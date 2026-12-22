#!/bin/bash
# mrb-rescue.sh - keep the media library usable when the cloud mount hangs or dies.
#   check     (every minute) probe the cloud mount; when it does not answer: pause the apps that would mistake missing
#             cloud files for deleted ones, stop rclone, drop the cloud from the running mergerfs pool, restart rclone,
#             add it back. rclone goes first: programs stuck on a frozen mount leave mergerfs no thread to take the drop
#   release   let paused apps run again now (the cloud stays dropped)
#   off       put everything back (cloud in the pool, apps running) before the job is switched off
# media.rescue_mode: alert (default: only tell) | auto (act) | off. media.rescue_hold: apps to pause; unset = every app
# using the library except the players. The pool is changed only while it runs: MOS's saved settings are never touched.
# rclone is restarted with the command it was running with, recorded while it was healthy.
# Nothing here may touch the cloud mount or the pool in a way that can block this script.
# Overrides for tests: MRB_RESCUE_DIR, MRB_PROC, MRB_DOCKER, MRB_RESCUE_WAIT, MRB_RESCUE_RETRY.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init media-rescue
CMD=${1:-check}

MOUNT=$(cfg .media.mount); MOUNT=${MOUNT%/}; POOL=$(cfg .media.pool); POOL=${POOL%/}
ACTION=$(cfg .media.rescue_mode); ACTION=${ACTION:-alert}; T=$(cfg .media.rescue_timeout); T=${T:-20}
PROC=${MRB_PROC:-/proc}; DK=${MRB_DOCKER:-docker}
RDIR=${MRB_RESCUE_DIR:-/run/mrb-rescue}   # RAM: a reboot remounts everything afresh, and a command line may hold secrets
mkdir -p -m 700 "$RDIR" || exit 1
ST=$RDIR/state.json
[ -n "$MOUNT" ] || exit 0

st()     { jq -r "$1 // empty" "$ST" 2>/dev/null; }
st_set() { local f=$1; shift; [ -s "$ST" ] || echo '{}' > "$ST"; jq "$@" "$f" "$ST" > "$ST.tmp" 2>/dev/null && mv "$ST.tmp" "$ST"; }
mounted() { awk -v p="${1// /\\040}" '$5==p {f=1} END{exit !f}' "$PROC/self/mountinfo" 2>/dev/null; }

# bounded <seconds> <command...>: give up waiting even on a process the kernel will not let go of
bounded() {
  local n=$1 p i; shift
  timeout -s KILL "$n" "$@" 9>&- & p=$!
  for ((i = 0; i < n * 5 + 10; i++)); do kill -0 "$p" 2>/dev/null || { wait "$p"; return $?; }; sleep 0.2; done
  return 124
}
probe() { mounted "$MOUNT" && bounded "$T" sh -c 'stat -f -- "$1" && ls -f -- "$1"' probe "$MOUNT" >/dev/null 2>&1; }

