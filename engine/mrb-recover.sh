#!/bin/bash
# mrb-recover.sh - bring one app's data back from the backups, and rehearse exactly that.
#   rehearse [<container>]   restore the app's data from the backup into a scratch folder, compare it with the live data, and start a copy
#                            of the container on the restored data with NO network; no name = the app rehearsed longest ago
#   app <container> [--source local|cloud|auto] [--snapshot <id>] [--plan]
#                            put the app's data back from a backup: stops the app (and the ones sharing its network), keeps the current folder
#                            aside as .mrb-old-*, restores, starts it again and waits until it is healthy. --plan only says what it would do.
# The rehearsal and the real recovery share the same steps (pick the repository and snapshot, restore, check), so a rehearsal that passes
# is a recovery that has been run for real except for the final swap.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
. "$HERE/mrb-snap.sh"
mrb_log_init recover
CMD=${1:-}; shift
DOCKER=${MRB_DOCKER:-docker}
HEALTH_WAIT=${MRB_HEALTH_WAIT:-180}
APPDATA=$(cfg .sources.appdata_dir); [ -z "$APPDATA" ] && APPDATA=$(jq -r '.appdata // empty' /boot/config/docker.json 2>/dev/null)
RSTATE=$LOG_DIR/rehearse-apps.json
die() { log "recover $CMD FAILED: $1"; echo "FAILED: $1"; exit 1; }
validname() { case "$1" in ''|*[!A-Za-z0-9_.-]*) return 1 ;; esac; }

