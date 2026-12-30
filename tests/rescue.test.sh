#!/bin/bash
# rescue.test.sh - a real rclone mount (of a local folder) inside a real mergerfs pool, both in a temp folder,
# frozen and killed. docker is a stand-in. Needs root, rclone, mergerfs and FUSE; skips otherwise.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
RB=${RCLONE_BIN:-/usr/bin/rcloneorig}
[ "$(id -u)" = 0 ] && [ -x "$RB" ] && [ -e /dev/fuse ] && command -v mergerfs >/dev/null && command -v setfattr >/dev/null || { echo "SKIP: needs root, rclone, mergerfs and FUSE"; exit 0; }
T=$(mktemp -d)
cleanup() {
  pkill -9 -f -- "mount $T/cloud/ $T/mount" 2>/dev/null
  fusermount -uz "$T/pool" 2>/dev/null; fusermount -uz "$T/mount" 2>/dev/null
  mountpoint -q "$T/pool" || mountpoint -q "$T/mount" || rm -rf --one-file-system "$T"
}
trap cleanup EXIT
mkdir -p "$T"/{staging/movies,cloud/movies,mount,pool,log,run}; : > "$T/rclone.conf"
echo local > "$T/staging/movies/local.mkv"; echo far > "$T/cloud/movies/far.mkv"
settings() { # settings [jq filter]
  cat > "$T/settings.json" <<JSON
{"enabled":true,"log_dir":"$T/log","alerts":{"notify":false},
 "media":{"enabled":true,"mode":"keep_both","mount":"$T/mount","pool":"$T/pool","rescue_mode":"auto","rescue_timeout":3}}
JSON
  [ -z "${1:-}" ] || { jq "$1" "$T/settings.json" > "$T/s2.json" && mv "$T/s2.json" "$T/settings.json"; }
}
# a docker that knows three apps using the pool and one that does not
cat > "$T/docker" <<E2
#!/bin/bash
echo "\$*" >> "$T/docker.log"
half=\$(cat "$T/halfpause" 2>/dev/null)
case \$1 in
  pause) [ "\$2" != "\$half" ] || { echo 1 > "$T/cg/\$2/cgroup.freeze"; exit 1; } ;;
  unpause) [ "\$2" != "\$half" ] || exit 1 ;;
  ps) echo "1 2 3 4" ;;
  inspect) [ "\$2" != -f ] || { [ "\$4" = "\$half" ] && echo "true false 42" || echo "true false 0"; exit 0; }
    p=$T/pool; app() { printf '{"Name":"/%s","Config":{"Image":"%s"},"State":{"Running":true,"Paused":false},"Mounts":[{"Type":"bind","Source":"%s"}]}' "\$1" "\$2" "\$3"; }
    echo "[\$(app jellyfin x/jellyfin \$p),\$(app manager x/manager \$p/movies),\$(app downloader x/dl \$p),\$(app other x/other /elsewhere)]" ;;
