#!/bin/bash
# mrb-flash-sync.sh - keep the second internal boot flash identical to the live /boot.
# The second flash is made once with MOS's own installer (backup label). A plain copy of /boot
# would lose its boot label, so grub.cfg is rebuilt from the live one with the label substituted.
# Usage: mrb-flash-sync.sh [--dry-run]
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init flash
mrb_job flash-sync "Boot flash sync"
cfg_true .second_flash.enabled || { log "second flash disabled in settings"; exit 0; }
LABEL=$(cfg .second_flash.label); SERIAL=$(cfg .second_flash.serial)
MNT=/tmp/backup-flash
DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1
exec 9>/tmp/mrb-flash-sync.lock; flock -n 9 || { log "another sync is running"; exit 0; }

PART=$(blkid -L "$LABEL" 2>/dev/null)
if [ -z "$PART" ]; then log "FAILED: no device labelled $LABEL"; status_set '.flash.sync={"result":"missing","finished":"'"$(date -Is)"'"}'; mrb_alert flash_sync "Second boot flash ($LABEL) not found"; exit 1; fi
if [ "$(findmnt -n -o SOURCE /boot)" = "$PART" ]; then
  log "running from the backup flash ($LABEL); flash sync paused"
  status_set '.flash.sync={"result":"paused_running_from_backup","finished":"'"$(date -Is)"'"}'
  mrb_alert flash_sync "Running from the BACKUP boot flash ($LABEL). The main flash failed or was not booted. Flash sync is paused."
  exit 1
fi
DISK="/dev/$(lsblk -no PKNAME "$PART" | head -1)"
SER=$(udevadm info -q property -n "$DISK" 2>/dev/null | sed -n 's/^ID_SERIAL_SHORT=//p')
if [ -n "$SERIAL" ] && [ "$SER" != "$SERIAL" ]; then log "FAILED: $PART serial $SER != expected $SERIAL"; mrb_alert flash_sync "Second boot flash serial mismatch: refusing to write"; exit 1; fi

mkdir -p "$MNT"; OPT=rw; [ $DRY -eq 1 ] && OPT=ro
mount -o "$OPT,noatime" "$PART" "$MNT" || { log "FAILED: cannot mount $PART"; mrb_alert flash_sync "Cannot mount the second boot flash"; exit 1; }
mrb_atexit 'sync; umount "$MNT" 2>/dev/null; rmdir "$MNT" 2>/dev/null'

RS=(rsync -rt --modify-window=2 --delete --itemize-changes
    --exclude=/grub/grub.cfg --exclude=/EFI --exclude=/config/system/mos.chk --exclude='/System Volume Information'
    --filter='P /grub/***')   # keep GRUB files that grub-install created on this flash
[ $DRY -eq 1 ] && RS+=(--dry-run)
OUT=$("${RS[@]}" /boot/ "$MNT"/ 2>&1); rc=$?
if [ $rc -ne 0 ]; then log "FAILED: rsync exit $rc"; echo "$OUT" | tail -5 | tee -a "$MRB_LOG"; mrb_alert flash_sync "Second boot flash sync FAILED (rsync $rc)"; exit 1; fi
CHANGED=$(echo "$OUT" | grep -c '^[<>c]')
log "rsync done: $CHANGED file change(s)$([ $DRY -eq 1 ] && echo ' (dry run)')"

NEW=$(mktemp); mrb_atexit 'rm -f "$NEW"'; cp /boot/grub/grub.cfg "$NEW"
# BOOT_LABEL has to be the last word on the boot line: the early boot code reads the label up to the next "=", so
# "BOOT_LABEL=X panic=60" is read as the label "X panic" and the spare cannot find itself. panic=60 makes a crash restart the NAS.
sed -i -E "/^menuentry \"MOS\"/,/^}/{ /^[[:space:]]*linux[[:space:]]/ { s/[[:space:]]+BOOT_LABEL=[^[:space:]]*//g; /panic=/! s/\$/ panic=60/; s/\$/ BOOT_LABEL=$LABEL/ } }" "$NEW"
grep -q "BOOT_LABEL=$LABEL" "$NEW" || { log "FAILED: could not build grub.cfg with BOOT_LABEL=$LABEL"; mrb_alert flash_sync "Second flash: could not set boot label"; exit 1; }
if ! cmp -s "$NEW" "$MNT/grub/grub.cfg"; then log "grub.cfg: $([ $DRY -eq 1 ] && echo would update || echo updating)"; [ $DRY -eq 0 ] && cp "$NEW" "$MNT/grub/grub.cfg"; fi

fail=0
[ -f "$MNT/EFI/BOOT/BOOTX64.EFI" ] || { log "FAILED: EFI/BOOT/BOOTX64.EFI missing"; fail=1; }
grep -q "BOOT_LABEL=$LABEL" "$MNT/grub/grub.cfg" || { log "FAILED: label missing from grub.cfg"; fail=1; }
for f in rootfs image microcode; do
  [ "$(md5sum "/boot/$f" 2>/dev/null | cut -d' ' -f1)" = "$(md5sum "$MNT/$f" 2>/dev/null | cut -d' ' -f1)" ] || { log "FAILED: $f differs"; fail=1; }
done
if [ $DRY -eq 0 ]; then
  if [ $fail -ne 0 ]; then status_set '.flash.sync={"result":"verify_failed","finished":"'"$(date -Is)"'"}'; mrb_alert flash_sync "Second boot flash verification FAILED"; exit 1; fi
  status_set ".flash.sync={\"result\":\"ok\",\"finished\":\"$(date -Is)\",\"changed\":$CHANGED,\"serial\":\"$SER\",\"label\":\"$LABEL\"}"; mrb_alert_clear flash_sync
fi
log "second flash $LABEL verified ($DISK serial $SER)"
