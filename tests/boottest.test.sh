#!/bin/bash
# boottest.test.sh - the spare flash comparison and the boot test, with a stand-in for the flashes, the firmware
# boot entries, the reboot and the NAS commands. Touches nothing outside a temp folder.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
mkdir -p "$T/boot/config/mos-restic-backup" "$T/boot/grub/x86_64-efi" "$T/boot/EFI/BOOT" "$T/primary/config/mos-restic-backup" "$T/log" "$T/efi" "$T/bin"
echo '{"x":1}' > "$T/boot/config/app.json"; head -c 100000 /dev/urandom > "$T/boot/rootfs"; echo kernel > "$T/boot/image"; echo efi > "$T/boot/EFI/BOOT/BOOTX64.EFI"; echo mod > "$T/boot/grub/x86_64-efi/normal.mod"
cat > "$T/boot/grub/grub.cfg" <<'EOF'
menuentry "MOS" {
  linux  /image quiet
  initrd /microcode /rootfs
}
EOF
cat > "$T/boot/config/mos-restic-backup/settings.json" <<JSON
{"enabled":true,"log_dir":"$T/log","alerts":{"notify":false},
 "second_flash":{"enabled":true,"label":"MOS_BACKUP","serial":""},
 "boot_test":{"enabled":true,"unattended":false,"defer_while":["$T/busy.lock"],"defer_processes":[],"rclone_rc":"","wait_containers_seconds":2,"overall_seconds":120}}
JSON
make_spare() {   # the spare is a copy of the primary with its own boot menu
  rm -rf "$T/spare"; cp -a "$T/boot" "$T/spare"; sed -i 's|^  linux  /image quiet|  linux  /image quiet panic=60 BOOT_LABEL=MOS_BACKUP|' "$T/spare/grub/grub.cfg"; rm -f "$T/spare/config/mos-restic-backup/boot-test.json"
}
make_spare
# firmware boot entries: 0003 = main flash (MBR signature 8120c3e9, partition 1), 0004 = spare (GPT guid)
python3 -I - "$T/efi" <<'EOF'
import struct, sys, uuid
def entry(num, sig, kind, partnum):
    hd = struct.pack("<IQQ", partnum, 2048, 100000) + sig + bytes([1 if kind == 1 else 2, kind])
    dp = bytes([4, 1]) + struct.pack("<H", 4 + len(hd)) + hd + bytes([0x7F, 0xFF, 4, 0])
    desc = "UEFI: test".encode("utf-16le") + b"\0\0"
    data = struct.pack("<IH", 1, len(dp)) + desc + dp
    open(f"{sys.argv[1]}/Boot{num}-8be4df61-93ca-11d2-aa0d-00e098032b8c", "wb").write(struct.pack("<I", 7) + data)
