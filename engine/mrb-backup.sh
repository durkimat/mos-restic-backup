#!/bin/bash
# mrb-backup.sh - nightly backup: stop listed containers -> restic backup to the PRIMARY destination (the first
# "local" destination, normally a disk in this NAS) -> restart them -> copy the new snapshots to every other
# destination (off-site rclone remotes, folders) -> retention -> publish the restore guide.
# Containers are stopped only while the primary copy is taken, never during uploads.
#
# Usage: mrb-backup.sh [--dry-run | --local]
#   --dry-run  show what would be backed up; stops nothing, writes nothing
#   --local    primary destination only (no copies to other destinations)
# All behaviour comes from settings.json (see settings.default.json).

HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init backup

MODE=full
case "${1:-}" in --dry-run) MODE=dry ;; --local) MODE=local ;; "") ;; *) echo "usage: $0 [--dry-run|--local]" >&2; exit 1 ;; esac
START=$(date +%s)

exec 9>/tmp/mrb-backup.lock
flock -n 9 || { log "another backup run is active, exiting"; exit 0; }

# A folder conversion or rollback swaps folders for a second or two: wait for it (it refuses to start while we run).
exec 7>/tmp/mrb-subvol.lock
flock -w 600 7 || { log "ABORT: a folder conversion has held its lock for 10 minutes"; mrb_alert backup "Backup skipped: a folder conversion is still running"; exit 1; }

# Optional: wait for another job's lock (e.g. a nightly media mover) so they do not overlap.
WLOCK=$(cfg .wait_for_lock.file); WSEC=$(cfg .wait_for_lock.seconds)
if [ -n "$WLOCK" ] && [ "${WSEC:-0}" -gt 0 ]; then
  exec 8>"$WLOCK"
  # the backup comes first: ask a long media job to pause (it stops at once and resumes at its next run), then wait for the lock
  if ! flock -n 8; then
    log "$WLOCK is busy: asking the media job to pause so the backup can run"; : > "${MRB_MEDIA_YIELD:-/tmp/mrb-media-yield}"
    flock -w "$WSEC" 8 || { rm -f "${MRB_MEDIA_YIELD:-/tmp/mrb-media-yield}"; log "ABORT: lock $WLOCK still held after ${WSEC}s"; mrb_alert backup "Backup skipped: $WLOCK busy for ${WSEC}s"; exit 1; }
    rm -f "${MRB_MEDIA_YIELD:-/tmp/mrb-media-yield}"
  fi
fi

