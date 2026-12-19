#!/bin/bash
# rehearse.test.sh - the restore rehearsal and the disk facts, against a throw-away restic repository. Touches nothing outside a temp folder.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
RB=${RESTIC_BIN:-/boot/optional/bin/restic}; [ -x "$RB" ] || [ -r "$RB" ] || { echo "SKIP: no restic at $RB"; exit 0; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp "$RB" "$T/restic"; chmod +x "$T/restic"; echo test-password-123456 > "$T/pw"
mkdir -p "$T/boot/config/sub" "$T/dmos" "$T/log"
echo '{"a":1}' > "$T/boot/config/a.json"; echo plain > "$T/boot/config/sub/b.txt"; head -c 200000 /dev/urandom > "$T/boot/image"; echo '{"s":2}' > "$T/dmos/state.json"; echo old > "$T/boot/left.txt"
cat > "$T/settings.json" <<JSON
{"enabled":true,"password_file":"$T/pw","restic_binary":"$T/restic","log_dir":"$T/log","cache_dir":"$T/cache","alerts":{"notify":false},
 "sources":{"include_boot":false,"include_docker_state":false,"appdata_dir":"/nonexistent","extra_paths":["$T/boot","$T/dmos"]},
 "rehearsal":{"enabled":true,"include":["$T/boot","$T/dmos"],"defer_while":["$T/busy.lock"],"scratch_dir":"$T/scratch"},
 "destinations":[{"id":"loc","name":"Scratch","role":"local","type":"folder","path":"$T/repo"}]}
JSON
export MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
st() { jq -r "$1" "$T/log/status.json"; }
bash "$ENG/mrb-backup.sh" --local >/dev/null 2>&1; t "a backup to rehearse against" ok "$(st '.backup.destinations.loc.result')"
sleep 1
R() { bash "$ENG/mrb-rehearse.sh" "$@" >/dev/null 2>&1; }
R --repo local; t "rehearsal succeeds" ok "$(st '.rehearsal.local.result')"
t "every file compared and identical" "true" "$(st '.rehearsal.local | (.files > 0 and .identical == .files)')"
t "JSON files were checked" 2 "$(st '.rehearsal.local.json_valid')"
t "nothing left out" 0 "$(st '.rehearsal.local.left_out')"
t "the scratch copy is removed" 0 "$(ls "$T/scratch" 2>/dev/null | wc -l)"
t "no alert" null "$(st '.alerts.rehearsal_local')"
echo "changed after" > "$T/boot/config/sub/b.txt"; R --repo local; t "a file changed since the snapshot is not a failure" "ok 1" "$(st '.rehearsal.local | "\(.result) \(.changed_since)"')"
sleep 1; echo late > "$T/boot/newer.txt"; touch -d '1 hour ago' "$T/boot/newer.txt"; R --repo local
t "a file that exists but is not in the backup is reported as left out" "1" "$(st '.rehearsal.local.left_out')"
t "and named" "$T/boot/newer.txt" "$(st '.rehearsal.local.left_out_examples[0]')"
# damage the repository: the rehearsal must notice a restored file that differs
rm -f "$T/boot/newer.txt"
while read -r f; do for off in 40 120 400 3000 40000 120000; do head -c 64 /dev/urandom | dd of="$f" bs=1 seek=$off conv=notrunc 2>/dev/null; done; done < <(find "$T/repo/data" -type f)
R --repo local; case "$(st '.rehearsal.local.result')" in failed) ok "a damaged repository fails the rehearsal" ;; *) bad "a damaged repository fails the rehearsal ($(st '.rehearsal.local.result'))" ;; esac
t "and raises an alert" true "$(st '.alerts.rehearsal_local != null')"
# deferral
rm -rf "$T/repo" "$T/cache"; bash "$ENG/mrb-backup.sh" --local >/dev/null 2>&1; sleep 1
( exec 7>"$T/busy.lock"; flock 7; R --repo local; t "deferred while another job holds its lock" "true" "$(st '.rehearsal.local.deferred != null')" ; sleep 0 )
R --repo local; t "runs again once the lock is free" ok "$(st '.rehearsal.local.result')"
t "and clears the alert" null "$(st '.alerts.rehearsal_local')"
t "an unknown repo name is refused" 1 "$(bash "$ENG/mrb-rehearse.sh" --repo 'a b' >/dev/null 2>&1; echo $?)"
# disk facts with a fake smartctl
cat > "$T/smartctl" <<'S'
#!/bin/bash
case "$*" in *sdz*) printf 'Device Model:     BADDISK\nSMART overall-health self-assessment test result: FAILED!\n  5 Reallocated_Sector_Ct 0x0033 100 100 050 Pre-fail Always - 12\n194 Temperature_Celsius 0x0022 100 100 000 Old_age Always - 40 (Min/Max 8/60)\n' ;; *) printf 'Device Model:     GOODDISK\nSMART overall-health self-assessment test result: PASSED\n  5 Reallocated_Sector_Ct 0x0033 100 100 050 Pre-fail Always - 0\n' ;; esac
S
chmod +x "$T/smartctl"
MRB_SMARTCTL=$T/smartctl bash "$ENG/mrb-readiness.sh" >/dev/null 2>&1
t "disk facts are recorded" true "$(st '.readiness.disks.checked != null')"
[ $fail = 0 ] && echo "ALL REHEARSAL TESTS PASSED" || { echo "SOME REHEARSAL TESTS FAILED"; exit 1; }
