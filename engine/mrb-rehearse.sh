#!/bin/bash
# mrb-rehearse.sh - proves the NAS's own configuration can be restored exactly.
# Restores /boot and the Docker state (settings: rehearsal.include) from the newest snapshot into a scratch folder and compares
# every file with the live one, checks that JSON files parse and SQLite files are sound, and notes anything the backup left out.
# Usage: mrb-rehearse.sh [--repo local|cloud|<destination id>]    (default: local)
# Runs at the lowest priority and does nothing while another job holds one of rehearsal.defer_while (the library copy, the media mover).
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init rehearse
WHICH=local; [ "${1:-}" = "--repo" ] && WHICH=${2:-local}
case "$WHICH" in *[!A-Za-z0-9_.-]*) echo "bad repo name" >&2; exit 1 ;; esac
cfg_true .rehearsal.enabled || { log "the nightly restore rehearsal is switched off"; exit 0; }
exec 9>/tmp/mrb-rehearse.lock; flock -n 9 || { log "a rehearsal is already running"; exit 0; }
for f in $(cfg_list .rehearsal.defer_while); do
  [ -e "$f" ] || continue
  exec 8<"$f"; if ! flock -n 8; then log "not now: $f is held by another job; the rehearsal will run at the next scheduled time"; status_set '.rehearsal[$w].deferred=$t' --arg w "$WHICH" --arg t "$(date -Is)"; exit 0; fi; exec 8<&-
done
mrb_restic_prep || { log "restic not ready"; exit 1; }
K=$(dest_find "$WHICH"); [ -n "$K" ] || { log "no $WHICH destination to rehearse against"; exit 0; }
NAME=${D_NAME[$K]}; R() { nice -n 19 ionice -c3 "$RESTIC" -r "${D_REPO[$K]}" "${DOPTS[@]}" "$@"; }; dest_opts "$K"
fail() {   # fail <message>: record, alert, stop
  log "FAILED: $1"; status_set '.rehearsal[$w]={result:"failed",finished:$t,repo:$n,message:$m}' --arg w "$WHICH" --arg t "$(date -Is)" --arg n "$NAME" --arg m "$1"
  mrb_alert "rehearsal_$WHICH" "Restore rehearsal ($NAME): $1"; exit 1; }
T0=$(date +%s)
SNAP=
for try in 1 2 3; do
  SNAP=$(dest_restic "$K" snapshots --json --latest 1 2>>"$MRB_LOG" | jq -r 'sort_by(.time)|last|.id // empty'); [ -n "$SNAP" ] && break
  log "no answer from $NAME listing snapshots (try $try of 3)"; sleep 20
