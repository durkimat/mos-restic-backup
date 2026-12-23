#!/bin/bash
# snapshots.test.sh - snapshot library, backup-from-snapshot, conversion, rollback and retention on a throw-away btrfs image.
# Needs root, loop devices, btrfs-progs, unshare and restic (RESTIC_BIN, default /boot/optional/bin/restic); skips otherwise.
# Touches nothing outside a temp folder; docker is replaced by a stub that logs the calls it receives.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
RB=${RESTIC_BIN:-/boot/optional/bin/restic}
[ "$(id -u)" = 0 ] && command -v mkfs.btrfs >/dev/null && command -v unshare >/dev/null && [ -r "$RB" ] || { echo "SKIP: needs root, btrfs-progs, unshare and restic"; exit 0; }
T=$(mktemp -d); M=$T/pool
cleanup() { umount "$M" 2>/dev/null || umount -l "$M" 2>/dev/null; rm -rf "$T"; }; trap cleanup EXIT
truncate -s 600M "$T/pool.img" && mkfs.btrfs -q -f "$T/pool.img" && mkdir "$M" && mount -o loop "$T/pool.img" "$M" || { echo "SKIP: cannot mount a loop btrfs here"; exit 0; }
cp "$RB" "$T/restic"; chmod +x "$T/restic"; echo test-password-123456 > "$T/pw"; mkdir -p "$T/log" "$T/bin"

# ---- data: appdata with a subvolume app (with a nested subvolume), a plain-folder app, and a docker stub ----
AD=$M/appdata; mkdir -p "$AD/plain"; btrfs subvolume create "$AD/app1" >/dev/null; btrfs subvolume create "$AD/app1/nested" >/dev/null
echo one > "$AD/app1/a.txt"; echo nest > "$AD/app1/nested/n.txt"; echo pl > "$AD/plain/p.txt"
mkdir -p "$T/ext"; echo ext > "$T/ext/e.txt"        # a folder that is NOT on btrfs (the temp dir)
cat > "$T/bin/docker" <<'STUB'
#!/bin/bash
# fake docker: containers come from $DK_CONTAINERS ("name:bindpath" per line); every call is logged
echo "$*" >> "$DK_LOG"
case "$1" in
  ps) cut -d: -f1 "$DK_CONTAINERS" ;;
  inspect) if [ "$2" = -f ]; then echo true; else n=$2; b=$(grep "^$n:" "$DK_CONTAINERS" | cut -d: -f2); echo "[{\"Name\":\"/$n\",\"Mounts\":[{\"Type\":\"bind\",\"Source\":\"$b\"}]}]"; fi ;;
esac
exit 0
STUB
chmod +x "$T/bin/docker"
export MRB_POOL_ROOT=$T DK_LOG=$T/docker.log DK_CONTAINERS=$T/containers MRB_DOCKER=$T/bin/docker
printf 'app1c:%s\nplainc:%s\nextc:%s\n' "$AD/app1" "$AD/plain" "$T/ext" > "$DK_CONTAINERS"

settings() {   # settings <snapshots-json> <stop_containers-json>
  cat > "$T/settings.json" <<JSON
{"enabled":true,"password_file":"$T/pw","restic_binary":"$T/restic","log_dir":"$T/log","cache_dir":"$T/cache",
 "sources":{"include_boot":false,"include_docker_state":false,"appdata_dir":"$AD","extra_paths":["$T/ext"]},"alerts":{"notify":false},
 "stop_containers":$2,"snapshots":$1,
 "destinations":[{"id":"loc","name":"Scratch","role":"local","type":"folder","path":"$T/repo"}]}
JSON
}
export MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json MRB_MAILBOX=$T/mb.json
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }

# ---- library ----
( . "$ENG/mrb-lib.sh"; . "$ENG/mrb-snap.sh"
  snap_is_subvol "$AD/app1" && echo SUB_OK; snap_is_subvol "$AD/plain" || echo PLAIN_OK
  [ "$(snap_root_of "$AD/plain/p.txt" 2>/dev/null)" = "$M" ] && echo ROOT_OK
  [ "$(snap_root_of "$AD/app1")" = "$AD/app1" ] && echo SELF_OK
  [ "$(snap_nested "$AD" | tr '\n' ' ')" = "$AD/app1 $AD/app1/nested " ] && echo NESTED_OK
  [ -z "$(snap_nested "$AD/plain")" ] && echo NONESTED_OK
  [ "$(snap_provider "$M")" = btrfs ] && [ "$(snap_provider "$T/ext")" != btrfs ] && echo PROV_OK
) > "$T/lib.out" 2>&1
for k in SUB_OK PLAIN_OK ROOT_OK SELF_OK NESTED_OK NONESTED_OK PROV_OK; do grep -q "^$k" "$T/lib.out" && ok "lib $k" || { bad "lib $k"; cat "$T/lib.out"; }; done

