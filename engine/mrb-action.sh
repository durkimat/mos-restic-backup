#!/bin/bash
# mrb-action.sh - run one action requested by the plugin page. The page writes the action into the settings mailbox as
#   "_action": { "type": "...", ... }   (arguments such as passwords cannot travel on a command line)
# This script removes "_action" from the mailbox first, then performs it and records the outcome in status.json under
# .actions.<type> = { state: running|ok|failed, message, finished }.
#
# Types: set_password {password} | install_restic | create_second_flash {serial, confirm} |
#        remove_second_flash {mode: stop|erase, serial, confirm} |
#        restore {dest, snapshot, includes[], mode: custom|original, target, overwrite, dry_run, confirm, stop_apps} |
#        check {dest, read_percent} | unlock {dest} | refresh_stats {dest}
#        snapshot_create {policy} | snapshot_delete {policy, snapshot} | snapshot_run |
#        snapshot_restore {policy, snapshot, includes[], mode: custom|original, target, overwrite, dry_run, confirm, stop_apps} |
#        snapshot_rollback {policy, snapshot, confirm: ROLLBACK} |
#        update_check | update_run {container} | update_rollback {container, mode: both|image, confirm: ROLLBACK (mode both)}
#        recover_plan {container, source} | recover_app {container, source: local|cloud|auto, confirm: RECOVER}
#        rehearse_app {container}   (a practice restore of one app, started by hand)
#        media_mkdirs | media_retire_legacy   (set-up helpers for the media library)
#        media_ack_deletes                    (clear the big delete warning)
#        media_boot_install | media_boot_remove   (the plugin starts the cloud and the media pool at boot, or stops)
#        media_release_apps                   (let apps paused during a cloud rescue run again)
#        verify_kit {password}   (checks the copy of the password kept off the NAS; never stored)
#        measure_tree {path}
#        subvol_convert {path, policy} | subvol_unconvert {path} | subvol_cleanup {path}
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
# the slow ones are listed under Running jobs, so they can be seen after the page is closed or reloaded
P=; [ "$(arg dry_run)" = true ] && P=" preview"
case "$TYPE" in
restore)           mrb_job restore "Restore$P" ;;
snapshot_restore)  mrb_job snapshot_restore "Restore from an undo point$P" ;;
snapshot_rollback) mrb_job snapshot_rollback "Folder rollback" ;;
recover_app)       mrb_job recover_app "Putting $(arg container) back" ;;
check)             mrb_job check "Backup check" ;;
esac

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
media_ack_deletes)
  [ -n "$DRY" ] && ok "dry run: would clear the big delete warning"
  out=$(bash "$HERE/mrb-media.sh" ack-deletes 2>>"$MRB_LOG" | tail -1)
  case "$out" in OK:*) ok "${out#OK: }" ;; *) fail "the warning could not be cleared" ;; esac
  ;;
media_boot_install|media_boot_remove)
  [ -n "$DRY" ] && ok "dry run: would $([ "$TYPE" = media_boot_install ] && echo let the plugin start the cloud and the media pool at boot || echo take the plugin out of the startup script)"
  out=$(bash "$HERE/mrb-boot.sh" "${TYPE#media_boot_}" 2>>"$MRB_LOG" | tail -1)
  case "$out" in OK:*) bash "$HERE/mrb-apply-schedule.sh" >>"$MRB_LOG" 2>&1; ok "${out#OK: }" ;; *) fail "${out#FAILED: }" ;; esac
  ;;
media_release_apps)
  [ -n "$DRY" ] && ok "dry run: would let the paused apps run again"
  out=$(bash "$HERE/mrb-rescue.sh" release 2>>"$MRB_LOG" | tail -1)
  case "$out" in OK:*) ok "${out#OK: }" ;; *) fail "${out#FAILED: }" ;; esac
  ;;
