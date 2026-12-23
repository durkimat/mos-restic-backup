#!/bin/bash
# rebuild.test.sh - the password check, the off-site flash bundle check and the rebuild plan, against a throw-away
# restic repository and a folder that stands in for the off-site destination. Touches nothing outside a temp folder.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
RB=${RESTIC_BIN:-/boot/optional/bin/restic}; [ -x "$RB" ] || [ -r "$RB" ] || { echo "SKIP: no restic at $RB"; exit 0; }
T=$(mktemp -d); trap 'for l in "${L1:-}" "${L2:-}" "${L3:-}"; do [ -n "$l" ] && losetup -d "$l" >/dev/null 2>&1; done; rm -rf "$T"' EXIT   # only our own: never losetup -D, which detaches every loop device on the machine
cp "$RB" "$T/restic"; chmod +x "$T/restic"; echo test-password-123456 > "$T/pw"
mkdir -p "$T/boot/config/mos-restic-backup" "$T/boot/grub" "$T/log" "$T/off/flash" "$T/data"
echo '{"a":1}' > "$T/boot/config/app.json"; echo sys > "$T/boot/config/system.json"; head -c 300000 /dev/urandom > "$T/boot/rootfs"; echo k > "$T/boot/image"; echo menu > "$T/boot/grub/grub.cfg"
echo hello > "$T/data/f.txt"
cat > "$T/boot/config/mos-restic-backup/settings.json" <<JSON
{"enabled":true,"password_file":"$T/pw","restic_binary":"$T/restic","log_dir":"$T/log","cache_dir":"$T/cache","alerts":{"notify":false},
 "sources":{"include_boot":false,"include_docker_state":false,"appdata_dir":"/nonexistent","extra_paths":["$T/data"]},
 "flash_bundle":{"enabled":true,"keep":3,"dir":"flash"},"rehearsal":{"defer_while":["$T/busy.lock"],"scratch_dir":"$T/scratch"},
 "destinations":[{"id":"loc","name":"Local","role":"local","type":"folder","path":"$T/repo"},{"id":"off","name":"Off-site","role":"offsite","type":"folder","path":"$T/off"}]}
JSON
export MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/boot/config/mos-restic-backup/settings.json MRB_BOOT_DIR=$T/boot
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
st() { jq -r "$1" "$T/log/status.json"; }
bash "$ENG/mrb-backup.sh" >/dev/null 2>&1; t "a backup to check the password against" ok "$(st '.backup.result')"

# ---- the password kept outside the NAS
echo test-password-123456 > "$T/typed"; bash "$ENG/mrb-kit.sh" verify "$T/typed" >/dev/null 2>&1
t "the right password is accepted" ok "$(st '.kit.result')"
t "it opened both backups" 2 "$(st '.kit.repos')"
echo not-the-password > "$T/typed"; bash "$ENG/mrb-kit.sh" verify "$T/typed" >/dev/null 2>&1; rc=$?
t "a wrong password is refused" failed "$(st '.kit.result')"
t "with a non-zero exit" 1 "$rc"
t "and an alert" true "$(st '.alerts.kit != null')"
echo test-password-123456 > "$T/typed"; bash "$ENG/mrb-kit.sh" verify "$T/typed" >/dev/null 2>&1; t "the right password clears the alert" null "$(st '.alerts.kit')"
t "the typed password is not kept anywhere in the status" 0 "$(grep -c 'test-password' "$T/log/status.json")"
bash "$ENG/mrb-kit.sh" verify "$T/missing" >/dev/null 2>&1; t "no password file is a usage error" 1 "$?"

# ---- the flash bundle check: build a bundle the way mrb-flash-bundle.sh does and put it "off-site"
mkbundle() { # mkbundle <stamp>
  local n="mos-flash-bundle-$1.tar.gz.enc"
  tar -C "$T" -czf - boot 2>/dev/null | openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -salt -pass "file:$T/pw" -out "$T/off/flash/$n"
  (cd "$T/off/flash" && sha256sum "$n" > "$n.sha256"); }
