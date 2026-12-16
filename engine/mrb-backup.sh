#!/bin/bash
# mrb-backup.sh - nightly backup: stop listed containers -> restic backup to the LOCAL repo ->
# restart them -> copy new snapshots to the CLOUD repo -> retention -> publish the restore guide.
# Containers are stopped only while the local copy is taken, never during the upload.
#
# Usage: mrb-backup.sh [--dry-run | --local]
#   --dry-run  show what would be backed up; stops nothing, writes nothing
#   --local    local repository only (no cloud copy)
#
# All behaviour comes from settings.json (see settings.default.json).

HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init backup

MODE=full
case "${1:-}" in --dry-run) MODE=dry ;; --local) MODE=local ;; "") ;; *) echo "usage: $0 [--dry-run|--local]" >&2; exit 1 ;; esac
START=$(date +%s)

exec 9>/tmp/mrb-backup.lock
flock -n 9 || { log "another backup run is active, exiting"; exit 0; }

# Optional: wait for another job's lock (e.g. a nightly media mover) so they do not overlap.
WLOCK=$(cfg .wait_for_lock.file); WSEC=$(cfg .wait_for_lock.seconds)
if [ -n "$WLOCK" ] && [ "${WSEC:-0}" -gt 0 ]; then
  exec 8>"$WLOCK"
  flock -w "$WSEC" 8 || { log "ABORT: lock $WLOCK still held after ${WSEC}s"; mrb_alert backup "Backup skipped: $WLOCK busy for ${WSEC}s"; exit 1; }
fi

mrb_restic_prep || { log "ABORT: cannot prepare restic"; mrb_alert backup "Backup aborted: restic or password file missing"; exit 1; }

# ---- preflight ----------------------------------------------------------------------------
cfg_true .sources.include_boot && ! mountpoint -q /boot && { log "ABORT: /boot not mounted"; mrb_alert backup "Backup aborted: /boot not mounted"; exit 1; }
if cfg_true .local_repo.enabled; then
  LP=$(dirname "$LOCAL_REPO"); LM=$(df -P "$LP" 2>/dev/null | awk 'NR==2{print $6}')
  [ -d "$LP" ] || { log "ABORT: $LP missing (pool not mounted?)"; mrb_alert backup "Backup aborted: local repository location missing"; exit 1; }
  if [ -d "$LOCAL_REPO" ]; then
    "$RESTIC" -r "$LOCAL_REPO" cat config >/dev/null 2>&1 || { log "ABORT: local repo $LOCAL_REPO unreadable"; mrb_alert backup "Backup aborted: local repository unreadable"; exit 1; }
  else
    log "local repository not found, creating it"; "$RESTIC" -r "$LOCAL_REPO" init >>"$MRB_LOG" 2>&1 || { log "ABORT: cannot create local repo"; exit 1; }
  fi
fi