entry("0003", struct.pack("<I", 0x8120c3e9) + b"\0" * 12, 1, 1)
entry("0004", uuid.UUID("b0228877-57cb-45e4-af09-b4a624d42bbc").bytes_le, 2, 1)
EOF
# stand-ins for the NAS commands
cat > "$T/bin/docker" <<EOF
#!/bin/bash
case "\$1" in ps) cat "$T/containers" ;; inspect) n=\${@: -1}; grep -qx "\$n" "$T/down" 2>/dev/null && echo false || echo true ;; esac
EOF
cat > "$T/bin/findmnt" <<EOF
#!/bin/bash
case "\$*" in *"-t btrfs"*) echo /mnt/P1 ;; *SOURCE*/boot*) echo /dev/primary ;; esac; exit 0
EOF
cat > "$T/bin/curl" <<EOF
#!/bin/bash
case "\$*" in *core/stats*) cat "$T/transfers" 2>/dev/null || echo '{}' ;; *http_code*) echo 200 ;; esac
EOF
printf '#!/bin/bash\necho "default via 10.0.0.1"\n' > "$T/bin/ip"; printf '#!/bin/bash\nexit 0\n' > "$T/bin/ping"; printf '#!/bin/bash\necho 1.2.3.4 github.com\n' > "$T/bin/getent"; printf '#!/bin/bash\nexit 0\n' > "$T/bin/btrfs"
printf '#!/bin/bash\necho "$@" >> %s/reboots\n' "$T" > "$T/reboot.sh"; chmod +x "$T"/bin/* "$T/reboot.sh"
printf 'appone\napptwo\n' > "$T/containers"
export PATH="$T/bin:$PATH" MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/boot/config/mos-restic-backup/settings.json
export MRB_BOOT_DIR=$T/boot MRB_SPARE_MNT=$T/spare MRB_SPARE_PART=/dev/spare MRB_SPARE_PARTUUID=b0228877-57cb-45e4-af09-b4a624d42bbc MRB_PRIMARY_MNT=$T/primary
export MRB_EFIVARS=$T/efi MRB_REBOOT_CMD=$T/reboot.sh MRB_SKIP_SYNC=1 MRB_BOOT_LABEL=MOS
BT() { bash "$ENG/mrb-boot-test.sh" "$@" >>"$T/out.log" 2>&1; }
st() { jq -r "$1" "$T/log/status.json"; }
MK=$T/boot/config/mos-restic-backup/boot-test.json

# ---- the firmware entry lookup
t "main flash entry found by its MBR signature" 0003 "$(python3 -I "$ENG/mrb-efi-entry.py" 8120c3e9-01 "$T/efi")"
t "spare flash entry found by its GPT guid" 0004 "$(python3 -I "$ENG/mrb-efi-entry.py" b0228877-57cb-45e4-af09-b4a624d42bbc "$T/efi")"
t "a flash without an entry gives nothing" "" "$(python3 -I "$ENG/mrb-efi-entry.py" 11111111-2222-3333-4444-555555555555 "$T/efi")"
t "a wrong partition number does not match" "" "$(python3 -I "$ENG/mrb-efi-entry.py" 8120c3e9-02 "$T/efi")"

# ---- compare
BT compare; t "an identical spare passes" ok "$(st '.flash.compare.result')"
t "it names the boot entry" 0004 "$(st '.flash.compare.entry')"
t "and counted the files" true "$(st '.flash.compare.files > 3')"
echo '{"x":2}' > "$T/spare/config/app.json"; BT compare
t "a file with different content but the same size and date is found" failed "$(st '.flash.compare.result')"
t "and named" true "$(st '.flash.compare.problems[0] | contains("app.json")')"
t "and alerts" true "$(st '.alerts.flash_compare != null')"
make_spare; BT compare; t "fixed, it passes again" ok "$(st '.flash.compare.result')"
t "and the alert clears" null "$(st '.alerts.flash_compare')"
rm "$T/spare/EFI/BOOT/BOOTX64.EFI"; BT compare; t "a spare that cannot start a PC fails" failed "$(st '.flash.compare.result')"
make_spare; echo extra > "$T/spare/leftover.txt"; BT compare; t "a file only on the spare is found" failed "$(st '.flash.compare.result')"
make_spare; sed -i 's/BOOT_LABEL=MOS_BACKUP//' "$T/spare/grub/grub.cfg"; BT compare; t "a boot menu that does not name the spare fails" failed "$(st '.flash.compare.result')"
make_spare; sed -i 's/quiet panic=60 BOOT_LABEL=MOS_BACKUP/quiet BOOT_LABEL=MOS_BACKUP panic=60/' "$T/spare/grub/grub.cfg"; BT compare; t "a label that is not the last word on the boot line fails" failed "$(st '.flash.compare.result')"
# the line the sync builds from the main flash's own boot menu: label last, one panic=
sed -E "/^menuentry \"MOS\"/,/^}/{ /^[[:space:]]*linux[[:space:]]/ { s/[[:space:]]+BOOT_LABEL=[^[:space:]]*//g; /panic=/! s/\$/ panic=60/; s/\$/ BOOT_LABEL=MOS_BACKUP/ } }" "$T/boot/grub/grub.cfg" > "$T/built.cfg"
t "the sync puts the label last" "  linux  /image quiet panic=60 BOOT_LABEL=MOS_BACKUP" "$(grep -m1 '^[[:space:]]*linux  /image' "$T/built.cfg")"
make_spare; echo different > "$T/spare/grub/x86_64-efi/normal.mod"; BT compare; t "the spare's own boot loader files may differ" ok "$(st '.flash.compare.result')"
make_spare; rm -rf "$T/spare/grub/x86_64-efi"; BT compare; t "but a spare with no boot loader files fails" failed "$(st '.flash.compare.result')"
make_spare; MRB_SPARE_PARTUUID=11111111-2222-3333-4444-555555555555 BT compare
t "a spare with no firmware entry fails" failed "$(st '.flash.compare.result')"
make_spare