media_mkdirs|media_retire_legacy)
  [ -n "$DRY" ] && ok "dry run: would $([ "$TYPE" = media_mkdirs ] && echo create the media folders || echo switch off the old media mover)"
  out=$(bash "$HERE/mrb-media.sh" "$([ "$TYPE" = media_mkdirs ] && echo mkdirs || echo retire-legacy)" 2>>"$MRB_LOG" | tail -1)
  bash "$HERE/mrb-media.sh" setup-plan >>"$MRB_LOG" 2>&1
  case "$out" in OK:*) ok "${out#OK: }" ;; *) fail "${out#FAILED: }" ;; esac
  ;;
rehearse_app)
  CN=$(arg container); case "$CN" in ''|*[!A-Za-z0-9_.-]*) fail "bad container name" ;; esac
  [ -n "$DRY" ] && ok "dry run: would restore $CN into a sandbox with no network and start a copy of it"
  out=$(MRB_REHEARSE_NOW=1 bash "$HERE/mrb-recover.sh" rehearse "$CN" 2>>"$MRB_LOG" | tail -1)
  case "$out" in OK:*) ok "${out#OK: }" ;; *) fail "${out#FAILED: }" ;; esac
  ;;
verify_kit)
  TYPED=$(arg password); [ ${#TYPED} -ge 1 ] || fail "type the password from your password manager"
  KF=$(mktemp); chmod 600 "$KF"; mrb_atexit 'rm -f "$KF"'; printf '%s' "$TYPED" > "$KF"
  [ -n "$DRY" ] && ok "dry run: would check the typed password against the backups"
  if bash "$HERE/mrb-kit.sh" verify "$KF" >>"$MRB_LOG" 2>&1; then ok "$(jq -r '.kit.message' "$STATUS_FILE")"; else fail "$(jq -r '.kit.message // "the check could not run (see the log)"' "$STATUS_FILE")"; fi
  ;;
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
restore)
  mrb_restic_prep || fail "backup settings are incomplete (see the log)"
  k=$(dest_find "$(arg dest)"); [ -n "$k" ] || fail "that backup location is not available"
  SNAP=$(arg snapshot); [[ "$SNAP" =~ ^[0-9a-f]{6,64}$|^latest$ ]] || fail "choose a restore point first"
  RMODE=$(arg mode); OW=$(arg overwrite); OW=${OW:-never}
  case "$OW" in always|if-changed|if-newer|never) ;; *) fail "unknown overwrite choice: $OW" ;; esac
  INC=(); while read -r p; do [ -z "$p" ] && continue; case "$p" in /*) INC+=("$p") ;; *) fail "paths must be absolute: $p" ;; esac; done < <(echo "$ACT" | jq -r '.includes[]? // empty')
  case "$RMODE" in
    original) TARGET=/
      [ "$(arg confirm)" = RESTORE ] || fail "to restore over the live files type RESTORE to confirm" ;;
    custom) TARGET=$(arg target); TARGET=${TARGET%/}
      case "$TARGET" in /*) ;; *) fail "choose a folder to restore into" ;; esac
      case "$TARGET" in ""|/|/boot|/boot/*|/proc*|/sys*|/dev*|/bin*|/sbin*|/lib*|/usr*|/etc*|/var*|/root*|/run*) fail "refusing to restore into $TARGET: choose a folder on one of your pools" ;; esac
      PAR=$(dirname "$TARGET"); [ -d "$PAR" ] || fail "the parent folder $PAR does not exist"
      for r in "${D_REPO[@]}"; do case "$TARGET/" in "$r"/*) fail "the target is inside a backup repository" ;; esac; done ;;
    *) fail "unknown restore mode" ;;
  esac
  ARGS=(restore "$SNAP" --target "${TARGET:-/}" --overwrite "$OW" --json)
  for p in "${INC[@]}"; do ARGS+=(--include "$p"); done
  [ ${#INC[@]} -eq 0 ] && [ "$RMODE" = original ] && log "restoring the whole restore point over the live files"
  if [ -n "$DRY" ] || [ "$(arg dry_run)" = true ]; then
    ARGS+=(--dry-run)
    out=$(dest_restic "$k" "${ARGS[@]}" 2>>"$MRB_LOG" | tail -50) ; rc=$?
    sum=$(echo "$out" | grep '"message_type":"summary"' | tail -1)
    n=$(echo "$sum" | jq -r '.total_files // .files_restored // 0'); b=$(echo "$sum" | jq -r '.total_bytes // .bytes_restored // 0')
    ok "dry run: would restore $n items ($((b/1000000)) MB) into ${TARGET:-/} and overwrite: $OW. Nothing was written."
  fi
  # apps that use the files being replaced are stopped during an in-place restore and restarted afterwards
  STOPPED=(); restart_all() { local c; for c in "${STOPPED[@]}"; do docker start "$c" >/dev/null 2>&1 && log "restarted $c"; done; STOPPED=(); }
  mrb_atexit 'restart_all'
  if [ "$RMODE" = original ] && [ "$(arg stop_apps)" != false ]; then
    if [ ${#INC[@]} -eq 0 ]; then mapfile -t INC_SCOPE < <(dest_restic "$k" snapshots --json --no-lock "$SNAP" 2>/dev/null | jq -r '.[0].paths[]?'); else INC_SCOPE=("${INC[@]}"); fi
    for c in $(docker ps --format '{{.Names}}' 2>/dev/null); do
      hit=$(docker inspect "$c" 2>/dev/null | jq -r --argjson sc "$(printf '%s\n' "${INC_SCOPE[@]}" | jq -R . | jq -s .)" \
        '.[0].Mounts[]?|select(.Type=="bind")|.Source as $b|select([$sc[] as $p|($p==$b or ($p|startswith($b+"/")) or ($b|startswith($p+"/")))]|any)|.Source' | head -1)
      [ -n "$hit" ] && docker stop -t 60 "$c" >/dev/null 2>&1 && { STOPPED+=("$c"); log "stopped $c (uses $hit)"; }
    done
  fi
  log "restoring $SNAP from ${D_NAME[$k]} into ${TARGET:-/} (overwrite: $OW${INC[*]:+, only: ${INC[*]}})"
  state running "restoring..."
  ARGS+=(--verify)
  out=$(dest_restic "$k" "${ARGS[@]}" 2>>"$MRB_LOG" | tail -50); rc=$?
  sum=$(echo "$out" | grep '"message_type":"summary"' | tail -1)
  n=$(echo "$sum" | jq -r '.files_restored // .total_files // 0'); b=$(echo "$sum" | jq -r '.bytes_restored // .total_bytes // 0')
  [ $rc -eq 0 ] || fail "restic could not finish the restore (exit $rc, see the log). Some files may have been restored."
  status_set ".last_restore={\"snapshot\":\"$SNAP\",\"target\":\"${TARGET:-/}\",\"files\":${n:-0},\"finished\":\"$(date -Is)\"}"
  ok "restored $n items ($((b/1000000)) MB) into ${TARGET:-/}, and verified them against the backup${STOPPED:+; apps restarted}"
  ;;
check)
  mrb_restic_prep || fail "backup settings are incomplete (see the log)"
  k=$(dest_find "$(arg dest)"); [ -n "$k" ] || fail "that backup location is not available"
  PCT=$(arg read_percent); PCT=${PCT:-0}; [[ "$PCT" =~ ^[0-9]+$ ]] && [ "$PCT" -le 100 ] || fail "read_percent must be 0 to 100"
  CK=(check); [ "$PCT" -gt 0 ] && CK+=("--read-data-subset=${PCT}%")
  [ -n "$DRY" ] && ok "dry run: would check ${D_NAME[$k]} (read ${PCT}% of the data)"
  state running "checking ${D_NAME[$k]}..."
  if dest_restic "$k" "${CK[@]}" >>"$MRB_LOG" 2>&1; then
    status_set ".backup.destinations[\"${D_ID[$k]}\"].check={\"result\":\"ok\",\"read_percent\":$PCT,\"finished\":\"$(date -Is)\"}"; mrb_alert_clear "check_${D_ID[$k]}"
    ok "${D_NAME[$k]} is healthy (read $PCT% of the data)"
  else
    status_set ".backup.destinations[\"${D_ID[$k]}\"].check={\"result\":\"failed\",\"read_percent\":$PCT,\"finished\":\"$(date -Is)\"}"; mrb_alert "check_${D_ID[$k]}" "Integrity check FAILED for ${D_NAME[$k]}"
    fail "the check found problems in ${D_NAME[$k]} (see the log)"
  fi ;;
unlock)
  mrb_restic_prep || fail "backup settings are incomplete (see the log)"
  k=$(dest_find "$(arg dest)"); [ -n "$k" ] || fail "that backup location is not available"
  [ -n "$DRY" ] && ok "dry run: would remove stale locks on ${D_NAME[$k]}"
  dest_restic "$k" unlock >>"$MRB_LOG" 2>&1 || fail "could not unlock ${D_NAME[$k]} (see the log)"
  ok "stale locks removed on ${D_NAME[$k]} (a running backup keeps its own lock)" ;;
refresh_stats)
  mrb_restic_prep || fail "backup settings are incomplete (see the log)"
  k=$(dest_find "$(arg dest)"); [ -n "$k" ] || fail "that backup location is not available"
  record_stats "$k" || fail "could not read ${D_NAME[$k]}"
  ok "size and snapshot count of ${D_NAME[$k]} refreshed" ;;
update_check|update_run|update_rollback)
  . "$HERE/mrb-snap.sh"
  sub() { local out; out=$("$@" 2>>"$MRB_LOG" | tail -1); case "$out" in OK:*) ok "${out#OK: }" ;; FAILED:*) fail "${out#FAILED: }" ;; *) fail "unexpected result: ${out:-nothing}" ;; esac; }
  CN=$(arg container); case "$CN" in *[!A-Za-z0-9_.-]*) fail "bad container name" ;; esac
  case "$TYPE" in
  update_check) [ -n "$DRY" ] && ok "dry run: would look for newer images"; sub bash "$HERE/mrb-updates.sh" check ;;
  update_run)   [ -n "$DRY" ] && ok "dry run: would update $CN"; sub bash "$HERE/mrb-updates.sh" update "$CN" ;;
  update_rollback)
    RM=$(arg mode); [ "$RM" = both ] && [ "$(arg confirm)" != ROLLBACK ] && fail "to put the data back as well type ROLLBACK to confirm"
    [ -n "$DRY" ] && ok "dry run: would roll $CN back ($RM)"; sub bash "$HERE/mrb-updates.sh" rollback "$CN" "$RM" ;;
  esac ;;
recover_plan|recover_app)
  . "$HERE/mrb-snap.sh"
  CN=$(arg container); case "$CN" in ''|*[!A-Za-z0-9_.-]*) fail "bad container name" ;; esac
  SRCW=$(arg source); case "$SRCW" in ''|local|cloud|auto) ;; *) fail "the source must be local, cloud or auto" ;; esac
  if [ "$TYPE" = recover_app ]; then [ "$(arg confirm)" = RECOVER ] || fail "to put the app's data back from the backup type RECOVER to confirm"; fi
  [ -n "$DRY" ] && ok "dry run: would $([ "$TYPE" = recover_plan ] && echo plan || echo run) the recovery of $CN"
  out=$(bash "$HERE/mrb-recover.sh" app "$CN" --source "${SRCW:-auto}" $([ "$TYPE" = recover_plan ] && echo --plan) 2>>"$MRB_LOG" | tail -1)
  case "$out" in OK:*) ok "${out#OK: }" ;; *) fail "${out#FAILED: }" ;; esac ;;
measure_tree)
  ok_path=0; for r in ${MRB_TREE_ALLOW:-/mnt /boot /var/lib/docker}; do case "$(arg path)" in "$r"|"$r"/*) ok_path=1 ;; esac; done
  [ $ok_path = 1 ] || fail "that folder cannot be measured"
  [ -n "$DRY" ] && ok "dry run: would measure the folders in $(arg path)"
  out=$(bash "$HERE/mrb-tree.sh" measure "$(arg path)" 2>>"$MRB_LOG" | tail -1)
  case "$out" in OK:*) ok "${out#OK: }" ;; *) fail "${out#FAILED: }" ;; esac ;;
snapshot_create|snapshot_delete|snapshot_run|snapshot_restore|snapshot_rollback|subvol_convert|subvol_unconvert|subvol_cleanup)
  . "$HERE/mrb-snap.sh"
  # run an engine script whose last output line is "OK: ..." or "FAILED: ..." and report it
  sub() { local out; out=$("$@" 2>>"$MRB_LOG" | tail -1); case "$out" in OK:*) ok "${out#OK: }" ;; FAILED:*) fail "${out#FAILED: }" ;; *) fail "unexpected result: ${out:-nothing}" ;; esac; }
  POLICY=$(arg policy); SNAPN=$(arg snapshot)
  case "$TYPE" in
  snapshot_create)   [ -n "$DRY" ] && ok "dry run: would take a snapshot"; sub bash "$HERE/mrb-snapshots.sh" create "$POLICY" manual ;;
  snapshot_delete)   [ -n "$DRY" ] && ok "dry run: would delete $SNAPN"; sub bash "$HERE/mrb-snapshots.sh" delete "$POLICY" "$SNAPN" ;;
  snapshot_run)      [ -n "$DRY" ] && ok "dry run: would run the snapshot job"; bash "$HERE/mrb-snapshots.sh" run >>"$MRB_LOG" 2>&1 && ok "snapshots are up to date" || fail "the snapshot job reported a problem (see the log)" ;;
  snapshot_restore)
    PJ=$(jq -c --arg id "$POLICY" '(.snapshots.policies // [])[] | select(.id==$id)' "$MRB_CFG"); [ -n "$PJ" ] || fail "unknown snapshot policy"
    RMODE=$(arg mode); log "snapshot_restore request: mode='$RMODE' target='$(arg target)' overwrite='$(arg overwrite)' dry_run='$(arg dry_run)' includes=$(echo "$ACT" | jq -c '.includes // []')"
    case "$RMODE" in custom|original) ;; *) fail "the page did not say where the files should go (mode '$RMODE'): choose 'Into a separate folder' or 'Back where they were'" ;; esac
    DRYR=0; { [ -n "$DRY" ] || [ "$(arg dry_run)" = true ]; } && DRYR=1
    if [ "$RMODE" = original ] && [ "$DRYR" = 0 ]; then
      [ "$(arg confirm)" = RESTORE ] || fail "to restore over the live files type RESTORE to confirm"
      if [ "$(arg stop_apps)" != false ]; then mrb_atexit 'restart_apps'; stop_apps_using "$(echo "$PJ" | jq -r .path)"; fi
    fi
    mapfile -t INC < <(echo "$ACT" | jq -r '.includes[]? // empty')
    sub bash "$HERE/mrb-snapshots.sh" restore "$POLICY" "$SNAPN" "$RMODE" "$(arg target)" "$(arg overwrite)" "$DRYR" -- "${INC[@]}" ;;
  snapshot_rollback)
    [ "$(arg confirm)" = ROLLBACK ] || fail "to roll the whole folder back type ROLLBACK to confirm"
    [ -n "$DRY" ] && ok "dry run: would replace the folder with snapshot $SNAPN (the current state is kept)"
    sub bash "$HERE/mrb-snapshots.sh" rollback "$POLICY" "$SNAPN" ;;
  subvol_convert)    [ -n "$DRY" ] && ok "dry run: would convert $(arg path)"; sub bash "$HERE/mrb-subvol.sh" convert "$(arg path)" $([ "$(arg policy)" = true ] && echo --policy) ;;
  subvol_unconvert)  [ -n "$DRY" ] && ok "dry run: would convert $(arg path) back to a plain folder"; sub bash "$HERE/mrb-subvol.sh" unconvert "$(arg path)" ;;
  subvol_cleanup)    [ -n "$DRY" ] && ok "dry run: would delete $(arg path)"; sub bash "$HERE/mrb-subvol.sh" cleanup "$(arg path)" ;;
  esac ;;
*) fail "unknown action: $TYPE" ;;
esac
