#!/bin/bash
# mrb-boot.sh - start the cloud and the media pool at boot, from the plugin's block in mounted.sh.
#   install   record the running rclone command and add the plugin's block to mounted.sh (the user's own lines stay,
#             below it); safe to repeat
#   remove    take the block out again, and the file if nothing else is left in it
#   start     (from mounted.sh, before Docker) pool up with the local disks, then the cloud. When the cloud cannot be
#             reached within media.boot_wait seconds, boot carries on and the rescue job keeps trying every minute
#   prepare   (from the plugin's mos_start, before the disks) make the cloud folder, so MOS can mount the pool itself
# A non-zero exit from "start" means nothing was done.
# Overrides for tests: MRB_BOOT_SCRIPT, MRB_MOUNT_VPOOLS, MRB_VPOOLS_JSON, and those of mrb-rescue.sh.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init media-boot
CMD=${1:-}
. "$HERE/mrb-mounts.sh" || exit 1
VPOOLS=${MRB_VPOOLS_JSON:-/boot/config/vpools.json}
MOUNT_VPOOLS=${MRB_MOUNT_VPOOLS:-/usr/local/bin/mos-mount_vpools}

say() { log "$*"; echo "[mos-restic-backup] $*"; }
pool_json() { jq -c --arg n "${POOL##*/}" '.[] | select(.name==$n)' "$VPOOLS" 2>/dev/null; }
arg_of() {   # arg_of <flag>: its value in the recorded command
  local argv=() i
  mapfile -d '' -t argv < "$BDIR/rclone.cmd"
  for ((i = 0; i < ${#argv[@]}; i++)); do
    [ "${argv[i]}" = "$1" ] && { echo "${argv[i+1]}"; return; }
    [[ ${argv[i]} == "$1"=* ]] && { echo "${argv[i]#*=}"; return; }
  done
}

BEGIN='# >>> mos-restic-backup boot >>>'; END='# <<< mos-restic-backup boot <<<'
block() {
  cat <<END_BLOCK
$BEGIN
# Written by the MOS Restic Backup plugin, which starts the cloud and the media pool at boot.
# Lines of your own can go below the closing line; "Remove" on the Media page takes this block out again.
if [ -f "$HERE/mrb-boot.sh" ]; then bash "$HERE/mrb-boot.sh" start; fi
$END
END_BLOCK
}

case $CMD in
install)
  [ -n "$MOUNT" ] && [ -n "$POOL" ] || { echo "FAILED: set the cloud folder and the media pool first"; exit 1; }
  [ -n "$(pool_json)" ] || { echo "FAILED: ${POOL##*/} is not a pool MOS knows about"; exit 1; }
  probe || { echo "FAILED: the cloud must be connected, so its command can be recorded"; exit 1; }
  remember; keep_command && [ -s "$BDIR/rclone.cmd" ] || { echo "FAILED: could not record how rclone was started"; exit 1; }
  if ! boot_managed; then
    mkdir -p "$(dirname "$BOOT_SCRIPT")"
    { if [ -f "$BOOT_SCRIPT" ] && head -1 "$BOOT_SCRIPT" | grep -q '^#!'; then head -1 "$BOOT_SCRIPT"; block; tail -n +2 "$BOOT_SCRIPT"
      else echo '#!/bin/sh'; block; if [ -f "$BOOT_SCRIPT" ]; then cat "$BOOT_SCRIPT"; fi; fi; } > "$BOOT_SCRIPT.tmp" || { echo "FAILED: could not write $BOOT_SCRIPT"; exit 1; }
    chmod --reference="$BOOT_SCRIPT" "$BOOT_SCRIPT.tmp" 2>/dev/null || chmod 755 "$BOOT_SCRIPT.tmp"
    mv "$BOOT_SCRIPT.tmp" "$BOOT_SCRIPT" || { echo "FAILED: could not write $BOOT_SCRIPT"; exit 1; }
    say "the plugin now starts the cloud and the media pool at boot"
  fi
  publish_boot; echo "OK: the plugin now starts the cloud and the media pool at boot" ;;
remove)
  boot_managed || { echo "OK: the plugin was not starting anything at boot"; publish_boot; exit 0; }
  awk -v b="$BEGIN" -v e="$END" '$0==b{skip=1} !skip{print} $0==e{skip=0}' "$BOOT_SCRIPT" > "$BOOT_SCRIPT.tmp" || { echo "FAILED: could not edit $BOOT_SCRIPT"; exit 1; }
  if grep -q -v -e '^#!' -e '^[[:space:]]*$' "$BOOT_SCRIPT.tmp"; then chmod --reference="$BOOT_SCRIPT" "$BOOT_SCRIPT.tmp" 2>/dev/null; mv "$BOOT_SCRIPT.tmp" "$BOOT_SCRIPT"; else rm -f "$BOOT_SCRIPT.tmp" "$BOOT_SCRIPT"; fi \
    || { echo "FAILED: could not edit $BOOT_SCRIPT"; exit 1; }
  say "the plugin no longer starts anything at boot"; publish_boot; echo "OK: the plugin no longer starts anything at boot" ;;
prepare)
  boot_managed && [ -n "$MOUNT" ] && mkdir -p "$MOUNT"
  exit 0 ;;