# ---- boot: the guards
BT boot --scheduled; t "the first test is never started unattended" true "$(st '.boot_test.deferred.reason | contains("first boot test")')"
t "so nothing was armed" 0 "$(ls "$MK" 2>/dev/null | wc -l)"
t "and the NAS was not restarted" 0 "$(cat "$T/reboots" 2>/dev/null | wc -l)"
( exec 8>"$T/busy.lock"; flock 8; BT boot ); t "a running job defers a manual test" true "$(st '.boot_test.deferred.reason | contains("busy.lock")')"
t "and nothing was restarted" 0 "$(cat "$T/reboots" 2>/dev/null | wc -l)"
echo '{"transferring":[{"name":"film.mkv"}]}' > "$T/transfers"; jq '.boot_test.rclone_rc="http://rc"' "$MRB_SETTINGS" > "$T/s.json" && cp "$T/s.json" "$MRB_SETTINGS"
BT boot; t "a running file copy defers it" true "$(st '.boot_test.deferred.reason | contains("copy is running")')"
rm "$T/transfers"; jq '.boot_test.rclone_rc=""' "$MRB_SETTINGS" > "$T/s.json" && cp "$T/s.json" "$MRB_SETTINGS"
t "the deferral says it was asked for by hand" manual "$(st '.boot_test.deferred.mode')"
MRB_BOOT_LABEL=MOS_BACKUP BT boot; t "it will not start from the spare itself" 0 "$(cat "$T/reboots" 2>/dev/null | wc -l)"
BT compare; echo '{"x":3}' > "$T/spare/config/app.json"; BT boot
t "a spare that differs does not boot" 0 "$(ls "$MK" 2>/dev/null | wc -l)"
# a pattern with spaces in it is one pattern, not several words (it once matched every kernel thread, so a test never started)
jq '.boot_test.defer_processes=["^nosuchjob (copy|sync|move) "]' "$MRB_SETTINGS" > "$T/s.json" && cp "$T/s.json" "$MRB_SETTINGS"
BT boot; t "a job pattern with spaces matches only what it says, so the test went on to the checks" null "$(st '.boot_test.deferred')"
t "and the page's progress note is cleared when the checks stop it" null "$(st '.boot_test_run')"
jq '.boot_test.defer_processes=[]' "$MRB_SETTINGS" > "$T/s.json" && cp "$T/s.json" "$MRB_SETTINGS"
t "and says why" true "$(st '.alerts.boot_test.message | contains("not started")')"
make_spare

# ---- boot: armed
BT boot
t "the test is armed" armed "$(jq -r .phase "$MK")"
t "BootNext points at the spare's entry" 070000000400 "$(xxd -p "$T/efi/BootNext-8be4df61-93ca-11d2-aa0d-00e098032b8c")"
t "the NAS was restarted once" 1 "$(wc -l < "$T/reboots")"
t "the page can tell it is in progress" armed "$(st '.boot_test_run.phase')"
t "the marker lists the containers to expect" 2 "$(jq '.containers | length' "$MK")"
t "and the pools" '["/mnt/P1"]' "$(jq -c .pools "$MK")"
BT boot; t "a second start while one is in progress is refused" 1 "$(wc -l < "$T/reboots")"

