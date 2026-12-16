#!/bin/bash
# mrb-auto-restore.sh - restore application data after a rebuild.
#
# At boot (cron @reboot, no arguments) it does NOTHING unless the flag file exists
# (settings auto_restore.flag_file). A person creates the flag when they build a new flash and want
# the NAS to restore itself. Run by hand (Claude or a human) with options:
#   --dry-run          restore into a scratch folder with restic's own dry-run; changes nothing
#   --run              restore for real (flag file not required, confirmation implied)
#   --source local|cloud|auto    default from settings (auto = local if readable, else cloud)
#   --snapshot ID      default: latest
#   --with-boot        also restore /boot/config and /boot/optional (for a clean official flash)
#   --force            allow restoring over an appdata folder that already holds files
#
# Guards: refuses when appdata already has files (unless --force); never formats or creates pools;
# waits for the pool holding appdata to be mounted (alerts the human to create it); logs everything.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init restore

MODE=boot; SRC=$(cfg .auto_restore.source); SNAPID=latest; WITHBOOT=$(cfg .auto_restore.restore_boot_files); FORCE=0
while [ $# -gt 0 ]; do case "$1" in
  --dry-run) MODE=dry ;; --run) MODE=run ;; --source) SRC=$2; shift ;; --snapshot) SNAPID=$2; shift ;;
  --with-boot) WITHBOOT=true ;; --force) FORCE=1 ;; *) echo "unknown option $1" >&2; exit 1 ;; esac; shift; done

FLAG=$(cfg .auto_restore.flag_file)
if [ "$MODE" = boot ]; then
  [ -e "$FLAG" ] || exit 0
  log "restore flag found ($FLAG): starting automatic restore"
  grep -qi force "$FLAG" 2>/dev/null && FORCE=1
  grep -qi with-boot "$FLAG" 2>/dev/null && WITHBOOT=true
  MODE=run
fi
exec 9>/tmp/mrb-auto-restore.lock; flock -n 9 || { log "a restore is already running"; exit 0; }
mrb_restic_prep || { log "ABORT: restic or password file missing"; mrb_alert restore "Restore aborted: restic or password file missing"; exit 1; }

APPDATA=$(cfg .sources.appdata_dir); [ -z "$APPDATA" ] && APPDATA=$(jq -r '.appdata // empty' /boot/config/docker.json 2>/dev/null)
[ -n "$APPDATA" ] || { log "ABORT: appdata directory unknown"; exit 1; }

# 1. the pool that holds appdata must be a real mounted filesystem (not the RAM root)
MP=$(findmnt -n -o TARGET -T "$APPDATA" 2>/dev/null); WAITM=$(cfg .auto_restore.wait_mounts_seconds); t=0
while [ -z "$MP" ] || [ "$MP" = "/" ]; do
  if [ $t -eq 0 ]; then log "waiting for the storage pool holding $APPDATA (create it in the MOS web UI)"; mrb_alert restore_wait "Restore is waiting: the pool for $APPDATA is not mounted. Create/mount it in the MOS web UI." warning; fi
  sleep 20; t=$((t+20)); [ $t -ge "$WAITM" ] && { log "ABORT: pool not mounted after ${WAITM}s"; mrb_alert restore "Restore aborted: pool for $APPDATA never appeared"; exit 1; }
  mkdir -p "$APPDATA" 2>/dev/null; MP=$(findmnt -n -o TARGET -T "$APPDATA" 2>/dev/null)
done
mrb_alert_clear restore_wait

# 2. never restore over existing data unless told to
EXISTING=$(find "$APPDATA" -type f 2>/dev/null | head -1)
if [ -n "$EXISTING" ] && [ $FORCE -eq 0 ] && [ "$MODE" = run ]; then
  log "ABORT: $APPDATA already contains files (e.g. $EXISTING). Use --force if overwriting is intended."
  mrb_alert restore "Restore refused: $APPDATA already contains data. Remove it or use --force."; exit 1
fi

