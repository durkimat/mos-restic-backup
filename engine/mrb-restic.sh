#!/bin/bash
# mrb-restic.sh - run restic against a configured destination.
#   mrb-restic.sh local snapshots            the first "local" destination
#   mrb-restic.sh cloud snapshots            the first "offsite" destination (alias: offsite)
#   mrb-restic.sh <destination-id> ...       a destination by id (see settings.json)
#   mrb-restic.sh list                       show the destinations
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
where=${1:-}; shift
mrb_restic_prep || exit 1
if [ "$where" = list ] || [ -z "$where" ]; then for k in "${!D_ID[@]}"; do echo "${D_ID[$k]}  ${D_ROLE[$k]}  ${D_TYPE[$k]}  ${D_NAME[$k]}"; done; exit 0; fi
k=$(dest_find "$where"); [ -n "$k" ] || { echo "no enabled destination matches '$where' (try: $0 list)" >&2; exit 1; }
dest_opts "$k"; exec "$RESTIC" -r "${D_REPO[$k]}" "${DOPTS[@]}" "$@"
