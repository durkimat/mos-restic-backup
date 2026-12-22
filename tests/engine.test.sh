#!/bin/bash
# engine.test.sh - exercises browse, restore, check, unlock and stats against a throw-away repository.
# Needs a restic binary (RESTIC_BIN, default /boot/optional/bin/restic); skips when there is none. Touches nothing outside a temp folder.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
RB=${RESTIC_BIN:-/boot/optional/bin/restic}; [ -x "$RB" ] || [ -r "$RB" ] || { echo "SKIP: no restic at $RB"; exit 0; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp "$RB" "$T/restic"; chmod +x "$T/restic"; echo test-password-123456 > "$T/pw"
mkdir -p "$T/src/a/b" "$T/src/c" "$T/log"; echo hi > "$T/src/a/b/f.txt"; echo yo > "$T/src/c/g.txt"
cat > "$T/settings.json" <<JSON
{"enabled":true,"password_file":"$T/pw","restic_binary":"$T/restic","log_dir":"$T/log","cache_dir":"$T/cache",
 "sources":{"include_boot":false,"include_docker_state":false,"appdata_dir":"/nonexistent","extra_paths":["$T/src"]},"alerts":{"notify":false},
 "destinations":[{"id":"loc","name":"Scratch","role":"local","type":"folder","path":"$T/repo"}]}
JSON
export MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json MRB_MAILBOX=$T/mb.json
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || { bad "$1 (got '$3', want '$2')"; }; }
act() { echo "{\"_action\":$1}" > "$T/mb.json"; bash "$ENG/mrb-action.sh" "$T/mb.json" >/dev/null 2>&1; jq -r ".actions[\"$2\"] | \"\(.state)\"" "$T/log/status.json"; }
msg() { jq -r ".actions[\"$1\"].message" "$T/log/status.json"; }