# pids of the rclone process(es) that serve this mount
rclone_pids() {
  local f a
  for f in "$PROC"/[0-9]*/cmdline; do
    grep -qa rclone "$f" 2>/dev/null || continue
    mapfile -d '' -t a < "$f" 2>/dev/null || continue
    [[ ${a[0]##*/} == rclone* ]] || continue
    printf '%s\n' "${a[@]:1}" | grep -qx mount && printf '%s\n' "${a[@]:1}" | grep -qxE -- "$(printf '%s' "$MOUNT" | sed 's/[][\.*^$+?(){}|]/\\&/g')/?" && { f=${f%/cmdline}; echo "${f##*/}"; }
  done
}
remember() {   # the healthy mount's command line and rclone environment
  local p; p=$(rclone_pids | head -1); [ -n "$p" ] || return 0
  ( umask 077; cat "$PROC/$p/cmdline" > "$RDIR/rclone.cmd.tmp" && mv "$RDIR/rclone.cmd.tmp" "$RDIR/rclone.cmd"
    tr '\0' '\n' < "$PROC/$p/environ" 2>/dev/null | grep -E '^(RCLONE_|HOME=|PATH=)' | tr '\n' '\0' > "$RDIR/rclone.env" )
}

# ---- the pool ---------------------------------------------------------------------------------------------------
branches() { [ -n "$POOL" ] && mounted "$POOL" && bounded 15 getfattr --absolute-names -n user.mergerfs.branches --only-values "$POOL/.mergerfs" 2>/dev/null; }
set_branches() { bounded 15 setfattr -n user.mergerfs.branches -v "$1" "$POOL/.mergerfs" 2>/dev/null; }
is_cloud() { local p=${1%%=*}; p=${p%/}; [ "$p" = "$MOUNT" ] || [[ $p == "$MOUNT"/* ]]; }

# ---- apps ---------------------------------------------------------------------------------------------------------
# name<TAB>image for every running, not paused container that is given the library (or a folder in it)
pool_apps() {
  local ids
  ids=$(timeout -k 5 20 "$DK" ps -q 2>/dev/null) && [ -n "$ids" ] || return 0
  timeout -k 5 30 "$DK" inspect $ids 2>/dev/null | jq -r --arg p "$POOL" '.[] | select(.State.Running and (.State.Paused|not)) | select(any(.Mounts[]?; .Type=="bind" and (.Source==$p or (.Source|startswith($p+"/"))))) | [(.Name|ltrimstr("/")), (.Config.Image // "")] | @tsv'
}
# would files be missing with the cloud dropped? Unknown counts as yes
cloud_only_files() {
  [ "$(cfg .media.mode)" = cloud_only ] && return 0
  [ "$(jq -r '.media.check.only_cloud' "$STATUS_FILE" 2>/dev/null)" != 0 ]
}
hold_apps() {
  local name image chosen
  chosen=$(jq -c '.media.rescue_hold // null' "$MRB_CFG")
  while IFS=$'\t' read -r name image; do
    [ -n "$name" ] || continue
    if [ "$chosen" = null ]; then [[ "${name,,} ${image,,}" =~ jellyfin|plex|emby ]] && continue
    else jq -e --arg n "$name" 'index($n) != null' <<< "$chosen" >/dev/null || continue; fi
    st_set '.held=((.held // []) + [$n] | unique)' --arg n "$name"   # recorded first, so a slow pause is still undone later
    if timeout -k 5 30 "$DK" pause "$name" >/dev/null 2>&1; then log "paused $name"; else log "could not pause $name"; fi
  done < <(pool_apps)
}
release_apps() {
  local n
  while read -r n; do
    [ -n "$n" ] || continue
    timeout -k 5 30 "$DK" unpause "$n" >/dev/null 2>&1 && log "let $n run again"
  done < <(jq -r '.held // [] | .[]' "$ST" 2>/dev/null)
  st_set 'del(.held)'
}

# ---- drop, restart, add back ----------------------------------------------------------------------------------
drop_cloud() {
  local cur b keep= entry=
  cur=$(branches) && [ -n "$cur" ] || return 1
  local IFS=:
  for b in $cur; do if is_cloud "$b"; then entry=$b; else keep=${keep:+$keep:}$b; fi; done
  unset IFS
  [ -n "$entry" ] && [ -n "$keep" ] || return 1   # not a member, or nothing would be left
  st_set '.drop={original:$o,reduced:$k,entry:$e}' --arg o "$cur" --arg k "$keep" --arg e "$entry"
  if set_branches "$keep"; then log "dropped the cloud from $POOL"; else log "could not drop the cloud from $POOL"; return 1; fi
}
add_cloud() {   # 0 when the pool has the cloud again (or never lost it)
  local orig entry cur b
  orig=$(st .drop.original); [ -n "$orig" ] || return 0
  entry=$(st .drop.entry)
  mounted "$POOL" || { st_set 'del(.drop)'; return 0; }   # pool stopped: it starts again from MOS's saved settings
  cur=$(branches) && [ -n "$cur" ] || return 1
  local IFS=:
  for b in $cur; do is_cloud "$b" && { st_set 'del(.drop)'; return 0; }; done   # remounted meanwhile
  unset IFS
  if [ "$cur" = "$(st .drop.reduced)" ]; then set_branches "$orig" || return 1; else set_branches "+>$entry" || return 1; fi
  log "added the cloud back to $POOL"; st_set 'del(.drop)'
}
stop_rclone() {   # also releases everything waiting on the mount
  local p i
  st_set '.last_restart=($n|tonumber)' --arg n "$(date +%s)"
  for p in $(rclone_pids); do kill -9 "$p" 2>/dev/null; done
  for ((i = 0; i < 50; i++)); do [ -z "$(rclone_pids)" ] && break; sleep 0.2; done
  mounted "$MOUNT" && { bounded 20 fusermount -uz "$MOUNT" >/dev/null 2>&1 || bounded 20 umount -l "$MOUNT" >/dev/null 2>&1; }
}
start_rclone() {
  local argv=() envs=() i
  mapfile -d '' -t argv < "$RDIR/rclone.cmd"; [ -s "$RDIR/rclone.env" ] && mapfile -d '' -t envs < "$RDIR/rclone.env"
  log "restarting rclone"
  env -i "${envs[@]}" setsid "${argv[@]}" >/dev/null 2>&1 < /dev/null 9>&- &
  for ((i = 0; i < ${MRB_RESCUE_WAIT:-90}; i += 3)); do sleep 3; probe && return 0; done
  return 1
}

publish() {   # publish <state: ok|down|unmounted> [message]
  status_set '.media.rescue={checked:$t,mode:$a,state:$s,message:$m,dropped:($st.drop!=null),held:($st.held // []),since:($st.since // null),can_restart:($c=="1"),last:($st.last // null)}' \
    --arg t "$(date -Is)" --arg a "$ACTION" --arg s "$1" --arg m "${2:-}" --arg c "$([ -s "$RDIR/rclone.cmd" ] && echo 1)" --argjson st "$(cat "$ST" 2>/dev/null || echo '{}')"
}
tell() { cfg_true .alerts.notify && /usr/local/bin/notify -t "MOS Restic Backup" -m "$1" -p normal >/dev/null 2>&1; return 0; }
alert_once() { [ "$(jq -r '.alerts.media_rescue.message // empty' "$STATUS_FILE" 2>/dev/null)" = "$1" ] || mrb_alert media_rescue "$1"; }

recovered() {   # the mount answers: put everything back
  if ! add_cloud; then alert_once "The cloud is answering again, but it could not be added back to $POOL."; publish down "Could not add the cloud back"; return 1; fi
  release_apps
  if [ -n "$(st .down)" ]; then
    local secs=$(( $(date +%s) - $(st .down) ))
    st_set '.last={at:$t,seconds:($s|tonumber)}|del(.down,.since,.last_restart)' --arg t "$(date -Is)" --arg s "$secs"
    log "the cloud is back after ${secs}s"; tell "The media cloud is back after $secs seconds."
  fi
  mrb_alert_clear media_rescue; publish ok
}

exec 9>"$RDIR/lock"
if [ "$CMD" = release ]; then
  flock -w 120 9 || { echo "FAILED: the rescue is busy"; exit 1; }
  release_apps; publish "$([ -n "$(st .down)" ] && echo down || echo ok)"; echo "OK: the apps are running"; exit 0
fi
if [ "$CMD" = off ] || [ "$ACTION" = off ] || ! cfg_true .media.enabled || ! cfg_true .enabled; then
  flock -w 120 9 || exit 1
  release_apps; add_cloud; [ -n "$(st .drop.original)" ] || rm -f "$ST"
  mrb_alert_clear media_rescue; ACTION=off; publish off; exit 0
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
elif [ $(( $(date +%s) - $(st '.last_restart // 0') )) -lt "${MRB_RESCUE_RETRY:-600}" ]; then publish down "Waiting before trying rclone again"; exit 0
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