# ---- sources --------------------------------------------------------------------------------
APPDATA=$(cfg .sources.appdata_dir); [ -z "$APPDATA" ] && APPDATA=$(jq -r '.appdata // empty' /boot/config/docker.json 2>/dev/null)
SRC=()
cfg_true .sources.include_boot && SRC+=(/boot)
cfg_true .sources.include_docker_state && [ -d /var/lib/docker/mos ] && SRC+=(/var/lib/docker/mos)
SRC+=("$STATE_DIR")
if [ -n "$APPDATA" ] && [ -d "$APPDATA" ]; then for d in "$APPDATA"/*/; do [ -d "$d" ] && SRC+=("${d%/}"); done; fi
while read -r p; do
  [ -z "$p" ] && continue
  if [ -e "$p" ]; then SRC+=("$p"); else log "warning: extra path missing: $p"; fi
done < <(cfg_list .sources.extra_paths)
EXCL=$(mktemp); mrb_atexit 'rm -f "$EXCL"'; cfg_list .sources.excludes > "$EXCL"

# ---- state snapshot (what a restore needs to know) ------------------------------------------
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
  echo; echo "## Appdata folders (all auto-included)"; [ -d "$APPDATA" ] && du -sh "$APPDATA"/* 2>/dev/null
  echo; echo "## Extra paths"; cfg_list .sources.extra_paths
  echo; echo "## Containers stopped during the local backup"; cfg_list .stop_containers
  echo; echo "## Cron jobs"; crontab -l 2>/dev/null
  echo; echo "## Mounts"; mount | grep -E '/mnt/|/boot ' ; echo; lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT 2>/dev/null
} > "$STATE_DIR/STATE.md" 2>/dev/null
docker ps -a --format '{{json .}}' > "$STATE_DIR/containers.jsonl" 2>/dev/null
for c in $(docker ps -a --format '{{.Names}}' 2>/dev/null); do docker inspect "$c"; done > "$STATE_DIR/container-inspect.json" 2>/dev/null
docker images --format '{{json .}}' > "$STATE_DIR/images.jsonl" 2>/dev/null
cp "$MRB_SETTINGS" "$STATE_DIR/settings.json" 2>/dev/null

if [ "$MODE" = dry ]; then
  log "DRY RUN: ${#SRC[@]} sources: ${SRC[*]}"
  "$RESTIC" -r "$LOCAL_REPO" backup --dry-run --exclude-caches --exclude-file "$EXCL" "${SRC[@]}" 2>&1 | tail -8 | tee -a "$MRB_LOG"
  exit 0
fi

# ---- stop containers, back up locally, restart ----------------------------------------------
STOPPED=()
restart_all() { local c; for c in "${STOPPED[@]}"; do docker start "$c" >/dev/null 2>&1 && log "restarted $c"; done; STOPPED=(); }
mrb_atexit 'restart_all'
while read -r c; do
  [ -z "$c" ] && continue
  if [ "$(docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" = true ]; then
    docker stop -t 60 "$c" >/dev/null 2>&1 && { STOPPED+=("$c"); log "stopped $c"; }
  fi
done < <(cfg_list .stop_containers)

LOCAL_OK=0
if cfg_true .local_repo.enabled; then
  log "backing up to local repo (${#SRC[@]} sources)"
  nice -n 10 ionice -c3 "$RESTIC" -r "$LOCAL_REPO" backup --tag nightly --exclude-caches \
    --exclude-file "$EXCL" --host "$(hostname)" --json "${SRC[@]}" 2>>"$MRB_LOG" | tail -50 > /tmp/mrb-backup-json.$$
  rc=${PIPESTATUS[0]}
  SUMMARY=$(grep '"message_type":"summary"' /tmp/mrb-backup-json.$$ | tail -1); rm -f /tmp/mrb-backup-json.$$
  restart_all
  if [ $rc -eq 0 ] || [ $rc -eq 3 ]; then
    LOCAL_OK=1; log "local backup OK (restic exit $rc)"
    SNAP=$(echo "$SUMMARY" | jq -r '.snapshot_id // empty'); ADDED=$(echo "$SUMMARY" | jq -r '.data_added // 0')
    status_set ".backup.local={\"result\":\"ok\",\"finished\":\"$(date -Is)\",\"snapshot\":\"$SNAP\",\"bytes_added\":${ADDED:-0},\"restic_exit\":$rc}"
    mrb_alert_clear backup_local
  else
    log "FAILED: local backup exit $rc"; status_set '.backup.local={"result":"failed","finished":"'"$(date -Is)"'"}'; mrb_alert backup_local "Local backup FAILED (restic exit $rc)"; exit 1
  fi
  F=$(cfg .retention.local.daily); W=$(cfg .retention.local.weekly); M=$(cfg .retention.local.monthly)
  "$RESTIC" -r "$LOCAL_REPO" forget --keep-daily "$F" --keep-weekly "$W" --keep-monthly "$M" >>"$MRB_LOG" 2>&1
  if [ "$(date +%u)" = "$(cfg .maintenance_weekday)" ]; then
    "$RESTIC" -r "$LOCAL_REPO" prune >>"$MRB_LOG" 2>&1
    if "$RESTIC" -r "$LOCAL_REPO" check --read-data-subset="$(cfg .local_check_percent)%" >>"$MRB_LOG" 2>&1; then log "weekly local check OK"; mrb_alert_clear local_check
    else log "FAILED: weekly local check"; mrb_alert local_check "Weekly local repository check FAILED"; fi
  fi
else
  restart_all
fi

[ "$MODE" = local ] && { log "local-only run finished"; status_set ".backup.last_run=\"$(date -Is)\""; exit 0; }

# ---- cloud copy -------------------------------------------------------------------------------
if [ -n "$CLOUD_REPO" ]; then
  if ! "$RESTIC" -r "$CLOUD_REPO" "${CLOUD_OPTS[@]}" cat config >/dev/null 2>&1; then
    # Either the remote is unreachable, or this is the first run and the repository does not exist yet.
    RB=$(cfg .cloud_repo.rclone_binary); RC=$(cfg .cloud_repo.rclone_config)
    if "$RB" --config "$RC" lsd "$(cfg .cloud_repo.remote):" --tpslimit 5 >/dev/null 2>&1 \
       && ! "$RB" --config "$RC" lsf "$(cfg .cloud_repo.remote):$(cfg .cloud_repo.dir)/repo/config" --tpslimit 5 >/dev/null 2>&1; then
      log "cloud repository does not exist yet: creating it"
      if [ $LOCAL_OK = 1 ]; then INITX=(--from-repo "$LOCAL_REPO" --from-password-file "$RESTIC_PASSWORD_FILE" --copy-chunker-params); else INITX=(); fi
      "$RESTIC" -r "$CLOUD_REPO" "${CLOUD_OPTS[@]}" init "${INITX[@]}" >>"$MRB_LOG" 2>&1 || { log "FAILED: cannot create the cloud repository"; mrb_alert backup_cloud "Cannot create the cloud backup repository"; exit 2; }
    else
      log "FAILED: cloud repo not reachable"; status_set '.backup.cloud={"result":"unreachable","finished":"'"$(date -Is)"'"}'
      mrb_alert backup_cloud "Cloud backup repository unreachable (local backup succeeded)"; exit 2
    fi
  fi
  if [ $LOCAL_OK = 1 ]; then
    log "copying snapshots to cloud repo"
    "$RESTIC" -r "$CLOUD_REPO" "${CLOUD_OPTS[@]}" copy --from-repo "$LOCAL_REPO" --from-password-file "$RESTIC_PASSWORD_FILE" >>"$MRB_LOG" 2>&1
    rc=$?
  else
    log "no local repo: backing up straight to the cloud repo"
    "$RESTIC" -r "$CLOUD_REPO" "${CLOUD_OPTS[@]}" backup --tag nightly --exclude-caches --exclude-file "$EXCL" --host "$(hostname)" "${SRC[@]}" >>"$MRB_LOG" 2>&1
    rc=$?
  fi
  if [ $rc -ne 0 ] && [ $rc -ne 3 ]; then log "FAILED: cloud copy exit $rc"; status_set '.backup.cloud={"result":"failed","finished":"'"$(date -Is)"'"}'; mrb_alert backup_cloud "Cloud copy FAILED (exit $rc); local backup is fine"; exit 2; fi
  log "cloud copy OK"; status_set ".backup.cloud={\"result\":\"ok\",\"finished\":\"$(date -Is)\"}"; mrb_alert_clear backup_cloud
  F=$(cfg .retention.cloud.daily); W=$(cfg .retention.cloud.weekly); M=$(cfg .retention.cloud.monthly)
  "$RESTIC" -r "$CLOUD_REPO" "${CLOUD_OPTS[@]}" forget --keep-daily "$F" --keep-weekly "$W" --keep-monthly "$M" >>"$MRB_LOG" 2>&1
  if [ "$(date +%u)" = "$(cfg .maintenance_weekday)" ]; then
    "$RESTIC" -r "$CLOUD_REPO" "${CLOUD_OPTS[@]}" prune >>"$MRB_LOG" 2>&1
    if "$RESTIC" -r "$CLOUD_REPO" "${CLOUD_OPTS[@]}" check >>"$MRB_LOG" 2>&1; then log "weekly cloud check OK"; mrb_alert_clear cloud_check
    else log "FAILED: weekly cloud check"; mrb_alert cloud_check "Weekly cloud repository check FAILED"; fi
  fi
fi

# ---- publish the restore guide (plain text, no secrets) ---------------------------------------------
if cfg_true .publish.enabled && [ -n "$CLOUD_REPO" ]; then
  RB=$(cfg .cloud_repo.rclone_binary); RC=$(cfg .cloud_repo.rclone_config); REM=$(cfg .cloud_repo.remote); DIR=$(cfg .cloud_repo.dir)
  PUB=$(mktemp -d); mrb_atexit 'rm -rf "$PUB"'
  cp "$(cfg .publish.guide_file)" "$PUB/RESTORE-GUIDE.md" 2>/dev/null
  cp "$STATE_DIR/STATE.md" "$PUB/STATE.md"
  mkdir -p "$PUB/scripts"; cp "$HERE"/*.sh "$HERE"/settings.default.json "$PUB/scripts/" 2>/dev/null
  cp "$(cfg .restic_binary).version" "$PUB/restic.version" 2>/dev/null
  jq 'del(.password_file)' "$MRB_SETTINGS" > "$PUB/scripts/settings.json" 2>/dev/null
  # scripts/ is mirrored (sync) so stale files disappear; the rest is copied. Never sync the whole folder:
  # it also holds repo/ and flash/.
  "$RB" --config "$RC" sync "$PUB/scripts" "$REM:$DIR/scripts" --tpslimit 5 >>"$MRB_LOG" 2>&1 \
    && "$RB" --config "$RC" copy "$PUB" "$REM:$DIR" --tpslimit 5 --exclude "/scripts/**" >>"$MRB_LOG" 2>&1 \
    && log "restore guide published" || log "warning: could not publish the restore guide"
fi

status_set ".backup.last_run=\"$(date -Is)\" | .backup.duration_seconds=$(( $(date +%s) - START )) | .backup.result=\"ok\""
date +%s > "$LOG_DIR/last-success"
log "=== backup complete ==="
exit 0