# retention: 10 hourly snapshots over 2 days, keep 3 hourly + 2 daily
KEEP=$( . "$ENG/mrb-lib.sh"; . "$ENG/mrb-snap.sh"
  for d in 20261215T230000 20261215T180000 20261215T060000 20261214T230000 20261214T120000 20261213T230000; do echo "${d}_auto"; done | snap_prune_keep 2 2 0 0 | tr '\n' ' ')
t "prune keeps newest 2 hourly + 2 daily" "20261215T230000_auto 20261215T180000_auto 20261214T230000_auto " "$KEEP"

# ---- backup from snapshot ----
settings '{"backup_source":{"enabled":true,"container_mode":"pause"}}' '["app1c","plainc","extc"]'
: > "$DK_LOG"; bash "$ENG/mrb-backup.sh" --local >/dev/null 2>&1
t "snapshot backup ok" ok "$(jq -r '.backup.destinations.loc.result' "$T/log/status.json")"
t "snapshot source used" true "$(jq -r '.backup.snapshot_source.used' "$T/log/status.json")"
grep -q '^pause app1c' "$DK_LOG" && grep -q '^unpause app1c' "$DK_LOG" && ok "app on a subvolume was paused and resumed" || bad "app on a subvolume was paused and resumed"
grep -q '^stop .*app1c' "$DK_LOG" && bad "subvolume app must not be stopped" || ok "subvolume app was not stopped"
grep -q '^stop .*extc' "$DK_LOG" && ok "app on a non-snapshot folder is stopped instead" || bad "app on a non-snapshot folder is stopped instead"
grep -q '^start extc' "$DK_LOG" && ok "and restarted" || bad "and restarted"
[ -z "$(ls -A "$M/.snapshots/backup" 2>/dev/null)" ] && ok "backup snapshots deleted afterwards" || bad "backup snapshots deleted afterwards"
S=$(bash "$ENG/mrb-browse.sh" snapshots local | jq -r '.snapshots[0].short_id')
LS=$("$T/restic" -r "$T/repo" --password-file "$T/pw" ls "$S" 2>/dev/null)
echo "$LS" | grep -qx "$AD/app1/a.txt" && ok "repository holds the original path (not the snapshot path)" || bad "repository holds the original path"
echo "$LS" | grep -qx "$AD/app1/nested/n.txt" && ok "nested subvolume content is included" || bad "nested subvolume content is included"
echo "$LS" | grep -qx "$AD/plain/p.txt" && ok "plain-folder app is included" || bad "plain-folder app is included"
echo "$LS" | grep -q '\.snapshots' && bad "no snapshot folder in the backup" || ok "no snapshot folder in the backup"
bash "$ENG/mrb-backup.sh" --local >/dev/null 2>&1
S2=$(bash "$ENG/mrb-browse.sh" snapshots local | jq -r --arg s "$S" '[.snapshots[]|select(.short_id!=$s)][0].short_id')
ALLD=$("$T/restic" -r "$T/repo" --password-file "$T/pw" diff "$S" "$S2" 2>/dev/null | grep -E '^[+M-] ')
DIFF=$(echo "$ALLD" | grep -c "$AD"); [ -n "$ALLD" ] || DIFF=-1      # the state files do change every run: an empty diff means the check itself failed
[ "$DIFF" = 0 ] && ok "second run sees the files as unchanged (snapshots keep inode numbers)" || bad "second run sees the files as unchanged ($DIFF changed)"

# ---- disabled: old behaviour ----
settings '{"backup_source":{"enabled":false}}' '["app1c"]'
: > "$DK_LOG"; bash "$ENG/mrb-backup.sh" --local >/dev/null 2>&1
grep -q '^stop .*app1c' "$DK_LOG" && ok "snapshots off: containers are stopped as before" || bad "snapshots off: containers are stopped as before"
grep -q '^pause' "$DK_LOG" && bad "snapshots off: nothing is paused" || ok "snapshots off: nothing is paused"

