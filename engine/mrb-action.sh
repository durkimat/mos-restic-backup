#!/bin/bash
# mrb-action.sh - run one action requested by the plugin page. The page writes the action into the settings mailbox as
#   "_action": { "type": "...", ... }   (arguments such as passwords cannot travel on a command line)
# This script removes "_action" from the mailbox first, then performs it and records the outcome in status.json under
# .actions.<type> = { state: running|ok|failed, message, finished }.
#
# Types: set_password {password} | install_restic | create_second_flash {serial, confirm} |
#        remove_second_flash {mode: stop|erase, serial, confirm}
# MRB_ACTION_DRY=1 checks everything and prints what it would do without changing anything.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init actions
MB=${1:-$MRB_MAILBOX}
[ -f "$MB" ] || { echo "no mailbox at $MB" >&2; exit 1; }
ACT=$(jq -c '._action // empty' "$MB")
[ -n "$ACT" ] || { echo "no action requested"; exit 0; }
jq 'del(._action)' "$MB" > "$MB.tmp" && cat "$MB.tmp" > "$MB"; rm -f "$MB.tmp"     # never leave secrets in the mailbox
TYPE=$(echo "$ACT" | jq -r '.type // empty')
arg() { echo "$ACT" | jq -r ".$1 // empty"; }
DRY=${MRB_ACTION_DRY:-}
msg_json() { jq -Rn --arg m "$1" '$m'; }
state() { status_set ".actions[\"$TYPE\"]={\"state\":\"$1\",\"message\":$(msg_json "$2"),\"finished\":\"$(date -Is)\"}"; }
ok()   { log "$TYPE: $1"; state ok "$1"; exit 0; }
fail() { log "$TYPE FAILED: $1"; state failed "$1"; exit 1; }
state running "started"
log "action $TYPE requested${DRY:+ (dry run)}"

# find a USB disk by serial -> DEV; refuse the boot device, mounted disks, and wrong confirmations
find_usb() {
  local ser=$1 conf=$2
  [ -n "$ser" ] || fail "no flash was chosen"
  [ "$conf" = "$ser" ] || fail "the confirmation text does not match the flash serial number"
  DEV=$(lsblk -J -b -o PATH,SERIAL,TRAN,TYPE,SIZE | jq -r --arg s "$ser" '.blockdevices[]|select(.type=="disk" and .tran=="usb" and .serial==$s)|.path' | head -1)
  [ -n "$DEV" ] || fail "no USB disk with serial $ser is connected"
  DEVSIZE=$(lsblk -bdno SIZE "$DEV")
  lsblk -no MOUNTPOINT "$DEV" | grep -q '^/boot$' && fail "$DEV is the current boot flash: refusing"
  [ -z "$(lsblk -no MOUNTPOINT "$DEV" | grep -v '^$')" ] || fail "$DEV has a mounted partition: unmount it first"
  [ "$(findmnt -n -o SOURCE /boot | sed 's/[0-9]*$//')" != "$DEV" ] || fail "$DEV is the boot flash: refusing"
}