done
[ -n "$SNAP" ] || fail "no snapshot could be read from $NAME"
STIME=$(dest_restic "$K" snapshots --json 2>/dev/null | jq -r --arg id "$SNAP" '.[]|select(.id==$id)|.time'); SEPOCH=$(date -d "$STIME" +%s)
PATHS=(); while read -r p; do [ -n "$p" ] && PATHS+=("$p"); done < <(cfg_list .rehearsal.include)
[ ${#PATHS[@]} -gt 0 ] || fail "nothing is listed to rehearse (rehearsal.include)"
SCR=$(cfg .rehearsal.scratch_dir); [ -n "$SCR" ] || SCR=$LOG_DIR/rehearse-tmp
rm -rf "$SCR"; mkdir -p "$SCR"; mrb_atexit 'rm -rf "$SCR"'
need=0; for p in "${PATHS[@]}"; do [ -e "$p" ] && need=$((need + $(du -sxb "$p" 2>/dev/null | cut -f1))); done
have=$(df -B1 --output=avail "$SCR" | tail -1); [ "$have" -gt $((need * 3 / 2 + 50000000)) ] || fail "not enough free space in $SCR to restore $(( need / 1000000 )) MB"
INC=(); for p in "${PATHS[@]}"; do INC+=(--include "$p"); done
log "rehearsing the restore of ${PATHS[*]} from snapshot ${SNAP:0:8} ($NAME)"
R restore "$SNAP" --target "$SCR" "${INC[@]}" >>"$MRB_LOG" 2>&1 || fail "the restore itself failed (see the log)"
files=0; same=0; changed=0; gone=0; bad=0; jok=0; dok=0; PROB=(); LEFT=(); left=0
HAVE_SQLITE=0; command -v sqlite3 >/dev/null 2>&1 && HAVE_SQLITE=1
while IFS= read -r -d '' f; do
  rel=${f#"$SCR"}; files=$((files+1))
  case "$rel" in *.json) if jq -e . "$f" >/dev/null 2>&1; then jok=$((jok+1)); elif [ -e "$rel" ] && ! jq -e . "$rel" >/dev/null 2>&1; then :; else PROB+=("not valid JSON after restore: $rel"); fi ;; esac
  if [ "$HAVE_SQLITE" = 1 ]; then case "$rel" in *.db|*.sqlite|*.sqlite3) if [ "$(sqlite3 "$f" 'pragma integrity_check' 2>/dev/null | head -1)" = ok ]; then dok=$((dok+1)); else PROB+=("database damaged after restore: $rel"); fi ;; esac; fi
  [ -f "$rel" ] || { gone=$((gone+1)); continue; }
  [ "$(stat -c %Y "$rel")" -gt "$SEPOCH" ] && { changed=$((changed+1)); continue; }
  if cmp -s "$rel" "$f"; then same=$((same+1)); else bad=$((bad+1)); PROB+=("restored copy differs from the original: $rel"); fi
done < <(find "$SCR" -type f -print0)
# anything older than the snapshot that is on the NAS but not in the restore was left out of the backup
for p in "${PATHS[@]}"; do [ -d "$p" ] || continue
  while IFS= read -r -d '' f; do [ -e "$SCR$f" ] || { left=$((left+1)); [ ${#LEFT[@]} -lt 10 ] && LEFT+=("$f"); }; done < <(find "$p" -xdev -type f ! -newermt "@$SEPOCH" -print0 2>/dev/null)
done
[ "$files" -gt 0 ] || fail "the restore produced no files"
SECS=$(( $(date +%s) - T0 ))
log "rehearsal ($NAME, snapshot ${SNAP:0:8}): $files files restored, $same identical, $changed changed since, $gone gone since, $bad different, ${#PROB[@]} problem(s), $left left out of the backup, $jok JSON files valid, $dok databases sound, ${SECS}s"
printf '%s\n' "${PROB[@]}" | head -10 | while IFS= read -r l; do [ -n "$l" ] && log "PROBLEM: $l"; done
RES=ok; [ ${#PROB[@]} -eq 0 ] || RES=failed
status_set '.rehearsal[$w]={result:$r,finished:$t,repo:$n,snapshot:$s,snapshot_time:$st,files:($f|tonumber),identical:($i|tonumber),changed_since:($c|tonumber),gone_since:($g|tonumber),left_out:($l|tonumber),left_out_examples:$le,json_valid:($j|tonumber),databases_sound:($d|tonumber),problems:$p,seconds:($sec|tonumber)}' \
  --arg w "$WHICH" --arg r "$RES" --arg t "$(date -Is)" --arg n "$NAME" --arg s "${SNAP:0:8}" --arg st "$STIME" --arg f "$files" --arg i "$same" --arg c "$changed" --arg g "$gone" --arg l "$left" \
  --argjson le "$(printf '%s\n' "${LEFT[@]}" | jq -R . | jq -sc 'map(select(length>0))')" --arg j "$jok" --arg d "$dok" --argjson p "$(printf '%s\n' "${PROB[@]}" | head -10 | jq -R . | jq -sc 'map(select(length>0))')" --arg sec "$SECS"
if [ "$RES" = ok ]; then mrb_alert_clear "rehearsal_$WHICH"; bash "$HERE/mrb-readiness.sh" >/dev/null 2>&1 || true
else mrb_alert "rehearsal_$WHICH" "Restore rehearsal ($NAME) found ${#PROB[@]} problem(s): ${PROB[0]}"; exit 1; fi
