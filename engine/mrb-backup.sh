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

# Optional: wait for another job's lock (e.g. a nightly media mover) so they do not overlap.
WLOCK=$(cfg .wait_for_lock.file); WSEC=$(cfg .wait_for_lock.seconds)
if [ -n "$WLOCK" ] && [ "${WSEC:-0}" -gt 0 ]; then
  exec 8>"$WLOCK"
  flock -w "$WSEC" 8 || { log "ABORT: lock $WLOCK still held after ${WSEC}s"; mrb_alert backup "Backup skipped: $WLOCK busy for ${WSEC}s"; exit 1; }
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

[ "$MODE" = dry ] || { status_set ".backup.running={\"started\":\"$(date -Is)\",\"mode\":\"$MODE\"}"; mrb_atexit 'status_set "del(.backup.running)"'; }

# ---- preflight ----------------------------------------------------------------------------------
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

# ---- stop containers, back up to the primary destination, restart ------------------------------------
STOPPED=()
restart_all() { local c; for c in "${STOPPED[@]}"; do docker start "$c" >/dev/null 2>&1 && log "restarted $c"; done; STOPPED=(); }
mrb_atexit 'restart_all'
while read -r c; do
  [ -z "$c" ] && continue
  if [ "$(docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" = true ]; then
    docker stop -t 60 "$c" >/dev/null 2>&1 && { STOPPED+=("$c"); log "stopped $c"; }
  fi
done < <(cfg_list .stop_containers)

log "backing up to ${D_NAME[$P]} (${#SRC[@]} sources)"
dest_opts "$P"
nice -n 10 ionice -c3 "$RESTIC" -r "${D_REPO[$P]}" "${DOPTS[@]}" backup --tag nightly --exclude-caches \
  --exclude-file "$EXCL" --host "$(hostname)" --json "${SRC[@]}" 2>>"$MRB_LOG" | tail -50 > /tmp/mrb-backup-json.$$
rc=${PIPESTATUS[0]}
SUMMARY=$(grep '"message_type":"summary"' /tmp/mrb-backup-json.$$ | tail -1); rm -f /tmp/mrb-backup-json.$$
restart_all
if [ $rc -eq 0 ] || [ $rc -eq 3 ]; then
  log "backup to ${D_NAME[$P]} OK (restic exit $rc)"
  SNAP=$(echo "$SUMMARY" | jq -r '.snapshot_id // empty'); ADDED=$(echo "$SUMMARY" | jq -r '.data_added // 0'); TOTAL=$(echo "$SUMMARY" | jq -r '.total_bytes_processed // 0')
  dest_status "$P" ok ",\"snapshot\":\"$SNAP\",\"bytes_added\":${ADDED:-0},\"bytes_total\":${TOTAL:-0},\"restic_exit\":$rc"
  mrb_alert_clear "backup_${D_ID[$P]}"
else
  log "FAILED: backup to ${D_NAME[$P]} exit $rc"; dest_status "$P" failed ""; mrb_alert "backup_${D_ID[$P]}" "Backup to ${D_NAME[$P]} FAILED (restic exit $rc)"; exit 1
fi
maintain "$P" "$(cfg .local_check_percent)"

[ "$MODE" = local ] && { log "primary-only run finished"; status_set ".backup.last_run=\"$(date -Is)\""; exit 0; }

# ---- copy to every other destination ------------------------------------------------------------------
FAILED=0
for k in "${!D_ID[@]}"; do
  [ "$k" = "$P" ] && continue
  if ! dest_ensure "$k" from-primary; then
    log "FAILED: ${D_NAME[$k]} not reachable"; dest_status "$k" unreachable ""; mrb_alert "backup_${D_ID[$k]}" "${D_NAME[$k]} is not reachable (the primary backup succeeded)"; FAILED=1; continue
  fi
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
