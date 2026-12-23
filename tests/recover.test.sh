#!/bin/bash
# recover.test.sh - app recovery and its rehearsal against a throw-away restic repository, a loopback btrfs appdata and a pretend docker.
# Needs root, loop devices, btrfs-progs and restic; skips otherwise. Touches nothing outside a temp folder.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
RB=${RESTIC_BIN:-/boot/optional/bin/restic}
[ "$(id -u)" = 0 ] && command -v mkfs.btrfs >/dev/null && [ -r "$RB" ] || { echo "SKIP: needs root, btrfs-progs and restic"; exit 0; }
T=$(mktemp -d); M=$T/pool
cleanup() { umount "$M" 2>/dev/null || umount -l "$M" 2>/dev/null; rm -rf "$T"; }; trap cleanup EXIT
truncate -s 600M "$T/pool.img" && mkfs.btrfs -q -f "$T/pool.img" && mkdir "$M" && mount -o loop "$T/pool.img" "$M" || { echo "SKIP: cannot mount a loop btrfs here"; exit 0; }
cp "$RB" "$T/restic"; chmod +x "$T/restic"; echo test-password-123456 > "$T/pw"; mkdir -p "$T/log" "$T/bin" "$T/dk"
AD=$M/appdata; mkdir -p "$AD"
btrfs subvolume create "$AD/app1" >/dev/null; echo "alpha" > "$AD/app1/a.txt"; echo '{"x":1}' > "$AD/app1/conf.json"; head -c 100000 /dev/urandom > "$AD/app1/blob.bin"
btrfs subvolume create "$AD/app2" >/dev/null; echo "beta" > "$AD/app2/b.txt"
btrfs subvolume create "$AD/vpn" >/dev/null; echo "v" > "$AD/vpn/v.txt"
# ---- pretend docker: containers described by $T/dk/<name>.json (an `inspect` array), a log of every command, sandbox state in $T/dk
cat > "$T/bin/docker" <<'STUB'
#!/bin/bash
D=$DK_DIR; echo "docker $*" >> "$DK_LOG"
case "$1" in
  ps) ls "$D"/c-*.json 2>/dev/null | sed 's|.*/c-||;s|\.json$||' ;;
  inspect) case "$2" in -f) f=$3; n=$4; case "$f" in *Health*) echo ;; *NetworkMode*) jq -r '.[0].HostConfig.NetworkMode' "$D/c-$n.json" 2>/dev/null ;; *'{{.Id}}'*) jq -r '.[0].Id' "$D/c-$n.json" ;; *Status*) [ -f "$D/sb-$n.fail" ] && echo exited || echo running ;; *RestartCount*) echo 0 ;; *) echo ;; esac ;;
           *) [ -f "$D/c-$2.json" ] && cat "$D/c-$2.json" || { [ -f "$D/sb-$2" ] && echo '[{"State":{}}]' || exit 1; } ;; esac ;;
  image) [ "$2" = inspect ] && { [ -f "$D/noimage" ] && exit 1; echo '[{}]'; } ;;
  create) shift; while [ $# -gt 0 ]; do [ "$1" = --name ] && n=$2; shift; done; echo "$n" > "$D/sb-$n"; echo "$n" ;;
  start) [ -f "$D/sb-$2" ] && { [ -f "$D/startfail" ] && touch "$D/sb-$2.fail"; exit 0; }; echo started "$2" >> "$D/started" ;;
  stop) shift; [ "$1" = -t ] && shift 2; echo "$1" >> "$D/stopped" ;;
  rm) rm -f "$D/sb-$3" "$D/sb-$3.fail" ;;
  logs) echo "app log line" ;;
esac
exit 0
STUB
chmod +x "$T/bin/docker"
ctr() { # ctr <name> <image> <bind source> [capadd]
  jq -nc --arg n "$1" --arg img "$2" --arg src "$3" --arg cap "${4:-}" '[{Id:("id"+$n),Name:("/"+$n),Config:{Image:$img,Env:["A=1"],User:"",Cmd:["run"],Entrypoint:null,Labels:{}},HostConfig:{NetworkMode:"bridge",Privileged:false,CapAdd:(if $cap=="" then null else [$cap] end),Devices:null},Mounts:[{Type:"bind",Source:$src,Destination:"/config",RW:true},{Type:"bind",Source:"/mnt/media",Destination:"/media",RW:false}]}]' > "$T/dk/c-$1.json"; }
