#!/bin/bash
# mrb-subvol.sh - turn app folders into btrfs subvolumes (so each can be snapshotted and rolled back on its own), and back.
#
#   plan <dir>              JSON: what a conversion would do and anything that blocks it (read-only)
#   convert <dir> [--policy]    plain folder -> subvolume. Apps using it are stopped for the copy-and-swap, then started.
#   unconvert <dir>         subvolume -> plain folder (same steps, the other way)
#   cleanup <old folder>    delete the .mrb-old-* folder a conversion left behind (after the user confirmed everything works)
#   list                    JSON: folders waiting to be converted, and old folders waiting to be removed
#   reconcile               list; and convert new app folders when snapshots.auto_convert_new_apps is on
#
# The copy is `cp -a --reflink=always`: on the same btrfs pool it shares the data blocks, so it takes seconds and uses no extra space.
# The old folder is kept as <parent>/.mrb-old-<name>-<time> (hidden: the backup does not see it) until `cleanup`.
# Convert and unconvert print a final line "OK: ..." or "FAILED: ..." and exit 0 / 1.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
. "$HERE/mrb-snap.sh"
mrb_log_init subvol
CMD=${1:-}; DIR=${2:-}
OLD_RE='^\.mrb-old-.+-[0-9]{8}T[0-9]{6}$'

die()  { log "subvol $CMD FAILED: $1"; echo "FAILED: $1"; exit 1; }
json_arr() { jq -R . | jq -s .; }

