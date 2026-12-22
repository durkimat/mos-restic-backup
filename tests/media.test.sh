#!/bin/bash
# media.test.sh - the media library engine against two plain folders standing in for the staging area and the cloud.
# Touches nothing outside a temp folder.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
RB=${RCLONE_BIN:-/usr/bin/rcloneorig}; [ -x "$RB" ] || { echo "SKIP: no rclone at $RB"; exit 0; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/staging" "$T/cloud" "$T/mount" "$T/log" "$T/conf"; : > "$T/rclone.conf"
settings() { # settings <mode> [extra jq filter]
  cat > "$T/settings.json" <<JSON
{"enabled":true,"log_dir":"$T/log","alerts":{"notify":false},"rclone":{"config":"$T/rclone.conf"},
 "media":{"enabled":true,"mode":"$1","remote":"$T/cloud/","staging":"$T/staging","mount":"$T/mount","pool":"$T/pool","dirs":["movies","TV"],"min_age":"2h","bandwidth_limit":"off","max_duration":"1h","rc":"127.0.0.1:59999","rclone_binary":"$RB","rclone_config":"$T/rclone.conf"}}
JSON
  [ -z "${2:-}" ] || { jq "$2" "$T/settings.json" > "$T/s2.json" && mv "$T/s2.json" "$T/settings.json"; }
}
export MRB_POOLS_JSON=/nonexistent MRB_DOCKER=/nonexistent MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json MRB_MEDIA_YIELD=$T/yield MRB_MEDIA_PORT=25581 MRB_MEDIA_LOCK=$T/lock MRB_MEDIA_NOMOUNTCHECK=1 MRB_CRON_JSON=$T/cron.json MRB_VPOOLS_JSON=$T/vpools.json
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
st() { jq -r "$1" "$T/log/status.json"; }
M() { bash "$ENG/mrb-media.sh" "$@" >>"$T/out.log" 2>&1; }
old() { touch -d '5 hours ago' "$@"; }
mk() { mkdir -p "$(dirname "$T/staging/$1")"; echo "$1 $2" > "$T/staging/$1"; }

# ---- the facts
settings keep_both; mkdir -p "$T/staging/movies" "$T/staging/TV"
M status
t "the staging folder is found" true "$(st '.media.health.staging.ok')"
t "with its free space" true "$(st '.media.health.staging.free_percent | type == "number"')"
t "the mount answers" true "$(st '.media.health.mount.ok')"
t "the cloud answers" true "$(st '.media.health.cloud.ok')"
t "a pool that is not mounted is reported as not there" false "$(st '.media.health.pool.ok')"
rm -rf "$T/cloud"; M status; t "a cloud that cannot be listed is reported" false "$(st '.media.health.cloud.ok')"; mkdir -p "$T/cloud"

# ---- keep both: copy up, keep the local file
mk movies/A/a.mkv one; old "$T/staging/movies/A/a.mkv"; mk movies/B/new.mkv fresh; mk movies/A/c.mkv.partial half; old "$T/staging/movies/A/c.mkv.partial"; mk TV/S/e1.mkv ep; old "$T/staging/TV/S/e1.mkv"
M sync
t "an old file was copied to the cloud" "movies/A/a.mkv one" "$(cat "$T/cloud/movies/A/a.mkv" 2>/dev/null)"
t "and the local copy is still there" "movies/A/a.mkv one" "$(cat "$T/staging/movies/A/a.mkv")"
t "files in the second folder too" "TV/S/e1.mkv ep" "$(cat "$T/cloud/TV/S/e1.mkv" 2>/dev/null)"
t "a file younger than two hours waits" 0 "$(ls "$T/cloud/movies/B/new.mkv" 2>/dev/null | wc -l)"
t "a partial file is never sent" 0 "$(ls "$T/cloud/movies/A/c.mkv.partial" 2>/dev/null | wc -l)"
t "the run is recorded" "ok keep_both 2" "$(st '.media.sync | "\(.result) \(.mode) \(.files)"')"
echo "changed locally" > "$T/staging/movies/A/a.mkv"; old "$T/staging/movies/A/a.mkv"; M sync
t "an existing cloud file is never overwritten" "movies/A/a.mkv one" "$(cat "$T/cloud/movies/A/a.mkv")"
t "a second run with nothing new copies nothing" 0 "$(st '.media.sync.files')"

# ---- check: both ways
echo "movies/A/a.mkv one" > "$T/staging/movies/A/a.mkv"; old "$T/staging/movies/A/a.mkv"
M verify; t "a full verify compares contents with whatever hash the cloud keeps" "ok true" "$(st '.media.check | "\(.result) \(.hashes)"')"
M check; t "when both sides match the check is ok" ok "$(st '.media.check.result')"
t "it counted the files it matched" true "$(st '.media.check.dirs.movies.matching >= 1')"
t "and measured both sides" true "$(st '.media.check.dirs.movies | .local_bytes > 0 and .cloud_bytes > 0')"
mkdir -p "$T/cloud/movies/D"; echo cloudonly > "$T/cloud/movies/D/d.mkv"; old "$T/cloud/movies/D/d.mkv"
mk movies/E/e.mkv localonly; old "$T/staging/movies/E/e.mkv"
M check
t "a file only in the cloud is found" 1 "$(st '.media.check.only_cloud')"
t "a file only here is found" 1 "$(st '.media.check.only_local')"
t "so the result says there are differences" differences "$(st '.media.check.result')"
t "and an alert is raised" true "$(st '.alerts.media_check != null')"

mkdir -p "$T/staging/downloads/x"; echo dl > "$T/staging/downloads/x/f"; M check
t "folders that are only kept here are listed, not mirrored" "downloads" "$(st '.media.extras[0].name')"
rm -rf "$T/staging/downloads"
# ---- pull: bring it down, delete nothing
M pull
t "a cloud-only file comes down" "cloudonly" "$(cat "$T/staging/movies/D/d.mkv" 2>/dev/null)"
t "nothing local was removed" "movies/E/e.mkv localonly" "$(cat "$T/staging/movies/E/e.mkv")"
t "nothing in the cloud was removed" 1 "$(ls "$T/cloud/movies/D/d.mkv" | wc -l)"
M sync; M check; t "after a sync and a pull both sides match" ok "$(st '.media.check.result')"
t "and the alert clears" null "$(st '.alerts.media_check')"

# ---- the saved list: nothing new means the cloud is not asked
t "a clean check saved a list of what is in the cloud" 1 "$(ls "$T/log/state/media-manifest/movies.tsv" 2>/dev/null | wc -l)"
M sync
t "with nothing new, sync only compares with the saved list" manifest "$(st '.media.sync.method')"; t "and copies nothing" 0 "$(st '.media.sync.files')"; t "and says the cloud was not contacted" true "$(st '.media.sync.message | contains("not contacted")')"
mk movies/H/h.mkv fresh2; old "$T/staging/movies/H/h.mkv"; M sync
t "a new file after the list was saved is copied" "movies/H/h.mkv fresh2" "$(cat "$T/cloud/movies/H/h.mkv" 2>/dev/null)"; t "and only that one" 1 "$(st '.media.sync.files')"
rm "$T/cloud/movies/H/h.mkv"; M sync
t "a file that vanished from the cloud is not noticed by the quick run" 0 "$(ls "$T/cloud/movies/H/h.mkv" 2>/dev/null | wc -l)"
M check; t "but the next full check finds it" 1 "$(st '.media.check.only_local')"
t "and drops the saved list for that folder" 0 "$(ls "$T/log/state/media-manifest/movies.tsv" 2>/dev/null | wc -l)"
M sync; t "so the following sync puts it back" "movies/H/h.mkv fresh2" "$(cat "$T/cloud/movies/H/h.mkv" 2>/dev/null)"; t "using the slow full comparison once" full "$(st '.media.sync.method')"
M check; t "and the list is saved again" ok "$(st '.media.check.result')"
# same size, different content: only the content check sees it
mkdir -p "$T/cloud/movies/V"; echo aaaa > "$T/cloud/movies/V/v.mkv"; mk movies/V/v.mkv bbbb; echo bbbb > "$T/staging/movies/V/v.mkv"; old "$T/staging/movies/V/v.mkv" "$T/cloud/movies/V/v.mkv"
M check; t "a normal check calls same-size files equal" ok "$(st '.media.check.result')"
M verify; t "the content check finds a file whose content differs" 1 "$(st '.media.check.differ')"; t "and reports differences" differences "$(st '.media.check.result')"; t "and that it compared contents" true "$(st '.media.check.hashes')"
rm -rf "$T/cloud/movies/V" "$T/staging/movies/V"; M verify; t "when they agree the content check is ok" ok "$(st '.media.check.result')"

# ---- the backup comes first: a running job pauses when it is asked to
settings keep_both; jq '.media.bandwidth_limit="20k"' "$T/settings.json" > "$T/s2.json" && mv "$T/s2.json" "$T/settings.json"
head -c 400000 /dev/urandom > "$T/staging/movies/big.mkv"; old "$T/staging/movies/big.mkv"; rm -f "$T/log/state/media-manifest/movies.tsv"
( M sync ) & SP=$!; sleep 8; : > "$T/yield"; wait $SP
t "a job asked to give way pauses instead of failing" paused "$(st '.media.sync.result')"
t "and no alert is raised for it" null "$(st '.alerts.media_sync')"
t "and the half-sent file is not mistaken for a finished one" 0 "$(ls "$T/log/state/media-manifest/movies.tsv" 2>/dev/null | wc -l)"
jq '.media.bandwidth_limit="off"' "$T/settings.json" > "$T/s2.json" && mv "$T/s2.json" "$T/settings.json"; M sync
t "the next run finishes the job" ok "$(st '.media.sync.result')"; t "and the file arrived whole" "$(md5sum < "$T/staging/movies/big.mkv")" "$(md5sum < "$T/cloud/movies/big.mkv")"

# ---- cloud only: move, remove the local copy after the upload
settings cloud_only; mk movies/F/f.mkv moveme; old "$T/staging/movies/F/f.mkv"; M sync
t "a file is uploaded" "movies/F/f.mkv moveme" "$(cat "$T/cloud/movies/F/f.mkv" 2>/dev/null)"
t "and its local copy is removed after the upload" 0 "$(ls "$T/staging/movies/F/f.mkv" 2>/dev/null | wc -l)"
t "files that were already in the cloud are left in place" "movies/A/a.mkv one" "$(cat "$T/staging/movies/A/a.mkv")"
M pull; t "pulling is refused in cloud-only mode" refused "$(st '.media.pull.result')"

# ---- local only
settings local_only; mk movies/G/g.mkv stay; old "$T/staging/movies/G/g.mkv"; M sync
t "local only sends nothing" 0 "$(ls "$T/cloud/movies/G/g.mkv" 2>/dev/null | wc -l)"; t "and says so" skipped "$(st '.media.sync.result')"

# ---- failures and overlap
settings keep_both; MRB_MEDIA_NOMOUNTCHECK= M sync
t "a mount that is not mounted stops the sync" failed "$(st '.media.sync.result')"; t "with a clear reason" true "$(st '.media.sync.message | contains("mount")')"
t "and an alert" true "$(st '.alerts.media_sync != null')"
( exec 8>$T/lock; flock 8; M sync ); t "a second job waits when one is running" "another media job is running" "$(st '.media.deferred.reason')"

# ---- the watch: disk pools, media apps, big deletes (fake docker and mount tables)
settings keep_both '.media.delete_warn_files=3'
export MRB_POOLS_JSON=$T/pools.json MRB_PROC=$T/proc MRB_DOCKER=$T/docker
echo '[{"name":"nosuchpool_mrbtest","automount":true},{"name":"off","automount":false}]' > "$T/pools.json"
mkdir -p "$T/proc/self" "$T/proc/11" "$T/proc/12"
mi() { echo "40 1 $1 / $2 rw - fuse.mergerfs a:b rw"; }
mi 0:77 "$T/pool" > "$T/proc/self/mountinfo"; mi 0:77 /data/media > "$T/proc/11/mountinfo"; mi 0:55 /data/media > "$T/proc/12/mountinfo"
ct() { jq -nc --arg n "$1" --argjson r "$2" --argjson p "$3" --arg s "$4" '{Name:("/"+$n),State:{Running:$r,Pid:$p},Mounts:[{Type:"bind",Source:$s,Destination:"/data/media"}]}'; }
{ ct good true 11 "$T/pool"; ct stale true 12 "$T/pool"; ct stopped false 0 "$T/pool/movies"; ct unrelated true 13 /somewhere; } | jq -s . > "$T/inspect.json"
printf '#!/bin/sh\n[ "$1" = ps ] && echo a b c d && exit 0\ncat "%s/inspect.json"\n' "$T" > "$T/docker"; chmod +x "$T/docker"
rm -rf "$T/staging/movies" "$T/log/state"/media-seen* "$T/log/state"/media-gone*
for i in 1 2 3 4 5 6; do mk movies/W/f$i.mkv w; done; mk movies/W/x.part tmp
M status
t "a disk pool that is not mounted is found, one not mounted at boot is left out" "nosuchpool_mrbtest false" "$(st '.media.watch.pools | map("\(.name) \(.ok)") | join(",")')"
t "and alerted" true "$(st '.alerts.media_disks != null')"
t "only apps given the library are listed" "good stale stopped" "$(st '.media.watch.apps | map(.name) | join(" ")')"
t "with whether each still sees it" "true false null" "$(st '.media.watch.apps | map(.sees|tostring) | join(" ")')"
t "nothing is counted on the first look" 0 "$(st '.media.watch.deletes.count')"
mv "$T/staging/movies/W/f1.mkv" "$T/staging/movies/W/renamed.mkv"; rm "$T/staging/movies/W/f2.mkv" "$T/staging/movies/W/x.part"; M status
t "a rename or a temporary file is not a delete" 1 "$(st '.media.watch.deletes.count')"
t "below the limit there is no warning" null "$(st '.alerts.media_deletes')"
rm "$T/staging/movies/W/f3.mkv" "$T/staging/movies/W/f4.mkv"; M status
t "deletes add up over several looks" 3 "$(st '.media.watch.deletes.count')"
t "and raise the warning" true "$(st '.alerts.media_deletes != null')"
t "naming some of them" true "$(st '.media.watch.deletes.examples | index("movies/W/f2.mkv") != null')"
mk movies/W/f2.mkv back; M status
t "a file that comes back stops counting" 2 "$(st '.media.watch.deletes.count')"
rm "$T/staging/movies/W/f5.mkv"; M status; M ack-deletes
t "\"that was me\" clears the count and the warning" "0 null" "$(st '"\(.media.watch.deletes.count) \(.alerts.media_deletes)"')"
rm "$T/staging/movies/W/f6.mkv"; M status; t "and counting starts again from there" 1 "$(st '.media.watch.deletes.count')"
settings cloud_only '.media.delete_warn_files=3'; for i in 1 2 3 4; do mk movies/M/m$i.mkv $i; old "$T/staging/movies/M/m$i.mkv"; done; M status; M sync; M status
t "files the plugin moved to the cloud itself are not counted as deleted" "1 null" "$(st '"\(.media.watch.deletes.count) \(.alerts.media_deletes)"')"
settings keep_both; rm -rf "$T/cloud"; M status; t "one missed answer from the cloud is not alerted" null "$(st '.alerts.media_cloud')"; M status; t "two in a row are" true "$(st '.alerts.media_cloud != null')"; mkdir -p "$T/cloud"; M status; t "and it clears by itself" null "$(st '.alerts.media_cloud')"
export MRB_POOLS_JSON=/nonexistent MRB_DOCKER=/nonexistent; unset MRB_PROC

# ---- set-up
cat > "$T/cron.json" <<JSON
[{"id":"1","name":"Media mover","scriptPath":"/boot/optional/scripts/cron/media-mover.sh","enabled":true},{"id":"2","name":"Other","scriptPath":"/x/other.sh","enabled":true}]
JSON
M setup-plan
t "the checklist is written" true "$(st '.media.setup.steps | length >= 6')"
t "the old mover is flagged" todo "$(st '.media.setup.steps[] | select(.id=="mover") | .state')"
t "the missing pool is flagged with how to fix it" true "$(st '.media.setup.steps[] | select(.id=="pool") | .how | contains("virtual pool")')"
t "the remote is found" ok "$(st '.media.setup.steps[] | select(.id=="reach") | .state')"
rm -rf "$T/staging"; M setup-plan; t "a missing staging folder is flagged" todo "$(st '.media.setup.steps[] | select(.id=="staging") | .state')"
M mkdirs; t "the folders can be created" "1 1" "$(ls -d "$T/staging/movies" 2>/dev/null | wc -l) $(ls -d "$T/staging/TV" 2>/dev/null | wc -l)"
if [ "$(id -u)" -eq 0 ] && id mos >/dev/null 2>&1; then
  t "new folders belong to mos, not root" "mos mos mos" "$(stat -c %U "$T/staging" "$T/staging/movies" "$T/staging/TV" | xargs)"
  mkdir -p "$T/cloud/movies/H"; echo down > "$T/cloud/movies/H/h.mkv"; settings keep_both; M pull
  t "a file brought down belongs to mos" mos "$(stat -c %U "$T/staging/movies/H/h.mkv" 2>/dev/null)"
fi
M retire-legacy
t "the old mover job is switched off" false "$(jq '.[0].enabled' "$T/cron.json")"; t "other jobs are left alone" true "$(jq '.[1].enabled' "$T/cron.json")"
t "a backup of the cron file was kept" 1 "$(ls "$T"/cron.json.bak-mrb-media-* 2>/dev/null | wc -l)"
M setup-plan; t "so the mover step is now fine" ok "$(st '.media.setup.steps[] | select(.id=="mover") | .state')"

# a new system with nothing filled in
echo '{"enabled":true,"log_dir":"'$T'/log","media":{"enabled":true}}' > "$T/settings.json"; M setup-plan
t "nothing filled in: the checklist asks for the places" "todo false" "$(st '.media.setup | "\(.steps[] | select(.id=="where") | .state) \(.ready)"')"

[ $fail -eq 0 ] && echo "ALL MEDIA TESTS PASSED" || echo "SOME MEDIA TESTS FAILED"
exit $fail
