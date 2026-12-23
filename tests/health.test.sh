#!/bin/bash
# health.test.sh - the hourly health look, with stand-ins for every tool. Needs only jq. Touches nothing outside a temp folder.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; mkdir -p "$T/bin" "$T/log" "$T/hw/hwmon0" "$T/net/eth0/statistics"
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
st() { jq -rc "$1" "$T/log/status.json"; }
echo k10temp > "$T/hw/hwmon0/name"; echo 53375 > "$T/hw/hwmon0/temp1_input"
echo up > "$T/net/eth0/operstate"; echo 1000 > "$T/net/eth0/speed"; echo 0 > "$T/net/eth0/statistics/rx_errors"; echo 0 > "$T/net/eth0/statistics/tx_errors"
printf '#!/bin/bash\necho "default via 10.0.0.1 dev eth0"\n' > "$T/bin/ip"
cat > "$T/bin/lsblk" <<'S'
#!/bin/bash
case "$*" in *-J*) echo '{"blockdevices":[{"name":"sdb","type":"disk","tran":"sata","rota":true,"size":8000,"model":"M","serial":"S","children":[]}]}' ;; *NAME,TRAN,TYPE*) echo "sdb sata disk" ;; esac
S
printf '#!/bin/bash\nexit 0\n' > "$T/bin/findmnt"
cat > "$T/bin/smartctl" <<S
#!/bin/bash
echo "\$*" >> "$T/smart.calls"
if [ -f "$T/asleep" ] && [ "\$1" = -n ]; then echo "Device is in STANDBY mode, exit(2)"; exit 2; fi
echo "Device Model: M"; echo "SMART overall-health self-assessment test result: \$(cat $T/health 2>/dev/null || echo PASSED)"
S
cat > "$T/bin/rclone" <<'S'
#!/bin/bash
case "$2" in
  full:) echo '{"total":1000,"used":970,"free":30}' ;;
  media:) echo '{"total":1000,"used":100,"free":900}' ;;
  plain:) echo "ERROR : plain doesn't support about" >&2; exit 1 ;;
  *) exit 1 ;;
esac
S
cat > "$T/bin/upsc" <<S
#!/bin/bash
[ -f "$T/ups" ] || exit 1
[ "\$1" = -l ] && { echo myups; exit 0; }
printf 'ups.status: OB DISCHRG\nbattery.charge: 64\nbattery.runtime: 900\n'
S
chmod +x "$T"/bin/*
jq -n --arg l "$T/log" '{log_dir:$l, alerts:{notify:false}, media:{enabled:true, remote:"media:"}, destinations:[{id:"a",type:"rclone",remote:"full",role:"offsite"},{id:"b",type:"rclone",remote:"plain",role:"offsite"},{id:"c",type:"rclone",remote:"gone",role:"offsite"},{id:"d",type:"folder",path:"/x",role:"local"}]}' > "$T/settings.json"
run() { PATH=$T/bin:$PATH MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json MRB_POOLS_JSON=$T/none MRB_SMARTCTL=$T/bin/smartctl MRB_HWMON=$T/hw MRB_NET=$T/net bash "$ENG/mrb-health.sh" >"$T/out" 2>&1; }
run
t "the processor temperature" 53 "$(st .health.cpu_c)"
t "the network link" '["eth0",true,1000]' "$(st '.health.net|[.iface,.up,.speed_mbps]')"
t "no UPS is not a fault" false "$(st .health.ups.present)"
t "cloud space, one per remote" 'full:ok:97 gone:unreachable: media:ok:10 plain:unsupported:' "$(st '[.health.cloud[]|"\(.remote):\(.state):\(.used_percent // "")"]|join(" ")')"
t "a nearly full cloud raises an alert" "Cloud space is nearly gone: full is 97% full" "$(st '.alerts.health_cloud.message')"
t "disks were checked" ok "$(st '.readiness.disks.all[0].level')"
t "a sleeping disk is left asleep and keeps its last state" ok "$(touch "$T/asleep"; echo FAILED > "$T/health"; run; st '.readiness.disks.all[0].level')"
grep -q '^-n standby' "$T/smart.calls" && ok "asked without waking" || bad "asked without waking"
rm "$T/asleep"; touch "$T/ups"; run
t "a failing disk is noticed" bad "$(st '.readiness.disks.all[0].level')"
t "and raises an alert" true "$(st '.alerts.health_disk.message|startswith("A disk needs attention: sdb")')"
t "a UPS on battery" '["OB DISCHRG",64,900]' "$(st '.health.ups|[.status,.charge,.runtime_s]')"
echo PASSED > "$T/health"; run
t "the alert clears" null "$(st '.alerts.health_disk // null')"
H() { PATH=$T/bin:$PATH MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json MRB_POOLS_JSON=$T/none MRB_SMARTCTL=$T/bin/smartctl MRB_HWMON=$T/hw MRB_NET=$T/net MRB_HEALTH_WAIT=0 bash "$ENG/mrb-health.sh" "$1" >"$T/out" 2>&1; }
before=$(st .readiness.disks.checked); : > "$T/smart.calls"; echo FAILED > "$T/health"; echo 61000 > "$T/hw/hwmon0/temp1_input"; sleep 1; H live
t "the quick look reads the temperature" 61 "$(st .health.cpu_c)"
t "without asking the disks anything" 0 "$(wc -l < "$T/smart.calls")"
t "keeping their last answers" ok "$(st '.readiness.disks.all[0].level')"
t "and when they were last asked" "$before" "$(st .readiness.disks.checked)"
t "and the cloud figures" 4 "$(st '.health.cloud|length')"
H disks; t "the 10-minute look asks the disks" bad "$(st '.readiness.disks.all[0].level')"
[ $fail = 0 ] && echo "ALL HEALTH TESTS PASSED" || { echo "SOME HEALTH TESTS FAILED"; cat "$T/out"; }
exit $fail
