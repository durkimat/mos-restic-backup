#!/bin/bash
# mrb-readiness.sh - facts about the disks that the Status page's "Recovery readiness" list needs:
# SMART health of every internal disk and whether each btrfs pool still has all its disks and its redundancy.
# Writes status.json .readiness.disks. (Scrub results and error counters are read by the snapshot job already.)
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init readiness
SMART=${MRB_SMARTCTL:-smartctl}
DISKS='[]'
while read -r name tran; do
  [ "$tran" = usb ] && continue                    # the boot flashes have no SMART data
  dev=/dev/$name; out=$("$SMART" -H -A -i "$dev" 2>/dev/null) || true
  [ -n "$out" ] || continue
  model=$(echo "$out" | sed -n 's/^\(Device Model\|Model Number\|Product\): *//p' | head -1)
  health=$(echo "$out" | sed -n 's/^SMART overall-health self-assessment test result: *//p;s/^SMART Health Status: *//p' | head -1)
  [ -n "$health" ] || continue
  ok=true; why=""
  case "$health" in PASSED|OK) ;; *) ok=false; why="the disk reports itself as $health" ;; esac
  for a in 5 187 197 198; do v=$(echo "$out" | awk -v a=$a '$1==a{print $NF}' | head -1); [ -n "$v" ] && [ "$v" != 0 ] && { ok=false; why="${why:+$why; }SMART attribute $a is $v"; }; done
  cw=$(echo "$out" | sed -n 's/^Critical Warning: *0x\(.*\)/\1/p' | head -1); [ -n "$cw" ] && [ "$cw" != 00 ] && { ok=false; why="${why:+$why; }the SSD raised a critical warning"; }
  used=$(echo "$out" | sed -n 's/^Percentage Used: *\([0-9]*\)%.*/\1/p' | head -1)
  temp=$(echo "$out" | sed -n 's/^Temperature: *\([0-9]*\) Celsius.*/\1/p;s/^194 .* \([0-9]\+\)\( (.*\)\?$/\1/p' | head -1)
  DISKS=$(echo "$DISKS" | jq -c --arg d "$dev" --arg m "$model" --argjson ok "$ok" --arg w "$why" --arg u "$used" --arg t "$temp" '. + [{dev:$d,model:$m,ok:$ok,problem:$w,wear_percent:(if $u=="" then null else ($u|tonumber) end),temp_c:(if $t=="" then null else ($t|tonumber) end)}]')
done < <(lsblk -dn -o NAME,TRAN,TYPE 2>/dev/null | awk '$3=="disk"{print $1, $2}')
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
while read -r mp; do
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
status_set '.readiness.disks={checked:$t,smart:$d,pools:$p}' --arg t "$(date -Is)" --argjson d "$DISKS" --argjson p "$POOLS"
log "disks checked: $(echo "$DISKS" | jq -c 'map(select(.ok|not))|length') with problems of $(echo "$DISKS" | jq length); pools: $(echo "$POOLS" | jq -c 'map(.mount+" "+.data_profile)|join(", ")')"
