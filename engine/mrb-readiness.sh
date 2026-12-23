#!/bin/bash
# mrb-readiness.sh - facts about the disks that the Status page's "Recovery readiness" list needs:
# SMART health of every internal disk and whether each btrfs pool still has all its disks and its redundancy.
# Writes status.json .readiness.disks, including every disk with its pool and state for the picture on Home.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init readiness
SMART=${MRB_SMARTCTL:-smartctl}
# disks: the 10-minute look; no sleeping disk is woken. live: the 30-second look; the disks' own health reports are not
# asked for, the last answers are kept. Neither writes anything to the flash.
MODE=${1:-full}; QUICK=; [ "$MODE" != full ] && QUICK=1
DISKS='[]'
if [ "$MODE" = live ]; then
  DISKS=$(jq -c '.readiness.disks.smart // []' "$STATUS_FILE" 2>/dev/null); [ -n "$DISKS" ] || DISKS='[]'
else
while read -r name tran; do
  [ "$tran" = usb ] && continue                    # the boot flashes have no SMART data
  dev=/dev/$name; prev=
  [ -n "$QUICK" ] && prev=$(jq -c --arg d "$dev" 'first((.readiness.disks.smart // [])[] | select(.dev == $d)) // empty' "$STATUS_FILE" 2>/dev/null)
  out=$("$SMART" ${prev:+-n standby} -H -A -i "$dev" 2>/dev/null) || true
  # asleep: keep what was last seen
  if [ -n "$prev" ] && echo "$out" | grep -qi 'in STANDBY\|in SLEEP'; then DISKS=$(echo "$DISKS" | jq -c --argjson p "$prev" '. + [$p]'); continue; fi
  [ -n "$out" ] || continue
  model=$(echo "$out" | sed -n 's/^\(Device Model\|Model Number\|Product\): *//p' | head -1)
  health=$(echo "$out" | sed -n 's/^SMART overall-health self-assessment test result: *//p;s/^SMART Health Status: *//p' | head -1)
  [ -n "$health" ] || continue
  ok=true; why=""; failed=false
  case "$health" in PASSED|OK) ;; *) ok=false; failed=true; why="the disk reports itself as $health" ;; esac
  for a in 5 187 197 198; do v=$(echo "$out" | awk -v a=$a '$1==a{print $NF}' | head -1); [ -n "$v" ] && [ "$v" != 0 ] && { ok=false; why="${why:+$why; }SMART attribute $a is $v"; }; done
  cw=$(echo "$out" | sed -n 's/^Critical Warning: *0x\(.*\)/\1/p' | head -1); [ -n "$cw" ] && [ "$cw" != 00 ] && { ok=false; failed=true; why="${why:+$why; }the SSD raised a critical warning"; }
  used=$(echo "$out" | sed -n 's/^Percentage Used: *\([0-9]*\)%.*/\1/p' | head -1)
  temp=$(echo "$out" | sed -n 's/^Temperature: *\([0-9]*\) Celsius.*/\1/p;s/^194 .* \([0-9]\+\)\( (.*\)\?$/\1/p' | head -1)
  DISKS=$(echo "$DISKS" | jq -c --arg d "$dev" --arg m "$model" --argjson ok "$ok" --argjson f "$failed" --arg w "$why" --arg u "$used" --arg t "$temp" '. + [{dev:$d,model:$m,ok:$ok,failed:$f,problem:$w,wear_percent:(if $u=="" then null else ($u|tonumber) end),temp_c:(if $t=="" then null else ($t|tonumber) end)}]')
done < <(lsblk -dn -o NAME,TRAN,TYPE 2>/dev/null | awk '$3=="disk"{print $1, $2}')
fi
POOLS='[]'
while read -r mp; do
  [ -n "$mp" ] && [ "$(findmnt -n -o FSTYPE "$mp" 2>/dev/null)" = btrfs ] || continue
  show=$(btrfs filesystem show "$mp" 2>/dev/null); df=$(btrfs filesystem df "$mp" 2>/dev/null)
  total=$(echo "$show" | sed -n 's/.*Total devices \([0-9]*\).*/\1/p' | head -1); present=$(echo "$show" | grep -c 'devid .* path ')
  missing=$(echo "$show" | grep -c -i 'missing'); level=$(echo "$df" | sed -n 's/^Data, \([A-Za-z0-9]*\):.*/\1/p' | head -1)
  POOLS=$(echo "$POOLS" | jq -c --arg m "$mp" --arg l "$level" --argjson t "${total:-0}" --argjson p "$present" --argjson x "$missing" '. + [{mount:$m,data_profile:$l,devices:$t,present:$p,missing:$x}]')
