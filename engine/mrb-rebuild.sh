#!/bin/bash
# mrb-rebuild.sh plan - READ-ONLY. What a rebuild needs from a person today: which storage pools the NAS knows about
# but cannot find, which empty disks are available to rebuild them with, and the exact steps. Everything after the
# pools exist (restoring the apps and their data, starting them) is automatic: see mrb-auto-restore.sh.
# Writes status .rebuild.plan. Never changes a disk.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init recover
mrb_job rebuild-plan "Rebuild plan"
[ "${1:-plan}" = plan ] || { echo "usage: $0 plan" >&2; exit 1; }
CONFDIR=$(dirname "$MRB_SETTINGS")
POOLS=${MRB_POOLS_JSON:-/boot/config/pools.json}
LAYOUT=${MRB_LAYOUT_JSON:-$CONFDIR/layout.json}
MNTROOT=${MRB_MNT_ROOT:-/mnt}
BOOTSRC=$(findmnt -n -o SOURCE /boot 2>/dev/null | sed 's/[0-9]*$//')

# 1. the pools MOS has on record, and whether each one is there
pools='[]'
if [ -s "$POOLS" ]; then
  while IFS=$'\t' read -r name type raid ndev; do
    [ -n "$name" ] || continue
    present=false; findmnt -n "$MNTROOT/$name" >/dev/null 2>&1 && present=true
    need=$(jq -r --arg n "$name" '[.pools[]? | select(.name==$n) | .devices[]?.size_bytes] | min // empty' "$LAYOUT" 2>/dev/null)
    pools=$(echo "$pools" | jq -c --arg n "$name" --arg t "$type" --arg r "$raid" --argjson d "$ndev" --argjson p "$present" --arg z "${need:-}" '. + [{name:$n,type:$t,raid_level:$r,devices:$d,present:$p,min_disk_bytes:(if $z=="" then null else ($z|tonumber) end)}]')
  done < <(jq -r '.[] | [.name, .type, (.config.raid_level // ""), (.data_devices|length)] | @tsv' "$POOLS")
fi
# 2. empty disks: not removable, no partitions, no file system signature, not the boot flash
blank='[]'
for name in $(lsblk -dn -o NAME -e "${MRB_LSBLK_EXCLUDE:-7,11}" 2>/dev/null); do
  dev=/dev/$name
  [ "$dev" = "$BOOTSRC" ] && continue
  [ "$(lsblk -dn -o TRAN "$dev" 2>/dev/null | tr -d ' ')" = usb ] && continue
  [ "$(lsblk -n -o NAME "$dev" 2>/dev/null | wc -l)" -le 1 ] || continue          # has partitions
  [ -z "$(wipefs -n "$dev" 2>/dev/null | tail -n +2)" ] || continue               # has a file system or other signature
  blank=$(echo "$blank" | jq -c --arg d "$dev" --argjson s "$(lsblk -dnb -o SIZE "$dev" | head -1)" --arg m "$(lsblk -dn -o MODEL "$dev" | sed 's/ *$//')" --arg z "$(lsblk -dn -o SERIAL "$dev" | tr -d ' ')" '. + [{dev:$d,size_bytes:$s,model:$m,serial:$z}]')
done
# 3. the steps
missing=$(echo "$pools" | jq '[.[]|select(.present|not)]')
steps='[]'; add() { steps=$(echo "$steps" | jq -c --arg s "$1" '. + [$s]'); }
if [ "$(echo "$missing" | jq length)" -eq 0 ]; then
  add "Every storage pool MOS knows about is present. Nothing is needed from you."
else
  while read -r row; do
    n=$(echo "$row" | jq -r .name); c=$(echo "$row" | jq -r .devices); r=$(echo "$row" | jq -r '.raid_level // ""'); t=$(echo "$row" | jq -r .type); z=$(echo "$row" | jq -r '.min_disk_bytes // 0')
    ok=$(echo "$blank" | jq --argjson z "$z" '[.[] | select(.size_bytes >= $z)] | length')
    if [ "$ok" -ge "$c" ]; then add "Create the pool \"$n\" in the MOS web page (Storage, add pool): $t$([ -n "$r" ] && echo ", $r") with $c empty disk(s) of at least $((z/1000000000)) GB. $ok suitable empty disk(s) are plugged in."
    else add "Pool \"$n\" is missing and needs $c empty disk(s) of at least $((z/1000000000)) GB; only $ok suitable one(s) are plugged in. Fit the replacement disk(s) first."; fi
  done < <(echo "$missing" | jq -c '.[]')
  add "Then do nothing: with the restore flag set, the NAS waits for the pools, restores the apps and their data from the backup and starts them (mrb-auto-restore.sh)."
fi
status_set '.rebuild.plan={at:$t,pools:$p,blank_disks:$b,missing:($p|map(select(.present|not)|.name)),steps:$s}' --arg t "$(date -Is)" --argjson p "$pools" --argjson b "$blank" --argjson s "$steps"
log "rebuild plan: $(echo "$missing" | jq -r 'map(.name)|join(", ")|if .=="" then "nothing missing" else "missing: "+. end'); $(echo "$blank" | jq length) empty disk(s)"