# ---- what belongs to an app ---------------------------------------------------------------------------------------------
# app_units <container json>: the appdata folders an app uses (one per line): bind mounts under the appdata folder, plus its compose folder
app_units() {
  local j=$1 b rel w
  [ -n "$APPDATA" ] || return 0
  { echo "$j" | jq -r '.Mounts[]?|select(.Type=="bind")|.Source'
    echo "$j" | jq -r '.Config.Labels["com.docker.compose.project.working_dir"] // empty'; } | while read -r b; do
    case "$b" in "$APPDATA"/*) rel=${b#"$APPDATA"/}; echo "$APPDATA/${rel%%/*}" ;; esac
  done | sort -u
}
# the apps that have data under the appdata folder (one container name per line)
covered_apps() { local c; for c in $("$DOCKER" ps -a --format '{{.Names}}' 2>/dev/null); do case "$c" in mrb-rehearse-*) continue ;; esac; j=$("$DOCKER" inspect "$c" 2>/dev/null | jq -c '.[0]'); [ -n "$(app_units "$j" | head -1)" ] && echo "$c"; done; }
# not_rehearsable <container json>: prints why an app cannot be started safely as a copy, or nothing
not_rehearsable() {
  local j=$1
  [ "$(echo "$j" | jq -r '.HostConfig.Privileged')" = true ] && { echo "it runs privileged"; return; }
  echo "$j" | jq -e '[.Mounts[]?|select(.Source|test("docker.sock"))]|length>0' >/dev/null 2>&1 && { echo "it controls Docker itself"; return; }
  echo "$j" | jq -e '[.HostConfig.CapAdd[]?|select(test("NET_ADMIN|SYS_ADMIN"))]|length>0 or ([.HostConfig.Devices[]?|select(.PathOnHost|test("net/tun"))]|length>0)' >/dev/null 2>&1 && { echo "it needs network administration rights (a VPN)"; return; }
  "$DOCKER" image inspect "$(echo "$j" | jq -r '.Config.Image')" >/dev/null 2>&1 || { echo "its image is not on this NAS"; return; }
}

# ---- the shared steps ---------------------------------------------------------------------------------------------------
pick_repo() {   # pick_repo <local|cloud|auto> -> sets K, SNAP, STIME, SEPOCH
  local want=$1 k order=() try
  mrb_restic_prep || die "restic or the password file is not ready"
  case "$want" in local) order=(local) ;; cloud) order=(cloud) ;; *) order=(local cloud) ;; esac
  for w in "${order[@]}"; do
    k=$(dest_find "$w"); [ -n "$k" ] || continue
    SNAP=; for try in 1 2 3; do SNAP=$(dest_restic "$k" snapshots --json --latest 1 2>>"$MRB_LOG" | jq -r 'sort_by(.time)|last|.id // empty'); [ -n "$SNAP" ] && break; sleep 10; done
    [ -n "$SNAP" ] && { K=$k; STIME=$(dest_restic "$K" snapshots --json 2>/dev/null | jq -r --arg id "$SNAP" '.[]|select(.id==$id)|.time'); SEPOCH=$(date -d "$STIME" +%s); return 0; }
    log "no snapshot could be read from ${D_NAME[$k]}"
  done
  die "no backup could be read (tried: ${order[*]})"
}
restore_units() {   # restore_units <target> <unit...>: restore the folders from the chosen snapshot, at the lowest priority
  local tgt=$1 inc=() u; shift
  for u in "$@"; do inc+=(--include "$u"); done
  dest_opts "$K"; nice -n 19 ionice -c3 "$RESTIC" -r "${D_REPO[$K]}" "${DOPTS[@]}" restore "$SNAP" --target "$tgt" "${inc[@]}" >>"$MRB_LOG" 2>&1
}
unit_bytes() { local t=0 u; for u in "$@"; do [ -e "$u" ] && t=$((t + $(du -sxb "$u" 2>/dev/null | cut -f1))); done; echo $t; }
wait_healthy() {   # wait_healthy <container> <seconds> -> 0 healthy (or running and steady), 1 not
  local n=$1 limit=$2 t=0 h st r r0 steady=0
  r0=$("$DOCKER" inspect -f '{{.RestartCount}}' "$n" 2>/dev/null)
  while [ $t -lt "$limit" ]; do
    st=$("$DOCKER" inspect -f '{{.State.Status}}' "$n" 2>/dev/null); h=$("$DOCKER" inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$n" 2>/dev/null); r=$("$DOCKER" inspect -f '{{.RestartCount}}' "$n" 2>/dev/null)
    case "$st" in exited|dead) return 1 ;; esac
    [ "$r" = "$r0" ] || return 1
    if [ -n "$h" ]; then [ "$h" = healthy ] && return 0; [ "$h" = unhealthy ] && return 1
    else [ "$st" = running ] && steady=$((steady+1)) || steady=0; [ $steady -ge "${MRB_STABLE_SECONDS:-30}" ] && return 0; fi
    sleep 1; t=$((t+1))
  done
  [ -n "$h" ] && return 1 || return 0
}

# run_sandbox <container name> <container json> <root>: start a copy of the container with NO network, every folder under the appdata folder
# taken from <root><original path> instead (the restored data), anything else read-only. 0 = it came up healthy/steady, 1 = it did not
# (SBWHY says what the log showed), 2 = it never got to start.
run_sandbox() {
  local SB=$1 j=$2 ROOT=$3 SCR=$3
  local args=() img hc; img=$(echo "$j" | jq -r '.Config.Image')
  args=(create --name "$SB" --label mrb.rehearsal=1 --network none --restart no --cpus 1 --memory "$(cfg .rehearsal.sandbox_memory || echo 2g)" --pids-limit 1024 --stop-timeout 5)
  local usr wd; usr=$(echo "$j" | jq -r '.Config.User // empty'); wd=$(echo "$j" | jq -r '.Config.WorkingDir // empty')
  [ -n "$usr" ] && args+=(--user "$usr"); [ -n "$wd" ] && args+=(--workdir "$wd")
  while IFS= read -r e; do [ -n "$e" ] && args+=(-e "$e"); done < <(echo "$j" | jq -r '.Config.Env[]?')
  local src dst rw
  while IFS=$'\t' read -r ty src dst rw; do
    case "$ty" in
      bind) case "$src" in "$APPDATA"/*) if [ -e "$ROOT$src" ]; then args+=(-v "$ROOT$src:$dst"); else mkdir -p "$ROOT/.empty$dst"; chmod 1777 "$ROOT/.empty" "$ROOT/.empty$dst" 2>/dev/null; args+=(-v "$ROOT/.empty$dst:$dst"); fi ;; *) if [ "$rw" = true ]; then mkdir -p "$ROOT/.empty$dst"; chmod 1777 "$ROOT/.empty" 2>/dev/null; chown --reference="$src" "$ROOT/.empty$dst" 2>/dev/null; chmod --reference="$src" "$ROOT/.empty$dst" 2>/dev/null || chmod 1777 "$ROOT/.empty$dst"; args+=(-v "$ROOT/.empty$dst:$dst"); else args+=(-v "$src:$dst:ro"); fi ;; esac ;;   # a folder the app writes to gets an empty one: the real data is never touched
      tmpfs) args+=(--tmpfs "$dst") ;;
      volume) args+=(-v "$dst") ;;
    esac
  done < <(echo "$j" | jq -r '.Mounts[]?|[.Type,.Source,.Destination,.RW]|@tsv')
  hc=$(echo "$j" | jq -c '.Config.Healthcheck // empty')
  if [ -n "$hc" ] && [ "$(echo "$hc" | jq -r '.Test[0]')" != NONE ]; then
    local ht; case "$(echo "$hc" | jq -r '.Test[0]')" in CMD-SHELL) ht=$(echo "$hc" | jq -r '.Test[1]') ;; CMD) ht=$(echo "$hc" | jq -c '.Test[1:]' | jq -r -f "$HERE/mrb-shquote.jq") ;; esac
    [ -n "${ht:-}" ] && args+=(--health-cmd "$ht" --health-interval 10s --health-retries 3 --health-start-period 30s)
  fi
  local ent; ent=$(echo "$j" | jq -r '.Config.Entrypoint // empty | if type=="array" then .[0] else . end')
  [ -n "$ent" ] && args+=(--entrypoint "$ent")
  args+=("$img")
  while IFS= read -r -d '' a; do args+=("$a"); done < <(echo "$j" | jq -j '[(.Config.Entrypoint // [] | if type=="array" then .[1:] else [] end)[], (.Config.Cmd // [])[]] | .[] | (. + "\u0000")')   # NUL-separated: an argument may hold newlines
  "$DOCKER" rm -f "$SB" >/dev/null 2>&1
  "$DOCKER" "${args[@]}" >>"$MRB_LOG" 2>&1 || { SBWHY="the copy of the container could not be created (see the log)"; return 2; }
  "$DOCKER" start "$SB" >>"$MRB_LOG" 2>&1 || { SBWHY="the copy of the container could not be started"; return 2; }
  if wait_healthy "$SB" "$HEALTH_WAIT"; then return 0; fi
  SBWHY=$("$DOCKER" logs --tail 15 "$SB" 2>&1 | sed 's/^/    /'); echo "$SBWHY" >> "$MRB_LOG"
  return 1
}
# the copy has no network, so an app that needs the internet to start (downloads, a VPN, a build) is not a failed restore
needs_network() { echo "$1" | grep -qiE 'EAI_AGAIN|ENOTFOUND|getaddrinfo|could not resolve|name resolution|network is unreachable|no route to host|temporary failure in name|connection refused.*(443|80)|dial tcp.*lookup'; }

# defer_check: exit quietly while another job that must not be slowed (the library copy, a backup, the media mover) is running
defer_check() {
  local f lockfiles; lockfiles=$(cfg_list .rehearsal.defer_while); [ -n "${MRB_REHEARSE_NOW:-}" ] && lockfiles=    # started by hand: do not wait for the library copy, only for a backup
  for f in $lockfiles /tmp/mrb-backup.lock; do
    [ -e "$f" ] || continue; exec 8<"$f"; if ! flock -n 8; then log "not now: $f is held by another job"; echo "OK: deferred, another job is running"; exit 0; fi; exec 8<&-
  done
}

# compare_restored <root> <unit...>: the restored files (under <root><unit>) against the live ones. Sets files same changed bad dbok dbbad and CMPWHY; 1 = a problem
compare_restored() {
  local root=$1 u f rel; shift
  files=0; same=0; changed=0; bad=0; dbok=0; dbbad=0; CMPWHY=
  for u in "$@"; do
    [ -d "$root$u" ] || { [ -e "$u" ] && { CMPWHY="$u is not in the backup"; return 1; }; continue; }
    while IFS= read -r -d '' f; do
      rel=${f#"$root"}; files=$((files+1))
      case "$rel" in *.db|*.sqlite|*.sqlite3) mrb_db_check "$f"; case $? in 0) dbok=$((dbok+1)) ;; 1) dbbad=$((dbbad+1)); log "DATABASE damaged after restore: $rel" ;; esac; continue ;; esac
      case "/${rel#"$u"/}" in */cache/*|*/logs/*|*/log/*|*/tmp/*|*/transcodes/*|*.log|*.tmp|*.lock|*.pid|*.db-wal|*.db-shm) continue ;; esac   # these change or rotate while the app runs
      [ -f "$rel" ] || continue
      [ "$(stat -c '%Y %Z' "$rel" | tr ' ' '\n' | sort -n | tail -1)" -gt "$SEPOCH" ] && { changed=$((changed+1)); continue; }   # rewritten since (mtime or ctime): not comparable
      if cmp -s "$rel" "$f"; then same=$((same+1)); else bad=$((bad+1)); log "DIFFERENT after restore: $rel"; fi
    done < <(find "$root$u" -type f -print0)
  done
  [ "$files" -gt 0 ] || { CMPWHY="the restore produced no files"; return 1; }
  [ "$bad" -eq 0 ] || { CMPWHY="$bad restored file(s) differ from the originals"; return 1; }
  [ "$dbbad" -eq 0 ] || { CMPWHY="$dbbad restored database(s) failed their integrity check"; return 1; }
  return 0
}

# ---- rehearsal ----------------------------------------------------------------------------------------------------------
rstate_get() { [ -s "$RSTATE" ] && cat "$RSTATE" || echo '{}'; }
rstate_set() {   # rstate_set <name> <ok|failed|skipped> <message>
  rstate_get | jq --arg n "$1" --arg r "$2" --arg m "$3" --arg t "$(date -Is)" '.[$n]={result:$r,finished:$t,message:$m}' > "$RSTATE.tmp" && mv "$RSTATE.tmp" "$RSTATE"
  publish_apps
}
# the summary the page shows: how many apps have a passing rehearsal in the last 30 days
publish_apps() {
  local apps; apps=$(covered_apps | jq -R . | jq -sc 'map(select(length>0))')
  status_set '.rehearsal.apps=($r|{result:(.last.result // "none"),finished:(.last.finished // null),app:(.last.name // null),message:(.last.message // ""),total:($a|length),proven:[ $a[] as $n | select((.map[$n].result=="ok" or .map[$n].result=="data_only") and ((.map[$n].finished|sub("[+-][0-9:]+$";"Z")|fromdateiso8601) > (now - 30*86400))) | $n ],skipped:[ $a[] as $n | select(.map[$n].result=="skipped") | $n ],data_only:[ $a[] as $n | select(.map[$n].result=="data_only") | $n ],failed:[ $a[] as $n | select(.map[$n].result=="failed") | $n ],map:(.map|with_entries(select(.key as $k | $a|index($k))))})' --argjson a "$apps" --argjson r "$(rstate_get | jq -c '{map:., last:(to_entries|sort_by(.value.finished)|last|if . then (.value + {name:.key}) else null end)}')" 2>>"$MRB_LOG" || true
}
next_app() {   # the covered app whose last rehearsal is the oldest (never rehearsed first)
  local st; st=$(rstate_get)
  covered_apps | while read -r a; do echo "$(echo "$st" | jq -r --arg n "$a" '.[$n].finished // "0"') $a"; done | sort | head -1 | cut -d' ' -f2
}
rehearse() {
  local n=${1:-}; [ -n "$n" ] || n=$(next_app); [ -n "$n" ] || { log "no app has data in the backup to rehearse"; echo "OK: nothing to rehearse"; exit 0; }
  validname "$n" || die "bad container name"
  cfg_true .rehearsal.enabled || { log "the restore rehearsal is switched off"; echo "OK: switched off"; exit 0; }
  exec 9>$LOG_DIR/.rehearse-app.lock; flock -n 9 || { echo "OK: a rehearsal is already running"; exit 0; }
  defer_check
  local j; j=$("$DOCKER" inspect "$n" 2>/dev/null | jq -c '.[0]'); [ -n "$j" ] && [ "$j" != null ] || die "no such container: $n"
  local units=(); mapfile -t units < <(app_units "$j"); [ ${#units[@]} -gt 0 ] || die "$n keeps no data under the appdata folder"
  local why; why=$(not_rehearsable "$j"); if [ -n "$why" ]; then log "$n cannot be rehearsed: $why"; rstate_set "$n" skipped "cannot be rehearsed: $why"; mrb_alert_clear "rehearsal_app_$n"; echo "OK: $n skipped ($why)"; exit 0; fi
  pick_repo "$(cfg .rehearsal.source)"
  local need have max; SB=mrb-rehearse-$n
  SCR=$(cfg .rehearsal.scratch_dir); [ -n "$SCR" ] || SCR=$LOG_DIR/rehearse-tmp; SCR=$SCR/app-$n
  rm -rf "$SCR"; mkdir -p "$SCR"
  mrb_atexit '"$DOCKER" rm -f "$SB" >/dev/null 2>&1; rm -rf "$SCR"'
  "$DOCKER" rm -f "$SB" >/dev/null 2>&1
  need=$(unit_bytes "${units[@]}"); have=$(df -B1 --output=avail "$SCR" | tail -1); max=$(cfg .rehearsal.max_app_mb); max=${max:-30000}
  [ $((need / 1000000)) -le "$max" ] || { rstate_set "$n" skipped "too big to rehearse nightly ($((need/1000000)) MB)"; mrb_alert_clear "rehearsal_app_$n"; echo "OK: $n skipped (too big)"; exit 0; }
  [ "$have" -gt $((need * 2 + 200000000)) ] || { rstate_set "$n" failed "not enough free space to rehearse ($((need/1000000)) MB needed)"; die "not enough free space for the rehearsal of $n"; }
  log "rehearsing the recovery of $n from snapshot ${SNAP:0:8} (${D_NAME[$K]}): ${units[*]}"
  fail() { log "REHEARSAL FAILED ($n): $1"; rstate_set "$n" failed "$1"; mrb_alert "rehearsal_app_$n" "Recovery rehearsal of $n failed: $1"; echo "FAILED: $1"; exit 1; }
  restore_units "$SCR" "${units[@]}" || fail "the restore from the backup failed (see the log)"
  # 1. the restored files against the live ones
  compare_restored "$SCR" "${units[@]}" || fail "$CMPWHY"
  # 2. a copy of the container on the restored data, with no network
  local rc=0 SBWHY=; run_sandbox "$SB" "$j" "$SCR" || rc=$?
  if [ $rc -eq 0 ]; then
    log "rehearsal of $n passed: $files files restored ($same identical, $changed changed since), $dbok database(s) sound, the copy of the container ran with no network"
    rstate_set "$n" ok "$files files restored, copy started and ran steady"; mrb_alert_clear "rehearsal_app_$n"
    echo "OK: $n can be restored from the backup and starts from the restored data"
  elif [ $rc -eq 1 ] && needs_network "$SBWHY"; then
    log "rehearsal of $n: the data restored identically, but the app needs the internet to start so the copy could not be checked"
    rstate_set "$n" data_only "$files files restored and identical; the app needs the internet to start, so only the data was proven"; mrb_alert_clear "rehearsal_app_$n"
    echo "OK: $n's data restores identically (the app itself needs the internet to start, so it was not started)"
  else
    fail "$(echo "$SBWHY" | sed 's/^ *//' | grep -v '^$' | tail -1)"
  fi
}