# ---- the spare side
cp "$MK" "$T/spare/config/mos-restic-backup/boot-test.json"; cp "$MK" "$T/primary/config/mos-restic-backup/boot-test.json"
SM=$T/spare/config/mos-restic-backup/boot-test.json
spare() { MRB_BOOT_LABEL=MOS_BACKUP MRB_BOOT_DIR=$T/spare MRB_SETTINGS=$T/spare/config/mos-restic-backup/settings.json BT arrived; }
rm -f "$T/reboots"; spare
t "the spare finished its checks" spare_done "$(jq -r .phase "$SM")"
t "every required check passed" true "$(jq '[.checks[] | select(.required and (.ok|not))] | length == 0' "$SM")"
t "it started from the spare" true "$(jq '.checks[] | select(.id=="booted") | .ok' "$SM")"
t "it went back to the main flash" 1 "$(wc -l < "$T/reboots")"
t "the result reached the main flash" spare_done "$(jq -r .phase "$T/primary/config/mos-restic-backup/boot-test.json")"
# the main flash comes back
cp "$T/primary/config/mos-restic-backup/boot-test.json" "$MK"
BT arrived
t "the main flash records a pass" ok "$(st '.boot_test.result')"
t "with its checks" true "$(st '.boot_test.checks | length > 5')"
t "the marker is gone" 0 "$(ls "$MK" 2>/dev/null | wc -l)"
t "and the progress note" null "$(st '.boot_test_run')"
t "the first manual pass allows unattended tests" true "$(jq -r '.boot_test.unattended' "$MRB_SETTINGS")"
t "it is kept in the history" 1 "$(wc -l < "$T/log/state/boot-test-history.jsonl")"
t "the deferral note is gone" null "$(st '.boot_test.deferred')"
t "no alert" null "$(st '.alerts.boot_test')"

# ---- a failing spare: one container does not come up
make_spare; rm -f "$T/reboots" "$T/primary/config/mos-restic-backup/boot-test.json"; cp "$T/spare/config/app.json" "$T/boot/config/app.json" 2>/dev/null
BT boot --scheduled; t "now the weekly test runs by itself" armed "$(jq -r .phase "$MK")"
cp "$MK" "$SM"; cp "$MK" "$T/primary/config/mos-restic-backup/boot-test.json"; echo apptwo > "$T/down"
spare; cp "$T/primary/config/mos-restic-backup/boot-test.json" "$MK"; BT arrived
t "a container that did not start fails the test" failed "$(st '.boot_test.result')"
t "and names it" true "$(st '.boot_test.message | contains("apptwo")')"
t "and alerts" true "$(st '.alerts.boot_test != null')"
rm -f "$T/down"

# ---- the spare never reports back
make_spare; rm -f "$T/primary/config/mos-restic-backup/boot-test.json"; BT boot --scheduled; ep=$(jq -r .armed_epoch "$MK")
MRB_BTIME=$((ep - 100)) BT arrived; t "a boot that began before the test was armed is left alone" armed "$(jq -r .phase "$MK")"
MRB_BTIME=$((ep + 100)) BT arrived; t "a restart with no word from the spare is a failed test" failed "$(st '.boot_test.result')"
t "that says it came back by itself" true "$(st '.boot_test.message | contains("came back")')"
t "and the marker is cleared" 0 "$(ls "$MK" 2>/dev/null | wc -l)"

# ---- a marker that is stale, and a spare booted by the BIOS later on
make_spare; BT boot --scheduled; jq '.deadline_epoch=1' "$MK" > "$SM"; rm -f "$T/reboots"; spare
t "a stale marker on the spare is ignored (a real failover is not disturbed)" 0 "$(cat "$T/reboots" 2>/dev/null | wc -l)"
jq '.phase="spare_done"' "$MK" > "$SM"; spare; t "the spare booting again after a test raises an alert" true "$(st '.alerts.boot_test.message | contains("BIOS")')"
rm -f "$MK"

# ---- the retry
rm -f "$T/reboots"; st0=$(st '.boot_test.result'); BT boot --retry; t "a retry with nothing waiting does nothing" 0 "$(cat "$T/reboots" 2>/dev/null | wc -l)"
make_spare; ( exec 8>"$T/busy.lock"; flock 8; BT boot --scheduled ); t "a scheduled test that has to wait says so" true "$(st '.boot_test.deferred != null')"
t "and keeps the last result" "$st0" "$(st '.boot_test.result')"
BT boot --retry; t "the retry then goes ahead" armed "$(jq -r .phase "$MK")"

[ $fail -eq 0 ] && echo "ALL BOOT TEST TESTS PASSED" || echo "SOME BOOT TEST TESTS FAILED"
exit $fail
