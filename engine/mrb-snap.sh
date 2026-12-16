#!/bin/bash
# mrb-snap.sh - filesystem snapshot provider layer (source this after mrb-lib.sh).
#
# Everything that talks to btrfs lives here, so another filesystem (bcachefs) needs only new branches in the snap_* functions.
# Providers: btrfs (supported), bcachefs (detected and reported, nothing attempted), none.
#
# Layout inside each pool (the snapshot folder is a plain folder in the pool's top-level subvolume):
#   <pool>/.snapshots/backup/<id>-<pid>             read-only, taken for one backup run, deleted afterwards
#   <pool>/.snapshots/rollback/<policy id>/<time>_<auto|manual>
# <time> is local time YYYYmmddTHHMMSS. Only *_auto snapshots are ever pruned by retention.

SNAPDIR_NAME=$(cfg .snapshots.dir_name); SNAPDIR_NAME=${SNAPDIR_NAME:-.snapshots}
POOL_ROOT=${MRB_POOL_ROOT:-/mnt}      # storage pools are mounted directly under here on MOS (overridable for tests)
SNAP_STAMP_RE='^[0-9]{8}T[0-9]{6}_(auto|manual)$'

snap_mount()  { findmnt -n -o TARGET -T "$1" 2>/dev/null; }
snap_fstype() { findmnt -n -o FSTYPE -T "$1" 2>/dev/null; }
snap_provider() {                       # btrfs | bcachefs | none
  case "$(snap_fstype "$1")" in btrfs) command -v btrfs >/dev/null 2>&1 && echo btrfs || echo none ;; bcachefs) echo bcachefs ;; *) echo none ;; esac
}
snap_supported() { [ "$(snap_provider "$1")" = btrfs ]; }