# ---- the real recovery of one app ---------------------------------------------------------------------------------------
recover_app() {
  local n=${1:-}; shift; local SRC=auto SNAPID= PLAN=0
  while [ $# -gt 0 ]; do case "$1" in --source) SRC=$2; shift ;; --snapshot) SNAPID=$2; shift ;; --plan) PLAN=1 ;; *) die "unknown option $1" ;; esac; shift; done
  validname "$n" || die "bad container name"
  local j; j=$("$DOCKER" inspect "$n" 2>/dev/null | jq -c '.[0]'); [ -n "$j" ] && [ "$j" != null ] || die "no such container: $n"
  local units=(); mapfile -t units < <(app_units "$j"); [ ${#units[@]} -gt 0 ] || die "$n keeps no data under the appdata folder"
  pick_repo "$SRC"
  if [ -n "$SNAPID" ]; then SNAP=$SNAPID; STIME=$(dest_restic "$K" snapshots --json 2>/dev/null | jq -r --arg id "$SNAP" '.[]|select(.id|startswith($id))|.time'); [ -n "$STIME" ] || die "snapshot $SNAPID not found"; SEPOCH=$(date -d "$STIME" +%s); fi
  local deps=; deps=$(dependants_of "$n")
  if [ "$PLAN" = 1 ]; then
    echo "OK: would stop $n${deps:+ and $deps}, keep ${units[*]} aside as .mrb-old-*, restore it from snapshot ${SNAP:0:8} of $STIME (${D_NAME[$K]}), start $n again and wait until it is healthy"; exit 0
  fi
  lock_for_work
  local ts u old new bytes have c
  ts=$(snap_stamp)
  bytes=$(unit_bytes "${units[@]}"); have=$(df -B1 --output=avail "$(dirname "${units[0]}")" | tail -1); [ "$have" -gt $((bytes + 500000000)) ] || die "not enough free space to restore alongside the current data"
  SCR=$LOG_DIR/recover-tmp-$ts; mkdir -p "$SCR"; mrb_atexit 'rm -rf "$SCR"'
  log "recovering $n from snapshot ${SNAP:0:8} (${D_NAME[$K]}): ${units[*]}"
  restore_units "$SCR" "${units[@]}" || die "the restore from the backup failed; nothing was changed"
  for u in "${units[@]}"; do [ -d "$SCR$u" ] || die "$u is not in snapshot ${SNAP:0:8}; nothing was changed"; done
  for c in $deps; do "$DOCKER" stop -t 60 "$c" >/dev/null 2>&1 && STOPPED+=("$c"); done
  "$DOCKER" stop -t 60 "$n" >/dev/null 2>&1; STOPPED=("$n" "${STOPPED[@]}")
  local moved=()
  for u in "${units[@]}"; do
    old="$(dirname "$u")/.mrb-old-$(basename "$u")-$ts"; new="$u.mrb-new-$ts"
    if snap_supported "$u"; then snap_new_subvol "$new" || { restart_apps; die "could not create the new folder for $u; nothing was changed"; }; else mkdir -p "$new"; fi
    rsync -aHAX "$SCR$u"/ "$new"/ >>"$MRB_LOG" 2>&1 || { rm -rf "$new" 2>/dev/null; restart_apps; die "could not copy the restored data into place; the original was not touched"; }
    [ -e "$u" ] && { mv "$u" "$old" && moved+=("$old"); }
    mv "$new" "$u"
  done
  # the whole group was stopped: start the app first, then the ones that share its network
  "$DOCKER" start "$n" >>"$MRB_LOG" 2>&1
  local okh=true; wait_healthy "$n" "$HEALTH_WAIT" || okh=false
  for c in $deps; do "$DOCKER" start "$c" >>"$MRB_LOG" 2>&1; done; STOPPED=()
  status_set '.recover.last={app:$a,finished:$t,snapshot:$s,repo:$r,kept:$k,healthy:$h}' --arg a "$n" --arg t "$(date -Is)" --arg s "${SNAP:0:8}" --arg r "${D_NAME[$K]}" --argjson k "$(printf '%s\n' "${moved[@]:-}" | jq -R . | jq -sc 'map(select(length>0))')" --argjson h "$okh"
  [ "$okh" = true ] || die "$n was restored from snapshot ${SNAP:0:8} but is not healthy yet (see the log). The data from before is kept in ${moved[*]:-the .mrb-old folders}."
  log "recovered $n from snapshot ${SNAP:0:8}"
  echo "OK: $n is back as it was in snapshot ${SNAP:0:8} ($STIME). The data from before is kept in ${moved[*]:-.mrb-old folders}; remove it on the Snapshots tab when you are sure."
}

# dependants_of: containers sharing the network of another (same as the update engine)
dependants_of() {
  local name=$1 id c nm; id=$("$DOCKER" inspect -f '{{.Id}}' "$name" 2>/dev/null)
  for c in $("$DOCKER" ps -a --format '{{.Names}}' 2>/dev/null); do
    [ "$c" = "$name" ] && continue
    nm=$("$DOCKER" inspect -f '{{.HostConfig.NetworkMode}}' "$c" 2>/dev/null)
    case "$nm" in "container:$name"|"container:$id"|"container:${id:0:12}") echo "$c" ;; esac
  done
}

# ---- a lost pool ----------------------------------------------------------------------------------------------------------
# rehearse-pool: build a brand-new two-disk btrfs raid1 pool on loop files (a stand-in for two blank disks), create the app folders as subvolumes
# the way a recovery does, restore a set of small apps from the backup into it, compare, start one app from it, then take one "disk" away and
# check everything still reads (the mirror). Proves: blank pool -> restore -> app runs, and that the mirror does what it says.
rehearse_pool() {
  cfg_true .rehearsal.enabled || { log "the restore rehearsal is switched off"; echo "OK: switched off"; exit 0; }
  exec 9>$LOG_DIR/.rehearse-pool.lock; flock -n 9 || { echo "OK: a pool rehearsal is already running"; exit 0; }
  defer_check
  command -v losetup >/dev/null && command -v mkfs.btrfs >/dev/null || die "losetup and mkfs.btrfs are needed for the pool rehearsal"
  local cap; cap=$(cfg .rehearsal.pool_test_mb); cap=${cap:-1500}
  # which apps: the smallest ones that fit under the cap together
  local list=() total=0 a j units b one="" u
  while read -r a; do
    j=$("$DOCKER" inspect "$a" 2>/dev/null | jq -c '.[0]'); mapfile -t units < <(app_units "$j"); [ ${#units[@]} -gt 0 ] || continue
    b=$(unit_bytes "${units[@]}"); echo "$b $a"
  done < <(covered_apps) | sort -n | while read -r b a; do total=$((total + b)); [ $((total / 1000000)) -le "$cap" ] && echo "$a"; done > /tmp/mrb-pool-apps.$$
  mapfile -t list < /tmp/mrb-pool-apps.$$; rm -f /tmp/mrb-pool-apps.$$
  [ ${#list[@]} -gt 0 ] || die "no app is small enough for the pool rehearsal (limit ${cap} MB)"
  local units_all=() sbapp=""
  for a in "${list[@]}"; do j=$("$DOCKER" inspect "$a" 2>/dev/null | jq -c '.[0]'); mapfile -t units < <(app_units "$j"); units_all+=("${units[@]}")
    [ -z "$sbapp" ] && [ -z "$(not_rehearsable "$j")" ] && sbapp=$a; done
  mapfile -t units_all < <(printf '%s\n' "${units_all[@]}" | sort -u)
  local need; need=$(unit_bytes "${units_all[@]}")
  pick_repo "$(cfg .rehearsal.source)"
  SCR=$(cfg .rehearsal.scratch_dir); [ -n "$SCR" ] || SCR=$LOG_DIR/rehearse-tmp; SCR=$SCR/pool
  local img=$((need * 2 + 400000000)); [ "$img" -ge 600000000 ] || img=600000000
  img=$(( (img / 1048576 + 1) * 1048576 ))    # whole megabytes, so the loop devices see no partial sector
  [ "$(df -B1 --output=avail "$(dirname "$SCR")" | tail -1)" -gt $((img * 2 + need)) ] || die "not enough free space for the pool rehearsal"
  rm -rf "$SCR"; mkdir -p "$SCR/mnt"; POOLMNT=$SCR/mnt; LA=; LB=; SB=mrb-rehearse-pool
  mrb_atexit 'umount "$POOLMNT" 2>/dev/null; [ -n "$LA" ] && losetup -d "$LA" 2>/dev/null; [ -n "$LB" ] && losetup -d "$LB" 2>/dev/null; "$DOCKER" rm -f "$SB" >/dev/null 2>&1; rm -rf "$SCR"'
  local T0; T0=$(date +%s)
  pfail() { log "POOL REHEARSAL FAILED: $1"; status_set '.rehearsal.pool={result:"failed",finished:$t,message:$m}' --arg t "$(date -Is)" --arg m "$1"; mrb_alert rehearsal_pool "Pool rebuild rehearsal failed: $1"; echo "FAILED: $1"; exit 1; }
  truncate -s "$img" "$SCR/a.img" "$SCR/b.img" || pfail "could not create the stand-in disks"
  LA=$(losetup -f --show "$SCR/a.img") && LB=$(losetup -f --show "$SCR/b.img") || pfail "could not attach the stand-in disks"
  log "pool rehearsal: new raid1 pool on $LA + $LB, restoring ${list[*]} from snapshot ${SNAP:0:8} (${D_NAME[$K]})"
  mkfs.btrfs -q -f -d raid1 -m raid1 -L mrb-rehearse "$LA" "$LB" >>"$MRB_LOG" 2>&1 || pfail "a new raid1 pool could not be created"
  mount "$LA" "$POOLMNT" >>"$MRB_LOG" 2>&1 || pfail "the new pool could not be mounted"
  for u in "${units_all[@]}"; do mkdir -p "$(dirname "$POOLMNT$u")"; btrfs subvolume create "$POOLMNT$u" >>"$MRB_LOG" 2>&1 || pfail "could not create the folder for $u on the new pool"; done
  restore_units "$POOLMNT" "${units_all[@]}" || pfail "the restore into the new pool failed (see the log)"
  compare_restored "$POOLMNT" "${units_all[@]}" || pfail "$CMPWHY"
  local sbres="no app was started" rc=0 SBWHY=
  if [ -n "$sbapp" ]; then
    j=$("$DOCKER" inspect "$sbapp" 2>/dev/null | jq -c '.[0]'); run_sandbox "$SB" "$j" "$POOLMNT" || rc=$?
    if [ $rc -eq 0 ]; then sbres="$sbapp started from the new pool"
    elif [ $rc -eq 1 ] && needs_network "$SBWHY"; then sbres="$sbapp needs the internet to start, so only its data was checked"
    else pfail "$sbapp did not start from the new pool: $(echo "$SBWHY" | sed 's/^ *//' | grep -v '^$' | tail -1)"; fi
    "$DOCKER" rm -f "$SB" >/dev/null 2>&1
  fi
  # one disk dies: take it away, mount what is left, and read everything again
  sync; umount "$POOLMNT" || pfail "the new pool could not be unmounted"
  losetup -d "$LB"; LB=
  mount -o degraded,ro "$LA" "$POOLMNT" >>"$MRB_LOG" 2>&1 || pfail "the pool would not mount with one disk missing"
  local f1=$files s1=$same
  compare_restored "$POOLMNT" "${units_all[@]}" || pfail "with one disk missing: $CMPWHY"
  local secs=$(( $(date +%s) - T0 ))
  log "pool rehearsal passed: ${#list[@]} apps ($((need/1000000)) MB) restored into a brand-new raid1 pool, $f1 files identical; $sbres; still fully readable with one disk missing (${secs}s)"
  status_set '.rehearsal.pool={result:"ok",finished:$t,apps:$a,megabytes:($m|tonumber),files:($f|tonumber),started:$s,one_disk_missing_ok:true,seconds:($sec|tonumber)}' --arg t "$(date -Is)" \
    --argjson a "$(printf '%s\n' "${list[@]}" | jq -R . | jq -sc .)" --arg m "$((need/1000000))" --arg f "$f1" --arg s "$sbres" --arg sec "$secs"
  mrb_alert_clear rehearsal_pool
  echo "OK: a brand-new pool restored from the backup, and still readable with one disk missing"
}

case "$CMD" in
  rehearse) mrb_job rehearse-apps "App recovery rehearsal"; rehearse "${1:-}" ;;
  app) recover_app "$@" ;;
  rehearse-pool) mrb_job rehearse-pool "New pool rehearsal"; rehearse_pool ;;
  list) covered_apps ;;
  *) echo "usage: $0 rehearse [<container>] | rehearse-pool | app <container> [--source local|cloud|auto] [--snapshot ID] [--plan] | list" >&2; exit 1 ;;
esac