# ---- live mode: nothing paused or stopped ----
settings '{"backup_source":{"enabled":true,"container_mode":"live"}}' '["app1c"]'
: > "$DK_LOG"; bash "$ENG/mrb-backup.sh" --local >/dev/null 2>&1
grep -qE '^(pause|stop) ' "$DK_LOG" && bad "live mode: no interruption" || ok "live mode: no interruption"


# ---- conversion: plain folder -> subvolume ----
settings '{}' '[]'
SV() { bash "$ENG/mrb-subvol.sh" "$@" 2>&1 | tail -1; }
P=$(bash "$ENG/mrb-subvol.sh" plan "$AD/plain")
t "plan is ok for a plain folder" true "$(echo "$P" | jq -r .ok)"
t "plan lists the app that uses it" plainc "$(echo "$P" | jq -r '.apps[0]')"
t "plan refuses a folder that is already a subvolume" false "$(bash "$ENG/mrb-subvol.sh" plan "$AD/app1" | jq -r .ok)"
t "plan refuses a folder that is not on btrfs" false "$(bash "$ENG/mrb-subvol.sh" plan "$T/ext" | jq -r .ok)"
t "plan refuses the pool itself" false "$(bash "$ENG/mrb-subvol.sh" plan "$M" | jq -r .ok)"
t "plan refuses a relative path" false "$(bash "$ENG/mrb-subvol.sh" plan "appdata/plain" | jq -r .ok)"
mkdir -p "$AD/links" "$M/media"; echo big > "$M/media/m.bin"; ln "$M/media/m.bin" "$AD/links/m.bin"
t "plan refuses hardlinks to outside the folder" false "$(bash "$ENG/mrb-subvol.sh" plan "$AD/links" | jq -r .ok)"
rm -rf "$AD/links" "$M/media"
# conversion keeps content, perms, hidden files, hardlinks inside the folder
mkdir -p "$AD/plain/sub"; echo h > "$AD/plain/.hidden"; echo i > "$AD/plain/sub/i"; ln "$AD/plain/sub/i" "$AD/plain/i2"; chmod 750 "$AD/plain"; chown 1234:5678 "$AD/plain"
: > "$DK_LOG"
OUT=$(SV convert "$AD/plain" --policy); case "$OUT" in OK:*) ok "convert finished";; *) bad "convert finished: $OUT";; esac
. "$ENG/mrb-lib.sh" >/dev/null 2>&1; . "$ENG/mrb-snap.sh"
mrb_atexit cleanup   # the library replaces the EXIT trap, which left the disk image mounted
snap_is_subvol "$AD/plain" && ok "folder is now a subvolume" || bad "folder is now a subvolume"
[ "$(cat "$AD/plain/p.txt")" = pl ] && [ "$(cat "$AD/plain/.hidden")" = h ] && ok "content and hidden files kept" || bad "content and hidden files kept"
[ "$(stat -c %i "$AD/plain/i2")" = "$(stat -c %i "$AD/plain/sub/i")" ] && ok "hardlinks inside the folder kept" || bad "hardlinks inside the folder kept"
t "owner and mode kept" "1234:5678 750" "$(stat -c '%u:%g %a' "$AD/plain")"
grep -q '^stop .*plainc' "$DK_LOG" && grep -q '^start plainc' "$DK_LOG" && ok "the app was stopped and started again" || bad "the app was stopped and started again"
grep -q '^stop .*app1c' "$DK_LOG" && bad "other apps are left alone" || ok "other apps are left alone"
OLD=$(ls -d "$AD"/.mrb-old-plain-* 2>/dev/null | head -1); [ -d "$OLD" ] && ok "original kept as a hidden folder" || bad "original kept as a hidden folder"
t "no temporary folder left" 0 "$(ls -d "$AD"/.mrb-new-* 2>/dev/null | wc -l)"
t "a policy was added" "$AD/plain" "$(jq -r '.snapshots.policies[0].path' "$T/settings.json")"
t "list shows the old folder" "$OLD" "$(bash "$ENG/mrb-subvol.sh" list | jq -r '.old_folders[0]')"
# the backup does not see the hidden old folder
settings '{"backup_source":{"enabled":true}}' '[]'; bash "$ENG/mrb-backup.sh" --local >/dev/null 2>&1
S3=$(bash "$ENG/mrb-browse.sh" snapshots local | jq -r '.snapshots[0].short_id')
"$T/restic" -r "$T/repo" --password-file "$T/pw" ls "$S3" 2>/dev/null | grep -q 'mrb-old' && bad "backup ignores .mrb-old folders" || ok "backup ignores .mrb-old folders"
"$T/restic" -r "$T/repo" --password-file "$T/pw" ls "$S3" 2>/dev/null | grep -qx "$AD/plain/p.txt" && ok "converted app is still backed up (from its own snapshot)" || bad "converted app is still backed up"
# cleanup is strict
t "cleanup refuses other folders" "FAILED: that is not a folder left by a conversion" "$(SV cleanup "$AD/app1")"
case "$(SV cleanup "$OLD")" in OK:*) ok "cleanup removes the old folder";; *) bad "cleanup removes the old folder";; esac
[ ! -e "$OLD" ] && ok "old folder gone" || bad "old folder gone"
# reconcile lists the new plain folder
mkdir -p "$AD/newapp"; echo x > "$AD/newapp/x"
t "reconcile finds the unconverted app" "$AD/newapp" "$(bash "$ENG/mrb-subvol.sh" list | jq -r '.unconverted[0]')"
settings '{"auto_convert_new_apps":true}' '[]'; bash "$ENG/mrb-subvol.sh" reconcile >/dev/null 2>&1
snap_is_subvol "$AD/newapp" && ok "auto-convert converts a new app folder" || bad "auto-convert converts a new app folder"
# convert back
OUT=$(SV unconvert "$AD/newapp"); case "$OUT" in OK:*) ok "unconvert finished";; *) bad "unconvert finished: $OUT";; esac
snap_is_subvol "$AD/newapp" && bad "folder is plain again" || ok "folder is plain again"
[ "$(cat "$AD/newapp/x")" = x ] && ok "content kept after converting back" || bad "content kept after converting back"
for o in "$AD"/.mrb-old-*; do [ -d "$o" ] && SV cleanup "$o" >/dev/null; done
t "all old folders removed (subvolumes too)" 0 "$(ls -d "$AD"/.mrb-old-* 2>/dev/null | wc -l)"
# refuses while a backup is running
exec 9>/tmp/mrb-backup.lock; flock -n 9
t "convert refuses while a backup runs" "FAILED: a backup is running: try again when it has finished" "$(SV convert "$AD/newapp")"
flock -u 9; exec 9>&-


