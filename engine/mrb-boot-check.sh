#!/bin/bash
# mrb-boot-check.sh - run at boot: records which flash MOS started from and alerts when it is
# not the main flash (the second-flash label is in settings: second_flash.label).
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init flash
[ "${1:-}" = "--now" ] || sleep 60
SRC=$(findmnt -n -o SOURCE /boot); LBL=$(blkid -s LABEL -o value "$SRC" 2>/dev/null)
SER=$(udevadm info -q property -n "/dev/$(lsblk -no PKNAME "$SRC" | head -1)" 2>/dev/null | sed -n 's/^ID_SERIAL_SHORT=//p')
BAK=$(cfg .second_flash.label)
if cfg_true .second_flash.enabled && [ "$LBL" = "$BAK" ]; then BACKUP_BOOT=true; else BACKUP_BOOT=false; fi
status_set ".flash.boot={\"device\":\"$SRC\",\"label\":\"${LBL:-?}\",\"serial\":\"${SER:-?}\",\"checked\":\"$(date -Is)\",\"running_from_backup\":$BACKUP_BOOT}"
TESTING=false; [ "$BACKUP_BOOT" = true ] && [ "$(jq -r '.phase // empty' "$(dirname "$MRB_SETTINGS")/boot-test.json" 2>/dev/null)" = armed ] && TESTING=true
if [ "$TESTING" = true ]; then
  log "booted from the spare flash ($LBL) for the boot test"
elif [ "$BACKUP_BOOT" = true ]; then
  log "booted from the BACKUP flash ($LBL, serial $SER)"
  mrb_alert boot_device "MOS booted from the backup flash '$LBL' (serial ${SER:-?}), not the main flash. Check the main boot flash and the BIOS boot order. Settings are as of the last nightly sync."
else
  log "booted from $SRC label=${LBL:-?} serial=${SER:-?}"; mrb_alert_clear boot_device
fi
# carries a boot test of the spare flash forward (does nothing when none is in progress)
bash "$HERE/mrb-boot-test.sh" arrived
