#!/bin/bash
# install.sh - install the mos-restic-backup engine onto a MOS NAS (before the plugin package exists).
# Copies the scripts to the boot flash, keeps any existing settings.json, prints the next steps.
set -e
HERE=$(dirname "$(readlink -f "$0")")
DEST=${DEST:-/boot/optional/mos-restic-backup}
CONF=${CONF:-/boot/config/mos-restic-backup}
mkdir -p "$DEST" "$CONF"
install -m 755 "$HERE"/engine/mrb-*.sh "$DEST"/
install -m 644 "$HERE"/engine/settings.default.json "$HERE"/engine/mrb-*.jq "$DEST"/
install -m 755 "$HERE"/engine/mrb-*.py "$DEST"/
[ -e "$CONF/settings.json" ] || echo '{ "version": 1 }' > "$CONF/settings.json"
echo "Installed to $DEST (settings: $CONF/settings.json, not overwritten if present)."
echo "Next: put the repository password in $CONF/restic.pass (chmod 600), the restic binary at /boot/optional/bin/restic,"
echo "set the locations in settings.json, then: bash $DEST/mrb-backup.sh --dry-run  and  bash $DEST/mrb-apply-schedule.sh"