# ---- rollback snapshots: policies, retention, browse, restore, rollback ----
POL='{"enabled":true,"min_free_percent":1,"policies":[{"id":"app1","path":"'$AD'/app1","enabled":true,"every_hours":6,"keep":{"hourly":0,"daily":2,"weekly":0,"monthly":0}}]}'
settings "$POL" '[]'
SN() { bash "$ENG/mrb-snapshots.sh" "$@" 2>&1; }
RB_DIR=$M/.snapshots/rollback/app1
for st in 20261210T230000 20261211T230000 20261211T120000 20261212T230000; do btrfs subvolume snapshot -r "$AD/app1" "$RB_DIR/${st}_auto" >/dev/null 2>&1 || { mkdir -p "$RB_DIR"; btrfs subvolume snapshot -r "$AD/app1" "$RB_DIR/${st}_auto" >/dev/null; }; done
btrfs subvolume snapshot -r "$AD/app1" "$RB_DIR/20261201T010101_manual" >/dev/null
SN run >/dev/null
N=$(ls "$RB_DIR" | wc -l); KEPT=$(ls "$RB_DIR" | tr '\n' ' ')
t "run: took one new snapshot, pruned to newest-per-day (2 days) plus the manual one" 3 "$N"
echo "$KEPT" | grep -q 20261201T010101_manual && ok "manual snapshots are never pruned" || bad "manual snapshots are never pruned"
echo "$KEPT" | grep -q 20261212T230000_auto && ok "latest day-before kept" || bad "latest day-before kept ($KEPT)"
SN run >/dev/null; t "run again: nothing is due" 3 "$(ls "$RB_DIR" | wc -l)"
L=$(SN list)
t "list: provider" btrfs "$(echo "$L" | jq -r '.pools[0].provider')"
t "list: policy is a subvolume" true "$(echo "$L" | jq -r '.policies[0].is_subvolume')"
t "list: snapshot count" 3 "$(echo "$L" | jq -r '.policies[0].count')"
t "list: manual snapshot tagged" manual "$(echo "$L" | jq -r '[.policies[0].snapshots[]|select(.name|endswith("_manual"))][0].tag')"
mkdir -p "$AD/app1/docs"; echo doc > "$AD/app1/docs/d.txt"; sleep 1
MAN=$(SN create app1 manual | tail -1); case "$MAN" in OK:*) ok "manual snapshot";; *) bad "manual snapshot: $MAN";; esac
NEW=$(ls "$RB_DIR" | grep _manual | sort | tail -1)
# change the live folder after the snapshot, then browse and restore
echo changed > "$AD/app1/a.txt"; echo extra > "$AD/app1/extra.txt"
t "browse lists the files at the time of the snapshot" "a.txt docs nested" "$(SN ls app1 "$NEW" / | jq -r '[.items[].name]|sort|join(" ")')"
t "browse rejects ../" "FAILED: bad path" "$(SN ls app1 "$NEW" ../.. | tail -1)"
t "browse rejects a bad snapshot name" "FAILED: bad snapshot name" "$(SN ls app1 '../x' / | tail -1)"
D=$(SN restore app1 "$NEW" custom "$T/rout" always 1 -- a.txt | tail -1); case "$D" in "OK: Preview"*) ok "restore dry run";; *) bad "restore dry run: $D";; esac
[ ! -e "$T/rout" ] && ok "dry run wrote nothing" || bad "dry run wrote nothing"
SN restore app1 "$NEW" custom "$T/rout" always 0 -- a.txt docs >/dev/null
[ "$(cat "$T/rout$AD/app1/a.txt")" = one ] && [ "$(cat "$T/rout$AD/app1/docs/d.txt")" = doc ] && ok "files restored to a staging folder (files and a folder)" || bad "files restored to a staging folder"
[ "$(cat "$AD/app1/a.txt")" = changed ] && ok "live file untouched by a staged restore" || bad "live file untouched by a staged restore"
SN restore app1 "$NEW" original "" never 0 -- a.txt >/dev/null; t "overwrite=never keeps the live file" changed "$(cat "$AD/app1/a.txt")"
SN restore app1 "$NEW" original "" always 0 -- a.txt >/dev/null; t "overwrite=always replaces it" one "$(cat "$AD/app1/a.txt")"
t "restore refuses /etc" "FAILED: refusing to restore into /etc" "$(SN restore app1 "$NEW" custom /etc always 0 -- a.txt | tail -1)"
t "restore refuses .." "FAILED: bad path: ../x" "$(SN restore app1 "$NEW" custom "$T/rout2" always 0 -- ../x | tail -1)"
# whole-folder rollback (refused while the folder holds subvolumes of its own)
t "rollback refuses a folder with nested subvolumes" yes "$(SN rollback app1 "$NEW" | tail -1 | grep -q 'contains subvolumes of its own' && echo yes)"
btrfs subvolume delete "$AD/app1/nested" >/dev/null
echo changed > "$AD/app1/a.txt"; echo extra > "$AD/app1/extra.txt"; : > "$DK_LOG"
R=$(SN rollback app1 "$NEW" | tail -1); case "$R" in OK:*) ok "rollback finished";; *) bad "rollback finished: $R";; esac
[ "$(cat "$AD/app1/a.txt")" = one ] && [ ! -e "$AD/app1/extra.txt" ] && ok "folder is back to the snapshot state" || bad "folder is back to the snapshot state"
snap_is_subvol "$AD/app1" && ok "rolled-back folder is a subvolume" || bad "rolled-back folder is a subvolume"
ROLD=$(ls -d "$AD"/.mrb-old-app1-* | head -1); [ "$(cat "$ROLD/extra.txt")" = extra ] && ok "state before the rollback is kept" || bad "state before the rollback is kept"
grep -q '^stop .*app1c' "$DK_LOG" && grep -q '^start app1c' "$DK_LOG" && ok "app was stopped and started again" || bad "app was stopped and started again"
sleep 1; t "the policy keeps working on the new subvolume" OK "$(SN create app1 manual | tail -1 | cut -c1-2)"
t "cleanup removes the pre-rollback folder" OK "$(SV cleanup "$ROLD" | cut -c1-2)"
exec 9>/tmp/mrb-backup.lock; flock -n 9
t "rollback refuses while a backup runs" "FAILED: a backup is running: try again when it has finished" "$(SN rollback app1 "$NEW" | tail -1)"
flock -u 9; exec 9>&-
t "delete a snapshot" "OK: deleted $NEW" "$(SN delete app1 "$NEW" | tail -1)"
t "delete rejects a bad name" "FAILED: bad snapshot name" "$(SN delete app1 '../../x' | tail -1)"
# space guard
settings "$(echo "$POL" | jq -c '.min_free_percent=101')" '[]'; BEFORE=$(ls "$RB_DIR" | wc -l)
for d in $(ls "$RB_DIR" | grep _auto | sort | tail -1); do btrfs subvolume delete "$RB_DIR/$d" >/dev/null; done
SN run >/dev/null; [ "$(ls "$RB_DIR" | wc -l)" -le "$BEFORE" ] && ok "a nearly full pool pauses new snapshots" || bad "a nearly full pool pauses new snapshots"
t "space alert recorded" true "$(jq -r '.alerts|has("snapshots_space")' "$T/log/status.json")"


