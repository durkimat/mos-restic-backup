#!/bin/bash
# mrb-sizes.sh - measure what the backup covers so the page can show sizes: every appdata folder, extra folders,
# boot flash, and candidate exclusions (cache/log/build folders). Slow on big folders, so it runs in the background
# and writes $LOG_DIR/sizes.json (the page reads it with `mos-restic-backup --sizes`).
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init sizes
exec 9>/tmp/mrb-sizes.lock; flock -n 9 || { log "sizes already being measured"; exit 0; }
mrb_job sizes "Measuring folder sizes"
OUT=$LOG_DIR/sizes.json; TMP=$OUT.tmp
APPDATA=$(cfg .sources.appdata_dir); [ -z "$APPDATA" ] && APPDATA=$(jq -r '.appdata // empty' /boot/config/docker.json 2>/dev/null)
sz() { nice -n 10 ionice -c3 du -sxb "$1" 2>/dev/null | cut -f1; }
szt() { timeout "${MRB_SIZE_TIMEOUT:-900}" nice -n 10 ionice -c3 du -sxb "$1" 2>/dev/null | cut -f1; }      # same, gives up on enormous folders
DOCKER=${MRB_DOCKER:-docker}
: > "$TMP.items"
add() { jq -nc --arg k "$1" --arg p "$2" --arg b "${3:-0}" '{key:$k,path:$p,bytes:($b|tonumber)}' >> "$TMP.items"; }
log "measuring sizes"
cfg_true .sources.include_boot && add boot /boot "$(sz /boot)"
cfg_true .sources.include_docker_state && [ -d /var/lib/docker/mos ] && add docker_state /var/lib/docker/mos "$(sz /var/lib/docker/mos)"
if [ -n "$APPDATA" ] && [ -d "$APPDATA" ]; then for d in "$APPDATA"/*/; do [ -d "$d" ] && add "appdata:$(basename "$d")" "${d%/}" "$(sz "${d%/}")"; done; fi
while read -r p; do [ -n "$p" ] && [ -d "$p" ] && add "extra:$p" "$p" "$(sz "$p")"; done < <(cfg_list .sources.extra_paths)
# Folders the apps use that are NOT in the backup: the size is what decides whether to add them. Cloud-backed or network
# storage (rclone, mergerfs over a cloud, NFS, SMB) is never crawled: listing it can take hours and stall the pool.
EXTRA_JSON=$(jq -c '.sources.extra_paths // []' "$MRB_CFG")
for c in $("$DOCKER" ps -a --format '{{.Names}}' 2>/dev/null); do "$DOCKER" inspect "$c" 2>/dev/null; done | jq -rs --arg ad "$APPDATA" --argjson ex "$EXTRA_JSON" '
    [.[][]?|.Mounts[]?|select(.Type=="bind")|.Source]|unique[]
    | select(. as $p | ((($ad!="") and ($p==$ad or ($p|startswith($ad+"/")))) or ([$ex[]|. as $e|($p==$e or ($p|startswith($e+"/")))]|any)) | not)' > "$TMP.unc"
while read -r p; do
  [ -d "$p" ] || continue
  ft=$(findmnt -n -o FSTYPE -T "$p" 2>/dev/null)
  case "$ft" in
    fuse*|nfs*|cifs*|smb*) jq -nc --arg p "$p" --arg n "Cloud-backed or network storage ($ft): not measured, so it is never crawled" '{key:("uncovered:"+$p),path:$p,bytes:null,note:$n}' >> "$TMP.items" ;;
    *) b=$(szt "$p")
       if [ -n "$b" ]; then add "uncovered:$p" "$p" "$b"
       else jq -nc --arg p "$p" '{key:("uncovered:"+$p),path:$p,bytes:null,note:"Too big to measure quickly"}' >> "$TMP.items"; fi ;;
  esac
done < "$TMP.unc"; rm -f "$TMP.unc"
# candidate exclusions inside everything that is backed up
: > "$TMP.groups"
ROOTS=(); [ -d "$APPDATA" ] && ROOTS+=("$APPDATA"); while read -r p; do [ -d "$p" ] && ROOTS+=("$p"); done < <(cfg_list .sources.extra_paths)
# (no -xdev: every app folder is its own btrfs subvolume, which find -xdev would refuse to enter; cloud and network mounts are pruned instead)
group() {   # group <id> <title> <reason> <find name pattern...>
  local id=$1 title=$2 reason=$3; shift 3
  local total=0 n=0 b d expr=() first=1; : > "$TMP.ex"
  for pat in "$@"; do [ $first = 1 ] || expr+=(-o); expr+=(-name "$pat"); first=0; done
  while read -r d; do [ -z "$d" ] && continue; b=$(sz "$d"); total=$((total + ${b:-0})); n=$((n+1)); printf '%s\t%s\n' "${b:-0}" "$d" >> "$TMP.ex"; done < <(find "${ROOTS[@]}" -maxdepth 7 \( -name '.mrb-old-*' -o -name .snapshots -o -fstype fuse.rclone -o -fstype fuse.mergerfs -o -fstype nfs -o -fstype nfs4 -o -fstype cifs \) -prune -o -type d \( "${expr[@]}" \) -prune -print 2>/dev/null)
  local ex; ex=$(sort -rn "$TMP.ex" | head -5 | jq -R -s 'split("\n")|map(select(length>0)|split("\t")|{bytes:(.[0]|tonumber),path:.[1]})')
  jq -nc --arg id "$id" --arg t "$title" --arg r "$reason" --argjson n "$n" --argjson b "$total" --argjson pats "$(printf '%s\n' "$@" | jq -R . | jq -s .)" --argjson ex "${ex:-[]}" '{id:$id,title:$t,reason:$r,count:$n,bytes:$b,patterns:$pats,examples:$ex}' >> "$TMP.groups"; rm -f "$TMP.ex"
}
group caches "Caches and temporary files" "Rebuilt automatically when the program runs again." cache .cache tmp .tmp
group builds "Developer build and package folders" "Downloaded or built again with npm, gradle or pip." node_modules .gradle __pycache__ .venv
group logs "Log folders" "Only useful for troubleshooting, not needed to restore." log logs
group transcodes "Video thumbnails and transcoding" "Created again by the media server when needed." transcodes trickplay
jq -n --slurpfile i "$TMP.items" --slurpfile g "$TMP.groups" --arg now "$(date -Is)" '{measured:$now, items:$i, groups:$g}' > "$TMP" && mv "$TMP" "$OUT"
rm -f "$TMP.items" "$TMP.groups"; log "sizes written to $OUT"