esac
E2
chmod +x "$T/docker"
export MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json MRB_DOCKER=$T/docker MRB_RESCUE_DIR=$T/run MRB_RESCUE_WAIT=30
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
st() { jq -r "$1" "$T/log/status.json"; }
R() { bash "$ENG/mrb-rescue.sh" "$@" >>"$T/out.log" 2>&1; }
rpid() { pgrep -f -- "mount $T/cloud/ $T/mount" | head -1; }
branches() { getfattr --absolute-names -n user.mergerfs.branches --only-values "$T/pool/.mergerfs"; }
paused() { grep -E '^(un)?pause ' "$T/docker.log" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
start_cloud() { RCLONE_LOG_LEVEL=ERROR "$RB" --config "$T/rclone.conf" mount "$T/cloud/" "$T/mount" --daemon --daemon-wait 15s --dir-cache-time 1s; }

start_cloud || { echo "SKIP: cannot mount"; exit 0; }
mergerfs -o category.create=epff,category.search=ff "$T/staging:$T/mount" "$T/pool" || { echo "SKIP: cannot pool"; exit 0; }
ORIG=$(branches)
settings

R
t "a healthy mount is reported ok" ok "$(st .media.rescue.state)"
t "and its restart command is recorded" true "$(st .media.rescue.can_restart)"
t "kept private" 600 "$(stat -c %a "$T/run/rclone.cmd")"
t "without rclone's internal daemon marker" 0 "$(tr '\0' '\n' < "$T/run/rclone.env" | grep -c _RCLONE_DAEMON_)"
t "with its own environment" 1 "$(tr '\0' '\n' < "$T/run/rclone.env" | grep -c '^RCLONE_LOG_LEVEL=ERROR')"
export NOT_FOR_RCLONE=1   # the rescue's own environment must not leak into the restarted rclone

# ---- only alert
settings '.media.rescue_mode="alert"'; old=$(rpid); kill -STOP "$old"
R
t "alert only: a frozen cloud is reported" down "$(st .media.rescue.state)"
t "with an alert" true "$(st '.alerts.media_rescue != null')"
t "and the pool is left alone" "$ORIG" "$(branches)"
t "and rclone too" "$old" "$(rpid)"
t "and no app is paused" "" "$(paused)"
kill -CONT "$old"; sleep 1; R
t "it recovers by itself and the alert goes" "ok null" "$(st '"\(.media.rescue.state) \(.alerts.media_rescue)"')"

# ---- rescue a frozen mount
settings; old=$(rpid); kill -STOP "$old"; : > "$T/docker.log"
R
new=$(rpid)
t "frozen: the cloud is back" ok "$(st .media.rescue.state)"
[ -n "$new" ] && [ "$new" != "$old" ] && ok "with a new rclone" || bad "with a new rclone ($old -> $new)"
t "which gets only the recorded environment" 0 "$(tr '\0' '\n' < /proc/$new/environ | grep -c NOT_FOR_RCLONE)"
t "the pool has its original folders again" "$ORIG" "$(branches)"
t "cloud files are visible through the pool" far "$(timeout 10 cat "$T/pool/movies/far.mkv")"
t "with cloud-only files unknown, the player keeps running and the others pause then resume" "pause manager pause downloader unpause downloader unpause manager" "$(paused)"
t "how long it took is recorded" true "$(st '.media.rescue.last.seconds | type == "number"')"
t "and kept in the dropout history" true "$(st '.media.rescue.history | length > 0 and (.[-1].seconds | type == "number")')"

# ---- frozen with other programs already stuck on the pool, as happens on a busy system
old=$(rpid); kill -STOP "$old"; : > "$T/log/media-rescue.log"
for i in $(seq 1 40); do timeout -s KILL 120 stat "$T/pool/movies/missing$i" >/dev/null 2>&1 & done
for i in 1 2 3; do timeout -s KILL 120 ls "$T/pool" "$T/pool/movies" >/dev/null 2>&1 & done
sleep 2; R
t "busy and frozen: the cloud is back" ok "$(st .media.rescue.state)"
t "after really being dropped from the pool" 1 "$(grep -c 'dropped the cloud from' "$T/log/media-rescue.log")"
t "and added back" "$ORIG" "$(branches)"
wait

# ---- nothing is cloud-only: no app needs pausing; the dead mount case
jq '.media.check.only_cloud=0' "$T/log/status.json" > "$T/s3" && mv "$T/s3" "$T/log/status.json"
kill -9 "$(rpid)"; sleep 1; : > "$T/docker.log"
R
t "killed: the cloud is back" ok "$(st .media.rescue.state)"
t "with everything on the local disks too, nothing is paused" "" "$(paused)"
t "the pool is as before" "$ORIG" "$(branches)"

# ---- restart does not help
jq '.media.check.only_cloud=3' "$T/log/status.json" > "$T/s3" && mv "$T/s3" "$T/log/status.json"
settings '.media.rescue_hold=["downloader"]'; : > "$T/docker.log"
cp "$T/run/rclone.cmd" "$T/good.cmd"
printf 'false\0' > "$T/broken"
kill -9 "$(rpid)"; sleep 1; cp "$T/broken" "$T/run/rclone.cmd"
MRB_RESCUE_WAIT=4 R
t "it stays down" down "$(st .media.rescue.state)"
t "the cloud stays out of the pool" "$T/staging=RW" "$(branches)"
t "local files still work" local "$(timeout 10 cat "$T/pool/movies/local.mkv")"
t "only the chosen app is paused" "pause downloader" "$(paused)"
t "and listed" downloader "$(st '.media.rescue.held | join(",")')"
t "with an alert" true "$(st '.alerts.media_rescue.message | contains("Paused: downloader")')"
MRB_RESCUE_WAIT=4 R
t "no second attempt straight away" "Waiting before trying rclone again" "$(st .media.rescue.message)"
t "and no second pause" "pause downloader" "$(paused)"
R release
t "release lets the apps run" "pause downloader unpause downloader" "$(paused)"
t "while the cloud stays out" down "$(st .media.rescue.state)"
cp "$T/good.cmd" "$T/run/rclone.cmd"; MRB_RESCUE_RETRY=0 R
t "a later attempt succeeds" ok "$(st .media.rescue.state)"
t "and adds the cloud back" "$ORIG" "$(branches)"

# ---- a pause that fails half way leaves the app frozen though docker says it is running
mkdir -p "$T/proc/42" "$T/cg/downloader"; echo "0::/downloader" > "$T/proc/42/cgroup"; echo 0 > "$T/cg/downloader/cgroup.freeze"
echo downloader > "$T/halfpause"; cp "$T/broken" "$T/run/rclone.cmd"; kill -9 "$(rpid)"; sleep 1; MRB_RESCUE_WAIT=4 MRB_RESCUE_RETRY=0 R
t "half paused: it is frozen" 1 "$(cat "$T/cg/downloader/cgroup.freeze")"
# the fake /proc only serves to find the freezer, so release is run on its own
MRB_PROC=$T/proc MRB_CGROUP=$T/cg R release
t "release thaws it although docker unpause refuses" 0 "$(cat "$T/cg/downloader/cgroup.freeze")"
t "and forgets it only then" "" "$(st '.media.rescue.held | join(",")')"
rm "$T/halfpause"; cp "$T/good.cmd" "$T/run/rclone.cmd"; MRB_RESCUE_RETRY=0 R

# ---- switched off while the cloud is down
: > "$T/docker.log"; cp "$T/broken" "$T/run/rclone.cmd"; kill -9 "$(rpid)"; sleep 1; MRB_RESCUE_WAIT=4 MRB_RESCUE_RETRY=0 R
t "down again, with the app paused" "down pause downloader" "$(st .media.rescue.state) $(paused)"
settings '.media.rescue_mode="off"'; R
t "switching rescue off lets the app run" "pause downloader unpause downloader" "$(paused)"
t "puts the cloud folder back in the pool" "$ORIG" "$(branches)"
t "and clears the alert" "off null" "$(st '"\(.media.rescue.state) \(.alerts.media_rescue)"')"
fusermount -uz "$T/mount"; cp "$T/good.cmd" "$T/run/rclone.cmd"; start_cloud; settings; R
t "switched on again it watches as before" ok "$(st .media.rescue.state)"

# ---- unmounted on purpose
: > "$T/docker.log"; fusermount -u "$T/mount"; sleep 1
R
t "an unmounted cloud is left alone" unmounted "$(st .media.rescue.state)"
t "rclone is not started" "" "$(rpid)"
t "the pool is left alone" "$ORIG" "$(branches)"

[ $fail = 0 ] && echo "ALL RESCUE TESTS PASSED" || { echo "SOME TESTS FAILED"; tail -30 "$T/out.log"; }
exit $fail
