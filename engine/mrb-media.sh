#!/bin/bash
# mrb-media.sh - the media library: a local staging folder on a disk pool, a cloud copy reached through rclone, and a
# mergerfs pool (set up in MOS) that presents the two as one library. This script owns the POLICY and the STATUS; MOS
# owns the mount and the pool.
#   status           read-only facts and the watch: mount, cloud, pool, room, disk pools, media apps, unusual deletes
#   ack-deletes      "that was me": forget the files counted by the big delete warning
#   sync             push new local files up (mode keep_both: copy; cloud_only: move; local_only: nothing)
#   pull             bring files that exist only in the cloud down to the local staging folder (never deletes)
#   check            compare both sides by name and size, both ways, and measure each side
#   verify           the same, but comparing each file's content hash too (slow: reads every local file)
#   setup-plan       read-only checklist of what a new system still needs
#   mkdirs           create the media folders in the staging area
#   retire-legacy    switch off an older media-mover cron job so two jobs do not fight
# Nothing here ever deletes a media file except `sync` in cloud_only mode, which removes the local copy of a file
# only after rclone has verified the upload. Settings: media.* (see settings.default.json).
# Speed: the cloud is several accounts joined together, so every folder listing costs several round trips. Sync therefore keeps a
# local manifest per folder (path, size, time of every file known to be in the cloud) and only contacts the cloud about files
# that are not in it. A clean check (or a full sync run) writes the manifest.
# Overrides for tests: MRB_MEDIA_YIELD, MRB_MEDIA_LOCK, MRB_MEDIA_PORT, MRB_MEDIA_NOMOUNTCHECK=1, MRB_CRON_JSON, MRB_VPOOLS_JSON,
# MRB_POOLS_JSON, MRB_PROC, MRB_DOCKER.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init media
CMD=${1:-status}; shift || true