# ---- actions (what the page sends) and the cron entries ----
settings "$POL" '[]'
act() { echo "{\"_action\":$1}" > "$T/mb.json"; bash "$ENG/mrb-action.sh" "$T/mb.json" >/dev/null 2>&1; jq -r ".actions[\"$2\"] | \"\(.state)\"" "$T/log/status.json"; }
amsg() { jq -r ".actions[\"$1\"].message" "$T/log/status.json"; }
mkdir -p "$AD/viaaction"; echo v > "$AD/viaaction/v"
t "action: convert a folder" ok "$(act "{\"type\":\"subvol_convert\",\"path\":\"$AD/viaaction\",\"policy\":true}" subvol_convert)"
t "action: convert added a policy" "$AD/viaaction" "$(jq -r '.snapshots.policies[-1].path' "$T/settings.json")"
sleep 1; t "action: snapshot now" ok "$(act '{"type":"snapshot_create","policy":"app1"}' snapshot_create)"
NEW=$(ls "$M/.snapshots/rollback/app1" | grep _manual | sort | tail -1)
t "action: restore over live files needs RESTORE" failed "$(act "{\"type\":\"snapshot_restore\",\"policy\":\"app1\",\"snapshot\":\"$NEW\",\"mode\":\"original\",\"confirm\":\"no\"}" snapshot_restore)"
t "action: restore preview" ok "$(act "{\"type\":\"snapshot_restore\",\"policy\":\"app1\",\"snapshot\":\"$NEW\",\"mode\":\"custom\",\"target\":\"$T/prev\",\"dry_run\":true}" snapshot_restore)"
[ ! -e "$T/prev" ] && ok "preview wrote nothing" || bad "preview wrote nothing"
t "action: restore to staging" ok "$(act "{\"type\":\"snapshot_restore\",\"policy\":\"app1\",\"snapshot\":\"$NEW\",\"mode\":\"custom\",\"target\":\"$T/stage\",\"includes\":[\"a.txt\"]}" snapshot_restore)"
[ -f "$T/stage$AD/app1/a.txt" ] && ok "staged file exists" || bad "staged file exists"
: > "$DK_LOG"; echo changed > "$AD/app1/a.txt"
t "action: restore in place" ok "$(act "{\"type\":\"snapshot_restore\",\"policy\":\"app1\",\"snapshot\":\"$NEW\",\"mode\":\"original\",\"confirm\":\"RESTORE\",\"overwrite\":\"always\",\"includes\":[\"a.txt\"]}" snapshot_restore)"
t "in-place restore replaced the file" one "$(cat "$AD/app1/a.txt")"
grep -q '^stop .*app1c' "$DK_LOG" && grep -q '^start app1c' "$DK_LOG" && ok "in-place restore stopped and started the app" || bad "in-place restore stopped and started the app"
t "action: rollback needs ROLLBACK" failed "$(act "{\"type\":\"snapshot_rollback\",\"policy\":\"app1\",\"snapshot\":\"$NEW\",\"confirm\":\"yes\"}" snapshot_rollback)"
t "action: unknown policy" failed "$(act '{"type":"snapshot_create","policy":"nope"}' snapshot_create)"
# cron: the snapshot and scrub jobs follow the settings
echo '[]' > "$T/cron.json"
settings '{"enabled":true,"policies":[]}' '[]'
MRB_CRON_JSON=$T/cron.json bash "$ENG/mrb-apply-schedule.sh" >/dev/null 2>&1
t "cron: snapshot job scheduled hourly" "5 * * * *" "$(jq -r '.[]|select(.name=="MOS Restic Backup: snapshots")|.schedule' "$T/cron.json")"
t "cron: snapshot job runs the job script with its argument" "/bin/bash $ENG/mrb-snapshots.sh run > /dev/null 2>&1" "$(jq -r '.[]|select(.name=="MOS Restic Backup: snapshots")|.command' "$T/cron.json")"
t "cron: no job of ours does scrubs (MOS schedules those)" 0 "$(jq '[.[]|select(.name=="MOS Restic Backup: scrub")]|length' "$T/cron.json")"
settings '{"enabled":false}' '[]'; MRB_CRON_JSON=$T/cron.json bash "$ENG/mrb-apply-schedule.sh" >/dev/null 2>&1
t "cron: snapshot job off when snapshots are off" false "$(jq -r '.[]|select(.name=="MOS Restic Backup: snapshots")|.enabled' "$T/cron.json")"


