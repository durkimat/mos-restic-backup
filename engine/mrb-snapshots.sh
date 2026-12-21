#!/bin/bash
# mrb-snapshots.sh - rollback snapshots: scheduled history per folder, retention, browsing, file restore, whole-folder rollback.
#
#   run                          the scheduled job: snapshot every policy that is due, prune, refresh status, look for new app folders
#   create <policy> [manual|auto]    take a snapshot now (manual ones are never pruned)
#   delete <policy> <snapshot>       delete one snapshot
#   list                         JSON: pools, policies with their snapshots, unmanaged snapshots, unconverted folders
#   ls <policy> <snapshot> <path>    JSON: folder contents inside a snapshot (path relative to the folder, "/" for the top)
#   restore <policy> <snapshot> <custom|original> <target> <overwrite always|never> <dry 0|1> [--] <relative paths...>
#   rollback <policy> <snapshot>     replace the whole folder with the snapshot (the current one is kept as .mrb-old-...)
# Policies come from settings.json: snapshots.policies[] = {id, path, enabled, every_hours, keep{hourly,daily,weekly,monthly}}.
# Final line of the mutating commands: "OK: ..." or "FAILED: ..."; exit 0 / 1.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
. "$HERE/mrb-snap.sh"
mrb_log_init snapshots
CMD=${1:-}

die() { log "snapshots $CMD FAILED: $1"; echo "FAILED: $1"; exit 1; }
pol()   { jq -c --arg id "$1" '(.snapshots.policies // [])[] | select(.id==$id)' "$MRB_CFG"; }
polf()  { echo "$1" | jq -r "$2"; }
valid_snap() { [[ "$1" =~ $SNAP_STAMP_RE ]]; }
snap_path() { echo "$(snap_dir "$1")/rollback/$2/$3"; }       # <policy path> <policy id> <snapshot>

# ---- take, prune ---------------------------------------------------------------------------------------------------
take() {   # take <policy json> <auto|manual>
  local p=$1 tag=$2 path id d
  path=$(polf "$p" .path); id=$(polf "$p" .id)
  snap_is_subvol "$path" || { log "$id: $path is not a subvolume (convert it first)"; return 1; }
  d=$(snap_path "$path" "$id" "$(snap_stamp)_$tag")
  [ -e "$d" ] && { log "$id: a snapshot with this name exists (wait a second and try again)"; return 1; }
  mkdir -p "$(dirname "$d")" && snap_create_ro "$path" "$d" || { log "$id: snapshot failed"; return 1; }
  [ -n "$(snap_nested "$path")" ] && log "$id: note: subvolumes nested inside $path are not part of its snapshots"
  log "$id: snapshot $(basename "$d")"
}
prune() {   # prune <policy json>
  local p=$1 path id m keep n del=0
  path=$(polf "$p" .path); id=$(polf "$p" .id); m=$(snap_mount "$path")
  keep=$(snap_list "$id" "$m" | grep '_auto$' | snap_prune_keep "$(polf "$p" '.keep.hourly // 0')" "$(polf "$p" '.keep.daily // 0')" "$(polf "$p" '.keep.weekly // 0')" "$(polf "$p" '.keep.monthly // 0')")
  for n in $(snap_list "$id" "$m" | grep '_auto$'); do
    echo "$keep" | grep -qx "$n" && continue
    snap_delete "$(snap_path "$path" "$id" "$n")" && { log "$id: pruned $n"; del=$((del+1)); }
  done
}
due() {   # due <policy json>: 0 when a new automatic snapshot should be taken
  local p=$1 id path m newest e every
  id=$(polf "$p" .id); path=$(polf "$p" .path); m=$(snap_mount "$path"); every=$(polf "$p" '.every_hours // 6')
  newest=$(snap_list "$id" "$m" | grep '_auto$' | head -1); [ -z "$newest" ] && return 0
  e=$(snap_epoch "$newest"); [ -z "$e" ] && return 0
  [ $(( $(date +%s) - e )) -ge $(( every * 3600 - 300 )) ]
}

