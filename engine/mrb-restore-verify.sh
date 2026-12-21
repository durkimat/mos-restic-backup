#!/bin/bash
# mrb-restore-verify.sh - proves backups are restorable: restores a random sample of small files from the
# latest snapshot into a scratch folder and compares them with the live copies.
# Usage: mrb-restore-verify.sh [--repo local|cloud|<destination-id>]   (default: first off-site, else local)
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init verify
mrb_job restore-verify "Restore test"
cfg_true .restore_verify.enabled || { log "restore verification disabled in settings"; exit 0; }
mrb_restic_prep || { log "restic not ready"; exit 1; }
WHERE=; [ "${1:-}" = "--repo" ] && WHERE=${2:-}
if [ -z "$WHERE" ]; then K=$(dest_first offsite); [ -z "$K" ] && K=$(dest_first local); else K=$(dest_find "$WHERE"); fi
[ -n "$K" ] || { log "no destination to test"; exit 1; }
NAME=${D_NAME[$K]}
R() { dest_restic "$K" "$@"; }
N=$(cfg .restore_verify.sample_files); MAXB=$(cfg .restore_verify.max_file_bytes)
SCR=$(cfg .cache_dir); [ -z "$SCR" ] && SCR=/tmp/mos-restic-backup/cache; SCR=$SCR/verify-tmp; rm -rf "$SCR"; mkdir -p "$SCR"; mrb_atexit 'rm -rf "$SCR"'
# an off-site repository sometimes answers late or not at all (rate limit, busy link): ask up to three times and log why
for try in 1 2 3; do
  SNAP=$(R snapshots --json --latest 1 2>>"$MRB_LOG" | jq -r 'sort_by(.time)|last|.id // empty')
  [ -n "$SNAP" ] && break; log "no answer from $NAME listing snapshots (try $try of 3)"; sleep 20
done
[ -n "$SNAP" ] || { log "FAILED: no snapshot found in $NAME"; mrb_alert restore_verify "Restore test: no snapshot found in $NAME"; exit 1; }
STIME=$(R snapshots --json 2>/dev/null | jq -r --arg id "$SNAP" '.[]|select(.id==$id)|.time'); SEPOCH=$(date -d "$STIME" +%s)
log "verifying $N random files from snapshot ${SNAP:0:8} ($NAME)"
# candidates: small regular files, skipping databases, logs and caches (they change while running)
R ls --json "$SNAP" 2>/dev/null | jq -r --argjson m "$MAXB" 'select(.type=="file" and .size<=$m and .size>0)|.path' \
  | grep -viE '\.(db|db-wal|db-shm|sqlite3?|log|tmp|lock|pid)$|/(cache|logs?|tmp|transcodes)/' | shuf -n "$N" > "$SCR/picked.txt"
COUNT=$(wc -l < "$SCR/picked.txt"); [ "$COUNT" -gt 0 ] || { log "FAILED: no candidate files in snapshot"; mrb_alert restore_verify "Restore test found no files to check"; exit 1; }
INC=(); while read -r p; do INC+=(--include "$p"); done < "$SCR/picked.txt"
R restore "$SNAP" --target "$SCR/out" "${INC[@]}" >>"$MRB_LOG" 2>&1 || { log "FAILED: restore command failed"; status_set '.restore_verify={"result":"restore_failed","finished":"'"$(date -Is)"'"}'; mrb_alert restore_verify "Restore test FAILED: restore command error"; exit 1; }
ok=0; bad=0; skipped=0
while read -r p; do
  live=$p; rest="$SCR/out$p"
  [ -f "$rest" ] || { echo "MISSING after restore: $p" | tee -a "$MRB_LOG"; bad=$((bad+1)); continue; }
  if [ ! -f "$live" ]; then skipped=$((skipped+1)); continue; fi
  if [ "$(stat -c %Y "$live")" -gt "$SEPOCH" ]; then skipped=$((skipped+1)); continue; fi   # changed since the snapshot
  if cmp -s "$live" "$rest"; then ok=$((ok+1)); else echo "MISMATCH: $p" | tee -a "$MRB_LOG"; bad=$((bad+1)); fi
done < "$SCR/picked.txt"
log "restore test: $ok identical, $bad problem(s), $skipped skipped (changed or gone since the snapshot)"
if [ "$bad" -eq 0 ] && [ "$ok" -gt 0 ]; then
  status_set ".restore_verify={\"result\":\"ok\",\"finished\":\"$(date -Is)\",\"repo\":$(jq -Rn --arg n "$NAME" '$n'),\"snapshot\":\"${SNAP:0:8}\",\"identical\":$ok,\"skipped\":$skipped}"; mrb_alert_clear restore_verify
else
  status_set ".restore_verify={\"result\":\"failed\",\"finished\":\"$(date -Is)\",\"repo\":$(jq -Rn --arg n "$NAME" '$n'),\"snapshot\":\"${SNAP:0:8}\",\"identical\":$ok,\"problems\":$bad,\"skipped\":$skipped}"
  mrb_alert restore_verify "Restore test found $bad problem(s) in $NAME (snapshot ${SNAP:0:8})"; exit 1
fi
