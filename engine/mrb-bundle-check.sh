#!/bin/bash
# mrb-bundle-check.sh - proves a boot flash can be rebuilt from the off-site flash bundle: downloads the newest bundle,
# checks its checksum, decrypts and unpacks it into a scratch folder, and compares the settings and system files with
# the live /boot. Files that changed on /boot after the bundle was made are not counted as differences.
# Result: status .bundle_check. Alert: bundle_check. Skipped while the library copy or media mover runs (like the rehearsals).
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init flash
mrb_job bundle-check "Boot flash copy check"
BOOT=${MRB_BOOT_DIR:-/boot}
cfg_true .flash_bundle.enabled || { log "bundle check: flash bundle is switched off"; exit 0; }
exec 9>"$LOG_DIR/.bundle-check.lock"; flock -n 9 || { log "bundle check already running"; exit 0; }
if [ -z "${MRB_REHEARSE_NOW:-}" ]; then
  for f in $(cfg_list .rehearsal.defer_while) /tmp/mrb-backup.lock; do
    [ -e "$f" ] || continue; exec 8<"$f"; flock -n 8 || { log "bundle check deferred: $f is held"; status_set '.bundle_check.deferred={"at":$t,"reason":$r}' --arg t "$(date -Is)" --arg r "$(basename "$f") is held"; exit 0; }; exec 8<&-
  done
fi
mrb_restic_prep >/dev/null 2>&1 || { log "bundle check: backup settings incomplete"; exit 1; }
fail() { log "bundle check FAILED: $1"; status_set '.bundle_check={result:"failed",finished:$t,message:$m}' --arg t "$(date -Is)" --arg m "$1"; mrb_alert bundle_check "Flash bundle check failed: $1"; exit 1; }
K=; for k in "${!D_ID[@]}"; do [ "${D_ROLE[$k]}" = offsite ] && { K=$k; break; }; done
[ -n "$K" ] || fail "there is no off-site destination to hold the bundle"
SUB=$(cfg .flash_bundle.dir); SUB=${SUB:-flash}
NAME=$(dest_list "$K" "$SUB" | grep -E '^mos-flash-bundle-[0-9]{8}-[0-9]{4}\.tar\.gz\.enc$' | sort | tail -1)
[ -n "$NAME" ] || fail "no flash bundle is stored in ${D_NAME[$K]}"
d=${NAME#mos-flash-bundle-}; d=${d%.tar.gz.enc}; BEPOCH=$(date -d "${d:0:4}-${d:4:2}-${d:6:2} ${d:9:2}:${d:11:2}" +%s)
AGE=$(( ($(date +%s) - BEPOCH) / 86400 ))
SCR=$(cfg .rehearsal.scratch_dir); SCR=${SCR:-$LOG_DIR/rehearse-tmp}; SCR=$SCR/bundle-check; rm -rf "$SCR"; mkdir -p "$SCR/x"; chmod 700 "$SCR"; mrb_atexit 'rm -rf "$SCR"'
SZ=$(dest_size "$K" "$SUB" "$NAME"); [ "${SZ:-0}" -gt 0 ] || fail "$NAME has no size on ${D_NAME[$K]}"
[ "$(df -B1 --output=avail "$SCR" | tail -1)" -gt $((SZ * 4)) ] || fail "not enough free space to unpack the bundle for the check"
log "bundle check: downloading $NAME ($((SZ/1048576)) MiB) from ${D_NAME[$K]}"
renice -n 19 $$ >/dev/null 2>&1; ionice -c3 -p $$ >/dev/null 2>&1   # stay out of the way of the library copy
dest_get "$K" "$SUB" "$NAME" "$SCR" >>"$MRB_LOG" 2>&1
dest_get "$K" "$SUB" "$NAME.sha256" "$SCR" >>"$MRB_LOG" 2>&1
[ "$(stat -c %s "$SCR/$NAME" 2>/dev/null)" = "$SZ" ] || fail "the download of $NAME is incomplete"
[ -s "$SCR/$NAME.sha256" ] && { (cd "$SCR" && sha256sum -c "$NAME.sha256" >/dev/null 2>&1) || fail "$NAME does not match its checksum"; }
openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -pass "file:$(cfg .password_file)" -in "$SCR/$NAME" 2>/dev/null | tar -xzf - -C "$SCR/x" 2>>"$MRB_LOG" || fail "$NAME cannot be decrypted and unpacked with the repository password"
rm -f "$SCR/$NAME"
for must in boot/config/system.json boot/rootfs boot/image boot/grub/grub.cfg; do [ -s "$SCR/x/$must" ] || fail "the bundle has no $must"; done
same=0; changed=0; diff=0; gone=0; ex=()
while IFS= read -r -d '' f; do
  rel=${f#"$SCR/x/boot/"}; live=$BOOT/$rel
  if [ ! -e "$live" ]; then gone=$((gone+1)); continue; fi
  if cmp -s "$f" "$live"; then same=$((same+1))
  elif [ "$(stat -c %Y "$live")" -gt "$BEPOCH" ] || [ "$(stat -c %Z "$live")" -gt "$BEPOCH" ]; then changed=$((changed+1))
  else diff=$((diff+1)); [ ${#ex[@]} -lt 5 ] && ex+=("$rel"); fi
done < <(find "$SCR/x/boot" \( -path "$SCR/x/boot/config/*" -o -path "$SCR/x/boot/optional/*" -o -name rootfs -o -name image -o -name microcode \) -type f -print0 2>/dev/null)
rm -rf "$SCR/x"
[ $diff -eq 0 ] || fail "$diff file(s) in the bundle differ from /boot although /boot did not change since: ${ex[*]}"
[ $AGE -le 10 ] || fail "the newest bundle is $AGE days old (it should be made weekly)"
status_set '.bundle_check={result:"ok",finished:$t,name:$n,age_days:$a,identical:$s,changed_since:$c,removed_since:$g,bytes:$z,message:$m}' --arg t "$(date -Is)" --arg n "$NAME" --argjson a "$AGE" --argjson s "$same" --argjson c "$changed" --argjson g "$gone" --argjson z "$SZ" --arg m "Downloaded, decrypted and unpacked; $same files identical."
mrb_alert_clear bundle_check; log "bundle check ok: $NAME ($AGE days old): $same identical, $changed changed since, $gone removed since"
