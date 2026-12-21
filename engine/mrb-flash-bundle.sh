#!/bin/bash
# mrb-flash-bundle.sh - encrypted archive of the whole boot flash (/boot) put into the "<flash_bundle.dir>" folder of
# every OFF-SITE destination. It is the "image" a new boot flash is built from: it holds all settings, the cloud login,
# the restic binary, the password file, plugins and these scripts.
# Encrypted with the repository password (AES-256-CBC, PBKDF2). Decrypt on any PC with:
#   openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -pass pass:'<password>' -in FILE.enc | tar -xz
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init flash
mrb_job flash-bundle "Boot flash bundle"
cfg_true .flash_bundle.enabled || { log "flash bundle disabled in settings"; exit 0; }
mrb_restic_prep >/dev/null 2>&1 || { log "FAILED: backup settings incomplete"; exit 1; }
OFF=(); for k in "${!D_ID[@]}"; do [ "${D_ROLE[$k]}" = offsite ] && OFF+=("$k"); done
[ ${#OFF[@]} -gt 0 ] || { log "flash bundle needs an off-site destination"; exit 0; }
exec 9>/tmp/mrb-flash-bundle.lock; flock -n 9 || { log "bundle job already running"; exit 0; }
PW=$(cfg .password_file); [ -s "$PW" ] || { log "FAILED: password file missing"; mrb_alert flash_bundle "Flash bundle failed: password file missing"; exit 1; }
SUB=$(cfg .flash_bundle.dir); KEEP=$(cfg .flash_bundle.keep)
TMP=$(cfg .cache_dir); [ -z "$TMP" ] && TMP=/tmp/mos-restic-backup/cache; TMP=$TMP/bundle-tmp; mkdir -p "$TMP"; chmod 700 "$TMP"; mrb_atexit 'rm -rf "$TMP"'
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
mkdir -p "$TMP/up"; cp "$TMP/$NAME" "$TMP/$NAME.sha256" "$TMP/up/"
ALLOK=1
for k in "${OFF[@]}"; do
  dest_put "$k" "$TMP/up" "$SUB" >>"$MRB_LOG" 2>&1
  [ "$(dest_size "$k" "$SUB" "$NAME")" = "$SIZE" ] || { log "FAILED: upload to ${D_NAME[$k]} (size mismatch)"; mrb_alert flash_bundle "Flash bundle upload to ${D_NAME[$k]} failed"; ALLOK=0; continue; }
  # keep the newest $KEEP
  dest_list "$k" "$SUB" | grep -E '\.enc$' | sort -r | tail -n +$((KEEP+1)) | while read -r old; do
    dest_delete "$k" "$SUB" "$old"; dest_delete "$k" "$SUB" "$old.sha256"; log "pruned $old on ${D_NAME[$k]}"
  done
  log "bundle stored on ${D_NAME[$k]}"
done
[ $ALLOK = 1 ] || exit 1
status_set ".flash.bundle={\"result\":\"ok\",\"finished\":\"$(date -Is)\",\"name\":\"$NAME\",\"bytes\":$SIZE}"; mrb_alert_clear flash_bundle
log "bundle uploaded: $NAME ($((SIZE/1048576)) MiB)"