echo '{"alerts":{"backup":{"message":"Backup skipped: busy","since":"2026-01-01T00:00:00+00:00"}}}' > "$T/log/status.json"
bash "$ENG/mrb-backup.sh" --local >/dev/null 2>&1; t "first backup ok" ok "$(jq -r '.backup.destinations.loc.result' "$T/log/status.json")"
t "a good backup clears an old skipped alert" null "$(jq -r '.alerts.backup' "$T/log/status.json")"
t "stats recorded" 1 "$(jq -r '.backup.destinations.loc.stats.snapshots' "$T/log/status.json")"
bash "$ENG/mrb-backup.sh" --local >/dev/null 2>&1; t "second backup keeps stats and last_ok" 2 "$(jq -r '.backup.destinations.loc.stats.snapshots' "$T/log/status.json")"
t "running flag cleared" null "$(jq -r '.backup.running' "$T/log/status.json")"
S=$(bash "$ENG/mrb-browse.sh" snapshots local | jq -r '.snapshots[0].short_id'); [ -n "$S" ] && ok "snapshots listed" || bad "snapshots listed"
t "ls finds the folder" a "$(bash "$ENG/mrb-browse.sh" ls local "$S" "$T/src" | jq -r '.items[0].name')"
t "ls rejects a bad snapshot id" "bad snapshot id" "$(bash "$ENG/mrb-browse.sh" ls local ';rm' / | jq -r '.error')"
t "dry run restore" ok "$(act "{\"type\":\"restore\",\"dest\":\"loc\",\"snapshot\":\"$S\",\"includes\":[\"$T/src/a\"],\"mode\":\"custom\",\"target\":\"$T/out\",\"dry_run\":true}" restore)"
[ ! -e "$T/out" ] && ok "dry run wrote nothing" || bad "dry run wrote nothing"
t "restore to a staging folder" ok "$(act "{\"type\":\"restore\",\"dest\":\"loc\",\"snapshot\":\"$S\",\"includes\":[\"$T/src/a\"],\"mode\":\"custom\",\"target\":\"$T/out\"}" restore)"
[ "$(cat "$T/out$T/src/a/b/f.txt" 2>/dev/null)" = hi ] && ok "restored file content" || bad "restored file content"
[ ! -e "$T/out$T/src/c" ] && ok "only the chosen folder was restored" || bad "only the chosen folder was restored"
t "refuses /boot" failed "$(act "{\"type\":\"restore\",\"dest\":\"loc\",\"snapshot\":\"$S\",\"mode\":\"custom\",\"target\":\"/boot/x\"}" restore)"
t "refuses a target inside the repo" failed "$(act "{\"type\":\"restore\",\"dest\":\"loc\",\"snapshot\":\"$S\",\"mode\":\"custom\",\"target\":\"$T/repo/x\"}" restore)"
t "refuses relative target" failed "$(act "{\"type\":\"restore\",\"dest\":\"loc\",\"snapshot\":\"$S\",\"mode\":\"custom\",\"target\":\"rel\"}" restore)"
t "in-place restore needs RESTORE" failed "$(act "{\"type\":\"restore\",\"dest\":\"loc\",\"snapshot\":\"$S\",\"mode\":\"original\",\"confirm\":\"no\"}" restore)"
echo changed > "$T/src/a/b/f.txt"
t "in-place restore" ok "$(act "{\"type\":\"restore\",\"dest\":\"loc\",\"snapshot\":\"$S\",\"includes\":[\"$T/src/a\"],\"mode\":\"original\",\"confirm\":\"RESTORE\",\"overwrite\":\"always\"}" restore)"
[ "$(cat "$T/src/a/b/f.txt")" = hi ] && ok "live file replaced" || bad "live file replaced"
echo changed > "$T/src/a/b/f.txt"
act "{\"type\":\"restore\",\"dest\":\"loc\",\"snapshot\":\"$S\",\"includes\":[\"$T/src/a\"],\"mode\":\"original\",\"confirm\":\"RESTORE\",\"overwrite\":\"never\"}" restore >/dev/null
[ "$(cat "$T/src/a/b/f.txt")" = changed ] && ok "overwrite=never keeps existing files" || bad "overwrite=never keeps existing files"
t "check" ok "$(act '{"type":"check","dest":"loc","read_percent":10}' check)"; t "check recorded" ok "$(jq -r '.backup.destinations.loc.check.result' "$T/log/status.json")"
t "unlock" ok "$(act '{"type":"unlock","dest":"loc"}' unlock)"
t "refresh stats" ok "$(act '{"type":"refresh_stats","dest":"loc"}' refresh_stats)"
t "unknown destination" failed "$(act '{"type":"check","dest":"nope"}' check)"
t "mailbox cleared of the action" null "$(jq -r '._action' "$T/mb.json")"
# tree sizes (what-to-back-up tree)
mkdir -p "$T/tr/a/deep" "$T/tr/b" "$T/tr/.mrb-old-x" "$T/tr/.snapshots"; head -c 3000 /dev/zero > "$T/tr/a/deep/f"
t "tree lists folders without sizes at first" "2 null" "$(bash "$ENG/mrb-tree.sh" list "$T/tr" | jq -r '"\(.dirs|length) \(.dirs[0].bytes)"')"
export MRB_TREE_ALLOW="$T"
t "tree measure action" ok "$(act "{\"type\":\"measure_tree\",\"path\":\"$T/tr\"}" measure_tree)"
t "measure refuses a folder outside the pools" failed "$(act '{"type":"measure_tree","path":"/etc"}' measure_tree)"
t "tree list shows the size afterwards" 3000 "$(bash "$ENG/mrb-tree.sh" list "$T/tr" | jq -r '.dirs[]|select(.name=="a").bytes')"
t "tree refuses .." "FAILED: bad path" "$(bash "$ENG/mrb-tree.sh" list "$T/tr/../tr")"
[ $fail = 0 ] && echo "ALL ENGINE TESTS PASSED" || { echo "SOME ENGINE TESTS FAILED"; exit 1; }