done < <(findmnt -rn -o TARGET -t btrfs | grep -E '^/mnt/[^/]+$')
# the pool layout, kept on the boot flash (it is bundled and copied to the spare) so a rebuild knows what to recreate
LAYOUT='[]'
[ -z "$QUICK" ] && while read -r mp; do
  [ -n "$mp" ] && [ "$(findmnt -n -o FSTYPE "$mp" 2>/dev/null)" = btrfs ] || continue
  devs='[]'
  while read -r p; do
    [ -b "$p" ] || continue; d=/dev/$(lsblk -no PKNAME "$p" 2>/dev/null | head -1); [ "$d" = /dev/ ] && d=$p
    devs=$(echo "$devs" | jq -c --arg s "$(lsblk -dno SERIAL "$d" 2>/dev/null)" --arg m "$(lsblk -dno MODEL "$d" 2>/dev/null | sed 's/ *$//')" --argjson z "$(lsblk -dnb -o SIZE "$d" 2>/dev/null | head -1)" '. + [{serial:$s,model:$m,size_bytes:$z}]')
  done < <(btrfs filesystem show "$mp" 2>/dev/null | sed -n 's/.*devid .* path \(\/dev\/[^ ]*\).*/\1/p')
  prof=$(btrfs filesystem df "$mp" 2>/dev/null | sed -n 's/^Data, \([A-Za-z0-9]*\):.*/\1/p' | head -1)
  LAYOUT=$(echo "$LAYOUT" | jq -c --arg n "$(basename "$mp")" --arg l "$prof" --argjson d "$devs" '. + [{name:$n,filesystem:"btrfs",data_profile:$l,devices:$d}]')
done < <(findmnt -rn -o TARGET -t btrfs | grep -E '^/mnt/[^/]+$')
if [ "$(echo "$LAYOUT" | jq length)" -gt 0 ] && [ -d "$(dirname "$MRB_SETTINGS")" ]; then
  echo "$LAYOUT" | jq --arg t "$(date -Is)" '{written:$t,pools:.}' > "$(dirname "$MRB_SETTINGS")/layout.json.tmp" && mv "$(dirname "$MRB_SETTINGS")/layout.json.tmp" "$(dirname "$MRB_SETTINGS")/layout.json"
fi
# every disk, the pool it belongs to (MOS names each pool's disks by file system id) and its state
BT='[]'
while read -r mp; do
  [ -n "$mp" ] && [ "$(findmnt -n -o FSTYPE "$mp" 2>/dev/null)" = btrfs ] || continue
  errs=$(btrfs device stats "$mp" 2>/dev/null | sed -n 's/^\[\(.*\)\]\.[a-z_]* *\([0-9]*\)$/\1 \2/p' | awk '{n[$1]+=$2} END{for(p in n) print p, n[p]}' | jq -Rn '[inputs | split(" ") | {path:.[0], n:(.[1]|tonumber)}]')
  BT=$(echo "$BT" | jq -c --arg n "$(basename "$mp")" --argjson e "${errs:-[]}" --argjson p "$POOLS" --arg m "$mp" '. + [{name:$n,errors:$e,profile:(first($p[]|select(.mount==$m).data_profile) // ""),missing:(first($p[]|select(.mount==$m).missing) // 0)}]')
done < <(findmnt -rn -o TARGET -t btrfs | grep -E '^/mnt/[^/]+$')
PJ=$(jq -c . "${MRB_POOLS_JSON:-/boot/config/pools.json}" 2>/dev/null); [ -n "$PJ" ] || PJ='[]'
FREE='{}'
while read -r n; do
  [ -n "$n" ] && findmnt -n "/mnt/$n" >/dev/null 2>&1 || continue
  used=$(df -P "/mnt/$n" 2>/dev/null | awk 'NR==2{sub("%","",$5); print $5}')
  [[ "$used" =~ ^[0-9]+$ ]] && FREE=$(echo "$FREE" | jq -c --arg n "$n" --argjson f "$((100 - used))" '.[$n]=$f')
done < <({ echo "$PJ" | jq -r '.[]?.name // empty'; echo "$BT" | jq -r '.[].name'; } | sort -u)
EACH=$(lsblk -J -b -o NAME,TYPE,TRAN,ROTA,SIZE,MODEL,SERIAL,UUID 2>/dev/null | jq -c --argjson smart "$DISKS" --argjson pools "$PJ" --argjson bt "$BT" --argjson free "$FREE" -f "$HERE/mrb-disks.jq")
[ -n "$EACH" ] || EACH='{"all":[],"groups":[]}'
# "checked" is when the disks were last asked how they are, which the live look does not do
status_set '.readiness.disks={checked:(if $live=="1" then .readiness.disks.checked else $t end),smart:$d,pools:$p,all:$e.all,groups:$e.groups}' --arg t "$(date -Is)" --arg live "$([ "$MODE" = live ] && echo 1)" --argjson d "$DISKS" --argjson p "$POOLS" --argjson e "$EACH"
[ -z "$QUICK" ] && log "disks checked: $(echo "$DISKS" | jq -c 'map(select(.ok|not))|length') with problems of $(echo "$DISKS" | jq length); pools: $(echo "$POOLS" | jq -c 'map(.mount+" "+.data_profile)|join(", ")')"