MODE=$(cfg .media.mode); MODE=${MODE:-keep_both}
REMOTE=$(cfg .media.remote); STAGING=$(cfg .media.staging); MOUNT=$(cfg .media.mount); POOL=$(cfg .media.pool)
MIN_AGE=$(cfg .media.min_age); MIN_AGE=${MIN_AGE:-2h}; BW=$(cfg .media.bandwidth_limit); BW=${BW:-off}
MAXD=$(cfg .media.max_duration); MAXD=${MAXD:-5h}; RCADDR=$(cfg .media.rc); RCADDR=${RCADDR:-127.0.0.1:5573}
RCB=$(cfg .media.rclone_binary); RCB=${RCB:-/usr/bin/rcloneorig}; RCONF=$(cfg .media.rclone_config); [ -n "$RCONF" ] || RCONF=$(cfg .rclone.config)
mapfile -t DIRS < <(cfg_list .media.dirs); mapfile -t SKIP < <(cfg_list .media.skip)
EX=(); for p in "${SKIP[@]}"; do [ -n "$p" ] && EX+=(--exclude "$p"); done
rcl() { nice -n 10 ionice -c3 "$RCB" --config "${RCONF:-/dev/null}" "$@"; }
need_cfg() { [ -n "$REMOTE" ] && [ -n "$STAGING" ] && [ -n "$MOUNT" ] && [ ${#DIRS[@]} -gt 0 ] || { log "media settings are incomplete (remote, staging, cloud folder, media folders)"; return 1; }; }
# anything this job writes as root is handed to mos, the user MOS apps run as
own_mos() { [ "$(id -u)" -eq 0 ] && id mos >/dev/null 2>&1 && [ -d "$1" ] && find "$1" -xdev -user root -exec chown -h mos:mos {} +; return 0; }
TMP=$(mktemp -d); mrb_atexit 'rm -rf "$TMP"'
bytes() { numfmt --to=iec "$1" 2>/dev/null || echo "$1"; }
RCP=${MRB_MEDIA_PORT:-5581}   # rclone control ports used while a job runs: this one and the next
TAB=$'\t'; MANI=$STATE_DIR/media-manifest
# list_local <dir> [more rclone flags]: every file under the staging folder as path<TAB>size<TAB>time, sorted
list_local() { local d=$1; shift; rcl lsf -R --files-only --format pst --separator "$TAB" "${EX[@]}" "$@" "$STAGING/$d" 2>/dev/null | LC_ALL=C sort; }

# ---- facts ---------------------------------------------------------------------------------------------------
facts() {
  local mount_ok=false fst= rc_ok=false cloud_ok=false cloud_msg= pool_ok=false branches='[]' create= search= st_ok=false size=0 avail=0 free=null
  if [ -n "${MRB_MEDIA_NOMOUNTCHECK:-}" ]; then [ -d "$MOUNT" ] && mount_ok=true
  elif [ -n "$MOUNT" ] && mountpoint -q "$MOUNT" 2>/dev/null; then fst=$(findmnt -n -o FSTYPE "$MOUNT" 2>/dev/null); timeout 30 ls "$MOUNT" >/dev/null 2>&1 && mount_ok=true; fi
  curl -s -m5 -XPOST "$RCADDR/core/pid" >/dev/null 2>&1 && rc_ok=true
  if [ -n "$REMOTE" ]; then
    if out=$(timeout 90 "$RCB" --config "${RCONF:-/dev/null}" lsf "$REMOTE" --max-depth 1 --dirs-only 2>&1); then cloud_ok=true; else cloud_msg=$(echo "$out" | tail -1 | cut -c1-160); fi
  fi
  if [ -n "$POOL" ] && read -r src pf opts < <(findmnt -n -o SOURCE,FSTYPE,OPTIONS "$POOL" 2>/dev/null); then
    case "$pf" in *mergerfs*) pool_ok=true ;; esac
    # mergerfs shortens the branch list in the mount table (it drops the common /mnt/), so read the real command line first
    local cl; cl=$(ps -eo args 2>/dev/null | grep -F -- " $POOL" | grep -E '^mergerfs ' | head -1)
    if [ -n "$cl" ]; then
      local br; br=$(printf '%s' "$cl" | awk '{print $(NF-1)}'); branches=$(printf '%s' "$br" | tr ':' '\n' | jq -R . | jq -sc .)
      create=$(printf '%s' "$cl" | tr ' ,' '\n\n' | sed -n 's/^category\.create=//p;s/^create=//p' | head -1); search=$(printf '%s' "$cl" | tr ' ,' '\n\n' | sed -n 's/^category\.search=//p;s/^search=//p' | head -1)
    else
      branches=$(printf '%s' "$src" | tr ':' '\n' | sed 's|^[^/]|/mnt/&|' | jq -R . | jq -sc .)
      create=$(printf '%s' "$opts" | tr ',' '\n' | sed -n 's/^category\.create=//p;s/^create=//p' | head -1); search=$(printf '%s' "$opts" | tr ',' '\n' | sed -n 's/^category\.search=//p;s/^search=//p' | head -1)
    fi
    if [ -z "$create" ] && command -v getfattr >/dev/null && [ -e "$POOL/.mergerfs" ]; then create=$(getfattr -n user.mergerfs.category.create --only-values "$POOL/.mergerfs" 2>/dev/null); search=$(getfattr -n user.mergerfs.category.search --only-values "$POOL/.mergerfs" 2>/dev/null); fi
  fi
  if [ -n "$STAGING" ] && [ -d "$STAGING" ]; then
    st_ok=true; read -r size avail < <(df -B1 --output=size,avail "$STAGING" 2>/dev/null | tail -1)
    [ "${size:-0}" -gt 0 ] && free=$(( avail * 100 / size ))
  fi
  status_set '.media.health={checked:$t,mount:{ok:$m,path:$mp,fstype:$f},rc:{ok:$r},cloud:{ok:$c,message:$cm,remote:$rem},pool:{ok:$p,path:$pp,branches:$b,create:$cr,search:$se},staging:{ok:$s,path:$sp,total_bytes:($z|tonumber),free_bytes:($a|tonumber),free_percent:$fr}}' \
    --arg t "$(date -Is)" --argjson m "$mount_ok" --arg mp "$MOUNT" --arg f "$fst" --argjson r "$rc_ok" --argjson c "$cloud_ok" --arg cm "$cloud_msg" --arg rem "$REMOTE" \
    --argjson p "$pool_ok" --arg pp "$POOL" --argjson b "$branches" --arg cr "$create" --arg se "$search" --argjson s "$st_ok" --arg sp "$STAGING" --arg z "${size:-0}" --arg a "${avail:-0}" --argjson fr "$free"
  MOUNT_OK=$mount_ok; POOL_OK=$pool_ok; CLOUD_OK=$cloud_ok; CLOUD_MSG=$cloud_msg; RC_OK=$rc_ok; STAGING_OK=$st_ok
}

# ---- the watch: what media depends on, checked without touching the cloud or changing anything ---------------------
# raise an alert only when the trouble is new, so a problem that lasts is notified once
watch_alert() { # watch_alert <key> <message, empty when all is well>
  if [ -z "$2" ]; then mrb_alert_clear "$1"; elif [ "$(jq -r --arg k "$1" '.alerts[$k] != null' "$STATUS_FILE" 2>/dev/null)" != true ]; then mrb_alert "$1" "$2"; fi
}
# the device a path is mounted from, as a given mount table sees it (reads /proc only, so a stuck mount cannot stall it)
mount_dev() { awk -v p="${2// /\\040}" '$5==p {d=$3} END{print d}' "$1" 2>/dev/null; }
watch_pools() {
  local pj=${MRB_POOLS_JSON:-/boot/config/pools.json} name ok out='[]'
  [ -s "$pj" ] || { echo "$out"; return; }
  while IFS= read -r name; do
    ok=false; mountpoint -q "/mnt/$name" 2>/dev/null && ok=true
    out=$(echo "$out" | jq -c --arg n "$name" --argjson o "$ok" '. + [{name:$n,mount:("/mnt/"+$n),ok:$o}]')
  done < <(jq -r '.[] | select(.automount != false) | .name' "$pj" 2>/dev/null)
  echo "$out"
}
# every container that is given the combined library (or a folder in it), and whether it still sees the mounted one
watch_apps() { # prints a JSON list, or null when Docker does not answer
  local dk=${MRB_DOCKER:-docker} proc=${MRB_PROC:-/proc} ids list host name run pid dest sees out='[]'
  [ -n "$POOL" ] && command -v "$dk" >/dev/null 2>&1 && ids=$(timeout -k 5 30 "$dk" ps -aq 2>/dev/null) || { echo null; return; }
  [ -n "$ids" ] || { echo "$out"; return; }
  list=$(timeout -k 5 60 "$dk" inspect $ids 2>/dev/null) || { echo null; return; }
  host=$(mount_dev "$proc/self/mountinfo" "$POOL")
  while IFS=$'\t' read -r name run pid dest; do
    sees=null
    if [ "$run" = true ]; then sees=false; [ -n "$host" ] && [ "$(mount_dev "$proc/$pid/mountinfo" "$dest")" = "$host" ] && sees=true; fi
    out=$(echo "$out" | jq -c --arg n "$name" --argjson r "$run" --argjson s "$sees" '. + [{name:$n,running:$r,sees:$s}]')
  done < <(echo "$list" | jq -r --arg p "$POOL" '.[] | (first(.Mounts[]? | select(.Type=="bind" and (.Source==$p or (.Source|startswith($p+"/")))))) as $m | [(.Name|ltrimstr("/")), .State.Running, .State.Pid, $m.Destination] | @tsv')
  echo "$out"
}
# Big delete warning: compare the files on this NAS with the last look. A file is gone when neither its name nor the file
# itself (inode: a rename or a move keeps it) is anywhere in the media folders. Gone files are counted over 24 hours.
# watch_deletes [rebase]: rebase takes the new look without counting (after this plugin moved files to the cloud itself)
watch_deletes() {
  local seen=$STATE_DIR/media-seen.tsv gone=$STATE_DIR/media-gone.tsv root=$STATE_DIR/media-seen.root cur=$TMP/seen now d p limit
  limit=$(cfg .media.delete_warn_files); limit=${limit:-25}
  [ "$STAGING_OK" = true ] || return 0
  [ -n "${MRB_MEDIA_NOMOUNTCHECK:-}" ] || [ "$(findmnt -n -o TARGET -T "$STAGING" 2>/dev/null)" != / ] || return 0   # its disk pool is not mounted
  local skip=(); for p in "${SKIP[@]}"; do case "$p" in ''|*/*) ;; *) skip+=(! -name "$p") ;; esac; done
  (
    flock -w 60 6 || exit 0
    : > "$cur"
    for d in "${DIRS[@]}"; do
      [ -d "$STAGING/$d" ] || continue
      find "$STAGING/$d" -xdev -type f "${skip[@]}" -printf "%i\t%s\t$d/%P\n" >> "$cur" 2>/dev/null || exit 0   # a partial look proves nothing
    done
    now=$(date +%s); touch "$gone"
    [ "$(cat "$root" 2>/dev/null)" = "$STAGING" ] || { rm -f "$seen"; : > "$gone"; echo "$STAGING" > "$root"; }
    if [ -f "$seen" ] && [ "${1:-}" != rebase ]; then
      awk -F'\t' -v now="$now" -v dirs="$(printf '%s\n' "${DIRS[@]}")" 'BEGIN{n=split(dirs,a,"\n"); for(i=1;i<=n;i++) want[a[i]]=1}
        FILENAME==ARGV[1] {ino[$1]=1; path[$3]=1; next} {split($3,s,"/")} (s[1] in want) && !($1 in ino) && !($3 in path) {print now "\t" $2 "\t" $3}' "$cur" "$seen" >> "$gone"
    fi
    # drop what is older than a day, and what has come back
    awk -F'\t' -v since="$((now - 86400))" 'FILENAME==ARGV[1] {path[$3]=1; next} $1>=since && !($3 in path)' "$cur" "$gone" > "$gone.new" && mv "$gone.new" "$gone"
    cp "$cur" "$seen"
    status_set '.media.watch.deletes={count:($c|tonumber),bytes:($b|tonumber),limit:($l|tonumber),since:(if $s=="" then null else ($s|tonumber|todate) end),examples:($e|split("\n")|map(select(.!="")))}' \
      --arg c "$(wc -l < "$gone")" --arg b "$(awk -F'\t' '{b+=$2} END{printf "%.0f", b}' "$gone")" --arg l "$limit" --arg s "$(head -1 "$gone" | cut -f1)" --arg e "$(tail -n 5 "$gone" | cut -f3)"
  ) 6>"$STATE_DIR/media-watch.lock"
  local n; n=$(wc -l < "$gone" 2>/dev/null || echo 0)
  if [ "$limit" -gt 0 ] && [ "$n" -ge "$limit" ]; then watch_alert media_deletes "$n media files were deleted from this NAS in the last day. If that was not you, open the Media page now, while they can still be got back."
  else mrb_alert_clear media_deletes; fi
}
watch() {
  local pools apps was_cloud bad
  was_cloud=$1
  pools=$(watch_pools); apps=$(watch_apps)
  status_set '.media.watch+={checked:$t,pools:$p,apps:$a}' --arg t "$(date -Is)" --argjson p "$pools" --argjson a "$apps"
  bad=$(echo "$pools" | jq -r '[.[]|select(.ok|not)|.name]|join(", ")'); watch_alert media_disks "${bad:+Disk pool not mounted: $bad.}"
  bad=; [ -n "$POOL" ] && [ "$POOL_OK" != true ] && bad="The combined media library $POOL is not mounted."; watch_alert media_pool "$bad"
  bad=$(echo "$apps" | jq -r '[(. // [])[]|select(.sees == false)|.name]|join(", ")'); [ "$POOL_OK" = true ] || bad=; watch_alert media_apps "${bad:+Not seeing the media library: $bad. Restart the app.}"
  # one missed answer from the cloud is normal; two in a row is worth telling
  bad=; [ -n "$REMOTE" ] && [ "$CLOUD_OK" != true ] && [ "$was_cloud" = false ] && bad="The cloud for your media has not answered twice in a row."; watch_alert media_cloud "$bad"
  # in cloud only mode a running job moves files away itself: leave the count to it
  [ "$MODE" = cloud_only ] && ! ( flock -n 9 ) 9>"${MRB_MEDIA_LOCK:-/tmp/media-mover.lock}" && return 0
  watch_deletes
}
do_status() {
  need_cfg || exit 1
  local was; was=$(jq -r '.media.health.cloud.ok' "$STATUS_FILE" 2>/dev/null)
  facts; watch "$was"
  clear_stale_running
  settle_check
}
# The weekly comparison removes a folder's saved list when files are only on this NAS; a list that is back means a sync
# has since run cleanly over that folder, so those files are in the cloud. Do not go on reporting them as missing.
settle_check() {
  [ "$MODE" = keep_both ] || return 0
  local d done='[]'
  for d in "${DIRS[@]}"; do [ -f "$MANI/$d.tsv" ] && done=$(echo "$done" | jq -c --arg d "$d" '. + [$d]'); done
  if jq -e --argjson done "$done" '[$done[] as $d | .media.check.dirs[$d].only_local // 0] | add // 0 | . > 0' "$STATUS_FILE" >/dev/null 2>&1; then
  status_set 'reduce $done[] as $d (.; if (.media.check.dirs[$d].only_local // 0) > 0 then .media.check.dirs[$d] |= (.matching += .only_local | .cloud_files += .only_local | (if (.differ // 0) == 0 and .only_cloud == 0 then .cloud_bytes = .local_bytes else . end) | .only_local = 0) else . end)
    | .media.check |= (.only_local = ([.dirs[].only_local] | add) | if .only_cloud + .only_local + (.differ // 0) == 0 then .result = "ok" | .message = "Both sides match: the sync since the comparison sent what was missing." else .message = "\(.only_cloud) file(s) only in the cloud, \(.only_local) only here\(if (.differ // 0) > 0 then ", \(.differ) differ" else "" end)." end)' --argjson done "$done"
  log "the sync since the last comparison sent the files that were only here"
  fi
  # the same rule as the comparison: files only here are not worth a warning (comparisons from older versions have no "differ")
  if jq -e '.alerts.media_check and (.media.check | .only_cloud == 0 and (.differ // 0) == 0)' "$STATUS_FILE" >/dev/null 2>&1; then mrb_alert_clear media_check; fi
}
# a record left behind by a run that was killed, or by a reboot: nothing holds the job lock, so nothing is running
clear_stale_running() {
  [ -n "$(jq -r '.media.running // empty' "$STATUS_FILE" 2>/dev/null)" ] || return 0
  ( exec 8>"${MRB_MEDIA_LOCK:-/tmp/media-mover.lock}"; flock -n 8 && status_set 'del(.media.running)' )
}
do_ack() {
  : > "$STATE_DIR/media-gone.tsv"
  status_set 'if .media.watch.deletes then .media.watch.deletes+={count:0,bytes:0,since:null,examples:[]} else . end'
  mrb_alert_clear media_deletes; log "big delete warning acknowledged"; echo "OK: the warning is cleared"
}

# ---- one run at a time; show what it is doing -------------------------------------------------------------------
lock_run() { exec 9>"${MRB_MEDIA_LOCK:-/tmp/media-mover.lock}"; flock -n 9 || { log "another media job is running, exiting"; status_set '.media.deferred={at:$t,reason:"another media job is running"}' --arg t "$(date -Is)"; exit 0; }; rm -f "$YIELD"; }
# The backup comes first: when it is waiting for this job's lock it drops a request file, and the job stops its rclone run
# (nothing is lost: a file that was half sent is simply sent again, and the saved list only moves forward after a clean run).
YIELD=${MRB_MEDIA_YIELD:-/tmp/mrb-media-yield}; YW=
yield_asked() { [ -e "$TMP/yielded" ]; }
yield_watch() { # yield_watch <pattern>: while this runs, stop the process matching <pattern> if the backup asks for the lock
  ( while sleep 5; do [ -e "$YIELD" ] && { : > "$TMP/yielded"; pkill -INT -f -- "$1"; sleep 3; pkill -INT -f -- "$1"; }; done ) >/dev/null 2>&1 9>&- &   # without the job lock open, so a leftover sleep cannot hold it
  YW=$!
}
yield_stop() { [ -n "$YW" ] && { pkill -P "$YW" 2>/dev/null; kill "$YW" 2>/dev/null; YW=; }; }
yield_done() { # yield_done <kind>: record a pause (not a failure) and tell the page
  log "paused $1 so the backup can run; it carries on at the next run"; [ "$1" = check ] && return 0   # an unfinished check leaves the last real result alone
  status_set ".media.$1={result:\"paused\",finished:\$t,mode:\$m,message:\"Paused so the backup could run. It carries on at the next run.\"}" --arg t "$(date -Is)" --arg m "$MODE"
  mrb_alert_clear "media_$1"; status_set 'del(.media.deferred)'
}
WATCH=
# mstep <text> [n of]: what the job is doing now; mrun publishes it (with rclone's counters when it has them)
mstep() { printf '%s\t%s\t%s\n' "$1" "${2:-0}" "${3:-0}" > "$TMP/step"; }
mrun() {   # mrun <kind> <dir> [rclone stats json]
  local st sn so s=${3:-} found; [ -n "$s" ] || s='{}'
  IFS=$'\t' read -r st sn so < "$TMP/step" 2>/dev/null || true; found=$(cat "$TMP/found" 2>/dev/null); found=${found:-0}
  status_set '.media.running={kind:$k,dir:$d,started:$st,bytes:($s.bytes // 0),total_bytes:($s.totalBytes // 0),speed:($s.speed // 0),files:($s.transfers // 0),eta:($s.eta // null),checks:($s.checks // 0),total_checks:($s.totalChecks // 0),total_transfers:($s.totalTransfers // 0),found:($f|tonumber),step:$stp,step_n:($sn|tonumber),step_of:($so|tonumber),transferring:[($s.transferring // [])[0:4][] | {name,percentage,speed}]}' --arg k "$1" --arg d "$2" --arg st "$RUN_STARTED" --argjson s "$s" --arg stp "${st:-}" --arg sn "${sn:-0}" --arg so "${so:-0}" --arg f "$found"
}
watch_start() {   # watch_start <kind> <dir> <port>: publish what rclone is doing, every 10 seconds (and once at once)
  local kind=$1 dir=$2 port=$3
  ( while :; do
      [ -e "$YIELD" ] && { : > "$TMP/yielded"; pkill -INT -f -- "--rc-addr 127.0.0.1:$port"; sleep 3; pkill -INT -f -- "--rc-addr 127.0.0.1:$port"; }   # a second interrupt makes rclone drop the file it is sending
      s=$(curl -s -m5 -XPOST "127.0.0.1:$port/core/stats" 2>/dev/null)
      [ -n "$s" ] && echo "$s" > "$TMP/stats.$kind"
      mrun "$kind" "$dir" "$s"
      sleep 10
    done ) >/dev/null 2>&1 9>&- &
  WATCH=$!
}
# tick_start <kind> <dir> <file>: while a listing is being written to <file>, publish how many names it holds so far
TICK=
tick_start() {
  ( while sleep 10; do wc -l < "$3" > "$TMP/found" 2>/dev/null; mrun "$1" "$2"; done ) >/dev/null 2>&1 9>&- &
  TICK=$!
}
tick_stop() { [ -n "$TICK" ] && { pkill -P "$TICK" 2>/dev/null; kill "$TICK" 2>/dev/null; TICK=; }; rm -f "$TMP/found"; }
watch_stop() { [ -n "$WATCH" ] && { pkill -P "$WATCH" 2>/dev/null; kill "$WATCH" 2>/dev/null; WATCH=; }; status_set 'del(.media.running)'; }
run_flags() { FL=(--ignore-existing --transfers "${1:-2}" --checkers 4 --tpslimit 5 --onedrive-chunk-size 10M --max-duration "$MAXD" --cutoff-mode soft --bwlimit "$BW" -v --stats 5m --stats-one-line --log-file "$MRB_LOG"); }

# ---- sync: push what is new ---------------------------------------------------------------------------------------
do_sync() {
  need_cfg || exit 1
  if [ "$MODE" = local_only ]; then status_set '.media.sync={result:"skipped",finished:$t,mode:$m,message:"The library is kept on this NAS only: nothing is sent to the cloud."}' --arg t "$(date -Is)" --arg m "$MODE"; log "sync skipped: local only"; return 0; fi
  lock_run; RUN_STARTED=$(date -Is); facts
  [ "$STAGING_OK" = true ] || { sync_fail "the staging folder $STAGING is missing"; return 1; }
  [ "$MOUNT_OK" = true ] || { sync_fail "the cloud mount is not answering, so nothing was sent"; return 1; }
  [ "$CLOUD_OK" = true ] || { sync_fail "the cloud is not reachable${CLOUD_MSG:+ ($CLOUD_MSG)}"; return 1; }
  local verb=copy files=0 d rc t0=$SECONDS di=0 stp L0 looked=0 fresh=0 method=manifest paused=; [ "$MODE" = cloud_only ] && verb=move; L0=$(wc -l < "$MRB_LOG" 2>/dev/null || echo 0)
  run_flags 2; mkdir -p "$MANI"
  [ "$MODE" = cloud_only ] && watch_deletes
  log "=== media sync start ($MODE) ==="
  for d in "${DIRS[@]}"; do
    [ -d "$STAGING/$d" ] || continue
    di=$((di + 1)); mstep "Listing $d on this NAS" "$di" "${#DIRS[@]}"; mrun sync "$d"
    local mf="$MANI/$d.tsv" cur="$TMP/cur.$d" delta="$TMP/delta.$d" args=("${FL[@]}") full=false
    if [ "$MODE" = cloud_only ]; then
      stp="Moving $d to the cloud"
      args+=("${EX[@]}" --min-age "$MIN_AGE" --no-traverse)   # a move empties the local folder, so only a few files are ever looked up
    else
      list_local "$d" --min-age "$MIN_AGE" > "$cur"; looked=$((looked + $(wc -l < "$cur")))
      if [ -f "$mf" ]; then
        comm -13 "$mf" "$cur" | cut -f1 > "$delta"
        if [ ! -s "$delta" ]; then log "$d: nothing new since the last run ($(wc -l < "$cur") files compared with the manifest)"; cp "$cur" "$mf"; continue; fi
        fresh=$((fresh + $(wc -l < "$delta"))); log "$d: $(wc -l < "$delta") file(s) are new or changed since the last run"; stp="Copying $(wc -l < "$delta") new file(s) in $d to the cloud"
        args+=(--files-from-raw "$delta" --no-traverse)   # the list is already filtered (folders skipped, min age), and rclone allows no other filter with it
      else full=true; stp="Comparing $d with the whole cloud folder (one time only), then copying what is missing"; args+=("${EX[@]}" --min-age "$MIN_AGE"); method=full; log "$d: no manifest yet, comparing with the whole cloud folder once"; fi
    fi
    mstep "$stp" "$di" "${#DIRS[@]}"; watch_start sync "$d" "$RCP"
    "$RCB" --config "${RCONF:-/dev/null}" "$verb" "$STAGING/$d" "${REMOTE}$d" "${args[@]}" --rc --rc-addr 127.0.0.1:$RCP --rc-no-auth > /dev/null 2>&1 < /dev/null
    rc=$?; watch_stop
    if yield_asked; then paused=1; break; fi
    [ $rc -ne 0 ] && log "rclone $verb $d exited $rc"
    # the manifest only moves forward after a run that finished cleanly, so an interrupted run is simply repeated
    if [ "$MODE" != cloud_only ]; then
      if [ $rc -eq 0 ]; then cp "$cur" "$mf"; elif [ "$full" = true ]; then log "$d: no manifest written, the next run will compare again"; fi
    fi
  done
  status_set 'del(.media.running)'   # a folder with nothing new skips watch_stop, which would leave "listing" behind
  [ "$MODE" = cloud_only ] && watch_deletes rebase
  # what was sent: count from the log of this run
  files=$(tail -n +$((L0 + 1)) "$MRB_LOG" | grep -c ": Copied (new)")
  if [ -n "$paused" ]; then yield_done sync; return 0; fi
  if [ "$RC_OK" = true ] && [ "$files" -gt 0 ]; then curl -s -m60 -XPOST "$RCADDR/vfs/refresh" -d recursive=false >/dev/null 2>&1; log "refreshed the mount's directory cache"; fi
  status_set '.media.sync={result:"ok",finished:$t,started:$st,mode:$m,files:$f,seconds:$s,method:$me,compared:$lk,message:$msg}' --arg t "$(date -Is)" --arg st "$RUN_STARTED" --arg m "$MODE" --argjson f "$files" --argjson s "$((SECONDS - t0))" --arg me "$method" --argjson lk "$looked" \
    --arg msg "$([ "$MODE" = cloud_only ] && echo "Moved $files new file(s) to the cloud." || { [ "$files" -eq 0 ] && [ "$fresh" -eq 0 ] && echo "Nothing new: $looked files compared with the saved list, the cloud was not contacted." || echo "Copied $files new file(s) to the cloud; the local copies stay."; })"
  mrb_alert_clear media_sync; status_set 'del(.media.deferred)'
  settle_check
  log "=== media sync done: $files file(s) ($MODE) ==="
}
sync_fail() { log "sync FAILED: $1"; status_set '.media.sync={result:"failed",finished:$t,mode:$m,message:$msg}' --arg t "$(date -Is)" --arg m "$MODE" --arg msg "$1"; mrb_alert media_sync "Media sync failed: $1"; }

# ---- pull: bring cloud-only files down -----------------------------------------------------------------------------
do_pull() {
  need_cfg || exit 1
  [ "$MODE" = cloud_only ] && { log "pull refused: the library is set to cloud only"; status_set '.media.pull={result:"refused",finished:$t,message:"The library is set to cloud only. Change it to keep both copies first."}' --arg t "$(date -Is)"; return 1; }
  lock_run; RUN_STARTED=$(date -Is); facts
  [ "$STAGING_OK" = true ] && [ "$MOUNT_OK" = true ] && [ "$CLOUD_OK" = true ] || { status_set '.media.pull={result:"failed",finished:$t,message:"The staging folder, the mount or the cloud is not available."}' --arg t "$(date -Is)"; return 1; }
  local d t0=$SECONDS di=0; run_flags 4
  log "=== media pull start ==="
  for d in "${DIRS[@]}"; do
    di=$((di + 1)); mstep "Bringing $d down from the cloud" "$di" "${#DIRS[@]}"; mkdir -p "$STAGING/$d"; own_mos "$STAGING/$d"; watch_start pull "$d" $((RCP + 1))
    "$RCB" --config "${RCONF:-/dev/null}" copy "${REMOTE}$d" "$STAGING/$d" "${EX[@]}" "${FL[@]}" --rc --rc-addr 127.0.0.1:$((RCP + 1)) --rc-no-auth > /dev/null 2>&1 < /dev/null
    watch_stop; own_mos "$STAGING/$d"
    yield_asked && { yield_done pull; return 0; }
  done
  status_set '.media.pull={result:"ok",finished:$t,started:$st,seconds:$s,message:"Files that were only in the cloud have been copied here. Nothing was deleted."}' --arg t "$(date -Is)" --arg st "$RUN_STARTED" --argjson s "$((SECONDS - t0))"
  log "=== media pull done ==="
}

# ---- check: compare both sides --------------------------------------------------------------------------------------
# One listing of each side per folder (not one check per direction), compared here. HASH=1 (verify) adds the cloud's own file hash,
# if it keeps one, which the local side has to read the file to compute.
do_check() {
  need_cfg || exit 1
  lock_run; RUN_STARTED=$(date -Is); facts
  local what=check; [ -n "${HASH:-}" ] && what=verify
  [ "$STAGING_OK" = true ] && [ "$MOUNT_OK" = true ] && [ "$CLOUD_OK" = true ] || { status_set '.media.check={result:"failed",finished:$t,message:"The staging folder, the mount or the cloud is not available, so the two sides could not be compared."}' --arg t "$(date -Is)"; return 1; }
  local d di=0 dirs='{}' oc=0 ol=0 df=0 t0=$SECONDS m x y z lb lf cb cf cf_fmt=ps hf=() lsum csum; log "=== media $what start ==="
  local htype= nohash=
  if [ -n "${HASH:-}" ]; then
    htype=$(rcl backend features "$REMOTE" 2>/dev/null | jq -r '.Hashes[0] // empty' 2>/dev/null)
    if [ -n "$htype" ]; then cf_fmt=psh; hf=(--hash "$htype"); else HASH=; nohash=1; log "this cloud keeps no file hashes: comparing names and sizes only"; fi
  fi
  yield_watch "lsf -R --files-only"; mrb_atexit yield_stop
  mkdir -p "$MANI"; mkdir -p "$STAGING" 2>/dev/null
  for d in "${DIRS[@]}"; do
    [ -d "$STAGING/$d" ] || { mkdir -p "$STAGING/$d"; own_mos "$STAGING/$d"; }
    di=$((di + 1)); mstep "Listing $d on this NAS${HASH:+ and reading each file}" "$di" "${#DIRS[@]}"; mrun check "$d"
    # local: path, size, time[, hash]; cloud: path, size[, hash]. Files younger than min_age are left out of both sides.
    rcl lsf -R --files-only --format "pst${HASH:+h}" --separator "$TAB" "${hf[@]}" "${EX[@]}" --min-age "$MIN_AGE" "$STAGING/$d" 2>>"$MRB_LOG" | LC_ALL=C sort > "$TMP/l.$d"; local lrc=${PIPESTATUS[0]}
    mstep "Listing $d in the cloud (slow: it asks each account in turn)" "$di" "${#DIRS[@]}"; tick_start check "$d" "$TMP/c.raw.$d"
    timeout 4h "$RCB" --config "${RCONF:-/dev/null}" lsf -R --files-only --format "$cf_fmt" --separator "$TAB" "${hf[@]}" "${EX[@]}" --min-age "$MIN_AGE" --tpslimit 10 "${REMOTE}$d" 2>>"$MRB_LOG" > "$TMP/c.raw.$d"; local crc=$?; tick_stop
    mstep "Comparing the two lists for $d" "$di" "${#DIRS[@]}"; mrun check "$d"; LC_ALL=C sort "$TMP/c.raw.$d" > "$TMP/c.$d"; rm -f "$TMP/c.raw.$d"
    if yield_asked; then yield_stop; status_set 'del(.media.running)'; yield_done check; return 0; fi
    if [ "$lrc" -ne 0 ] || [ "$crc" -ne 0 ]; then status_set 'del(.media.running)'; status_set '.media.check={result:"failed",finished:$t,message:"A folder could not be listed, so the two sides could not be compared."}' --arg t "$(date -Is)"; log "check failed: listing $d (local $lrc, cloud $crc)"; return 1; fi
    # path<TAB>size[<TAB>hash] for the local side, then compare
    awk -F'\t' -v OFS='\t' -v H="${HASH:+1}" '{print $1,$2,(H?$4:"")}' "$TMP/l.$d" > "$TMP/l2.$d"
    awk -F'\t' -v OFS='\t' -v H="${HASH:+1}" '{print $1,$2,(H?$3:"")}' "$TMP/c.$d" > "$TMP/c2.$d"
    read -r m x y z < <(awk -F'\t' 'NR==FNR{c[$1]=$2 "\t" $3; next} {k=$2 "\t" $3; if($1 in c){ if(c[$1]==k) m++; else d++; delete c[$1] } else ol++} END{for(p in c) oc++; print m+0, oc+0, ol+0, d+0}' "$TMP/c2.$d" "$TMP/l2.$d")
    lsum=$(awk -F'\t' '{b+=$2; n++} END{print b+0, n+0}' "$TMP/l2.$d"); csum=$(awk -F'\t' '{b+=$2; n++} END{print b+0, n+0}' "$TMP/c2.$d")
    read -r lb lf <<< "$lsum"; read -r cb cf <<< "$csum"
    oc=$((oc + x)); ol=$((ol + y)); df=$((df + z))
    dirs=$(echo "$dirs" | jq -c --arg d "$d" --argjson m "$m" --argjson oc "$x" --argjson ol "$y" --argjson df "$z" --argjson lb "$lb" --argjson lf "$lf" --argjson cb "$cb" --argjson cf "$cf" '.[$d]={matching:$m,only_cloud:$oc,only_local:$ol,differ:$df,local_bytes:$lb,local_files:$lf,cloud_bytes:$cb,cloud_files:$cf}')
    # everything here is in the cloud: remember that, so the nightly sync need not ask the cloud again
    if [ "$y" -eq 0 ] && [ "$z" -eq 0 ]; then cut -f1-3 "$TMP/l.$d" > "$MANI/$d.tsv"; else rm -f "$MANI/$d.tsv"; fi
  done
  yield_stop; status_set 'del(.media.running)'
  # what else lives in the staging area: kept here only, not mirrored
  local extras='[]' e name eb
  for e in "$STAGING"/* "$STAGING"/.[!.]*; do
    [ -d "$e" ] || continue; name=$(basename "$e"); case " ${DIRS[*]} " in *" $name "*) continue ;; esac
    eb=$(du -sb "$e" 2>/dev/null | cut -f1); extras=$(echo "$extras" | jq -c --arg n "$name" --argjson b "${eb:-0}" '. + [{name:$n,bytes:$b}]')
  done
  local res=ok msg="Both sides match."; [ -n "${HASH:-}" ] && msg="Both sides match, contents included."
  local dtxt=; [ "$df" -gt 0 ] && dtxt=", $df differ${HASH:+ in content or size}"
  case "$MODE" in
    keep_both) [ $((oc + ol + df)) -eq 0 ] || { res=differences; msg="$oc file(s) only in the cloud, $ol only here$dtxt."; } ;;
    cloud_only) [ $((ol + df)) -eq 0 ] || { res=differences; msg="$ol file(s) here have not been uploaded yet$dtxt."; } ;;
    local_only) msg="Kept here only; nothing to compare." ;;
  esac
  [ -z "$nohash" ] || msg="$msg This cloud keeps no file hashes, so only names and sizes were compared."
  status_set '.media.check={result:$r,finished:$t,started:$st,mode:$m,seconds:$s,only_cloud:$oc,only_local:$ol,differ:$df,hashes:$h,dirs:$d,message:$msg}' --arg r "$res" --arg t "$(date -Is)" --arg st "$RUN_STARTED" --arg m "$MODE" --argjson s "$((SECONDS - t0))" --argjson oc "$oc" --argjson ol "$ol" --argjson df "$df" --argjson h "$([ -n "${HASH:-}" ] && echo true || echo false)" --argjson d "$dirs" --arg msg "$msg"
  status_set '.media.extras=$x' --argjson x "$extras"
  # files that are only here are just waiting for the next sync: not worth an alert
  if [ "$res" = ok ] || { [ "$oc" -eq 0 ] && [ "$df" -eq 0 ]; }; then mrb_alert_clear media_check; else mrb_alert media_check "Media library: $msg"; fi
  log "=== media $what done: $res ($msg) in $((SECONDS - t0))s ==="
}

# ---- set-up: what a new system still needs ------------------------------------------------------------------------------
do_plan() {
  facts
  local steps='[]'; add() { steps=$(echo "$steps" | jq -c --arg id "$1" --arg t "$2" --arg s "$3" --arg d "$4" --arg h "$5" '. + [{id:$id,title:$t,state:$s,detail:$d,how:$h}]'); }
  local rname=${REMOTE%%:*}
  if [ -z "$REMOTE" ] || [ -z "$STAGING" ] || [ -z "$MOUNT" ] || [ -z "$POOL" ] || [ ${#DIRS[@]} -eq 0 ]; then
    add where "The plugin knows where your library is" todo "Some of the places are not filled in yet." "Under Settings, Media library, enter the cloud remote, the local staging folder, the cloud folder, the combined library and the media folders."
    status_set '.media.setup={checked:$t,steps:$s,ready:false}' --arg t "$(date -Is)" --argjson s "$steps"; log "setup plan: the media places are not filled in"; return 0
  fi
  [ -x "$RCB" ] && add rclone "rclone is installed" ok "Found at $RCB." "" || add rclone "rclone is installed" todo "rclone was not found at $RCB." "Install the rclone plugin from the MOS plugin hub."
  if [ -n "$REMOTE" ] && [ -x "$RCB" ] && "$RCB" --config "${RCONF:-/dev/null}" listremotes 2>/dev/null | grep -qx "$rname:"; then add remote "A cloud remote is set up" ok "The remote \"$rname\" exists in the rclone configuration." ""
  else add remote "A cloud remote is set up" todo "There is no rclone remote called \"${rname:-?}\"." "Run \`rclone config\` and add your cloud account (many cloud accounts ask you to sign in through a browser once). Then enter its name under Settings, Media library."; fi
  [ "$CLOUD_OK" = true ] && add reach "The cloud answers" ok "The remote could be listed." "" || add reach "The cloud answers" todo "${CLOUD_MSG:-The remote could not be listed.}" "Check the internet connection and that the sign-in has not expired (\`rclone config reconnect $rname:\`)."
  [ "$MOUNT_OK" = true ] && add mount "The cloud is mounted as a folder" ok "$MOUNT is mounted and answering." "" || add mount "The cloud is mounted as a folder" todo "$MOUNT is not mounted or not answering." "Mount the remote at $MOUNT with the rclone plugin's mount settings in MOS."
  local missing=() d; for d in "${DIRS[@]}"; do [ -d "$STAGING/$d" ] || missing+=("$d"); done
  if [ "$STAGING_OK" = true ] && [ ${#missing[@]} -eq 0 ]; then add staging "A local staging folder exists" ok "$STAGING holds ${DIRS[*]}." ""
  elif [ "$STAGING_OK" = true ]; then add staging "A local staging folder exists" todo "$STAGING exists but is missing: ${missing[*]}." "Press \"Create the folders\"."
  else add staging "A local staging folder exists" todo "$STAGING does not exist." "Create it on a disk pool in MOS, then press \"Create the folders\"."; fi
  local vp=${MRB_VPOOLS_JSON:-/boot/config/vpools.json} defined=false
  [ -s "$vp" ] && jq -e --arg p "$POOL" '[.[] | select(("/mnt/" + .name) == $p)] | length > 0' "$vp" >/dev/null 2>&1 && defined=true
  if [ "$(jq -r '.media.health.pool.ok' "$STATUS_FILE" 2>/dev/null)" = true ]; then
    local b; b=$(jq -r '.media.health.pool.branches | join(" then ")' "$STATUS_FILE")
    if [ "$(jq -r --arg s "$STAGING" --arg m "$MOUNT" '.media.health.pool.branches == [$s,$m]' "$STATUS_FILE")" = true ]; then add pool "One combined library (mergerfs)" ok "$POOL combines: $b." ""
    else add pool "One combined library (mergerfs)" todo "$POOL exists but combines: $b." "It should combine the staging folder first, then the cloud mount."; fi
  else add pool "One combined library (mergerfs)" todo "$POOL is not mounted$([ "$defined" = true ] && echo ' (it is defined in MOS, so mount it there)')." "In MOS open Storage, add a virtual pool (mergerfs) named $(basename "$POOL") with the branches $STAGING and $MOUNT, create policy epff, search policy ff."; fi
  local pc="${MRB_CRON_JSON:-/boot/config/system/cron.json}" leg=0
  [ -s "$pc" ] && leg=$(jq '[.[] | select((.scriptPath // "" | endswith("media-mover.sh")) and (.enabled == true))] | length' "$pc" 2>/dev/null)
  if [ "${leg:-0}" -gt 0 ]; then add mover "One job moves the files" todo "An older media-mover script is still scheduled, next to this plugin's media sync." "Press \"Switch off the old mover\"."
  else add mover "One job moves the files" ok "Only this plugin's media sync is scheduled." ""; fi
  status_set '.media.setup={checked:$t,steps:$s,ready:($s|all(.state=="ok"))}' --arg t "$(date -Is)" --argjson s "$steps"
  log "setup plan: $(echo "$steps" | jq -r '[.[]|select(.state!="ok")|.id]|join(", ")|if .=="" then "everything is in place" else "still to do: "+. end')"
}
do_mkdirs() { need_cfg || exit 1; local d; [ -n "${MRB_MEDIA_NOMOUNTCHECK:-}" ] || [ "$(findmnt -n -o TARGET -T "$(dirname "$STAGING")" 2>/dev/null)" != "/" ] || { echo "FAILED: $(dirname "$STAGING") is not on a disk pool"; exit 1; }
  local new=; [ -d "$STAGING" ] || new=1
  for d in "${DIRS[@]}"; do mkdir -p "$STAGING/$d" || { echo "FAILED: cannot create $STAGING/$d"; exit 1; }; own_mos "$STAGING/$d"; done
  [ -z "$new" ] || own_mos "$STAGING"; log "created the media folders in $STAGING"; echo "OK: ${DIRS[*]} exist in $STAGING"; }
do_retire() {
  local pc="${MRB_CRON_JSON:-/boot/config/system/cron.json}" n
  [ -s "$pc" ] || { echo "OK: no cron file"; exit 0; }
  n=$(jq '[.[] | select((.scriptPath // "" | endswith("media-mover.sh")) and (.enabled == true))] | length' "$pc")
  [ "$n" -gt 0 ] || { echo "OK: no old media mover is scheduled"; exit 0; }
  cp "$pc" "$pc.bak-mrb-media-$(date +%Y%m%d%H%M)"
  jq 'map(if ((.scriptPath // "") | endswith("media-mover.sh")) then .enabled = false else . end)' "$pc" > "$TMP/c.json" && jq -e . "$TMP/c.json" >/dev/null && cat "$TMP/c.json" > "$pc"
  [ -z "${MRB_CRON_JSON:-}" ] && /usr/local/bin/mos-cron_update >/dev/null 2>&1
  log "switched off $n old media-mover cron entr$([ "$n" = 1 ] && echo y || echo ies)"; echo "OK: switched off $n old media mover job(s)"
}

case "$CMD" in
  status) do_status ;;
  ack-deletes) do_ack ;;
  sync) do_sync ;;
  pull) do_pull ;;
  check) do_check ;;
  verify) HASH=1 do_check ;;
  setup-plan) do_plan ;;
  mkdirs) do_mkdirs ;;
  retire-legacy) do_retire ;;
  *) echo "usage: $0 status | ack-deletes | sync | pull | check | verify | setup-plan | mkdirs | retire-legacy" >&2; exit 1 ;;
esac
