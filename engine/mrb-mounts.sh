# mrb-mounts.sh - shared by mrb-rescue.sh and mrb-boot.sh: the cloud mount, the media pool and the apps using it.
# Sourced after mrb-lib.sh. Nothing here may touch the cloud mount or the pool in a way that can block the caller.
MOUNT=$(cfg .media.mount); MOUNT=${MOUNT%/}; POOL=$(cfg .media.pool); POOL=${POOL%/}
ACTION=$(cfg .media.rescue_mode); ACTION=${ACTION:-alert}; T=$(cfg .media.rescue_timeout); T=${T:-20}
PROC=${MRB_PROC:-/proc}; DK=${MRB_DOCKER:-docker}
RDIR=${MRB_RESCUE_DIR:-/run/mrb-rescue}   # RAM: a reboot remounts everything afresh, and a command line may hold secrets
mkdir -p -m 700 "$RDIR" || exit 1
ST=$RDIR/state.json
BDIR=$(dirname "$MRB_SETTINGS")/boot                          # the recorded command, kept across reboots
BOOT_SCRIPT=${MRB_BOOT_SCRIPT:-/boot/optional/scripts/mounted.sh}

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
  boot_managed && keep_command   # the next boot starts rclone the way it runs now
  return 0
}

# ---- startup ------------------------------------------------------------------------------------------------------
boot_managed() { grep -q '^# >>> mos-restic-backup boot >>>' "$BOOT_SCRIPT" 2>/dev/null; }
keep_command() {   # copy the recorded command to the flash, writing only when it changed
  local f
  mkdir -p -m 700 "$BDIR" || return 1
  for f in rclone.cmd rclone.env; do
    [ -f "$RDIR/$f" ] || continue
    cmp -s "$RDIR/$f" "$BDIR/$f" || ( umask 077; cp "$RDIR/$f" "$BDIR/$f.tmp" && mv "$BDIR/$f.tmp" "$BDIR/$f" ) || return 1
  done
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
  local name image pick old
  old=$(jq -c '.media.rescue_hold // null' "$MRB_CFG")   # the fixed list earlier versions saved
  while IFS=$'\t' read -r name image; do
    [ -n "$name" ] || continue
    pick=$(jq -r --arg n "$name" '.media.rescue_apps[$n] | if . == null then "" else tostring end' "$MRB_CFG")
    if [ "$pick" = false ]; then continue
    elif [ "$pick" != true ]; then   # no choice made for this app
      if [ "$old" = null ]; then [[ "${name,,} ${image,,}" =~ jellyfin|plex|emby ]] && continue
      else jq -e --arg n "$name" 'index($n) != null' <<< "$old" >/dev/null || continue; fi
    fi
    st_set '.held=((.held // []) + [$n] | unique)' --arg n "$name"   # recorded first, so a slow pause is still undone later
    if timeout -k 5 30 "$DK" pause "$name" >/dev/null 2>&1; then log "paused $name"; else log "could not pause $name"; fi
  done < <(pool_apps)
}
release_apps() {   # an app stays on the held list until it is seen running again; 1 if any is left
  local n
  while read -r n; do
    [ -n "$n" ] || continue
    if resume_container "$DK" "$n"; then st_set '.held-=[$n]' --arg n "$n"; log "let $n run again"
    else log "could not let $n run again"; fi
  done < <(jq -r '.held // [] | .[]' "$ST" 2>/dev/null)
  [ -n "$(st '.held[]?')" ] && return 1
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
launch_rclone() {
  local argv=() envs=()
  mapfile -d '' -t argv < "$RDIR/rclone.cmd"; [ -s "$RDIR/rclone.env" ] && mapfile -d '' -t envs < "$RDIR/rclone.env"
  env -i "${envs[@]}" setsid "${argv[@]}" >/dev/null 2>&1 < /dev/null 9>&- &
}
start_rclone() {
  local i
  log "restarting rclone"; launch_rclone
  for ((i = 0; i < ${MRB_RESCUE_WAIT:-90}; i += 3)); do sleep 3; probe && return 0; done
  return 1
}

publish_boot() {
  local managed=false
  boot_managed && managed=true
  # before the install, the page shows the script that is there: its lines keep running, below the plugin's block
  status_set '.media.boot=((.media.boot // {}) + {managed:$m, script:$s, current:$c})' --argjson m "$managed" --arg s "$BOOT_SCRIPT" \
    --arg c "$($managed || head -c 6000 "$BOOT_SCRIPT" 2>/dev/null)"
}