snap_is_subvol() { snap_supported "$1" && [ -d "$1" ] && [ ! -L "$1" ] && [ "$(stat -c %i "$1" 2>/dev/null)" = 256 ]; }
snap_root_of() {                        # nearest enclosing subvolume root of a path (the path itself if it is one)
  local p; p=$(readlink -f "$1") || return 1
  while [ "$p" != / ]; do snap_is_subvol "$p" && { echo "$p"; return 0; }; p=$(dirname "$p"); done
  return 1
}
snap_top_path() { btrfs subvolume show "$1" 2>/dev/null | head -1; }          # path of a subvolume from the top of the filesystem
snap_dir() { local m; m=$(snap_mount "$1"); [ -n "$m" ] && echo "$m/$SNAPDIR_NAME"; }
snap_id_for() { local m rel; m=$(snap_mount "$1"); rel=${1#"$m"}; rel=${rel#/}; rel=${rel//\//__}; echo "${rel:-ROOT}"; }
snap_free_percent() { local m; m=$(snap_mount "$1"); df -B1 --output=size,avail "$m" 2>/dev/null | awk 'NR==2 && $1>0 {printf "%d", $2*100/$1}'; }

# snap_nested <path>: absolute paths of subvolumes below <path> (recursive), not counting the snapshot folder
snap_nested() {
  local p; p=$(readlink -f "$1") || return 1
  local root top rel line sp abs
  root=$(snap_root_of "$p") || return 0
  top=$(snap_top_path "$root"); [ "$top" = "<FS_TREE>" ] && top=""
  btrfs subvolume list -o "$p" 2>/dev/null | sed -n 's/^ID .* path //p' | while read -r sp; do
    rel=${sp#"$top"}; rel=${rel#/}; abs="$root/$rel"
    case "$abs/" in "$p"/*) ;; *) continue ;; esac        # `list -o` returns every subvolume of the enclosing subvolume: keep those below <path>
    case "$abs" in "$(snap_dir "$root")"|"$(snap_dir "$root")"/*) continue ;; esac
    echo "$abs"; snap_nested "$abs"
  done
}

snap_create_ro() { snap_supported "$1" && btrfs subvolume snapshot -r "$1" "$2" >/dev/null; }
snap_create_rw() { snap_supported "$1" && btrfs subvolume snapshot "$1" "$2" >/dev/null; }
snap_new_subvol(){ snap_supported "$(dirname "$1")" && btrfs subvolume create "$1" >/dev/null; }
snap_delete()    { snap_is_subvol "$1" && btrfs subvolume delete "$1" >/dev/null 2>&1; }
snap_stamp()     { date +%Y%m%dT%H%M%S; }

# snap_epoch <stamp YYYYmmddTHHMMSS...>
snap_epoch() { date -d "${1:0:4}-${1:4:2}-${1:6:2} ${1:9:2}:${1:11:2}:${1:13:2}" +%s 2>/dev/null; }

# snap_list <policy id> <mount>: snapshot names, newest first
snap_list() {
  local d="$2/$SNAPDIR_NAME/rollback/$1"; [ -d "$d" ] || return 0
  ls -1 "$d" 2>/dev/null | grep -E "$SNAP_STAMP_RE" | sort -r
}

# snap_prune_keep <hourly> <daily> <weekly> <monthly>  (names newest first on stdin) -> names to KEEP, one per line.
# The newest snapshot is always kept. Only the names given are considered (callers pass the *_auto ones).
snap_prune_keep() {
  local names=() n; while read -r n; do [ -n "$n" ] && names+=("$n"); done
  [ ${#names[@]} -gt 0 ] || return 0
  local spec kind count key seen
  { echo "${names[0]}"
  for spec in "hourly:$1" "daily:$2" "weekly:$3" "monthly:$4"; do
    kind=${spec%%:*}; count=${spec#*:}; seen=" "
    [ "${count:-0}" -gt 0 ] || continue
    for n in "${names[@]}"; do
      case $kind in
        hourly)  key=${n:0:11} ;;
        daily)   key=${n:0:8} ;;
        weekly)  key=$(date -d "${n:0:4}-${n:4:2}-${n:6:2}" +%G-%V 2>/dev/null) ;;
        monthly) key=${n:0:6} ;;
      esac
      case "$seen" in *" $key "*) continue ;; esac
      [ "$(echo "$seen" | wc -w)" -ge "$count" ] && break
      seen="$seen$key "; echo "$n"
    done
  done; } | sort -ur
}

# docker access (overridable for tests)
DOCKER=${MRB_DOCKER:-docker}
# snap_containers_using <path>...: running containers with a bind mount that overlaps any of the paths (one name per line)
snap_containers_using() {
  local c paths; paths=$(printf '%s\n' "$@" | jq -R . | jq -s .)
  for c in $("$DOCKER" ps --format '{{.Names}}' 2>/dev/null); do
    "$DOCKER" inspect "$c" 2>/dev/null | jq -e --argjson sc "$paths" \
      '[.[0].Mounts[]?|select(.Type=="bind")|.Source as $b|select([$sc[] as $p|($p==$b or ($p|startswith($b+"/")) or ($b|startswith($p+"/")))]|any)]|length>0' >/dev/null && echo "$c"
  done
}

# ---- shared by conversion, rollback and file restore ------------------------------------------------------------
# lock_for_work: one swap at a time, and never while a backup runs (the backup waits for us the other way round). Needs die().
lock_for_work() {
  exec 8>/tmp/mrb-subvol.lock; flock -n 8 || die "another conversion or rollback is running"
  ( exec 9>/tmp/mrb-backup.lock; flock -n 9 ) || die "a backup is running: try again when it has finished"
}
STOPPED=(); restart_apps() { local c; for c in "${STOPPED[@]}"; do "$DOCKER" start "$c" >/dev/null 2>&1 && log "restarted $c"; done; STOPPED=(); }
stop_apps_using() { local c; for c in $(snap_containers_using "$@"); do "$DOCKER" stop -t 60 "$c" >/dev/null 2>&1 && { STOPPED+=("$c"); log "stopped $c"; }; done; }
snap_pools() { findmnt -rn -t btrfs -o TARGET 2>/dev/null | awk -v r="$POOL_ROOT" 'index($1, r "/")==1 && length($1)>length(r)+1 && substr($1, length(r)+2) !~ /\//'; }