# ---- scrub info comes from btrfs and from MOS's own pool schedule ----
settings '{"enabled":true,"policies":[]}' '[]'
t "never scrubbed pool reports it" never "$(SN list | jq -r '.pools[0].scrub.status')"
btrfs scrub start -B "$M" >/dev/null 2>&1
echo "[{\"name\":\"$(basename "$M")\",\"config\":{\"scrub\":{\"enabled\":true,\"schedule\":\"0 4 * * WED\"}}}]" > "$T/pools.json"
PJ=$(MRB_POOLS_JSON=$T/pools.json bash "$ENG/mrb-snapshots.sh" list | jq -c '.pools[0].scrub')
t "list: last scrub time is a number" number "$(echo "$PJ" | jq -r '.started_epoch|type')"
t "list: scrub finished" finished "$(echo "$PJ" | jq -r .status)"
t "list: MOS schedule has day names turned into numbers" "0 4 * * 3" "$(echo "$PJ" | jq -r .mos_schedule.cron)"
t "list: MOS schedule enabled flag" true "$(echo "$PJ" | jq -r .mos_schedule.enabled)"
t "list: no MOS entry means no schedule" false "$(MRB_POOLS_JSON=/nonexistent bash "$ENG/mrb-snapshots.sh" list | jq -r '.pools[0].scrub.mos_schedule.enabled')"