start)
  cfg_true .enabled && cfg_true .media.enabled && [ -n "$MOUNT" ] && [ -n "$POOL" ] && [ -s "$BDIR/rclone.cmd" ] || { say "startup is not set up here"; exit 3; }
  T0=$(date +%s); WAIT=$(cfg .media.boot_wait); WAIT=${WAIT:-60}
  exec 9>"$RDIR/lock"; flock -w 30 9 || { say "the rescue job is busy"; exit 3; }
  rm -f "$ST"; cp "$BDIR/rclone.cmd" "$RDIR/rclone.cmd"; [ -f "$BDIR/rclone.env" ] && cp "$BDIR/rclone.env" "$RDIR/rclone.env"

  # 1. the disks behind the pool (and rclone's cache) must be there before anything writes under them
  dirs=$({ pool_json | jq -r '.paths[]'; arg_of --cache-dir; } | while read -r d; do is_cloud "$d" || echo "$d"; done)
  for d in $dirs; do
    disk=$(echo "$d" | cut -d/ -f1-3)
    [[ $disk == /mnt/?* ]] || continue
    while ! mountpoint -q "$disk" && [ $(( $(date +%s) - T0 )) -lt "$WAIT" ]; do say "waiting for $disk"; sleep 2; done
    mountpoint -q "$disk" || { say "$disk is not mounted: leaving the cloud and the pool alone"; mrb_alert media_rescue "At startup $disk was not mounted, so the media pool was not started."; exit 0; }
  done
  mkdir -p "$MOUNT"
  c=$(arg_of --cache-dir); [ -n "$c" ] && mkdir -p "$c"
  l=$(arg_of --log-file); [ -n "$l" ] && mkdir -p "$(dirname "$l")"

  # 2. the pool, with MOS's own command so it shows in MOS
  mounted "$POOL" || { say "starting the media pool"; "$MOUNT_VPOOLS" "${POOL##*/}" 9>&-; }
  if mounted "$POOL"; then
    while IFS='=' read -r k v; do   # settings MOS saves but does not apply; some cannot change on a running pool
      [ -n "$k" ] && bounded 10 setfattr -n "user.mergerfs.$k" -v "$v" "$POOL/.mergerfs" >/dev/null 2>&1 || true
    done < <(pool_json | jq -r '.config.global_options[]?')
  else say "the media pool did not start"
  fi

  # 3. the cloud: local files are usable at once, the cloud joins when it answers
  probe || drop_cloud
  say "connecting the cloud"
  SECONDS=0
  while ! probe; do
    [ $SECONDS -lt "$WAIT" ] || break
    if [ -z "$(rclone_pids)" ]; then
      mounted "$MOUNT" && { bounded 20 fusermount -uz "$MOUNT" >/dev/null 2>&1 || true; }
      launch_rclone
    fi
    sleep 3
  done
  took=$(( $(date +%s) - T0 ))
  if probe && add_cloud; then
    rm -f "$ST"; mrb_alert_clear media_rescue
    say "cloud and media pool ready after ${took}s"; state=ok
  else
    st_set '.boot=true|.down=($n|tonumber)|.since=$t|.last_restart=($n|tonumber)' --arg n "$(date +%s)" --arg t "$(date -Is)"
    say "the cloud did not answer within ${WAIT}s: carrying on, trying again every minute"
    mrb_alert media_rescue "The cloud did not connect at startup. Local files work; trying again every minute."; state=waiting
  fi
  status_set '.media.boot=((.media.boot // {}) + {last:{at:$t,seconds:($s|tonumber),state:$st}})' --arg t "$(date -Is)" --arg s "$took" --arg st "$state"
  publish_boot
  exit 0 ;;
*) echo "usage: $0 install|remove|start|prepare" >&2; exit 2 ;;
esac
