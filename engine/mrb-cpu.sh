#!/bin/bash
# mrb-cpu.sh - CPU boost and energy preference for AMD pstate machines (the MOS CPU setting only covers the governor).
#   status   JSON: what the CPU is doing now (temperature, speed, boost, energy preference, limits)
#   apply    make the CPU match settings.json (cpu.*); run at boot and when the settings are saved
# boost: off = base clock only | limited = boost up to max_mhz | on = the CPU's own maximum
# A frequency cap lets a lone busy core boost a little while keeping heat down; cores are never capped one by one.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init cpu
SYS=${MRB_CPU_SYS:-/sys/devices/system/cpu}; HWMON=${MRB_HWMON:-/sys/class/hwmon}
BOOST=$SYS/cpufreq/boost; PSTATE=$SYS/amd_pstate
rd() { cat "$1" 2>/dev/null; }
cpus() { ls -d "$SYS"/cpu[0-9]* 2>/dev/null; }
first_cpu() { cpus | head -1; }
hwmax() { local v; v=$(rd "$1/cpufreq/amd_pstate_max_freq"); [ -n "$v" ] || v=$(rd "$1/cpufreq/cpuinfo_max_freq"); echo "$v"; }   # the real top speed, also while boost is off
temp_c() {   # CPU die temperature in degrees C (k10temp / coretemp / zenpower)
  local h n
  for h in "$HWMON"/hwmon*; do n=$(rd "$h/name"); case "$n" in k10temp|coretemp|zenpower) [ -r "$h/temp1_input" ] && { echo $(( $(rd "$h/temp1_input") / 1000 )); return; } ;; esac; done
}
status() {
  local c; c=$(first_cpu); [ -d "$c/cpufreq" ] || { echo '{"supported":false,"reason":"this CPU has no frequency control here"}'; return; }
  local maxf=0 cur=0 f
  for f in $(cpus); do v=$(rd "$f/cpufreq/scaling_cur_freq"); [ -n "$v" ] && [ "$v" -gt "$cur" ] && cur=$v; done
  jq -n --arg drv "$(rd "$c/cpufreq/scaling_driver")" --arg gov "$(rd "$c/cpufreq/scaling_governor")" --arg epp "$(rd "$c/cpufreq/energy_performance_preference")" \
        --arg epps "$(rd "$c/cpufreq/energy_performance_available_preferences")" --arg dyn "$(rd "$PSTATE/dynamic_epp")" --arg boost "$(rd "$BOOST")" \
        --arg tmax "$(hwmax "$c")" --arg tmin "$(rd "$c/cpufreq/cpuinfo_min_freq")" --arg smax "$(rd "$c/cpufreq/scaling_max_freq")" \
        --arg base "$(rd "$c/cpufreq/amd_pstate_max_freq")" --arg cur "$cur" --arg t "$(temp_c)" '
    {supported:true, driver:$drv, governor:$gov, epp:$epp, epp_choices:($epps|split(" ")|map(select(length>0))), dynamic_epp:$dyn,
     can_epp:($epp != ""), boost:(if $boost=="" then null else ($boost=="1") end), hardware_max_mhz:(($tmax|tonumber? // 0)/1000|floor), lowest_mhz:(($tmin|tonumber? // 0)/1000|floor),
     cap_mhz:(($smax|tonumber? // 0)/1000|floor), busiest_core_mhz:(($cur|tonumber)/1000|floor), temperature_c:(if $t=="" then null else ($t|tonumber) end)}'
}
setall() {   # setall <file under cpufreq> <value>
  local f; for f in $(cpus); do [ -w "$f/cpufreq/$1" ] && echo "$2" > "$f/cpufreq/$1" 2>/dev/null; done; return 0
}
apply() {
  local c mode cap energy hw base
  c=$(first_cpu); [ -d "$c/cpufreq" ] || { echo "FAILED: this CPU has no frequency control here"; exit 1; }
  mode=$(cfg .cpu.boost); [ -n "$mode" ] || mode=limited
  cap=$(cfg .cpu.max_mhz); energy=$(cfg .cpu.energy)
  case "$mode" in off|limited|on) ;; *) echo "FAILED: unknown boost mode '$mode'"; exit 1 ;; esac
  case "$cap" in ''|*[!0-9]*) cap=0 ;; esac   # 0: no limit
  case "$energy" in ''|default|performance|balance_performance|balance_power|power) ;; *) echo "FAILED: unknown energy preference '$energy'"; exit 1 ;; esac
  hw=$(hwmax "$c"); hw=${hw:-0}
  # the kernel's dynamic EPP keeps the energy preference pinned: switch it off before setting one
  if [ -n "$energy" ] && [ "$energy" != default ] && [ -w "$PSTATE/dynamic_epp" ] && [ "$(rd "$PSTATE/dynamic_epp")" = enabled ]; then echo disabled > "$PSTATE/dynamic_epp" 2>/dev/null; fi
  if [ -n "$energy" ] && [ "$energy" != default ]; then setall energy_performance_preference "$energy"; fi
  case "$mode" in
    off) [ -w "$BOOST" ] && echo 0 > "$BOOST"; setall scaling_max_freq "$hw" ;;
    on) [ -w "$BOOST" ] && echo 1 > "$BOOST"; setall scaling_max_freq "$hw" ;;
    limited) [ -w "$BOOST" ] && echo 1 > "$BOOST"
             [ "$cap" -gt 0 ] && [ "$((cap * 1000))" -lt "$hw" ] && setall scaling_max_freq "$((cap * 1000))" || setall scaling_max_freq "$hw" ;;
  esac
  log "cpu: boost $mode$([ "$mode" = limited ] && [ "$cap" -gt 0 ] && echo ", cap $cap MHz"), energy ${energy:-unchanged}"
  echo "OK: CPU boost is $mode${energy:+, energy preference $energy}"
}
case "${1:-}" in
  status) status ;;
  apply) apply ;;
  *) echo "usage: mrb-cpu.sh status|apply" >&2; exit 1 ;;
esac
