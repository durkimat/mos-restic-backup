#!/bin/bash
# mrb-tree.sh - sizes for the "What to back up" tree, one folder level at a time.
#
#   list <path>      JSON: the sub-folders of <path> with the size measured earlier (null until measured) and whether the
#                    folder is cloud-backed or network storage (never measured, never crawled). Read-only and quick.
#   measure <path>   measure every sub-folder of <path> (niced, a time limit each) and remember the sizes.
# Sizes are kept in $LOG_DIR/tree-cache.json as { "<path>": { "bytes": n, "at": "<time>" } }. Final line of measure: "OK: ..." or "FAILED: ...".
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init tree
CMD=${1:-}; P=${2:-}
CACHE=$LOG_DIR/tree-cache.json
LIMIT=${MRB_TREE_TIMEOUT:-60}

case "$P" in /*) ;; *) echo "FAILED: an absolute path is needed"; exit 1 ;; esac
case "/$P/" in */../*) echo "FAILED: bad path"; exit 1 ;; esac
P=$(readlink -f "$P" 2>/dev/null || echo "$P"); [ -d "$P" ] || { echo "FAILED: not a folder"; exit 1; }
is_net() { case "$(findmnt -n -o FSTYPE -T "$1" 2>/dev/null)" in fuse*|nfs*|cifs*|smb*) return 0 ;; esac; return 1; }
children() { find "$P" -mindepth 1 -maxdepth 1 -type d ! -name '.mrb-old-*' ! -name .snapshots -printf '%p\n' 2>/dev/null | sort; }

case "$CMD" in
list)
  C='{}'; [ -s "$CACHE" ] && C=$(cat "$CACHE")
  children | jq -R -s --argjson c "$C" --arg p "$P" --arg lock "$(flock -n /tmp/mrb-tree.lock true 2>/dev/null && echo 0 || echo 1)" '
    split("\n") | map(select(length>0)) as $d
    | {path:$p, measuring:($lock=="1"), dirs:[$d[] | {name:(split("/")|last), path:., bytes:($c[.].bytes // null), at:($c[.].at // null)}]}' > "$LOG_DIR/.tree-list.$$"
  # mark cloud-backed / network folders (a findmnt per folder: only the ones shown)
  NET=(); while read -r d; do [ -n "$d" ] && is_net "$d" && NET+=("$d"); done < <(children)
  jq --argjson net "$(printf '%s\n' "${NET[@]}" | jq -R . | jq -s 'map(select(length>0))')" '.dirs |= map(. + {net:(.path as $x | $net|index($x) != null)})' "$LOG_DIR/.tree-list.$$"; rm -f "$LOG_DIR/.tree-list.$$" ;;
measure)
  exec 8>/tmp/mrb-tree.lock; flock -n 8 || { echo "OK: already measuring"; exit 0; }
  [ -s "$CACHE" ] || echo '{}' > "$CACHE"
  n=0
  while read -r d; do
    [ -n "$d" ] || continue
    if is_net "$d"; then continue; fi
    b=$(timeout "$LIMIT" nice -n 10 ionice -c3 du -sxb "$d" 2>/dev/null | cut -f1)
    if [ -n "$b" ]; then jq --arg k "$d" --argjson b "$b" --arg t "$(date -Is)" '.[$k]={bytes:$b,at:$t}' "$CACHE" > "$CACHE.tmp" && mv "$CACHE.tmp" "$CACHE"; n=$((n+1))
    else log "tree: $d took longer than ${LIMIT}s: not measured"; fi
  done < <(children)
  echo "OK: measured $n folder(s) in $P" ;;
*) echo "FAILED: usage: list|measure <path>"; exit 1 ;;
esac
