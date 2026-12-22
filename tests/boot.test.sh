#!/bin/bash
# boot.test.sh - the startup job with a real rclone mount (of a local folder) and a real mergerfs pool, both in a temp
# folder. A "reboot" unmounts both and clears the RAM folder. Needs root, rclone, mergerfs and FUSE; skips otherwise.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
RB=${RCLONE_BIN:-/usr/bin/rcloneorig}
[ "$(id -u)" = 0 ] && [ -x "$RB" ] && [ -e /dev/fuse ] && command -v mergerfs >/dev/null && command -v setfattr >/dev/null || { echo "SKIP: needs root, rclone, mergerfs and FUSE"; exit 0; }
T=$(mktemp -d) && [ -n "$T" ] || exit 1
reboot_nas() {
  pkill -9 -f -- "mount ${T:?}/cloud/ ${T:?}/mount" 2>/dev/null; sleep 0.5
  fusermount -uz "${T:?}/pool" 2>/dev/null; fusermount -uz "${T:?}/mount" 2>/dev/null
  mountpoint -q "${T:?}/mount" && return 1
  rm -rf --one-file-system "${T:?}/run" "${T:?}/mount" "${T:?}/cache"
}
cleanup() { reboot_nas; mountpoint -q "${T:?}/pool" || mountpoint -q "${T:?}/mount" || rm -rf --one-file-system "${T:?}"; }
trap cleanup EXIT
mkdir -p "$T"/{staging/movies,cloud/movies,mount,pool,log}; : > "$T/rclone.conf"
echo local > "$T/staging/movies/local.mkv"; echo far > "$T/cloud/movies/far.mkv"
jq -n --arg t "$T" '[{name:"pool",paths:[$t+"/staging",$t+"/mount"],config:{global_options:["cache.entry=7"]}}]' > "$T/vpools.json"
cat > "$T/mount_vpools" <<E2
#!/bin/bash
[ -d "$T/mount" ] || { echo missing >> "$T/vpools.log"; exit 1; }
echo "mount \$1" >> "$T/vpools.log"
mergerfs -o category.create=epff,category.search=ff "$T/staging:$T/mount" "$T/pool"
E2
chmod +x "$T/mount_vpools"
settings() {
  cat > "$T/settings.json" <<JSON
{"enabled":true,"log_dir":"$T/log","alerts":{"notify":false},
 "media":{"enabled":true,"mode":"keep_both","mount":"$T/mount","pool":"$T/pool","rescue_mode":"alert","rescue_timeout":3,"boot_wait":20}}
JSON
  [ -z "${1:-}" ] || { jq "$1" "$T/settings.json" > "$T/s2.json" && mv "$T/s2.json" "$T/settings.json"; }
}
export MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json MRB_DOCKER=true MRB_RESCUE_DIR=$T/run MRB_RESCUE_WAIT=30 \
  MRB_BOOT_SCRIPT=$T/scripts/mounted.sh MRB_VPOOLS_JSON=$T/vpools.json MRB_MOUNT_VPOOLS=$T/mount_vpools
S=$T/scripts/mounted.sh
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
st() { jq -r "$1" "$T/log/status.json"; }
B() { bash "$ENG/mrb-boot.sh" "$@" 2>>"$T/out.log" | tee -a "$T/out.log"; }
R() { bash "$ENG/mrb-rescue.sh" "$@" >>"$T/out.log" 2>&1; }
boot() { B prepare; bash "$S" >>"$T/out.log" 2>&1; }
branches() { getfattr --absolute-names -n user.mergerfs.branches --only-values "$T/pool/.mergerfs"; }
mkdir -p "$T/scripts" "$T/cache"
printf '#!/bin/sh\necho own-line >> %s\n' "$T/own.log" > "$S"; cp "$S" "$T/original.sh"

settings
B install >/dev/null
t "installing needs a connected cloud" 0 "$(cmp -s "$S" "$T/original.sh"; echo $?)"
"$RB" --config "$T/rclone.conf" mount "$T/cloud/" "$T/mount" --daemon --daemon-wait 15s --dir-cache-time 1s --cache-dir "$T/cache" || { echo "SKIP: cannot mount"; exit 0; }
"$T/mount_vpools" pool || { echo "SKIP: cannot pool"; exit 0; }
ORIG=$(branches)
t "install" "OK: the plugin now starts the cloud and the media pool at boot" "$(B install | tail -1)"
t "the shebang stays first" '#!/bin/sh' "$(head -1 "$S")"
t "the user's line is kept, after the block" "echo own-line >> $T/own.log" "$(tail -1 "$S")"
t "only one block" 1 "$(grep -c '>>> mos-restic-backup boot >>>' "$S")"
B install >/dev/null
t "installing twice changes nothing" 1 "$(grep -c '>>> mos-restic-backup boot >>>' "$S")"
t "the rclone command is on the flash" true "$([ -s "$T/boot/rclone.cmd" ] && echo true)"
t "kept private" 600 "$(stat -c %a "$T/boot/rclone.cmd")"
t "shown as handled by the plugin" true "$(st .media.boot.managed)"