# 3. choose the repository
pick() {
  case "$1" in
    local) [ -n "$LOCAL_REPO" ] && "$RESTIC" -r "$LOCAL_REPO" cat config >/dev/null 2>&1 && R=("$RESTIC" -r "$LOCAL_REPO") ;;
    cloud) [ -n "$CLOUD_REPO" ] && "$RESTIC" -r "$CLOUD_REPO" "${CLOUD_OPTS[@]}" cat config >/dev/null 2>&1 && R=("$RESTIC" -r "$CLOUD_REPO" "${CLOUD_OPTS[@]}") ;;
  esac
}
R=()
if [ "$SRC" = auto ] || [ -z "$SRC" ]; then
  pick local; USED=local; [ ${#R[@]} -eq 0 ] && { 
    t=0; WN=$(cfg .auto_restore.wait_network_seconds)
    until curl -s -m5 -o /dev/null https://login.microsoftonline.com; do sleep 10; t=$((t+10)); [ $t -ge "$WN" ] && break; done
    pick cloud; USED=cloud; }
else pick "$SRC"; USED=$SRC; fi
[ ${#R[@]} -gt 0 ] || { log "ABORT: no readable repository (source=$SRC)"; mrb_alert restore "Restore aborted: no readable backup repository"; exit 1; }
SNAPJSON=$("${R[@]}" snapshots --json 2>/dev/null | jq -c 'sort_by(.time)|last')
[ "$SNAPID" = latest ] && SNAPID=$(echo "$SNAPJSON" | jq -r '.id // empty')
[ -n "$SNAPID" ] || { log "ABORT: no snapshots in the $USED repository"; mrb_alert restore "Restore aborted: no snapshots found"; exit 1; }
log "using the $USED repository, snapshot ${SNAPID:0:8} ($(echo "$SNAPJSON" | jq -r '.time // "?"'))"

# 4. what to restore
INC=(--include /var/lib/docker/mos --include "$APPDATA" --include "$STATE_DIR")
while read -r p; do [ -n "$p" ] && INC+=(--include "$p"); done < <(cfg_list .sources.extra_paths)
[ "$WITHBOOT" = true ] && INC+=(--include /boot/config --include /boot/optional)
log "restore set: ${INC[*]}"

if [ "$MODE" = dry ]; then
  SCR=$(cfg .cache_dir)/restore-dry; rm -rf "$SCR"; mkdir -p "$SCR"; mrb_atexit 'rm -rf "$SCR"'
  "${R[@]}" restore "$SNAPID" --target "$SCR" --dry-run -v "${INC[@]}" 2>&1 | tail -6 | tee -a "$MRB_LOG"
  log "DRY RUN complete: nothing was written"; exit 0
fi

# 5. restore
status_set '.restore={"result":"running","started":"'"$(date -Is)"'"}'
"${R[@]}" restore "$SNAPID" --target / "${INC[@]}" >>"$MRB_LOG" 2>&1; rc=$?
if [ $rc -ne 0 ]; then log "FAILED: restore exit $rc"; status_set '.restore={"result":"failed","finished":"'"$(date -Is)"'"}'; mrb_alert restore "Restore FAILED (restic exit $rc). See the restore log."; exit 1; fi
log "data restored"
while read -r c; do [ -n "$c" ] && { log "running: $c"; bash -c "$c" >>"$MRB_LOG" 2>&1 || log "warning: '$c' returned non-zero"; }; done < <(cfg_list .auto_restore.post_commands)
status_set ".restore={\"result\":\"ok\",\"finished\":\"$(date -Is)\",\"repo\":\"$USED\",\"snapshot\":\"${SNAPID:0:8}\"}"
rm -f "$FLAG"; mrb_alert_clear restore
/usr/local/bin/notify -t "MOS Restic Backup" -m "Restore finished from the $USED repository (snapshot ${SNAPID:0:8}). Check the containers and the restore log." -p normal >/dev/null 2>&1 || true
log "=== restore complete ==="
