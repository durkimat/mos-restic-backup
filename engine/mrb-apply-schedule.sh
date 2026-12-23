#!/bin/bash
# mrb-apply-schedule.sh - make the MOS cron jobs match settings.json (schedule.*, feature switches).
# Called by the plugin after settings are saved. Entries it owns are named "MOS Restic Backup: <job>".
# Usage: mrb-apply-schedule.sh [--remove-legacy]   (legacy = the pre-plugin script names)
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
CRON=${MRB_CRON_JSON:-/boot/config/system/cron.json}   # override for testing
[ -f "$CRON" ] || { echo "no $CRON" >&2; exit 1; }
cp "$CRON" "$CRON.bak-mrb-$(date +%Y%m%d%H%M)"
TMP=$(mktemp); mrb_atexit 'rm -f "$TMP"'; cp "$CRON" "$TMP"
LEGACY='["mos-backup.sh","sync-backup-flash.sh","boot-device-check.sh"]'
# job key | script | enabled-expression
MASTER=$(cfg_true .enabled && echo true || echo false)
[ "${MRB_REMOVE_ALL:-}" = 1 ] && MASTER=false   # used by the plugin uninstall
# the plugin handling startup needs the job that retries the cloud, whatever the rescue setting says
boot_managed() { grep -q '^# >>> mos-restic-backup boot >>>' "${MRB_BOOT_SCRIPT:-/boot/optional/scripts/mounted.sh}" 2>/dev/null; }
JOBS=(
  "backup|mrb-backup.sh|$MASTER"
  "flash_sync|mrb-flash-sync.sh|$([ "$MASTER" = true ] && cfg_true .second_flash.enabled && echo true || echo false)"
  "flash_bundle|mrb-flash-bundle.sh|$([ "$MASTER" = true ] && cfg_true .flash_bundle.enabled && echo true || echo false)"
  "restore_verify|mrb-restore-verify.sh|$([ "$MASTER" = true ] && cfg_true .restore_verify.enabled && echo true || echo false)"
  "snapshots|mrb-snapshots.sh run|$([ "$MASTER" = true ] && cfg_true .snapshots.enabled && echo true || echo false)"
  "updates|mrb-updates.sh run|$([ "$MASTER" = true ] && cfg_true .updates.enabled && echo true || echo false)"
  "rehearsal|mrb-rehearse.sh --repo local|$([ "$MASTER" = true ] && cfg_true .rehearsal.enabled && echo true || echo false)"
  "rehearsal_cloud|mrb-rehearse.sh --repo cloud|$([ "$MASTER" = true ] && cfg_true .rehearsal.enabled && echo true || echo false)"
  "rehearsal_apps|mrb-recover.sh rehearse|$([ "$MASTER" = true ] && cfg_true .rehearsal.enabled && echo true || echo false)"
  "rehearsal_pool|mrb-recover.sh rehearse-pool|$([ "$MASTER" = true ] && cfg_true .rehearsal.enabled && echo true || echo false)"
  "flash_compare|mrb-boot-test.sh compare|$([ "$MASTER" = true ] && cfg_true .second_flash.enabled && echo true || echo false)"
  "boot_test|mrb-boot-test.sh boot --scheduled|$([ "$MASTER" = true ] && cfg_true .second_flash.enabled && cfg_true .boot_test.enabled && echo true || echo false)"
  "boot_test_retry|mrb-boot-test.sh boot --retry|$([ "$MASTER" = true ] && cfg_true .second_flash.enabled && cfg_true .boot_test.enabled && echo true || echo false)"
  "bundle_check|mrb-bundle-check.sh|$([ "$MASTER" = true ] && cfg_true .flash_bundle.enabled && echo true || echo false)"
  "rebuild_plan|mrb-rebuild.sh plan|$MASTER"
  "media_status|mrb-media.sh status|$([ "$MASTER" = true ] && cfg_true .media.enabled && echo true || echo false)"
  "media_rescue|mrb-rescue.sh check|$([ "$MASTER" = true ] && cfg_true .media.enabled && { [ "$(cfg .media.rescue_mode)" != off ] || boot_managed; } && echo true || echo false)"
  "media_sync|mrb-media.sh sync|$([ "$MASTER" = true ] && cfg_true .media.enabled && echo true || echo false)"
  "media_check|mrb-media.sh check|$([ "$MASTER" = true ] && cfg_true .media.enabled && echo true || echo false)"
  "readiness|mrb-readiness.sh|$MASTER"
  "health|mrb-health.sh cloud|$MASTER"
  "health_live|mrb-health.sh live|$MASTER"
  "health_disks|mrb-health.sh disks|$MASTER"
  "cpu|mrb-cpu.sh apply|$([ "$MASTER" = true ] && cfg_true .cpu.enabled && echo true || echo false)"
  "boot_check|mrb-boot-check.sh|true"
  "boot_restore|mrb-auto-restore.sh|true"
)
# drop our previous entries (and legacy ones when asked), then add the current ones
FILT='map(select((.name|startswith("MOS Restic Backup:"))|not))'
[ "${1:-}" = "--remove-legacy" ] && FILT="$FILT | map(select((.scriptPath // \"\") as \$s | ($LEGACY | map(. as \$l | \$s|endswith(\$l)) | any) | not))"
jq "$FILT" "$TMP" > "$TMP.1" && mv "$TMP.1" "$TMP"
i=0
for j in "${JOBS[@]}"; do
  IFS='|' read -r key script en <<<"$j"
  sargs=""; case "$script" in *" "*) sargs=" ${script#* }"; script=${script%% *} ;; esac
  sched=$(cfg ".schedule.$key"); [ "$key" = boot_restore ] && sched="@reboot"
  [ -z "$sched" ] && continue
  i=$((i+1))
  jq --arg n "MOS Restic Backup: $key" --arg s "$sched" --arg p "$MRB_HOME/$script" --arg a "$sargs" --argjson e "$en" --arg id "$(date +%s)$i" \
    '. + [{"id":$id,"name":$n,"schedule":$s,"command":("/bin/bash "+$p+$a+" > /dev/null 2>&1"),"enabled":$e,"scriptPath":$p,"status":"stopped"}]' "$TMP" > "$TMP.1" && mv "$TMP.1" "$TMP"
done
jq . "$TMP" >/dev/null || { echo "generated cron.json invalid, not applied" >&2; exit 1; }
cat "$TMP" > "$CRON"
# rescue being switched off must not leave apps paused or the cloud out of the pool
if [ -z "${MRB_CRON_JSON:-}" ] && [ -s /run/mrb-rescue/state.json ] && ! { [ "$MASTER" = true ] && cfg_true .media.enabled && jq -e .boot /run/mrb-rescue/state.json >/dev/null 2>&1; } && { [ "$MASTER" != true ] || ! cfg_true .media.enabled || [ "$(cfg .media.rescue_mode)" = off ]; }; then bash "$HERE/mrb-rescue.sh" off >/dev/null 2>&1; fi
[ -z "${MRB_CRON_JSON:-}" ] && /usr/local/bin/mos-cron_update
[ -z "${MRB_CRON_JSON:-}" ] && cfg_true .cpu.enabled && bash "$HERE/mrb-cpu.sh" apply >/dev/null 2>&1
echo "cron updated: $(jq -r '[.[]|select(.name|startswith("MOS Restic Backup:"))|.name]|length' "$CRON") managed entries"
