#!/bin/bash
# mrb-browse.sh - read-only look inside a destination's repository (used by the plugin's Restore page). JSON output.
#   mrb-browse.sh snapshots <destination>            the restore points, newest first
#   mrb-browse.sh ls <destination> <snapshot> [path]  the contents of one folder inside a snapshot (default: top level)
#   mrb-browse.sh stats <destination>                snapshot count and stored size
# <destination> is an id from settings.json, or local / offsite (the first destination with that role).
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
cmd=${1:-}; where=${2:-}
jerr() { jq -n --arg e "$1" '{error:$e}'; exit 0; }
mrb_restic_prep 2>/tmp/mrb-browse.err || jerr "$(head -1 /tmp/mrb-browse.err)"
[ -n "$where" ] || where=local
k=$(dest_find "$where"); [ -n "$k" ] || jerr "no enabled destination matches '$where'"
case "$cmd" in
  snapshots)
    out=$(dest_restic "$k" snapshots --json --no-lock 2>/tmp/mrb-browse.err) || jerr "cannot read ${D_NAME[$k]}: $(tail -1 /tmp/mrb-browse.err | cut -c1-200)"
    echo "$out" | jq --arg d "${D_ID[$k]}" '{destination:$d, snapshots:(map({id, short_id, time, hostname, tags:(.tags//[]), paths,
        files:(.summary.total_files_processed // null), bytes:(.summary.total_bytes_processed // null), added:(.summary.data_added // null)}) | sort_by(.time) | reverse)}' ;;
  ls)
    snap=${3:-}; path=${4:-/}
    [[ "$snap" =~ ^[0-9a-f]{6,64}$|^latest$ ]] || jerr "bad snapshot id"
    case "$path" in /*) ;; *) jerr "path must be absolute" ;; esac
    out=$(dest_restic "$k" ls --json --no-lock "$snap" "$path" 2>/tmp/mrb-browse.err) || jerr "cannot list: $(tail -1 /tmp/mrb-browse.err | cut -c1-200)"
    echo "$out" | jq -s --arg p "$path" '{path:$p, items:([.[]|select(.message_type=="node" and .path!=$p)|{name, type, path, size:(.size//null), mtime}] | sort_by([(.type!="dir"), .name]))}' ;;
  stats)
    n=$(dest_restic "$k" snapshots --json --no-lock 2>/dev/null | jq 'length') || jerr "cannot read ${D_NAME[$k]}"
    sz=$(dest_restic "$k" stats --mode raw-data --json --no-lock 2>/dev/null | jq '.total_size // null')
    jq -n --argjson n "${n:-0}" --argjson s "${sz:-null}" '{snapshots:$n, size_bytes:$s}' ;;
  *) jerr "usage: snapshots|ls|stats" ;;
esac
