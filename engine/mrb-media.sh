#!/bin/bash
# mrb-media.sh - the media library: a local staging folder on a disk pool, a cloud copy reached through rclone, and a
# mergerfs pool (set up in MOS) that presents the two as one library. This script owns the POLICY and the STATUS; MOS
# owns the mount and the pool.
#   status           read-only facts: is the mount answering, is the cloud reachable, how is the pool built, is there room
#   sync             push new local files up (mode keep_both: copy; cloud_only: move; local_only: nothing)
#   pull             bring files that exist only in the cloud down to the local staging folder (never deletes)
#   check            compare both sides by name and size, both ways, and measure each side
#   setup-plan       read-only checklist of what a new system still needs
#   mkdirs           create the media folders in the staging area
#   retire-legacy    switch off an older media-mover cron job so two jobs do not fight
# Nothing here ever deletes a media file except `sync` in cloud_only mode, which removes the local copy of a file
# only after rclone has verified the upload. Settings: media.* (see settings.default.json).
# Overrides for tests: MRB_MEDIA_NOMOUNTCHECK=1, MRB_CRON_JSON, MRB_VPOOLS_JSON.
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
need_cfg() { [ -n "$REMOTE" ] && [ -n "$STAGING" ] && [ ${#DIRS[@]} -gt 0 ] || { log "media settings are incomplete (remote, staging, folders)"; return 1; }; }
TMP=$(mktemp -d); mrb_atexit 'rm -rf "$TMP"'
bytes() { numfmt --to=iec "$1" 2>/dev/null || echo "$1"; }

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
  MOUNT_OK=$mount_ok; CLOUD_OK=$cloud_ok; CLOUD_MSG=$cloud_msg; RC_OK=$rc_ok; STAGING_OK=$st_ok
}

# ---- one run at a time; show what it is doing -------------------------------------------------------------------
lock_run() { exec 9>/tmp/media-mover.lock; flock -n 9 || { log "another media job is running, exiting"; status_set '.media.deferred={at:$t,reason:"another media job is running"}' --arg t "$(date -Is)"; exit 0; }; }
WATCH=
watch_start() {   # watch_start <kind> <dir> <port>: publish what rclone is doing, every 10 seconds
  local kind=$1 dir=$2 port=$3
  ( while sleep 10; do
      s=$(curl -s -m5 -XPOST "127.0.0.1:$port/core/stats" 2>/dev/null) || continue; [ -n "$s" ] || continue
      echo "$s" > "$TMP/stats.$kind"
      status_set '.media.running={kind:$k,dir:$d,started:$st,bytes:($s.bytes // 0),total_bytes:($s.totalBytes // 0),speed:($s.speed // 0),files:($s.transfers // 0),eta:($s.eta // null),transferring:[($s.transferring // [])[0:4][] | {name,percentage,speed}]}' --arg k "$kind" --arg d "$dir" --arg st "$RUN_STARTED" --argjson s "$s"
    done ) >/dev/null 2>&1 &
  WATCH=$!
}
watch_stop() { [ -n "$WATCH" ] && { pkill -P "$WATCH" 2>/dev/null; kill "$WATCH" 2>/dev/null; WATCH=; }; status_set 'del(.media.running)'; }
run_flags() { FL=("${EX[@]}" --ignore-existing --transfers "${1:-2}" --checkers 4 --tpslimit 5 --onedrive-chunk-size 10M --max-duration "$MAXD" --cutoff-mode soft --bwlimit "$BW" -v --stats 5m --stats-one-line --log-file "$MRB_LOG"); }

# ---- sync: push what is new ---------------------------------------------------------------------------------------
do_sync() {
  need_cfg || exit 1
  if [ "$MODE" = local_only ]; then status_set '.media.sync={result:"skipped",finished:$t,mode:$m,message:"The library is kept on this NAS only: nothing is sent to the cloud."}' --arg t "$(date -Is)" --arg m "$MODE"; log "sync skipped: local only"; return 0; fi
  lock_run; RUN_STARTED=$(date -Is); facts
  [ "$STAGING_OK" = true ] || { sync_fail "the staging folder $STAGING is missing"; return 1; }
  [ "$MOUNT_OK" = true ] || { sync_fail "the cloud mount is not answering, so nothing was sent"; return 1; }
  [ "$CLOUD_OK" = true ] || { sync_fail "the cloud is not reachable${CLOUD_MSG:+ ($CLOUD_MSG)}"; return 1; }
  local verb=copy files=0 d rc t0=$SECONDS L0; [ "$MODE" = cloud_only ] && verb=move; L0=$(wc -l < "$MRB_LOG" 2>/dev/null || echo 0)
  run_flags 2; FL+=(--min-age "$MIN_AGE" --no-traverse)
  log "=== media sync start ($MODE) ==="
  for d in "${DIRS[@]}"; do
    [ -d "$STAGING/$d" ] || continue
    watch_start sync "$d" 5581
    "$RCB" --config "${RCONF:-/dev/null}" "$verb" "$STAGING/$d" "${REMOTE}$d" "${FL[@]}" --rc --rc-addr 127.0.0.1:5581 --rc-no-auth > /dev/null 2>&1 < /dev/null
    rc=$?; watch_stop
    [ $rc -ne 0 ] && log "rclone $verb $d exited $rc"
  done
  # what was sent: count from the log of this run
  files=$(tail -n +$((L0 + 1)) "$MRB_LOG" | grep -c ": Copied (new)")
  if [ "$RC_OK" = true ] && [ "$files" -gt 0 ]; then curl -s -m60 -XPOST "$RCADDR/vfs/refresh" -d recursive=false >/dev/null 2>&1; log "refreshed the mount's directory cache"; fi
  status_set '.media.sync={result:"ok",finished:$t,started:$st,mode:$m,files:$f,seconds:$s,message:$msg}' --arg t "$(date -Is)" --arg st "$RUN_STARTED" --arg m "$MODE" --argjson f "$files" --argjson s "$((SECONDS - t0))" \
    --arg msg "$([ "$MODE" = cloud_only ] && echo "Moved $files new file(s) to the cloud." || echo "Copied $files new file(s) to the cloud; the local copies stay.")"
  mrb_alert_clear media_sync; status_set 'del(.media.deferred)'
  log "=== media sync done: $files file(s) ($MODE) ==="
}
sync_fail() { log "sync FAILED: $1"; status_set '.media.sync={result:"failed",finished:$t,mode:$m,message:$msg}' --arg t "$(date -Is)" --arg m "$MODE" --arg msg "$1"; mrb_alert media_sync "Media sync failed: $1"; }

# ---- pull: bring cloud-only files down -----------------------------------------------------------------------------
do_pull() {
  need_cfg || exit 1
  [ "$MODE" = cloud_only ] && { log "pull refused: the library is set to cloud only"; status_set '.media.pull={result:"refused",finished:$t,message:"The library is set to cloud only. Change it to keep both copies first."}' --arg t "$(date -Is)"; return 1; }
  lock_run; RUN_STARTED=$(date -Is); facts
  [ "$STAGING_OK" = true ] && [ "$MOUNT_OK" = true ] && [ "$CLOUD_OK" = true ] || { status_set '.media.pull={result:"failed",finished:$t,message:"The staging folder, the mount or the cloud is not available."}' --arg t "$(date -Is)"; return 1; }
  local d t0=$SECONDS; run_flags 4
  log "=== media pull start ==="
  for d in "${DIRS[@]}"; do
    mkdir -p "$STAGING/$d"; watch_start pull "$d" 5582
    "$RCB" --config "${RCONF:-/dev/null}" copy "${REMOTE}$d" "$STAGING/$d" "${FL[@]}" --rc --rc-addr 127.0.0.1:5582 --rc-no-auth > /dev/null 2>&1 < /dev/null
    watch_stop
  done
  status_set '.media.pull={result:"ok",finished:$t,started:$st,seconds:$s,message:"Files that were only in the cloud have been copied here. Nothing was deleted."}' --arg t "$(date -Is)" --arg st "$RUN_STARTED" --argjson s "$((SECONDS - t0))"
  log "=== media pull done ==="
}

# ---- check: compare both sides --------------------------------------------------------------------------------------
parse_check() { # parse_check <output> <what>
  local m x; m=$(printf '%s' "$1" | sed -n 's/.*: \([0-9][0-9]*\) matching files.*/\1/p' | tail -1); x=$(printf '%s' "$1" | sed -n 's/.*: \([0-9][0-9]*\) files missing.*/\1/p' | tail -1)
  echo "${m:-0} ${x:-0}"
}
do_check() {
  need_cfg || exit 1
  lock_run; RUN_STARTED=$(date -Is); facts
  [ "$STAGING_OK" = true ] && [ "$MOUNT_OK" = true ] && [ "$CLOUD_OK" = true ] || { status_set '.media.check={result:"failed",finished:$t,message:"The staging folder, the mount or the cloud is not available, so the two sides could not be compared."}' --arg t "$(date -Is)"; return 1; }
  local d out1 out2 m1 x1 m2 x2 dirs='{}' oc=0 ol=0 t0=$SECONDS lb lf cb cf size; log "=== media check start ==="
  for d in "${DIRS[@]}"; do
    [ -d "$STAGING/$d" ] || mkdir -p "$STAGING/$d"
    watch_start check "$d" 5583
    out1=$("$RCB" --config "${RCONF:-/dev/null}" check "${REMOTE}$d" "$STAGING/$d" --size-only --one-way "${EX[@]}" --min-age "$MIN_AGE" --checkers 4 --tpslimit 5 --rc --rc-addr 127.0.0.1:5583 --rc-no-auth 2>&1 < /dev/null)
    out2=$("$RCB" --config "${RCONF:-/dev/null}" check "$STAGING/$d" "${REMOTE}$d" --size-only --one-way "${EX[@]}" --min-age "$MIN_AGE" --checkers 4 --tpslimit 5 --rc --rc-addr 127.0.0.1:5583 --rc-no-auth 2>&1 < /dev/null)
    watch_stop
    read -r m1 x1 < <(parse_check "$out1"); read -r m2 x2 < <(parse_check "$out2")
    size=$("$RCB" --config "${RCONF:-/dev/null}" size "$STAGING/$d" "${EX[@]}" --json 2>/dev/null); lb=$(echo "$size" | jq -r '.bytes // 0'); lf=$(echo "$size" | jq -r '.count // 0')
    size=$("$RCB" --config "${RCONF:-/dev/null}" size "${REMOTE}$d" "${EX[@]}" --json 2>/dev/null); cb=$(echo "$size" | jq -r '.bytes // 0'); cf=$(echo "$size" | jq -r '.count // 0')
    oc=$((oc + x1)); ol=$((ol + x2))
    dirs=$(echo "$dirs" | jq -c --arg d "$d" --argjson m "$m1" --argjson oc "$x1" --argjson ol "$x2" --argjson lb "$lb" --argjson lf "$lf" --argjson cb "$cb" --argjson cf "$cf" '.[$d]={matching:$m,only_cloud:$oc,only_local:$ol,local_bytes:$lb,local_files:$lf,cloud_bytes:$cb,cloud_files:$cf}')
    printf '%s\n' "$out1" "$out2" | grep -E "ERROR|NOTICE" | head -20 >> "$MRB_LOG"
  done
  # what else lives in the staging area: kept here only, not mirrored
  local extras='[]' e name eb
  for e in "$STAGING"/* "$STAGING"/.[!.]*; do
    [ -d "$e" ] || continue; name=$(basename "$e"); case " ${DIRS[*]} " in *" $name "*) continue ;; esac
    eb=$(du -sb "$e" 2>/dev/null | cut -f1); extras=$(echo "$extras" | jq -c --arg n "$name" --argjson b "${eb:-0}" '. + [{name:$n,bytes:$b}]')
  done
  local res=ok msg="Both sides match."
  case "$MODE" in
    keep_both) [ $((oc + ol)) -eq 0 ] || { res=differences; msg="$oc file(s) only in the cloud, $ol only here."; } ;;
    cloud_only) [ "$ol" -eq 0 ] || { res=differences; msg="$ol file(s) here have not been uploaded yet."; } ;;
    local_only) msg="Kept here only; nothing to compare." ;;
  esac
  status_set '.media.check={result:$r,finished:$t,started:$st,mode:$m,seconds:$s,only_cloud:$oc,only_local:$ol,dirs:$d,message:$msg}' --arg r "$res" --arg t "$(date -Is)" --arg st "$RUN_STARTED" --arg m "$MODE" --argjson s "$((SECONDS - t0))" --argjson oc "$oc" --argjson ol "$ol" --argjson d "$dirs" --arg msg "$msg"
  status_set '.media.extras=$x' --argjson x "$extras"
  [ "$res" = ok ] && mrb_alert_clear media_check || mrb_alert media_check "Media library: $msg"
  log "=== media check done: $res ($msg) ==="
}

# ---- set-up: what a new system still needs ------------------------------------------------------------------------------
do_plan() {
  facts
  local steps='[]'; add() { steps=$(echo "$steps" | jq -c --arg id "$1" --arg t "$2" --arg s "$3" --arg d "$4" --arg h "$5" '. + [{id:$id,title:$t,state:$s,detail:$d,how:$h}]'); }
  local rname=${REMOTE%%:*}
  [ -x "$RCB" ] && add rclone "rclone is installed" ok "Found at $RCB." "" || add rclone "rclone is installed" todo "rclone was not found at $RCB." "Install the rclone plugin from the MOS plugin hub."
  if [ -n "$REMOTE" ] && [ -x "$RCB" ] && "$RCB" --config "${RCONF:-/dev/null}" listremotes 2>/dev/null | grep -qx "$rname:"; then add remote "A cloud remote is set up" ok "The remote \"$rname\" exists in the rclone configuration." ""
  else add remote "A cloud remote is set up" todo "There is no rclone remote called \"${rname:-?}\"." "Run \`rclone config\` and add your cloud account (for OneDrive you sign in through a browser once). Then enter its name under Settings, Media library."; fi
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
  for d in "${DIRS[@]}"; do mkdir -p "$STAGING/$d" || { echo "FAILED: cannot create $STAGING/$d"; exit 1; }; done; log "created the media folders in $STAGING"; echo "OK: ${DIRS[*]} exist in $STAGING"; }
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
  status) need_cfg || exit 1; facts ;;
  sync) do_sync ;;
  pull) do_pull ;;
  check) do_check ;;
  setup-plan) need_cfg || exit 1; do_plan ;;
  mkdirs) do_mkdirs ;;
  retire-legacy) do_retire ;;
  *) echo "usage: $0 status | sync | pull | check | setup-plan | mkdirs | retire-legacy" >&2; exit 1 ;;
esac
