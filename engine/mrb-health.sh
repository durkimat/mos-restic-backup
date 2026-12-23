#!/bin/bash
# mrb-health.sh [live|disks|cloud] - the regular look at the things that change during a day. Writes status.json .health
# and .readiness.disks and raises an alert for a failing disk or a nearly full cloud. Changes nothing on the NAS and
# leaves sleeping disks asleep.
#   live   every 30 seconds: temperature, network, UPS, pool space, missing disks, read and write errors
#   disks  every 10 minutes: what each disk reports about itself (SMART)
#   cloud  every hour: the space left on each cloud remote
#   (none) all three, once
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init health
HWMON=${MRB_HWMON:-/sys/class/hwmon}; NET=${MRB_NET:-/sys/class/net}; RCLONE=${MRB_RCLONE:-rclone}; UPSC=${MRB_UPSC:-upsc}
WHAT=${1:-all}

# tell the owner once when something goes wrong, and clear it when that stops being so
tell() { # key message
  if [ -z "$2" ]; then mrb_alert_clear "$1"; return; fi
  [ "$(jq -r --arg k "$1" '.alerts[$k].message // empty' "$STATUS_FILE" 2>/dev/null)" = "$2" ] || mrb_alert "$1" "$2"
}
disk_alert() {
  tell health_disk "$(jq -r '[(.readiness.disks.all // [])[] | select(.level == "bad") | "\(.dev | ltrimstr("/dev/")) (\(.model)): \(.problem)"] | if length > 0 then "A disk needs attention: " + join(". ") else "" end' "$STATUS_FILE" 2>/dev/null)"
}
# one reading of the disks and pools at a time, so a quick one never overwrites a slower one's answers
disks() { ( flock -w 25 8 || exit 0; bash "$HERE/mrb-readiness.sh" "$1" >/dev/null 2>&1 ) 8>"$STATE_DIR/health.lock"; }

live() {
  disks live
  local cpu= net if ups name info h v
  for h in "$HWMON"/hwmon*; do
    case "$(cat "$h/name" 2>/dev/null)" in k10temp|coretemp|zenpower) v=$(cat "$h/temp1_input" 2>/dev/null); [ -n "$v" ] && { cpu=$((v / 1000)); break; } ;; esac
  done

  net=null
  if=$(ip route show default 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="dev"){print $(i+1); exit}}')
  if [ -n "$if" ]; then
    net=$(jq -cn --arg i "$if" --arg s "$(cat "$NET/$if/operstate" 2>/dev/null)" --arg m "$(cat "$NET/$if/speed" 2>/dev/null)" \
      --arg e "$(( $(cat "$NET/$if/statistics/rx_errors" 2>/dev/null || echo 0) + $(cat "$NET/$if/statistics/tx_errors" 2>/dev/null || echo 0) ))" \
      '{iface:$i, up:($s != "down"), speed_mbps:($m|tonumber? // null), errors:($e|tonumber)}')
  else
    net='{"iface":"","up":false,"speed_mbps":null,"errors":0}'
  fi

  ups='{"present":false}'
  name=$("$UPSC" -l 2>/dev/null | head -1)
  if [ -n "$name" ]; then
    info=$("$UPSC" "$name" 2>/dev/null)
    val() { echo "$info" | sed -n "s/^$1: *//p" | head -1; }
    ups=$(jq -cn --arg n "$name" --arg s "$(val ups.status)" --arg c "$(val battery.charge)" --arg r "$(val battery.runtime)" \
      '{present:true, name:$n, status:$s, charge:($c|tonumber? // null), runtime_s:($r|tonumber? // null)}')
  fi
  status_set '.health.checked=$t | .health.cpu_c=($c|tonumber? // null) | .health.net=$n | .health.ups=$u' --arg t "$(date -Is)" --arg c "$cpu" --argjson n "$net" --argjson u "$ups"
  disk_alert
}

cloud() {
  local cloud rem out rc e
  cloud='[]'
  while read -r rem; do
    [ -n "$rem" ] || continue
    rem=${rem%%:*}:
    out=$(timeout 90 "$RCLONE" about "$rem" --json 2>&1); rc=$?
    if [ $rc = 0 ] && echo "$out" | jq -e .total >/dev/null 2>&1; then
      e=$(echo "$out" | jq -c --arg n "${rem%:}" '{remote:$n, state:"ok", total:.total, free:(.free // (.total - (.used // 0))), used_percent:(if .total > 0 then ((.total - (.free // (.total - (.used // 0)))) * 100 / .total | floor) else null end)}')
    elif echo "$out" | grep -qi "support about\|not supported"; then e=$(jq -cn --arg n "${rem%:}" '{remote:$n, state:"unsupported"}')
    else e=$(jq -cn --arg n "${rem%:}" '{remote:$n, state:"unreachable"}'); log "could not ask $rem how much space is left"; fi
    cloud=$(echo "$cloud" | jq -c --argjson e "$e" '. + [$e]')
  done < <({ jq -r '(.destinations // [])[] | select((.enabled != false) and .type == "rclone") | .remote // empty' "$MRB_CFG"; cfg_true .media.enabled && cfg .media.remote; } 2>/dev/null | sed 's/:.*$//' | sort -u)
  status_set '.health.cloud=$cl | .health.cloud_checked=$t' --arg t "$(date -Is)" --argjson cl "$cloud"
  tell health_cloud "$(echo "$cloud" | jq -r '[.[] | select((.used_percent // 0) >= 95) | "\(.remote) is \(.used_percent)% full"] | if length > 0 then "Cloud space is nearly gone: " + join(", ") else "" end')"
}

case "$WHAT" in
  live)  live; sleep "${MRB_HEALTH_WAIT:-30}"; live ;;   # cron runs once a minute, so look twice
  disks) disks disks; disk_alert ;;
  cloud) cloud ;;
  all)   disks disks; live; cloud ;;
  *)     echo "usage: mrb-health.sh [live|disks|cloud]" >&2; exit 1 ;;
esac
