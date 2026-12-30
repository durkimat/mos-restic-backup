#!/bin/bash
# mrb-rescue.sh - keep the media library usable when the cloud mount hangs or dies.
#   check     (every minute) probe the cloud mount; when it does not answer: pause the apps that would mistake missing
#             cloud files for deleted ones, stop rclone, drop the cloud from the running mergerfs pool, restart rclone,
#             add it back. rclone goes first: programs stuck on a frozen mount leave mergerfs no thread to take the drop
#   release   let paused apps run again now (the cloud stays dropped)
#   off       put everything back (cloud in the pool, apps running) before the job is switched off
# media.rescue_mode: alert (default: only tell) | auto (act) | off. media.rescue_apps: {name: true|false}, the user's choice per app;
# an app with no choice is paused unless it is a player. The pool is changed only while it runs: MOS's saved settings are never touched.
# rclone is restarted with the command it was running with, recorded while it was healthy.
# Nothing here may touch the cloud mount or the pool in a way that can block this script.
# Overrides for tests: MRB_RESCUE_DIR, MRB_PROC, MRB_DOCKER, MRB_RESCUE_WAIT, MRB_RESCUE_RETRY.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init media-rescue
CMD=${1:-check}

. "$HERE/mrb-mounts.sh" || exit 1
[ -n "$MOUNT" ] || exit 0

dropouts() {   # the dropouts the log remembers, newest last: [{at, seconds}]
  local h; h=$(grep -s 'the cloud is back after [0-9]*s' "$MRB_LOG" | tail -50 | sed 's/^\([0-9-]* [0-9:]*\) .*after \([0-9]*\)s.*/\1\t\2/')
  paste <(cut -f1 <<<"$h" | grep . | date -Is -f -) <(cut -f2 <<<"$h" | grep .) | jq -Rnc '[inputs | split("\t") | {at: .[0], seconds: (.[1] | tonumber)}]'
}
publish() {   # publish <state: ok|down|unmounted> [message]
  status_set '.media.rescue={checked:$t,mode:$a,state:$s,message:$m,dropped:($st.drop!=null),held:($st.held // []),since:($st.since // null),can_restart:($c=="1"),last:($st.last // null),history:$h}' \
    --arg t "$(date -Is)" --arg a "$ACTION" --arg s "$1" --arg m "${2:-}" --arg c "$([ -s "$RDIR/rclone.cmd" ] && echo 1)" --argjson st "$(cat "$ST" 2>/dev/null || echo '{}')" --argjson h "$(dropouts)"
  publish_boot
}
tell() { cfg_true .alerts.notify && /usr/local/bin/notify -t "MOS Restic Backup" -m "$1" -p normal >/dev/null 2>&1; return 0; }
alert_once() { [ "$(jq -r '.alerts.media_rescue.message // empty' "$STATUS_FILE" 2>/dev/null)" = "$1" ] || mrb_alert media_rescue "$1"; }

recovered() {   # the mount answers: put everything back
  if ! add_cloud; then alert_once "The cloud is answering again, but it could not be added back to $POOL."; publish down "Could not add the cloud back"; return 1; fi
  local stuck=; release_apps || stuck=$(st '.held // [] | join(", ")')
  if [ -n "$(st .down)" ]; then
    local secs=$(( $(date +%s) - $(st .down) ))
    st_set '.last={at:$t,seconds:($s|tonumber)}|del(.down,.since,.last_restart,.boot)' --arg t "$(date -Is)" --arg s "$secs"
    log "the cloud is back after ${secs}s"; tell "The media cloud is back after $secs seconds."
  fi
  if [ -n "$stuck" ]; then alert_once "The cloud is back, but these apps could not be un-paused: $stuck. Trying again every minute."
  else mrb_alert_clear media_rescue; fi
  publish ok
}

exec 9>"$RDIR/lock"
if [ "$CMD" = release ]; then
  flock -w 120 9 || { echo "FAILED: the rescue is busy"; exit 1; }
  if release_apps; then out="OK: the apps are running"; rc=0; else out="FAILED: still paused: $(st '.held | join(", ")')"; rc=1; fi
  publish "$([ -n "$(st .down)" ] && echo down || echo ok)"; echo "$out"; exit $rc
fi
# the boot step left the cloud to us: bring it up whatever the rescue setting says, and try every minute
RETRY=${MRB_RESCUE_RETRY:-600}
[ -n "$(st .boot)" ] && { ACTION=auto; RETRY=${MRB_RESCUE_RETRY:-50}; }
if [ "$CMD" = off ] || [ "$ACTION" = off ] || ! cfg_true .media.enabled || ! cfg_true .enabled; then
  flock -w 120 9 || exit 1
  stuck=; release_apps || stuck=$(st '.held // [] | join(", ")')
  add_cloud; [ -n "$(st .drop.original)$stuck" ] || rm -f "$ST"   # kept while an app is still paused, to try again
  if [ -n "$stuck" ]; then alert_once "These apps could not be un-paused: $stuck. Trying again every minute."
  else mrb_alert_clear media_rescue; fi
  ACTION=off; publish off; exit 0
fi
flock -n 9 || exit 0

if probe; then remember; recovered; exit; fi
if [ -z "$(st .down)" ]; then
  # never seen healthy since boot (still starting), or unmounted cleanly (someone did it on purpose): leave it alone
  if ! mounted "$MOUNT"; then publish unmounted "The cloud folder is not mounted."; mrb_alert_clear media_rescue; exit 0; fi
  sleep 5; probe && { recovered; exit; }
  if [ "$ACTION" != auto ]; then
    alert_once "The cloud folder $MOUNT is not answering. Automatic rescue is not switched on."; publish down "The cloud folder is not answering"; exit 0
  fi
  log "$MOUNT is not answering"
  st_set '.down=($n|tonumber)|.since=$t' --arg n "$(date +%s)" --arg t "$(date -Is)"
  cloud_only_files && hold_apps                   # before the files disappear from view
elif [ "$ACTION" != auto ]; then publish down "The cloud folder is not answering"; exit 0
elif [ $(( $(date +%s) - $(st '.last_restart // 0') )) -lt "$RETRY" ]; then
  [ -n "$(st .boot)" ] && cloud_only_files && hold_apps   # apps that started after the boot step
  publish down "Waiting before trying rclone again"; exit 0
fi
if [ ! -s "$RDIR/rclone.cmd" ]; then              # nothing to start it with: leave rclone be, it may recover by itself
  st_set '.last_restart=($n|tonumber)' --arg n "$(date +%s)"
  log "no recorded rclone command: cannot restart it"; drop_cloud
  alert_once "The cloud for your media is not answering, and how to restart rclone was never recorded."
  publish down "Cannot restart rclone"; exit 0
fi
publish down "Restarting rclone"
stop_rclone
drop_cloud
if start_rclone; then recovered
else
  held=$(jq -r '.held // [] | join(", ")' "$ST")
  alert_once "The cloud for your media is not answering and restarting rclone did not fix it. $([ -n "$(st .drop.original)" ] && echo "Local files still work.")${held:+ Paused: $held.}"
  publish down "Restarting rclone did not help"
fi
