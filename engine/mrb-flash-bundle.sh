#!/bin/bash
# mrb-flash-bundle.sh - encrypted archive of the whole boot flash (/boot) uploaded to the cloud
# folder <dir>/<flash_bundle.dir>/. It is the "image" a new boot flash is built from: it holds all
# settings, the OneDrive login, the restic binary, the password file, plugins and these scripts.
# Encrypted with the restic repository password (AES-256-CBC, PBKDF2). Decrypt on any PC with:
#   openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -pass pass:'<password>' -in FILE.enc | tar -xz
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init flash
cfg_true .flash_bundle.enabled || { log "flash bundle disabled in settings"; exit 0; }
cfg_true .cloud_repo.enabled || { log "flash bundle needs the cloud repository enabled"; exit 0; }
exec 9>/tmp/mrb-flash-bundle.lock; flock -n 9 || { log "bundle job already running"; exit 0; }
PW=$(cfg .password_file); [ -s "$PW" ] || { log "FAILED: password file missing"; mrb_alert flash_bundle "Flash bundle failed: password file missing"; exit 1; }
RB=$(cfg .cloud_repo.rclone_binary); RC=$(cfg .cloud_repo.rclone_config); REM=$(cfg .cloud_repo.remote)
DEST="$REM:$(cfg .cloud_repo.dir)/$(cfg .flash_bundle.dir)"; KEEP=$(cfg .flash_bundle.keep)
TMP=$(cfg .cache_dir)/bundle-tmp; mkdir -p "$TMP"; chmod 700 "$TMP"; mrb_atexit 'rm -rf "$TMP"'
NAME="mos-flash-bundle-$(date +%Y%m%d-%H%M).tar.gz.enc"
log "building $NAME"
tar -C / -czf - --warning=no-file-changed boot 2>/dev/null | openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -salt -pass "file:$PW" -out "$TMP/$NAME"
[ -s "$TMP/$NAME" ] || { log "FAILED: bundle empty"; mrb_alert flash_bundle "Flash bundle build failed"; exit 1; }
# verify it decrypts and lists, and holds the essentials
openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -pass "file:$PW" -in "$TMP/$NAME" 2>/dev/null | tar -tzf - 2>/dev/null > "$TMP/list" || true
for must in boot/config/system.json boot/rootfs boot/grub/grub.cfg; do
  grep -qx "$must" "$TMP/list" || { log "FAILED: $must not found after decrypt"; mrb_alert flash_bundle "Flash bundle verification failed"; exit 1; }
done
SIZE=$(stat -c %s "$TMP/$NAME"); (cd "$TMP" && sha256sum "$NAME" > "$NAME.sha256")
BW=$(cfg .cloud_repo.bandwidth_limit)
"$RB" --config "$RC" copy "$TMP/$NAME" "$DEST" --tpslimit "$(cfg .cloud_repo.transactions_per_second)" ${BW:+--bwlimit $BW} >>"$MRB_LOG" 2>&1 || true
"$RB" --config "$RC" copy "$TMP/$NAME.sha256" "$DEST" --tpslimit 5 >>"$MRB_LOG" 2>&1
REMOTE_SIZE=$("$RB" --config "$RC" lsjson "$DEST" --tpslimit 5 2>/dev/null | jq -r --arg n "$NAME" '.[]|select(.Name==$n)|.Size')
[ "$REMOTE_SIZE" = "$SIZE" ] || { log "FAILED: upload size mismatch ($REMOTE_SIZE vs $SIZE)"; mrb_alert flash_bundle "Flash bundle upload failed"; exit 1; }
# keep the newest $KEEP
"$RB" --config "$RC" lsf "$DEST" --tpslimit 5 2>/dev/null | grep -E '\.enc$' | sort -r | tail -n +$((KEEP+1)) | while read -r old; do
  "$RB" --config "$RC" deletefile "$DEST/$old" --tpslimit 5 >>"$MRB_LOG" 2>&1; "$RB" --config "$RC" deletefile "$DEST/$old.sha256" --tpslimit 5 >>"$MRB_LOG" 2>&1; log "pruned $old"
done
status_set ".flash.bundle={\"result\":\"ok\",\"finished\":\"$(date -Is)\",\"name\":\"$NAME\",\"bytes\":$SIZE}"; mrb_alert_clear flash_bundle
log "bundle uploaded: $NAME ($((SIZE/1048576)) MiB)"