# ---- a normal start
reboot_nas; : > "$T/vpools.log"; boot
t "normal start: MOS's pool command is used" "mount pool" "$(cat "$T/vpools.log")"
t "the pool has both folders" "$ORIG" "$(branches)"
t "cloud files are there" far "$(timeout 10 cat "$T/pool/movies/far.mkv")"
t "saved pool settings are applied" 7 "$(getfattr --absolute-names -n user.mergerfs.cache.entry --only-values "$T/pool/.mergerfs")"
t "rclone's cache folder is made" true "$([ -d "$T/cache" ] && echo true)"
t "recorded as fine" ok "$(st .media.boot.last.state)"
t "the user's own line ran too" true "$([ -s "$T/own.log" ] && echo true || echo false)"

# ---- MOS had already mounted the pool
reboot_nas; B prepare; "$T/mount_vpools" pool; : > "$T/vpools.log"; bash "$S" >>"$T/out.log" 2>&1
t "pool already up: not mounted twice" "" "$(cat "$T/vpools.log")"
t "and the cloud joins it" far "$(timeout 10 cat "$T/pool/movies/far.mkv")"

# ---- no cloud at startup
cp "$T/boot/rclone.cmd" "$T/good.cmd"
reboot_nas; printf 'false\0mount\0%s\0%s\0' "$T/cloud/" "$T/mount" > "$T/boot/rclone.cmd"
settings '.media.boot_wait=5'; boot
t "no cloud: local files work" local "$(timeout 10 cat "$T/pool/movies/local.mkv")"
t "with the cloud left out" "$T/staging=RW" "$(branches)"
t "recorded as waiting" waiting "$(st .media.boot.last.state)"
t "with an alert" true "$(st '.alerts.media_rescue != null')"
cp "$T/good.cmd" "$T/run/rclone.cmd"; jq 'del(.last_restart)' "$T/run/state.json" > "$T/s3" && mv "$T/s3" "$T/run/state.json"; R
t "the every-minute job connects it, though rescue is only set to alert" ok "$(st .media.rescue.state)"
t "and the pool gets the cloud back" "$ORIG" "$(branches)"
t "the alert goes" null "$(st .alerts.media_rescue)"
cp "$T/good.cmd" "$T/boot/rclone.cmd"; settings

# ---- a disk that never appears
reboot_nas; cp "$T/vpools.json" "$T/vp.bak"; jq '.[0].paths += ["/mnt/mrb-no-such-disk/media"]' "$T/vp.bak" > "$T/vpools.json"
settings '.media.boot_wait=4'; : > "$T/vpools.log"; boot
t "missing disk: nothing is started" "" "$(cat "$T/vpools.log")$(pgrep -f -- "mount $T/cloud/ $T/mount")"
cp "$T/vp.bak" "$T/vpools.json"; settings

# ---- the plugin cannot do it: nothing is started
reboot_nas; settings '.media.enabled=false'; : > "$T/vpools.log"; boot
t "switched off: nothing is started" "" "$(cat "$T/vpools.log")$(pgrep -f -- "mount $T/cloud/ $T/mount")"
settings; reboot_nas; sed "s|$(readlink -f "$ENG")|$T/gone|g" "$S" > "$T/noengine.sh"; bash "$T/noengine.sh"
t "engine missing: the script does not fail" 0 "$?"
t "so no cloud mount" false "$(mountpoint -q "$T/mount" && echo true || echo false)"

# ---- remove
t "remove" "OK: the plugin no longer starts anything at boot" "$(B remove | tail -1)"
t "the script is exactly as before" 0 "$(cmp -s "$S" "$T/original.sh"; echo $?)"
t "removing again is harmless" "OK: the plugin was not starting anything at boot" "$(B remove | tail -1)"
t "shown as not set up" false "$(st .media.boot.managed)"
reboot_nas; B prepare
t "and nothing is prepared any more" false "$([ -d "$T/mount" ] && echo true || echo false)"
rm -f "$S"; mkdir -p "$T/mount" "$T/cache"; "$RB" --config "$T/rclone.conf" mount "$T/cloud/" "$T/mount" --daemon --daemon-wait 15s --dir-cache-time 1s --cache-dir "$T/cache"
t "with no script at all, install makes one" "OK: the plugin now starts the cloud and the media pool at boot" "$(B install | tail -1)"
t "it has a shebang and the block" '#!/bin/sh' "$(head -1 "$S")"
B remove >/dev/null
t "and remove deletes it again" false "$([ -e "$S" ] && echo true || echo false)"

[ $fail = 0 ] && echo "ALL BOOT TESTS PASSED" || { echo "SOME TESTS FAILED"; tail -30 "$T/out.log"; }
exit $fail
