#!/bin/bash
# disks.test.sh - which pool each disk is in and how it is doing, with stand-ins for lsblk, btrfs, smartctl and MOS's pools.
# Needs only jq. Touches nothing outside a temp folder.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; mkdir -p "$T/bin" "$T/log"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
st() { jq -rc "$1" "$T/log/status.json"; }
d() { printf '{"name":"%s","type":"disk","tran":"%s","rota":%s,"size":%s,"model":"M-%s","serial":"S-%s","uuid":null,"children":[{"name":"%s1","type":"part","uuid":%s}]}' "$1" "$2" "$3" "$4" "$1" "$1" "$1" "$5"; }
printf '{"blockdevices":[%s,%s,%s,%s,%s,%s]}' "$(d sda usb true 100 null)" "$(d sdb sata true 8000 '"hdd"')" "$(d sdc sata true 8000 '"hdd"')" "$(d sdd sata true 8000 '"xfs1"')" "$(d sde sata true 8000 '"par"')" "$(d sdf sata true 8000 null)" > "$T/lsblk.json"
cat > "$T/bin/lsblk" <<S
#!/bin/bash
case "\$*" in *-J*) cat "$T/lsblk.json" ;; *NAME,TRAN,TYPE*) printf 'sda usb disk\nsdb sata disk\nsdc sata disk\nsdd sata disk\nsde sata disk\nsdf sata disk\n' ;; esac
S
cat > "$T/bin/findmnt" <<'S'
#!/bin/bash
case "$*" in *"-t btrfs"*) echo /mnt/tank ;; *FSTYPE*) echo btrfs ;; *) exit 0 ;; esac
S
cat > "$T/bin/btrfs" <<'S'
#!/bin/bash
case "$*" in
  "filesystem show"*) printf 'Label: none\n\tTotal devices 3 FS bytes used 1\n\tdevid 1 size 1 used 1 path /dev/sdb1\n\tdevid 2 size 1 used 1 path /dev/sdc1\n\t*** Some devices missing\n' ;;
  "filesystem df"*) echo "Data, RAID1: total=1, used=1" ;;
  "device stats"*) printf '[/dev/sdb1].write_io_errs    0\n[/dev/sdc1].read_io_errs     2\n[/dev/sdc1].write_io_errs    1\n' ;;
esac
S
printf '#!/bin/bash\necho "F 1 1 1 40%% /"; echo "F 1 1 1 40%% /"\n' > "$T/bin/df"
cat > "$T/bin/smartctl" <<'S'
#!/bin/bash
dev=${!#}
[ "$dev" = /dev/sde ] && exit 0                       # a disk with no SMART answer
echo "Device Model: X"
[ "$dev" = /dev/sdf ] && echo "SMART overall-health self-assessment test result: FAILED!" || echo "SMART overall-health self-assessment test result: PASSED"
[ "$dev" = /dev/sdd ] && echo "194 Temperature_Celsius 0x0022 100 100 000 Old_age Always - 55"
S
chmod +x "$T"/bin/*
cat > "$T/pools.json" <<'J'
[{"name":"tank","type":"btrfs","data_devices":[{"id":"hdd"},{"id":"hdd"},{"id":"hdd"}],"parity_devices":[],"config":{"raid_level":"raid1"}},
 {"name":"media","type":"mergerfs","data_devices":[{"id":"xfs1"}],"parity_devices":[{"id":"par"}],"config":{}}]
J
echo "{\"log_dir\":\"$T/log\",\"alerts\":{\"notify\":false}}" > "$T/settings.json"
PATH=$T/bin:$PATH MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json MRB_POOLS_JSON=$T/pools.json MRB_SMARTCTL=$T/bin/smartctl bash "$ENG/mrb-readiness.sh" >"$T/out" 2>&1
D() { st ".readiness.disks.all[]|select(.dev==\"/dev/$1\")|$2"; }
t "the boot flash is not a data disk" 5 "$(st '.readiness.disks.all|length')"
t "a healthy disk in its pool" '["tank","data","ok"]' "$(D sdb '[.pool,.role,.level]')"
t "btrfs errors make a disk bad" '["tank","bad","3 read or write errors"]' "$(D sdc '[.pool,.level,.problem]')"
t "a hot disk in another pool type is a warning" '["media","data","warn","running hot (55 °C)"]' "$(D sdd '[.pool,.role,.level,.problem]')"
t "a parity disk without SMART is unknown" '["media","parity","unknown"]' "$(D sde '[.pool,.role,.level]')"
t "a failed disk outside any pool still shows" '["","bad"]' "$(D sdf '[.pool,.level]')"
t "the pool knows one disk is missing" '["tank","raid1",1,60]' "$(st '.readiness.disks.groups[0]|[.name,(.profile|ascii_downcase),.missing,.free_percent]')"
t "a whole pool of another type is listed" '["media","mergerfs",0]' "$(st '.readiness.disks.groups[1]|[.name,.type,.missing]')"
[ $fail = 0 ] && echo "ALL DISK TESTS PASSED" || { echo "SOME DISK TESTS FAILED"; cat "$T/out"; }
exit $fail