# ---- validation: sets BLOCKERS / WARNINGS (arrays) for convert|unconvert of $1 ----------------------------------
BLOCKERS=(); WARNINGS=()
validate() {   # validate <dir> <convert|unconvert>
  local d=$1 kind=$2 m
  BLOCKERS=(); WARNINGS=()
  case "$d" in /*) ;; *) BLOCKERS+=("the folder path must be absolute"); return ;; esac
  [ -d "$d" ] && [ ! -L "$d" ] || { BLOCKERS+=("that is not a folder"); return; }
  [ "$(readlink -f "$d")" = "$d" ] || { BLOCKERS+=("use the real path of the folder (no links or double slashes)"); return; }
  snap_supported "$d" || { BLOCKERS+=("this folder is not on a btrfs pool, so it cannot be a subvolume (filesystem: $(snap_fstype "$d"))"); return; }
  m=$(snap_mount "$d")
  case "$m/" in "$POOL_ROOT"/*) ;; *) BLOCKERS+=("only folders on a storage pool (under $POOL_ROOT) can be converted"); return ;; esac
  [ "$d" != "$m" ] || { BLOCKERS+=("the pool itself cannot be converted"); return; }
  mountpoint -q "$d" && { BLOCKERS+=("this folder is a mount point"); return; }
  case "$(basename "$d")" in .mrb-*|"$SNAPDIR_NAME") BLOCKERS+=("this is a plugin working folder"); return ;; esac
  [ -w "$(dirname "$d")" ] || { BLOCKERS+=("the parent folder is not writable"); return; }
  if [ "$kind" = convert ]; then
    snap_is_subvol "$d" && { BLOCKERS+=("this folder already is a subvolume"); return; }
    [ -n "$(snap_nested "$d")" ] && BLOCKERS+=("it contains subvolumes of its own; they would be flattened into plain folders")
  else
    snap_is_subvol "$d" || { BLOCKERS+=("this folder is not a subvolume"); return; }
    [ -n "$(snap_nested "$d")" ] && BLOCKERS+=("it contains subvolumes of its own")
  fi
  # hardlinks that reach outside the folder do not survive: hardlinks cannot cross a subvolume boundary
  local out; out=$(find "$d" -xdev -type f -links +1 -printf '%i %n\n' 2>/dev/null | awk '{c[$1]++; n[$1]=$2} END{for(i in c) if(c[i]<n[i]) x++; print x+0}')
  [ "${out:-0}" -gt 0 ] && BLOCKERS+=("$out file(s) are hardlinked to files outside this folder (for example downloads and media): they would stop being links")
  # reflink must work in the parent (same pool)
  local t; t=$(mktemp -p "$(dirname "$d")" .mrb-probe.XXXXXX 2>/dev/null) || { BLOCKERS+=("cannot write in the parent folder"); return; }
  echo probe > "$t"; cp --reflink=always "$t" "$t.2" 2>/dev/null || BLOCKERS+=("this pool does not support instant copies (reflink)"); rm -f "$t" "$t.2"
  local free; free=$(snap_free_percent "$d"); [ "${free:-100}" -lt 5 ] && WARNINGS+=("the pool is nearly full ($free% free)")
  return 0
}

plan_json() {   # plan_json <dir> <kind>
  local d=$1 kind=$2 size items cont
  validate "$d" "$kind"
  size=0; items=0
  if [ -d "$d" ] && case "$(snap_mount "$d")/" in "$POOL_ROOT"/*) true ;; *) false ;; esac; then size=$(timeout 60 du -sxb "$d" 2>/dev/null | cut -f1); items=$(timeout 60 find "$d" -xdev -printf x 2>/dev/null | wc -c); fi
  cont=$(snap_containers_using "$d" | json_arr)
  jq -n --arg p "$d" --arg k "$kind" --argjson sz "${size:-0}" --argjson it "${items:-0}" --argjson c "${cont:-[]}" \
        --argjson b "$(printf '%s\n' "${BLOCKERS[@]}" | grep -v '^$' | json_arr)" --argjson w "$(printf '%s\n' "${WARNINGS[@]}" | grep -v '^$' | json_arr)" \
    '{path:$p, kind:$k, ok:(($b|length)==0), size_bytes:$sz, items:$it, apps:$c, blockers:$b, warnings:$w}'
}

# ---- the swap ----------------------------------------------------------------------------------------------------
swap_folder() {   # swap_folder <dir> <convert|unconvert> [--policy]
  local d=$1 kind=$2 pol=${3:-} name parent ts new old c n_src n_new
  lock_for_work
  validate "$d" "$kind"; [ ${#BLOCKERS[@]} -eq 0 ] || die "${BLOCKERS[0]}"
  name=$(basename "$d"); parent=$(dirname "$d"); ts=$(snap_stamp)
  new="$parent/.mrb-new-$name-$ts"; old="$parent/.mrb-old-$name-$ts"
  mrb_atexit 'restart_apps'
  stop_apps_using "$d"
  if [ "$kind" = convert ]; then snap_new_subvol "$new" || die "could not create the subvolume"; else mkdir "$new" || die "could not create the folder"; fi
  fresh_drop() { if [ "$kind" = convert ]; then snap_delete "$new"; else rm -rf "$new"; fi; }
  log "copying $d into $new (instant copy)"
  cp -a --reflink=always "$d"/. "$new"/ 2>>"$MRB_LOG" || { fresh_drop; die "the copy failed (nothing was changed)"; }
  chown --reference="$d" "$new"; chmod --reference="$d" "$new"; touch -r "$d" "$new"
  command -v getfacl >/dev/null && command -v setfacl >/dev/null && getfacl -p "$d" 2>/dev/null | setfacl --set-file=- "$new" 2>/dev/null
  n_src=$(rsync -aHn --delete -i "$d"/ "$new"/ 2>/dev/null | grep -vc '^\.d\.\.t\.\.\.\.\.\. \./$')
  [ "${n_src:-0}" -eq 0 ] || { fresh_drop; die "the copy does not match the original ($n_src differences): nothing was changed"; }
  mv "$d" "$old" || { fresh_drop; die "could not move the original aside"; }
  mv "$new" "$d" || { mv "$old" "$d"; fresh_drop; die "could not put the new folder in place: the original was restored"; }
  restart_apps
  status_set '.snapshots.conversions[$id]={path:$p,kind:$k,old:$o,finished:$t}' --arg id "$(snap_id_for "$d")" --arg p "$d" --arg k "$kind" --arg o "$old" --arg t "$(date -Is)"
  if [ "$kind" = convert ] && [ "$pol" = --policy ]; then add_policy "$d"; fi
  log "$kind done: $d (original kept as $old)"
  echo "OK: $d is now $([ "$kind" = convert ] && echo a subvolume || echo a plain folder). The original is kept as $old until you remove it."
}

add_policy() {   # add_policy <dir>: default rollback policy for a folder (unless one exists)
  local d=$1 id; id=$(snap_id_for "$d")
  settings_update 'if ((.snapshots.policies // []) | map(.path) | index($p)) then . else .snapshots.enabled=true | .snapshots.policies=((.snapshots.policies // []) + [{id:$id,path:$p,enabled:true,every_hours:6,keep:{hourly:4,daily:7,weekly:4,monthly:0}}]) end' --arg p "$d" --arg id "$id"
}

cleanup_old() {   # cleanup_old <.mrb-old-... folder>
  local d=$1
  [[ "$(basename "$d")" =~ $OLD_RE ]] || die "that is not a folder left by a conversion"
  [ -d "$d" ] && [ ! -L "$d" ] || die "that folder does not exist"
  snap_supported "$d" || die "not on a btrfs pool"
  case "$(snap_mount "$d")/" in "$POOL_ROOT"/*) ;; *) die "not on a storage pool" ;; esac
  lock_for_work
  if snap_is_subvol "$d"; then snap_delete "$d" || die "could not delete the subvolume"; else rm -rf "$d" || die "could not delete the folder"; fi
  log "removed $d"; echo "OK: removed $d"
}

list_json() {
  local ad dirs d pend='[]' unc='[]' old='[]'
  ad=$(cfg .sources.appdata_dir); [ -z "$ad" ] && ad=$(jq -r '.appdata // empty' /boot/config/docker.json 2>/dev/null)
  dirs=$( { [ -n "$ad" ] && echo "$ad"; jq -r '(.snapshots.policies // [])[].path' "$MRB_CFG" | while read -r p; do dirname "$p"; done; } | sort -u)
  for d in $dirs; do
    [ -d "$d" ] || continue
    for f in "$d"/.mrb-old-*; do [ -d "$f" ] && [[ "$(basename "$f")" =~ $OLD_RE ]] && old=$(echo "$old" | jq --arg p "$f" '. + [$p]'); done
  done
  if [ -n "$ad" ] && [ -d "$ad" ] && snap_supported "$ad"; then
    for f in "$ad"/*/; do f=${f%/}; [ -d "$f" ] && [ ! -L "$f" ] && ! snap_is_subvol "$f" && unc=$(echo "$unc" | jq --arg p "$f" '. + [$p]'); done
  fi
  jq -n --argjson u "$unc" --argjson o "$old" --arg ad "$ad" '{appdata:$ad, unconverted:$u, old_folders:$o}'
}

case "$CMD" in
  plan)      plan_json "$DIR" convert ;;
  plan-unconvert) plan_json "$DIR" unconvert ;;
  convert)   swap_folder "$DIR" convert "${3:-}" ;;
  unconvert) swap_folder "$DIR" unconvert ;;
  cleanup)   cleanup_old "$DIR" ;;
  list)      list_json ;;
  reconcile)
    J=$(list_json); status_set '.snapshots.unconverted=$j.unconverted | .snapshots.old_folders=$j.old_folders' --argjson j "$J"
    if cfg_true .snapshots.auto_convert_new_apps; then
      for f in $(echo "$J" | jq -r '.unconverted[]'); do
        ( bash "$0" convert "$f" --policy ) >>"$MRB_LOG" 2>&1 && log "reconcile: converted $f" || log "reconcile: could not convert $f yet"
      done
      J=$(list_json); status_set '.snapshots.unconverted=$j.unconverted' --argjson j "$J"
    fi ;;
  *) echo "usage: $0 plan|plan-unconvert|convert|unconvert|cleanup|list|reconcile <folder>" >&2; exit 1 ;;
esac