# ---- listing -------------------------------------------------------------------------------------------------------
snaps_json() {   # snaps_json <policy id> <mount>
  local n
  for n in $(snap_list "$1" "$2"); do
    jq -n --arg n "$n" --arg e "$(snap_epoch "$n")" '{name:$n, tag:($n|sub(".*_";"")), epoch:($e|tonumber), time:($e|tonumber|strflocaltime("%Y-%m-%dT%H:%M:%S"))}'
  done | jq -s .
}
POOLS_JSON=${MRB_POOLS_JSON:-/boot/config/pools.json}      # MOS's pool settings, including each pool's scrub schedule
pool_json() {   # pool_json <mount>
  local m=$1 st sum ds sd se dur sch
  st=$(btrfs scrub status "$m" 2>/dev/null); sum=$(echo "$st" | sed -n 's/^Error summary: *//p'); ds=$(btrfs device stats "$m" 2>/dev/null | awk '$2!=0{n++} END{print n+0}')
  sd=$(echo "$st" | sed -n 's/^Scrub started: *//p'); se=""; [ -n "$sd" ] && se=$(date -d "$sd" +%s 2>/dev/null)
  dur=$(echo "$st" | sed -n 's/^Duration: *//p')
  # MOS keeps a cron text per pool (day names such as WED are turned into numbers so the page can read it)
  sch=$(jq -c --arg n "$(basename "$m")" '[.[]?|select(.name==$n)][0].config.scrub // {}' "$POOLS_JSON" 2>/dev/null || echo '{}')
  jq -n --arg m "$m" --arg f "$(snap_fstype "$m")" --arg pr "$(snap_provider "$m")" --arg sz "$(df -B1 --output=size "$m" | tail -1)" --arg fr "$(df -B1 --output=avail "$m" | tail -1)" \
        --arg ss "$(echo "$st" | sed -n 's/^Status: *//p')" --arg sd "$sd" --arg se "$se" --arg du "$dur" --arg sm "$sum" --argjson de "${ds:-0}" --argjson sch "${sch:-{\}}" '
    def dayno: ascii_upcase | gsub("SUN";"0") | gsub("MON";"1") | gsub("TUE";"2") | gsub("WED";"3") | gsub("THU";"4") | gsub("FRI";"5") | gsub("SAT";"6");
    {mount:$m, fstype:$f, provider:$pr, size:($sz|tonumber), free:($fr|tonumber), free_percent:((($fr|tonumber)*100/($sz|tonumber))|floor),
     scrub:{status:($ss|if .=="" then "never" else . end), started:$sd, started_epoch:($se|if .=="" then null else tonumber end), duration:$du, summary:$sm,
            mos_schedule:{enabled:($sch.enabled // false), cron:(($sch.schedule // "")|dayno)}}, device_errors:$de}'
}
list_json() {
  local mounts m pj='[]' pols='[]' orph='[]' p id path mm k
  mounts=$( { snap_pools; \
              jq -r '(.snapshots.policies // [])[].path' "$MRB_CFG" | while read -r x; do snap_mount "$x"; done; } | sort -u | grep -v '^$')
  for m in $mounts; do snap_supported "$m" && pj=$(echo "$pj" | jq --argjson o "$(pool_json "$m")" '. + [$o]'); done
  while read -r p; do
    [ -z "$p" ] && continue
    id=$(polf "$p" .id); path=$(polf "$p" .path); mm=$(snap_mount "$path"); [ -z "$mm" ] && mm=/nonexistent
    pols=$(echo "$pols" | jq --argjson p "$p" --argjson s "$(snaps_json "$id" "$mm")" --argjson sv "$(snap_is_subvol "$path" && echo true || echo false)" \
      '. + [$p + {is_subvolume:$sv, snapshots:$s, count:($s|length), newest:($s[0].time // null), newest_epoch:($s[0].epoch // null)}]')
  done < <(jq -c '(.snapshots.policies // [])[]' "$MRB_CFG")
  for m in $(echo "$pj" | jq -r '.[].mount'); do      # snapshot folders no policy owns any more
    for k in "$m/$SNAPDIR_NAME"/rollback/*/; do
      k=${k%/}; [ -d "$k" ] || continue; id=$(basename "$k")
      echo "$pols" | jq -e --arg id "$id" 'map(.id)|index($id)' >/dev/null && continue
      orph=$(echo "$orph" | jq --arg id "$id" --arg m "$m" --argjson s "$(snaps_json "$id" "$m")" '. + [{id:$id, mount:$m, snapshots:$s, count:($s|length)}]')
    done
  done
  jq -n --argjson pools "$pj" --argjson pols "$pols" --argjson orph "$orph" --argjson sv "$(bash "$HERE/mrb-subvol.sh" list)" --argjson cfg "$(jq -c '.snapshots | {enabled, auto_convert_new_apps, min_free_percent, backup_source}' "$MRB_CFG")" \
    '{pools:$pools, policies:$pols, unmanaged:$orph, unconverted:$sv.unconverted, old_folders:$sv.old_folders, appdata:$sv.appdata, settings:$cfg}'
}
refresh_status() { status_set '.snapshots.summary=$s | .snapshots.checked=$t' --argjson s "$(list_json | jq -c '{pools:[.pools[]|{mount,free_percent,scrub,device_errors}], policies:[.policies[]|{id,path,enabled,is_subvolume,count,newest_epoch,every_hours}], unconverted:(.unconverted|length)}')" --arg t "$(date -Is)"; }

# ---- the scheduled job -----------------------------------------------------------------------------------------------
run_job() {
  cfg_true .snapshots.enabled || { log "snapshots are off: nothing to do"; return 0; }
  local minfree p id path en free taken=0 fail=0
  minfree=$(cfg .snapshots.min_free_percent); minfree=${minfree:-10}
  while read -r p; do
    [ -z "$p" ] && continue
    id=$(polf "$p" .id); path=$(polf "$p" .path); en=$(polf "$p" '.enabled // true')
    [ "$en" = true ] || continue
    [ -d "$path" ] || { log "$id: $path is missing"; continue; }
    snap_is_subvol "$path" || { log "$id: $path is not a subvolume yet"; continue; }
    free=$(snap_free_percent "$path")
    if [ -n "$free" ] && [ "$free" -lt "$minfree" ]; then
      log "$id: pool has only $free% free: snapshots paused"; mrb_alert "snapshots_space" "Snapshots are paused: the pool holding $path has only $free% free"; prune "$p"; continue
    fi
    mrb_alert_clear snapshots_space
    if due "$p"; then take "$p" auto && taken=$((taken+1)) || fail=1; fi
    prune "$p"
  done < <(jq -c '(.snapshots.policies // [])[]' "$MRB_CFG")
  [ $fail = 0 ] && mrb_alert_clear snapshots || mrb_alert snapshots "A scheduled snapshot failed (see the snapshots log)"
  bash "$HERE/mrb-subvol.sh" reconcile >>"$MRB_LOG" 2>&1
  refresh_status; log "run finished: $taken snapshot(s) taken"
}

# ---- restore files, roll back ----------------------------------------------------------------------------------------------
resolve() {   # resolve <policy id> <snapshot>: sets PJ, PPATH, SNAP (die when invalid)
  PJ=$(pol "$1"); [ -n "$PJ" ] || die "unknown snapshot policy"
  valid_snap "$2" || die "bad snapshot name"
  PPATH=$(polf "$PJ" .path); SNAP=$(snap_path "$PPATH" "$1" "$2")
  snap_is_subvol "$SNAP" || die "that snapshot no longer exists"
}
safe_rel() { case "$1" in /*|*..*|"") return 1 ;; esac; [ "$(readlink -f "$SNAP/$1")" = "$SNAP/${1%/}" ] || [ -e "$SNAP/$1" ]; }

ls_snapshot() {   # ls_snapshot <policy> <snapshot> <relpath>
  resolve "$1" "$2"
  local rel=${3#/} dir; rel=${rel%/}
  case "$rel" in *..*) die "bad path" ;; esac
  dir=$(readlink -f "$SNAP/$rel"); case "$dir/" in "$SNAP"/*) ;; *) die "bad path" ;; esac
  [ -d "$dir" ] || die "not a folder"
  find "$dir" -mindepth 1 -maxdepth 1 -printf '%f\t%y\t%s\t%T@\n' 2>/dev/null | sort \
    | jq -R -s --arg p "/$rel" 'split("\n")|map(select(length>0)|split("\t"))|{path:$p, items:map({name:.[0], type:(if .[1]=="d" then "dir" else "file" end), size:(.[2]|tonumber), mtime:(.[3]|tonumber|floor)})}'
}

restore_files() {   # restore_files <policy> <snapshot> <mode> <target> <overwrite> <dry> -- <relative paths...>
  local id=$1 sn=$2 mode=$3 target=${4%/} ow=$5 dry=$6; shift 7
  resolve "$id" "$sn"
  local rel src dst n=0 bytes=0 cp=(cp -a --reflink=auto)
  [ "$ow" = never ] && cp+=(-n)
  [ $# -gt 0 ] || set -- ""                      # nothing ticked: the whole folder
  case "$mode" in
    original) base=$PPATH ;;
    custom) case "$target" in /*) ;; *) die "choose a folder to restore into" ;; esac
      case "$target" in ""|/|/boot*|/proc*|/sys*|/dev*|/bin*|/sbin*|/lib*|/usr*|/etc*|/var*|/root*|/run*) die "refusing to restore into $target" ;; esac
      [ -d "$(dirname "$target")" ] || die "the parent folder of $target does not exist"
      base=$target$PPATH ;;
    *) die "unknown restore mode" ;;
  esac
  for rel in "$@"; do
    rel=${rel#/}; rel=${rel%/}
    case "$rel" in *..*) die "bad path: $rel" ;; esac
    [ -z "$rel" ] || [ -e "$SNAP/$rel" ] || die "not in that snapshot: $rel"
    src=$SNAP${rel:+/$rel}; dst=$base${rel:+/$rel}
    n=$((n+1)); bytes=$((bytes + $(du -sb "$src" 2>/dev/null | cut -f1)))
    [ "$dry" = 1 ] && continue
    mkdir -p "$(dirname "$dst")" || die "cannot create $(dirname "$dst")"
    if [ -d "$src" ]; then mkdir -p "$dst" && "${cp[@]}" "$src"/. "$dst"/ 2>>"$MRB_LOG" || die "copy failed for $rel"
    else "${cp[@]}" "$src" "$dst" 2>>"$MRB_LOG" || die "copy failed for $rel"; fi
  done
  [ "$dry" = 1 ] && { echo "OK: dry run: would restore $n item(s) ($((bytes/1000000)) MB) into $base. Nothing was written."; return 0; }
  log "restored $n item(s) from $sn into $base"; echo "OK: restored $n item(s) ($((bytes/1000000)) MB) from $sn into $base"
}

rollback() {   # rollback <policy> <snapshot>
  resolve "$1" "$2"
  lock_for_work; mrb_atexit 'restart_apps'
  local old name parent ts; name=$(basename "$PPATH"); parent=$(dirname "$PPATH"); ts=$(snap_stamp); old="$parent/.mrb-old-$name-$ts"
  snap_is_subvol "$PPATH" || die "$PPATH is not a subvolume"
  [ -z "$(snap_nested "$PPATH")" ] || die "$PPATH contains subvolumes of its own (their data is not part of its snapshots): roll those back one by one"
  stop_apps_using "$PPATH"
  mv "$PPATH" "$old" || die "could not move the current folder aside"
  if ! snap_create_rw "$SNAP" "$PPATH"; then mv "$old" "$PPATH"; die "could not create the folder from the snapshot: the current folder was put back"; fi
  restart_apps
  status_set '.snapshots.conversions[$id]={path:$p,kind:"rollback",old:$o,snapshot:$s,finished:$t}' --arg id "$(snap_id_for "$PPATH")" --arg p "$PPATH" --arg o "$old" --arg s "$2" --arg t "$(date -Is)"
  log "rolled back $PPATH to $2 (previous state kept as $old)"
  echo "OK: $PPATH is back to how it was at $2. The state before the rollback is kept as $old until you remove it."
}

case "$CMD" in
  run) mrb_job snapshots "Snapshots"; run_job ;;
  create) PJ=$(pol "$2"); [ -n "$PJ" ] || die "unknown snapshot policy"; take "$PJ" "${3:-manual}" && { refresh_status; echo "OK: snapshot taken"; } || die "the snapshot failed" ;;
  delete) PJ=$(pol "$2"); [ -n "$PJ" ] || die "unknown snapshot policy"; valid_snap "$3" || die "bad snapshot name"
          snap_delete "$(snap_path "$(polf "$PJ" .path)" "$2" "$3")" && { log "deleted $2/$3"; refresh_status; echo "OK: deleted $3"; } || die "could not delete that snapshot" ;;
  list) list_json ;;
  ls) ls_snapshot "$2" "$3" "${4:-/}" ;;
  restore) shift; restore_files "$@" ;;
  rollback) rollback "$2" "$3" ;;
  *) echo "usage: $0 run|create|delete|list|ls|restore|rollback" >&2; exit 1 ;;
esac