ctr app1 ex/app1:latest "$AD/app1"; ctr app2 ex/app2:latest "$AD/app2"; ctr vpn ex/vpn:latest "$AD/vpn" NET_ADMIN
cat > "$T/settings.json" <<JSON
{"enabled":true,"password_file":"$T/pw","restic_binary":"$T/restic","log_dir":"$T/log","cache_dir":"$T/cache","alerts":{"notify":false},
 "sources":{"include_boot":false,"include_docker_state":false,"appdata_dir":"$AD","extra_paths":["$AD"]},
 "rehearsal":{"enabled":true,"include":["$AD"],"defer_while":["$T/busy.lock"],"scratch_dir":"$T/scratch","source":"local"},
 "destinations":[{"id":"loc","name":"Scratch","role":"local","type":"folder","path":"$T/repo"}]}
JSON
export MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json MRB_DOCKER=$T/bin/docker DK_DIR=$T/dk DK_LOG=$T/dk.log MRB_STABLE_SECONDS=2 MRB_HEALTH_WAIT=20 MRB_POOL_ROOT=$M
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
st() { jq -r "$1" "$T/log/status.json"; }
bash "$ENG/mrb-backup.sh" --local >/dev/null 2>&1; t "a backup to recover from" ok "$(st '.backup.destinations.loc.result')"
sleep 1
Rc() { bash "$ENG/mrb-recover.sh" "$@" 2>&1 | tail -1; }
t "the apps with data in the backup are listed" "app1 app2 vpn" "$(bash "$ENG/mrb-recover.sh" list | sort | tr '\n' ' ' | sed 's/ $//')"
# ---- rehearsal
OUT=$(Rc rehearse app1); case "$OUT" in "OK: app1 can be restored"*) ok "rehearsal of app1 passes" ;; *) bad "rehearsal of app1 passes ($OUT)" ;; esac
t "the sandbox copy is gone afterwards" 0 "$(ls "$T/dk"/sb-* 2>/dev/null | wc -l)"
t "the sandbox had no network" 1 "$(grep -c -- '--network none' "$T/dk.log" | awk '{print ($1>0)}')"
t "the original media folder was mounted read-only" 1 "$(grep -c -- '/mnt/media:/media:ro' "$T/dk.log" | awk '{print ($1>0)}')"
t "the scratch restore is removed" 0 "$(ls "$T/scratch" 2>/dev/null | wc -l)"
t "the page summary says app1 is proven" "1 app1" "$(st '.rehearsal.apps | "\(.proven|length) \(.proven[0])"')"
t "rotation picks an app not yet rehearsed" "app2" "$(bash "$ENG/mrb-recover.sh" rehearse 2>&1 | grep -o 'app2' | head -1)"
t "an app that needs a VPN device is skipped, not failed" "skipped" "$(Rc rehearse vpn >/dev/null; st '.rehearsal.apps.skipped|if index("vpn") then "skipped" else "no" end')"
touch "$T/dk/startfail"; case "$(Rc rehearse app1)" in FAILED:*) ok "a copy that does not start fails the rehearsal" ;; *) bad "a copy that does not start fails the rehearsal" ;; esac
t "and raises an alert" true "$(st '.alerts.rehearsal_app_app1 != null')"
rm -f "$T/dk/startfail"; Rc rehearse app1 >/dev/null; t "and the alert clears once it passes" null "$(st '.alerts.rehearsal_app_app1')"
( exec 7>"$T/busy.lock"; flock 7; t "deferred while another job holds its lock" "OK: deferred, another job is running" "$(Rc rehearse app1)" )
# a damaged backup is caught
while read -r f; do for off in 40 120 400 3000 40000 120000; do head -c 64 /dev/urandom | dd of="$f" bs=1 seek=$off conv=notrunc 2>/dev/null; done; done < <(find "$T/repo/data" -type f)
case "$(Rc rehearse app1)" in FAILED:*) ok "a damaged backup fails the rehearsal" ;; *) bad "a damaged backup fails the rehearsal" ;; esac
rm -rf "$T/repo" "$T/cache"; bash "$ENG/mrb-backup.sh" --local >/dev/null 2>&1; sleep 1
# ---- the real recovery
t "plan stops nothing" 0 "$(: > "$T/dk/stopped"; Rc app app1 --plan >/dev/null; wc -l < "$T/dk/stopped")"
case "$(Rc app app1 --plan)" in "OK: would stop app1"*) ok "plan describes the steps" ;; *) bad "plan describes the steps" ;; esac
echo "damaged" > "$AD/app1/a.txt"; rm -f "$AD/app1/conf.json"
OUT=$(Rc app app1); case "$OUT" in "OK: app1 is back as it was in snapshot"*) ok "recovery succeeds" ;; *) bad "recovery succeeds ($OUT)" ;; esac
t "the data is back as it was in the backup" "alpha" "$(cat "$AD/app1/a.txt")"
t "the deleted file is back" '{"x":1}' "$(cat "$AD/app1/conf.json")"
t "the folder is still a subvolume" 256 "$(stat -c %i "$AD/app1")"
t "the damaged data is kept aside" "damaged" "$(cat "$AD"/.mrb-old-app1-*/a.txt)"
t "the app was stopped and started" "app1" "$(sort -u "$T/dk/stopped" | tr '\n' ' ' | sed 's/ $//')"
t "the recovery is recorded" "app1" "$(st '.recover.last.app')"
t "an unknown app is refused" "FAILED: no such container: nope" "$(Rc app nope)"
t "a bad name is refused" "FAILED: bad container name" "$(Rc app 'a b')"
# ---- a brand-new pool
rm -f "$T/dk/startfail"; : > "$T/log/pool-before"
case "$(Rc rehearse-pool)" in "OK: a brand-new pool restored"*) ok "the new-pool rehearsal passes" ;; *) bad "the new-pool rehearsal passes ($(Rc rehearse-pool))" ;; esac
t "it recorded which apps went into the new pool" "app1 app2 vpn" "$(st '.rehearsal.pool.apps|sort|join(" ")')"
t "and that one disk missing was survived" true "$(st '.rehearsal.pool.one_disk_missing_ok')"
t "no stand-in disk is left attached" 0 "$(losetup -a | grep -c "$T/scratch")"
t "the scratch files are removed" 0 "$(ls "$T/scratch" 2>/dev/null | wc -l)"
# ---- the action layer (what the page sends)
export MRB_MAILBOX=$T/mb.json
act() { echo "{\"_action\":$1}" > "$T/mb.json"; bash "$ENG/mrb-action.sh" "$T/mb.json" >/dev/null 2>&1; jq -r ".actions[\"$2\"] | \"\\(.state): \\(.message)\"" "$T/log/status.json"; }
case "$(act '{"type":"recover_app","container":"app2"}' recover_app)" in "failed: to put the app's data back"*RECOVER*) ok "recovering needs the word RECOVER" ;; *) bad "recovering needs the word RECOVER ($(act '{"type":"recover_app","container":"app2"}' recover_app))" ;; esac
case "$(act '{"type":"recover_plan","container":"a b"}' recover_plan)" in "failed: bad container name") ok "a bad container name is refused by the action" ;; *) bad "a bad container name is refused by the action" ;; esac
case "$(act '{"type":"recover_plan","container":"app2","source":"nowhere"}' recover_plan)" in "failed: the source must be"*) ok "an unknown source is refused" ;; *) bad "an unknown source is refused" ;; esac
case "$(act '{"type":"recover_plan","container":"app2"}' recover_plan)" in "ok: would stop app2"*) ok "the plan is available through the action layer" ;; *) bad "the plan is available through the action layer ($(act '{"type":"recover_plan","container":"app2"}' recover_plan))" ;; esac
[ $fail = 0 ] && echo "ALL RECOVERY TESTS PASSED" || { echo "SOME RECOVERY TESTS FAILED"; exit 1; }