case "$TYPE" in
set_password)
  NEW=$(arg password); [ ${#NEW} -ge 12 ] || fail "the password must be at least 12 characters"
  PW=$(cfg .password_file); [ -n "$PW" ] || fail "the password file location is not set"
  mkdir -p "$(dirname "$PW")"
  if [ ! -s "$PW" ]; then
    [ -n "$DRY" ] && ok "dry run: would create the password file"
    ( umask 077; printf '%s' "$NEW" > "$PW" ); chmod 600 "$PW"; ok "password saved"
  fi
  mrb_restic_prep || fail "backup settings are incomplete (see the log)"
  NEWF=$(mktemp); chmod 600 "$NEWF"; mrb_atexit 'rm -f "$NEWF"'; printf '%s' "$NEW" > "$NEWF"
  done_k=(); n=0
  for k in "${!D_ID[@]}"; do
    dest_restic "$k" cat config >/dev/null 2>&1 || { log "repository ${D_NAME[$k]} not found or unreachable: skipped"; continue; }
    n=$((n+1)); [ -n "$DRY" ] && continue
    if dest_restic "$k" key passwd --new-password-file "$NEWF" >>"$MRB_LOG" 2>&1; then done_k+=("$k")
    else
      for r in "${done_k[@]}"; do RESTIC_PASSWORD_FILE=$NEWF dest_restic "$r" key passwd --new-password-file "$PW" >>"$MRB_LOG" 2>&1; done
      fail "could not change the password in ${D_NAME[$k]}; nothing was changed"
    fi
  done
  [ -n "$DRY" ] && ok "dry run: would change the password in $n repositories"
  cat "$NEWF" > "$PW"; chmod 600 "$PW"
  ok "password changed in $n repositories and saved"
  ;;
install_restic)
  BIN=$(cfg .restic_binary); [ -n "$BIN" ] || fail "restic program location is not set"
  VER=$(cfg .restic_version)
  [ -z "$VER" ] && VER=$(curl -s -m20 https://api.github.com/repos/restic/restic/releases/latest | jq -r '.tag_name // empty'); VER=${VER#v}
  [ -n "$VER" ] || fail "could not find the latest restic version (no internet?)"
  [ -n "$DRY" ] && ok "dry run: would install restic $VER to $BIN"
  W=$(mktemp -d); mrb_atexit 'rm -rf "$W"'
  B=https://github.com/restic/restic/releases/download/v$VER
  curl -sSL -m180 -o "$W/r.bz2" "$B/restic_${VER}_linux_amd64.bz2" && curl -sSL -m60 -o "$W/sums" "$B/SHA256SUMS" || fail "download failed"
  want=$(grep "restic_${VER}_linux_amd64.bz2" "$W/sums" | cut -d' ' -f1); got=$(sha256sum "$W/r.bz2" | cut -d' ' -f1)
  [ -n "$want" ] && [ "$want" = "$got" ] || fail "checksum mismatch: the download was not accepted"
  python3 -I -c 'import bz2,shutil,sys; shutil.copyfileobj(bz2.open(sys.argv[1],"rb"), open(sys.argv[2],"wb"))' "$W/r.bz2" "$W/restic" || fail "could not unpack the download"
  chmod +x "$W/restic"; "$W/restic" version >/dev/null 2>&1 || fail "the downloaded program does not run"
  mkdir -p "$(dirname "$BIN")"; cp "$W/restic" "$BIN"
  echo "restic v$VER linux_amd64 sha256(bz2) $got source $B" > "$BIN.version"
  ok "restic $VER installed (checksum verified)"
  ;;
create_second_flash)
  find_usb "$(arg serial)" "$(arg confirm)"
  USED=$(du -sxb /boot 2>/dev/null | cut -f1); NEED=$(( USED * 3 / 2 )); [ $NEED -lt 4294967296 ] && NEED=4294967296
  [ "$DEVSIZE" -ge "$NEED" ] || fail "the flash is too small: $((DEVSIZE/1000000)) MB, need at least $((NEED/1000000)) MB"
  LBL=$(cfg .second_flash.label); LBL=${LBL:-MOS_BACKUP}
  if [ -n "$DRY" ]; then ok "dry run: would erase $DEV and install a bootable copy labelled MOS_BACKUP"; fi
  log "erasing $DEV and installing (this takes several minutes)"
  bash /usr/local/bin/mos-install "$DEV" vfat quiet false api "" true >>"$MRB_LOG" 2>&1 || fail "the MOS installer failed (see the log)"
  settings_update ".second_flash.enabled=true | .second_flash.serial=\"$(arg serial)\" | .second_flash.label=\"MOS_BACKUP\""
  bash "$HERE/mrb-flash-sync.sh" >>"$MRB_LOG" 2>&1 || fail "the flash was created but the first sync/verification failed (see the log)"
  ok "second boot flash created and verified. Set your BIOS to boot the main flash first, with this one as the fallback."
  ;;
remove_second_flash)
  MODE=$(arg mode); SER=$(cfg .second_flash.serial)
  case "$MODE" in
    stop)  [ -n "$DRY" ] && ok "dry run: would stop syncing the second flash"
           settings_update '.second_flash.enabled=false'; bash "$HERE/mrb-apply-schedule.sh" >>"$MRB_LOG" 2>&1; ok "second flash syncing stopped (the flash itself was not touched)" ;;
    erase) [ "$(arg serial)" = "$SER" ] || fail "that is not the configured second flash"
           find_usb "$SER" "$(arg confirm)"
           [ -n "$DRY" ] && ok "dry run: would erase $DEV"
           wipefs -a "$DEV" >>"$MRB_LOG" 2>&1 || fail "could not erase $DEV"
           settings_update '.second_flash.enabled=false | .second_flash.serial=""'; bash "$HERE/mrb-apply-schedule.sh" >>"$MRB_LOG" 2>&1
           ok "second flash erased and removed from the settings" ;;
    *) fail "unknown mode" ;;
  esac ;;
*) fail "unknown action: $TYPE" ;;
esac