BC() { bash "$ENG/mrb-bundle-check.sh" >/dev/null 2>&1; }
BC; t "no bundle stored is a failure" failed "$(st '.bundle_check.result')"
stamp=$(date -d '2 days ago' +%Y%m%d-%H%M); mkbundle "$stamp"
# the files on the flash were written just now, so they look "changed since" a 2-day-old bundle: age them
find "$T/boot" -type f -exec touch -d '5 days ago' {} +
BC; t "an intact bundle passes" ok "$(st '.bundle_check.result')"
t "the files were compared" true "$(st '.bundle_check.identical >= 4')"
t "its age is reported" 2 "$(st '.bundle_check.age_days')"
echo '{"a":2}' > "$T/boot/config/app.json"; BC
t "a file changed on /boot after the bundle is not a failure" "ok 1" "$(st '.bundle_check | "\(.result) \(.changed_since)"')"
echo '{"a":1}' > "$T/boot/config/app.json"; rm -f "$T/off/flash"/*; mkbundle "$(date -d '1 minute' +%Y%m%d-%H%M)"   # a bundle dated just after the file was last written
echo '{"a":2}' > "$T/boot/config/app.json"; BC
t "but a different file that did not change since the bundle is a failure" failed "$(st '.bundle_check.result')"
echo '{"a":1}' > "$T/boot/config/app.json"; BC; t "back to identical it passes again" ok "$(st '.bundle_check.result')"
f=$(ls "$T/off/flash"/*.enc | head -1); printf 'X' | dd of="$f" bs=1 seek=5000 conv=notrunc 2>/dev/null; BC
t "a damaged bundle fails" failed "$(st '.bundle_check.result')"
t "and alerts" true "$(st '.alerts.bundle_check != null')"
rm -f "$T/off/flash"/*; mkbundle "$(date -d '20 days ago' +%Y%m%d-%H%M)"; BC; t "a bundle that is weeks old fails" failed "$(st '.bundle_check.result')"
rm -f "$T/off/flash"/*; mkbundle "$stamp"; ( exec 8>"$T/busy.lock"; flock 8; BC ); t "a running copy defers the check" true "$(st '.bundle_check.deferred != null')"
BC; t "a clean run clears the alert" null "$(st '.alerts.bundle_check')"
t "the scratch copy is removed" 0 "$(ls "$T/scratch" 2>/dev/null | wc -l)"

# ---- the rebuild plan
echo '[{"name":"POOLA","type":"btrfs","config":{"raid_level":"raid1"},"data_devices":[{"slot":1},{"slot":2}]},{"name":"POOLB","type":"btrfs","config":{"raid_level":"raid1"},"data_devices":[{"slot":1},{"slot":2}]}]' > "$T/pools.json"
echo '{"pools":[{"name":"POOLA","devices":[{"size_bytes":100000000},{"size_bytes":100000000}]},{"name":"POOLB","devices":[{"size_bytes":50000000},{"size_bytes":50000000}]}]}' > "$T/layout.json"
mkdir -p "$T/mnt/POOLA"
export MRB_POOLS_JSON=$T/pools.json MRB_LAYOUT_JSON=$T/layout.json MRB_MNT_ROOT=$T/mnt
PL() { MRB_LSBLK_EXCLUDE=11 bash "$ENG/mrb-rebuild.sh" plan >/dev/null 2>&1; }
if [ "$(id -u)" = 0 ] && command -v losetup >/dev/null; then
  for i in 1 2 3; do truncate -s 200M "$T/d$i.img"; done
  L1=$(losetup -f --show "$T/d1.img"); L2=$(losetup -f --show "$T/d2.img"); L3=$(losetup -f --show "$T/d3.img")
  mkfs.ext4 -q "$L3"
fi
PL
t "a pool that is not mounted is reported missing" '["POOLA","POOLB"]' "$(st '.rebuild.plan.missing | tojson')"
t "the plan lists a step per pool" true "$(st '.rebuild.plan.steps | length >= 3')"
t "the last step says the rest is automatic" true "$(st '.rebuild.plan.steps[-1] | contains("restores")')"
if [ -n "${L1:-}" ]; then
  t "empty disks are found, the one with a file system is not" 2 "$(st '[.rebuild.plan.blank_disks[] | select(.dev | test("loop"))] | length')"
  t "the loop disk with a file system is not offered" 0 "$(st --arg d "$L3" '[.rebuild.plan.blank_disks[] | select(.dev==$d)] | length' 2>/dev/null || jq -r --arg d "$L3" '[.rebuild.plan.blank_disks[] | select(.dev==$d)] | length' "$T/log/status.json")"
  t "two suitable disks means the step says to create the pool" true "$(st '.rebuild.plan.steps[0] | contains("Create the pool")')"
fi
mkdir -p "$T/mnt2"; export MRB_MNT_ROOT=$T/mnt2
t "the plan changed nothing on the disks" 0 "$(wipefs -n "${L1:-/dev/null}" 2>/dev/null | tail -n +2 | wc -l)"

[ $fail -eq 0 ] && echo "ALL REBUILD TESTS PASSED" || echo "SOME REBUILD TESTS FAILED"
exit $fail