mrb_restic_prep || { log "ABORT: cannot prepare restic (see message above)"; mrb_alert backup "Backup aborted: restic, password file or a destination setting is missing"; exit 1; }
[ ${#D_ID[@]} -gt 0 ] || { log "ABORT: no backup destination is enabled"; mrb_alert backup "Backup aborted: no destination configured"; exit 1; }
P=$(dest_first local); [ -z "$P" ] && P=0           # primary destination index
log "primary destination: ${D_NAME[$P]} (${D_TYPE[$P]}); ${#D_ID[@]} destination(s) in total"

# ---- helpers --------------------------------------------------------------------------------------
dest_reachable() {   # dest_reachable <k>: can we talk to it at all?
  if [ "${D_TYPE[$1]}" = folder ]; then [ -d "$(dirname "${D_REPO[$1]}")" ]
  else "$(cfg .rclone.binary)" --config "$(cfg .rclone.config)" lsd "$(jq -r ".destinations[${D_IDX[$1]}].remote" "$MRB_CFG"):" --tpslimit 5 >/dev/null 2>&1; fi
}
dest_ensure() {      # dest_ensure <k> [from-primary]: make sure the repository exists
  dest_restic "$1" cat config >/dev/null 2>&1 && return 0
  dest_reachable "$1" || return 1
  log "repository for ${D_NAME[$1]} does not exist yet: creating it"
  if [ -n "${2:-}" ] && [ "$1" != "$P" ]; then
    dest_restic "$1" init --from-repo "${D_REPO[$P]}" --from-password-file "$RESTIC_PASSWORD_FILE" --copy-chunker-params >>"$MRB_LOG" 2>&1
  else dest_restic "$1" init >>"$MRB_LOG" 2>&1; fi
}
dest_status() {      # dest_status <k> <result> [extra json fields]: merged into the destination's record (keeps stats and checks)
  local o; o="{\"name\":$(jq -Rn --arg n "${D_NAME[$1]}" '$n'),\"role\":\"${D_ROLE[$1]}\",\"result\":\"$2\",\"finished\":\"$(date -Is)\"$3}"
  status_set ".backup.destinations[\"${D_ID[$1]}\"] = ((.backup.destinations[\"${D_ID[$1]}\"] // {}) + $o + (if $o.result==\"ok\" then {last_ok:$o.finished} else {} end))"
  [ "${D_ROLE[$1]}" = local ] && status_set ".backup.local=.backup.destinations[\"${D_ID[$1]}\"]"
  [ "${D_ROLE[$1]}" = offsite ] && status_set ".backup.cloud=.backup.destinations[\"${D_ID[$1]}\"]"
  return 0
}
maintain() {         # maintain <k> <check percent or ''>: retention, weekly prune and integrity check
  dest_restic "$1" forget --keep-daily "$(dest_retention "$1" daily)" --keep-weekly "$(dest_retention "$1" weekly)" --keep-monthly "$(dest_retention "$1" monthly)" >>"$MRB_LOG" 2>&1
  if [ "$(date +%u)" = "$(cfg .maintenance_weekday)" ]; then
    dest_restic "$1" prune >>"$MRB_LOG" 2>&1
    local ck=(); [ -n "$2" ] && ck=(--read-data-subset="$2%")
    if dest_restic "$1" check "${ck[@]}" >>"$MRB_LOG" 2>&1; then log "weekly check OK: ${D_NAME[$1]}"; mrb_alert_clear "check_${D_ID[$1]}"
    else log "FAILED: weekly check ${D_NAME[$1]}"; mrb_alert "check_${D_ID[$1]}" "Weekly integrity check FAILED for ${D_NAME[$1]}"; fi
  fi
  record_stats "$1"
}

# bk_step <text>: what the backup is doing now, shown on the Running jobs sheet (step n of the total this run will have)
BK_N=0; BK_OF=3; [ "$MODE" = local ] || BK_OF=$(( 3 + ${#D_ID[@]} - 1 ))
bk_step() { BK_N=$((BK_N + 1)); [ "$MODE" = dry ] || status_set '.backup.running.step=$s|.backup.running.step_n=($n|tonumber)|.backup.running.step_of=($o|tonumber)|.backup.running.step_at=$t|del(.backup.running.progress)' --arg s "$1" --arg n "$BK_N" --arg o "$BK_OF" --arg t "$(date -Is)"; }
# bk_progress: passes restic's JSON lines on and, at most every 5 seconds, publishes the percentage, files and bytes done
bk_progress() {
  local l last=-5 now
  while IFS= read -r l; do
    printf '%s\n' "$l"
    case $l in *'"message_type":"status"'*) now=$SECONDS; [ $((now - last)) -ge 5 ] || continue; last=$now
      status_set '.backup.running.progress={percent:((($l.percent_done // 0) * 100) | floor),files_done:($l.files_done // 0),total_files:($l.total_files // 0),bytes_done:($l.bytes_done // 0),total_bytes:($l.total_bytes // 0),eta:($l.seconds_remaining // null)}' --argjson l "$l" 2>/dev/null ;; esac
  done
}

[ "$MODE" = dry ] || { status_set ".backup.running={\"started\":\"$(date -Is)\",\"mode\":\"$MODE\"}"; mrb_atexit 'status_set "del(.backup.running)"'; }

# ---- preflight ----------------------------------------------------------------------------------
bk_step "Getting ready (checking the disks, pausing or snapshotting the apps)"
cfg_true .sources.include_boot && ! mountpoint -q /boot && { log "ABORT: /boot not mounted"; mrb_alert backup "Backup aborted: /boot not mounted"; exit 1; }
if true; then
  dest_reachable "$P" || { log "ABORT: primary destination ${D_NAME[$P]} not reachable (disk not mounted?)"; mrb_alert backup "Backup aborted: ${D_NAME[$P]} is not reachable"; exit 1; }
  if ! dest_restic "$P" cat config >/dev/null 2>&1; then
    if [ "$MODE" = dry ]; then log "primary repository does not exist yet (dry run)"; else dest_ensure "$P" || { log "ABORT: cannot create ${D_NAME[$P]} repository"; mrb_alert backup "Backup aborted: cannot create the repository on ${D_NAME[$P]}"; exit 1; }; fi
  fi
fi

# ---- sources --------------------------------------------------------------------------------------
APPDATA=$(cfg .sources.appdata_dir); [ -z "$APPDATA" ] && APPDATA=$(jq -r '.appdata // empty' /boot/config/docker.json 2>/dev/null)
SRC=()
cfg_true .sources.include_boot && SRC+=(/boot)
cfg_true .sources.include_docker_state && [ -d /var/lib/docker/mos ] && SRC+=(/var/lib/docker/mos)
SRC+=("$STATE_DIR")
SKIP=$(cfg_list .sources.appdata_skip)
if [ -n "$APPDATA" ] && [ -d "$APPDATA" ]; then
  for d in "$APPDATA"/*/; do
    [ -d "$d" ] || continue; n=$(basename "$d")
    echo "$SKIP" | grep -qxF "$n" && continue        # folders the user unticked
    SRC+=("${d%/}")
  done
fi
while read -r p; do
  [ -z "$p" ] && continue
  if [ -e "$p" ]; then SRC+=("$p"); else log "warning: extra path missing: $p"; fi
done < <(cfg_list .sources.extra_paths)
EXCL=$(mktemp); mrb_atexit 'rm -f "$EXCL"'
# exclusions are plain patterns, or objects {pattern, reason} (the reason is for people)
jq -r '(.sources.excludes // [])[] | if type=="object" then .pattern else . end' "$MRB_CFG" > "$EXCL"

# ---- state snapshot (what a restore needs to know) -------------------------------------------------
{
  echo "# NAS state snapshot"; echo "Generated: $(date -Is)"; echo "Host: $(hostname)  Kernel: $(uname -r)"
  echo; echo "## Docker stacks (MOS source of truth: /boot/config/system/docker/compose)"
  for s in /boot/config/system/docker/compose/*/; do [ -d "$s" ] && echo "- $(basename "$s")"; done
  echo; echo "## Containers (name | image | bind mounts)"
  for c in $(docker ps -a --format '{{.Names}}' 2>/dev/null); do
    echo "- $c | $(docker inspect "$c" --format '{{.Config.Image}}') | $(docker inspect "$c" --format '{{range .Mounts}}{{.Source}}->{{.Destination}} {{end}}')"
  done
  echo; echo "## Images built locally (cannot be pulled; rebuild from the stack folder)"
  docker images --format '{{.Repository}}:{{.Tag}}' 2>/dev/null | grep -vE '/|<none>' || true
  echo; echo "## Appdata folders"; [ -d "$APPDATA" ] && du -sh "$APPDATA"/* 2>/dev/null
  echo; echo "## Extra paths"; cfg_list .sources.extra_paths
  echo; echo "## Containers stopped during the primary backup"; cfg_list .stop_containers
  echo; echo "## Destinations"; jq -r '.destinations[]|"- \(.name) (\(.role), \(.type))"' "$MRB_CFG"
  echo; echo "## Cron jobs"; crontab -l 2>/dev/null
  echo; echo "## Mounts"; mount | grep -E '/mnt/|/boot ' ; echo; lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT 2>/dev/null
} > "$STATE_DIR/STATE.md" 2>/dev/null
docker ps -a --format '{{json .}}' > "$STATE_DIR/containers.jsonl" 2>/dev/null
for c in $(docker ps -a --format '{{.Names}}' 2>/dev/null); do docker inspect "$c"; done > "$STATE_DIR/container-inspect.json" 2>/dev/null
docker images --format '{{json .}}' > "$STATE_DIR/images.jsonl" 2>/dev/null
jq 'del(.password_file)' "$MRB_SETTINGS" > "$STATE_DIR/settings.json" 2>/dev/null

if [ "$MODE" = dry ]; then
  log "DRY RUN: ${#SRC[@]} sources: ${SRC[*]}"
  if dest_restic "$P" cat config >/dev/null 2>&1; then
    dest_restic "$P" backup --dry-run --exclude-caches --exclude-file "$EXCL" "${SRC[@]}" 2>&1 | tail -8 | tee -a "$MRB_LOG"
  else log "the primary repository does not exist yet, so there is no size estimate (the first real run creates it)"; fi
  exit 0
fi

# ---- stop or pause containers, take snapshots, back up to the primary destination, restart ---------------
# With snapshots.backup_source.enabled the sources are read from read-only filesystem snapshots (see docs/SNAPSHOTS.md):
# listed containers are paused for the second the snapshot takes (or left running), not stopped for the whole copy.
# Anything that cannot be snapshotted, or any failure, falls back to the old method: stop, copy live, restart.
. "$HERE/mrb-snap.sh"
DOCKER=${MRB_DOCKER:-docker}
STOPPED=(); PAUSED=(); BSNAPS=(); NSRUN=()
restart_all() { local c; for c in "${STOPPED[@]}"; do "$DOCKER" start "$c" >/dev/null 2>&1 && log "restarted $c"; done; STOPPED=(); }
unpause_all() { local c; for c in "${PAUSED[@]}"; do if resume_container "$DOCKER" "$c"; then log "resumed $c"; else log "warning: could not resume $c"; fi; done; PAUSED=(); }
drop_backup_snaps() { local s; for s in "${BSNAPS[@]}"; do snap_delete "$s" || log "warning: could not delete backup snapshot $s"; done; BSNAPS=(); }
mrb_atexit 'drop_backup_snaps'; mrb_atexit 'restart_all'; mrb_atexit 'unpause_all'     # runs in reverse: resume, restart, then delete the snapshots
stop_one() { [ "$("$DOCKER" inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" = true ] && "$DOCKER" stop -t 60 "$1" >/dev/null 2>&1 && { STOPPED+=("$1"); log "stopped $1"; }; return 0; }

SNAPMAP=$(mktemp); mrb_atexit 'rm -f "$SNAPMAP"'     # alternating lines: snapshot path, original path (parents first)
declare -A ROOTSNAP=()
backup_snap_of() {   # backup_snap_of <subvolume root> -> LASTSNAP = its read-only snapshot (taken once per run; not a subshell: it keeps state)
  local r=$1 d
  if [ -n "${ROOTSNAP[$r]:-}" ]; then LASTSNAP=${ROOTSNAP[$r]}; return 0; fi
  d="$(snap_dir "$r")/backup/$(snap_id_for "$r")-$$"; mkdir -p "$(dirname "$d")" || return 1
  snap_create_ro "$r" "$d" || return 1
  BSNAPS+=("$d"); ROOTSNAP[$r]=$d; LASTSNAP=$d
}
take_backup_snapshots() {   # fills SNAPMAP; non-zero if any source that should be snapshotted could not be
  local s r n; : > "$SNAPMAP"
  for s in $(printf '%s\n' "${SRC[@]}" | sort); do
    [ -d "$s" ] && snap_supported "$s" || continue
    r=$(snap_root_of "$s") || continue
    backup_snap_of "$r" || { log "snapshot of $r failed"; return 1; }
    printf '%s\n%s\n' "$LASTSNAP${s#"$r"}" "$s" >> "$SNAPMAP"
    while read -r n; do
      [ -z "$n" ] && continue
      backup_snap_of "$n" || { log "snapshot of $n failed"; return 1; }
      printf '%s\n%s\n' "$LASTSNAP" "$n" >> "$SNAPMAP"
    done < <(snap_nested "$s" | sort -u)
  done
  return 0
}
NS_SCRIPT='while read -r s && read -r t; do mount --bind "$s" "$t" || exit 97; done < "$1"; shift; exec "$@"'

# a snapshot-served path is safe to leave running (or pause) only if everything the container mounts under a source is covered
covered() {   # covered <container>
  local b s
  while read -r b; do
    [ -z "$b" ] && continue
    for s in "${SRC[@]}"; do
      case "$b/" in "$s"/*) ;; *) case "$s/" in "$b"/*) ;; *) continue ;; esac ;; esac     # b and s overlap?
      [ -d "$s" ] && snap_supported "$s" && snap_root_of "$s" >/dev/null || return 1
    done
  done < <("$DOCKER" inspect "$1" 2>/dev/null | jq -r '.[0].Mounts[]?|select(.Type=="bind")|.Source')
  return 0
}

USE_SNAP=false
if cfg_true .snapshots.backup_source.enabled; then
  for s in "${SRC[@]}"; do      # snapshots left behind by a crashed run (we hold the backup lock, so none is in use)
    d="$(snap_dir "$s" 2>/dev/null)/backup"; [ -d "$d" ] || continue
    for o in "$d"/*; do [ -d "$o" ] && snap_delete "$o" && log "removed leftover backup snapshot $o"; done
  done
  DEFMODE=$(cfg .snapshots.backup_source.container_mode); DEFMODE=${DEFMODE:-pause}
  declare -A CMODE=()
  while read -r c; do
    [ -z "$c" ] && continue
    m=$(jq -r --arg c "$c" '.snapshots.backup_source.container_modes[$c] // empty' "$MRB_CFG"); m=${m:-$DEFMODE}
    [ "$m" = stop ] || covered "$c" || { log "$c has data that cannot be snapshotted: it is stopped instead"; m=stop; }
    CMODE[$c]=$m
  done < <(cfg_list .stop_containers)
  for c in "${!CMODE[@]}"; do [ "${CMODE[$c]}" = stop ] && stop_one "$c"; done
  for c in "${!CMODE[@]}"; do
    [ "${CMODE[$c]}" = pause ] && [ "$("$DOCKER" inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" = true ] && {
      PAUSED+=("$c")   # listed first: even a failed pause can leave it frozen
      if "$DOCKER" pause "$c" >/dev/null 2>&1; then log "paused $c"; else log "could not pause $c"; fi; }
  done
  T0=$(date +%s.%N)
  if take_backup_snapshots; then
    unpause_all
    if [ -s "$SNAPMAP" ]; then
      NSRUN=(unshare -m --propagation private bash -c "$NS_SCRIPT" _ "$SNAPMAP")
      if "${NSRUN[@]}" true 2>>"$MRB_LOG"; then
        USE_SNAP=true; log "backing up from $((($(wc -l < "$SNAPMAP"))/2)) read-only snapshot(s) taken in $(awk -v a="$(date +%s.%N)" -v b="$T0" 'BEGIN{printf "%.1f", a-b}')s"
      else log "could not mount the snapshots for the backup: falling back to stopping the apps"; fi
    else log "nothing to snapshot (sources are not on a snapshot-capable filesystem)"; fi
  else
    unpause_all; drop_backup_snaps; log "snapshot failed: falling back to stopping the apps"
  fi
  if ! $USE_SNAP; then
    NSRUN=(); drop_backup_snaps
    for c in "${!CMODE[@]}"; do stop_one "$c"; done
  fi
  status_set ".backup.snapshot_source={\"used\":$USE_SNAP,\"snapshots\":${#BSNAPS[@]},\"time\":\"$(date -Is)\"}"
else
  while read -r c; do [ -n "$c" ] && stop_one "$c"; done < <(cfg_list .stop_containers)
fi

bk_step "Backing up to ${D_NAME[$P]}"
log "backing up to ${D_NAME[$P]} (${#SRC[@]} sources$($USE_SNAP && echo ', from snapshots'))"
dest_opts "$P"
nice -n 10 ionice -c3 "${NSRUN[@]}" "$RESTIC" -r "${D_REPO[$P]}" "${DOPTS[@]}" backup --tag nightly --exclude-caches \
  --exclude-file "$EXCL" --host "$(hostname)" --json "${SRC[@]}" 2>>"$MRB_LOG" | bk_progress | tail -50 > /tmp/mrb-backup-json.$$
rc=${PIPESTATUS[0]}
SUMMARY=$(grep '"message_type":"summary"' /tmp/mrb-backup-json.$$ | tail -1); rm -f /tmp/mrb-backup-json.$$
drop_backup_snaps
restart_all
if [ $rc -eq 0 ] || [ $rc -eq 3 ]; then
  log "backup to ${D_NAME[$P]} OK (restic exit $rc)"
  SNAP=$(echo "$SUMMARY" | jq -r '.snapshot_id // empty'); ADDED=$(echo "$SUMMARY" | jq -r '.data_added // 0'); TOTAL=$(echo "$SUMMARY" | jq -r '.total_bytes_processed // 0')
  dest_status "$P" ok ",\"snapshot\":\"$SNAP\",\"bytes_added\":${ADDED:-0},\"bytes_total\":${TOTAL:-0},\"restic_exit\":$rc"
  mrb_alert_clear backup; mrb_alert_clear "backup_${D_ID[$P]}"   # "backup" = a run that was skipped or aborted
else
  log "FAILED: backup to ${D_NAME[$P]} exit $rc"; dest_status "$P" failed ""; mrb_alert "backup_${D_ID[$P]}" "Backup to ${D_NAME[$P]} FAILED (restic exit $rc)"; exit 1
fi
bk_step "Tidying old snapshots on ${D_NAME[$P]}"
maintain "$P" "$(cfg .local_check_percent)"

[ "$MODE" = local ] && { log "primary-only run finished"; status_set ".backup.last_run=\"$(date -Is)\""; exit 0; }

# ---- copy to every other destination ------------------------------------------------------------------
FAILED=0
for k in "${!D_ID[@]}"; do
  [ "$k" = "$P" ] && continue
  if ! dest_ensure "$k" from-primary; then
    log "FAILED: ${D_NAME[$k]} not reachable"; dest_status "$k" unreachable ""; mrb_alert "backup_${D_ID[$k]}" "${D_NAME[$k]} is not reachable (the primary backup succeeded)"; FAILED=1; continue
  fi
  bk_step "Copying the backup to ${D_NAME[$k]}"
  log "copying snapshots to ${D_NAME[$k]}"
  dest_opts "$k"
  dest_restic "$k" copy --from-repo "${D_REPO[$P]}" --from-password-file "$RESTIC_PASSWORD_FILE" >>"$MRB_LOG" 2>&1
  rc=$?
  if [ $rc -ne 0 ] && [ $rc -ne 3 ]; then log "FAILED: copy to ${D_NAME[$k]} exit $rc"; dest_status "$k" failed ""; mrb_alert "backup_${D_ID[$k]}" "Copy to ${D_NAME[$k]} FAILED (exit $rc); the primary backup is fine"; FAILED=1; continue; fi
  log "copy to ${D_NAME[$k]} OK"; dest_status "$k" ok ""; mrb_alert_clear "backup_${D_ID[$k]}"
  maintain "$k" ""
done

# ---- publish the restore guide (plain text, no secrets) to off-site destinations -----------------------------
if cfg_true .publish.enabled; then
  PUB=$(mktemp -d); mrb_atexit 'rm -rf "$PUB"'
  cp "$(cfg .publish.guide_file)" "$PUB/RESTORE-GUIDE.md" 2>/dev/null
  cp "$STATE_DIR/STATE.md" "$PUB/STATE.md"
  mkdir -p "$PUB/scripts"; cp "$HERE"/*.sh "$HERE"/settings.default.json "$PUB/scripts/" 2>/dev/null
  cp "$(cfg .restic_binary).version" "$PUB/restic.version" 2>/dev/null
  jq 'del(.password_file)' "$MRB_SETTINGS" > "$PUB/scripts/settings.json" 2>/dev/null
  mkdir -p "$PUB/_top"; cp "$PUB/RESTORE-GUIDE.md" "$PUB/STATE.md" "$PUB/restic.version" "$PUB/_top/" 2>/dev/null
  for k in "${!D_ID[@]}"; do
    [ "${D_ROLE[$k]}" = offsite ] || continue
    # scripts/ is mirrored so stale files disappear; the top-level files are copied. Never mirror the whole folder:
    # it also holds repo/ and flash/.
    if dest_sync "$k" "$PUB/scripts" scripts >>"$MRB_LOG" 2>&1 && dest_put "$k" "$PUB/_top" "" >>"$MRB_LOG" 2>&1; then log "restore guide published to ${D_NAME[$k]}"
    else log "warning: could not publish the restore guide to ${D_NAME[$k]}"; fi
  done
fi

status_set ".backup.last_run=\"$(date -Is)\" | .backup.duration_seconds=$(( $(date +%s) - START )) | .backup.result=\"$([ $FAILED = 0 ] && echo ok || echo partial)\""
[ $FAILED = 0 ] && date +%s > "$LOG_DIR/last-success"
log "=== backup complete$([ $FAILED = 0 ] || echo ' (with problems)') ==="
exit $FAILED