# ---- sizes of folders the apps use that are not backed up; examples of what each exclusion group matches ----
mkdir -p "$T/outside/data" "$AD/viaaction/node_modules/pkg" "$AD/viaaction/cache"; head -c 200000 /dev/zero > "$T/outside/data/blob"; head -c 50000 /dev/zero > "$AD/viaaction/node_modules/pkg/x.js"
printf 'outc:%s\n' "$T/outside" >> "$DK_CONTAINERS"
settings '{}' '[]'; bash "$ENG/mrb-sizes.sh" >/dev/null 2>&1
SZ=$T/log/sizes.json
t "sizes: a folder an app uses but the backup does not cover is measured" 200000 "$(jq -r --arg p "$T/outside" '[.items[]|select(.key=="uncovered:"+$p)|.bytes][0]' "$SZ" | awk '{print ($1>=200000 && $1<260000) ? 200000 : $1}')"
t "sizes: covered folders are not listed as uncovered" 0 "$(jq -r --arg p "$AD" '[.items[]|select(.key|startswith("uncovered:"+$p))]|length' "$SZ")"
t "sizes: a too-slow folder says so instead of being blank" "Too big to measure quickly" "$(MRB_SIZE_TIMEOUT=0.001 bash "$ENG/mrb-sizes.sh" >/dev/null 2>&1; jq -r --arg p "$T/outside" '[.items[]|select(.key=="uncovered:"+$p)|.note][0]' "$SZ")"
bash "$ENG/mrb-sizes.sh" >/dev/null 2>&1
t "sizes: the build-folder group lists the biggest matches" "$AD/viaaction/node_modules" "$(jq -r '[.groups[]|select(.id=="builds")|.examples[0].path][0]' "$SZ")"

[ $fail = 0 ] && echo "ALL SNAPSHOT TESTS PASSED" || { echo "SOME SNAPSHOT TESTS FAILED"; exit 1; }
