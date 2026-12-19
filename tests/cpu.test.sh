#!/bin/bash
# cpu.test.sh - CPU boost/energy settings against a pretend /sys tree. Touches nothing outside a temp folder.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
S=$T/sys; mkdir -p "$T/log" "$S/cpufreq" "$S/amd_pstate" "$T/hw/hwmon0" "$T/hw/hwmon1"
for i in 0 1 2 3; do d=$S/cpu$i/cpufreq; mkdir -p "$d"
  echo 5137904 > $d/amd_pstate_max_freq; echo 3801000 > $d/cpuinfo_max_freq; echo 400000 > $d/cpuinfo_min_freq; echo 3801000 > $d/scaling_max_freq
  echo 2100000 > $d/scaling_cur_freq; echo amd-pstate-epp > $d/scaling_driver; echo powersave > $d/scaling_governor
  echo performance > $d/energy_performance_preference; echo "default performance balance_performance balance_power power" > $d/energy_performance_available_preferences; done
echo 0 > $S/cpufreq/boost; echo enabled > $S/amd_pstate/dynamic_epp
echo nvme > $T/hw/hwmon0/name; echo 50000 > $T/hw/hwmon0/temp1_input; echo k10temp > $T/hw/hwmon1/name; echo 61375 > $T/hw/hwmon1/temp1_input
cfg() { echo "{\"enabled\":true,\"log_dir\":\"$T/log\",\"cpu\":$1}" > "$T/settings.json"; }
export MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json MRB_CPU_SYS=$S MRB_HWMON=$T/hw
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
A() { bash "$ENG/mrb-cpu.sh" apply 2>&1 | tail -1; }
f() { cat "$S/cpu${2:-0}/cpufreq/$1"; }
cfg '{"enabled":true,"boost":"limited","max_mhz":4200,"energy":"balance_power"}'
t "status reads the die temperature, not the drive's" 61 "$(bash "$ENG/mrb-cpu.sh" status | jq .temperature_c)"
t "status gives the real top speed while boost is off" 5137 "$(bash "$ENG/mrb-cpu.sh" status | jq .hardware_max_mhz)"
t "status lists the energy choices" true "$(bash "$ENG/mrb-cpu.sh" status | jq '.epp_choices|index("balance_power") != null')"
case "$(A)" in OK:*) ok "apply succeeds" ;; *) bad "apply succeeds" ;; esac
t "limited: boost on" 1 "$(cat $S/cpufreq/boost)"
t "limited: every core capped at 4200 MHz" "4200000 4200000" "$(f scaling_max_freq 0) $(f scaling_max_freq 3)"
t "energy preference set on every core" "balance_power balance_power" "$(f energy_performance_preference 0) $(f energy_performance_preference 3)"
t "dynamic EPP switched off so the preference sticks" disabled "$(cat $S/amd_pstate/dynamic_epp)"
cfg '{"enabled":true,"boost":"off","max_mhz":4200,"energy":"balance_power"}'; A >/dev/null
t "off: boost off" 0 "$(cat $S/cpufreq/boost)"
cfg '{"enabled":true,"boost":"on","max_mhz":4200,"energy":"default"}'; echo performance > $S/cpu0/cpufreq/energy_performance_preference; A >/dev/null
t "on: boost on and the speed cap lifted to the hardware maximum" "1 5137904" "$(cat $S/cpufreq/boost) $(f scaling_max_freq)"
t "energy 'default' leaves the preference alone" performance "$(f energy_performance_preference 0)"
cfg '{"enabled":true,"boost":"limited","max_mhz":9000,"energy":"power"}'; A >/dev/null
t "a cap above the hardware maximum means no cap" 5137904 "$(f scaling_max_freq)"
cfg '{"enabled":true,"boost":"sideways"}'; t "unknown boost mode refused" "FAILED: unknown boost mode 'sideways'" "$(A)"
cfg '{"enabled":true,"boost":"off","energy":"x; rm -rf /"}'; case "$(A)" in FAILED:*) ok "unknown energy preference refused" ;; *) bad "unknown energy preference refused" ;; esac
cfg '{"enabled":true,"boost":"limited","max_mhz":"abc"}'; A >/dev/null; t "a nonsense cap falls back to 4200" 4200000 "$(f scaling_max_freq)"
MRB_CPU_SYS=$T/none bash "$ENG/mrb-cpu.sh" status | jq -e '.supported == false' >/dev/null && ok "a machine without frequency control says so" || bad "no frequency control"
# the cron entry
echo '[]' > "$T/cron.json"; echo '{"enabled":true,"log_dir":"'$T'/log","cpu":{"enabled":true}}' > "$T/settings.json"
MRB_CRON_JSON=$T/cron.json bash "$ENG/mrb-apply-schedule.sh" >/dev/null 2>&1
t "cron: a boot entry applies the CPU settings" "@reboot true" "$(jq -r '.[]|select(.name=="MOS Restic Backup: cpu")|"\(.schedule) \(.enabled)"' "$T/cron.json")"
echo '{"enabled":true,"log_dir":"'$T'/log"}' > "$T/settings.json"; echo '[]' > "$T/cron.json"
MRB_CRON_JSON=$T/cron.json bash "$ENG/mrb-apply-schedule.sh" >/dev/null 2>&1
t "cron: off by default" "false" "$(jq -r '.[]|select(.name=="MOS Restic Backup: cpu")|.enabled' "$T/cron.json")"
[ $fail = 0 ] && echo "ALL CPU TESTS PASSED" || { echo "SOME CPU TESTS FAILED"; exit 1; }
