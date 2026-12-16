#!/bin/bash
# mrb-restic.sh - run restic against the configured repositories.
#   mrb-restic.sh local snapshots
#   mrb-restic.sh cloud restore latest --target /tmp/r --include /boot/config
# Works on a freshly installed MOS: needs settings.json (or defaults), the password file, the restic
# binary, and for "cloud" the rclone remote named in settings.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
where=${1:-}; shift
mrb_restic_prep || exit 1
case "$where" in
  local) [ -n "$LOCAL_REPO" ] || { echo "local repository not configured" >&2; exit 1; }; exec "$RESTIC" -r "$LOCAL_REPO" "$@" ;;
  cloud) [ -n "$CLOUD_REPO" ] || { echo "cloud repository not enabled in settings" >&2; exit 1; }; exec "$RESTIC" -r "$CLOUD_REPO" "${CLOUD_OPTS[@]}" "$@" ;;
  *) echo "usage: $0 local|cloud <restic arguments>" >&2; exit 1 ;;
esac
