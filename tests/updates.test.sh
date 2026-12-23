#!/bin/bash
# updates.test.sh - container updates: check, update with a data snapshot, health failure, rollback (data + image), pruning, action guards.
# Needs root, loop devices and btrfs-progs; skips otherwise. docker and docker-compose are replaced by stubs; nothing outside a temp folder is touched.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
[ "$(id -u)" = 0 ] && command -v mkfs.btrfs >/dev/null || { echo "SKIP: needs root and btrfs-progs"; exit 0; }
T=$(mktemp -d); M=$T/pool
cleanup() { umount "$M" 2>/dev/null || umount -l "$M" 2>/dev/null; rm -rf "$T"; }; trap cleanup EXIT
truncate -s 400M "$T/pool.img" && mkfs.btrfs -q -f "$T/pool.img" && mkdir "$M" && mount -o loop "$T/pool.img" "$M" || { echo "SKIP: cannot mount a loop btrfs here"; exit 0; }
mkdir -p "$T/log" "$T/bin" "$T/dk"
AD=$M/appdata; mkdir -p "$AD/plain"; btrfs subvolume create "$AD/app1" >/dev/null; echo one > "$AD/app1/a.txt"; echo pl > "$AD/plain/p.txt"
echo "services: {}" > "$T/compose.yaml"

# ---- fake docker: state in $T/dk (tags = "ref id" lines, img-<container> = image id, st-<container> = running|exited) ----
cat > "$T/bin/docker" <<'STUB'
#!/bin/bash
D=$DK_DIR; echo "docker $*" >> "$DK_LOG"
resolve() { case "$1" in sha256:*) echo "$1" ;; *) awk -v r="$1" '$1==r{print $2}' "$D/tags" | tail -1 ;; esac; }
img_json() { local id; id=$(resolve "$1"); [ -n "$id" ] || exit 1
  jq -nc --arg id "$id" --arg d "$(cat "$D/digest-$id" 2>/dev/null)" --arg v "$(cat "$D/ver-$id" 2>/dev/null)" '[{Id:$id,Created:"2026-01-01T00:00:00Z",RepoDigests:(if $d=="" then [] else [$d] end),Config:{Labels:{"org.opencontainers.image.version":$v}}}]'; }
case "$1" in
  ps) cut -d' ' -f1 "$D/containers" ;;
  inspect)
    if [ "$2" = -f ]; then n=$4
      case "$3" in
        '{{.Id}}') echo "id-$n-0123456789abcdef" ;;
        '{{.HostConfig.NetworkMode}}') jq -r '.[0].HostConfig.NetworkMode' "$D/c-$n.json" ;;
        '{{.State.Status}}') cat "$D/st-$n" ;;
        '{{if .State.Health}}'*) f="$D/health-$n"; if [ -f "$f" ]; then [ "$(cat "$D/img-$n")" = "$(cat "$f")" ] && echo unhealthy || echo healthy; fi ;;
        '{{.RestartCount}}') echo 0 ;;
      esac
    else n=$2; [ -f "$D/c-$n.json" ] || exit 1; jq --arg i "$(cat "$D/img-$n")" --arg s "$(cat "$D/st-$n")" '.[0].Image=$i|.[0].State.Status=$s' "$D/c-$n.json"; fi ;;
  image) [ "$2" = inspect ] && img_json "$3" ;;
  pull) [ -f "$D/pullfail" ] && exit 1; printf "abcdef012345: Downloading [==>  ]  10.5MB/42MB\r\n"; ref=$2; [ -f "$D/newid" ] && { grep -v "^$ref " "$D/tags" > "$D/tags.n"; echo "$ref $(cat "$D/newid")" >> "$D/tags.n"; mv "$D/tags.n" "$D/tags"; } ;;
  tag) id=$(resolve "$2"); grep -v "^$3 " "$D/tags" > "$D/tags.n"; echo "$3 $id" >> "$D/tags.n"; mv "$D/tags.n" "$D/tags" ;;
  rmi) grep -v "^$2 " "$D/tags" > "$D/tags.n"; mv "$D/tags.n" "$D/tags" ;;
  stop) echo exited > "$D/st-${@: -1}" ;;
  start) echo running > "$D/st-$2" ;;
  buildx) cat "$D/remote-$(echo "$4" | tr '/:' '__')" 2>/dev/null ;;
esac
exit 0
STUB
cat > "$T/bin/docker-compose" <<'STUB'
#!/bin/bash
D=$DK_DIR; echo "compose $*" >> "$DK_LOG"
args=("$@"); cmd=""; svc=""; for a in "${args[@]}"; do case "$a" in pull|up) cmd=$a ;; esac; done; svc=${args[-1]}
ref=$(jq -r '.[0].Config.Image' "$D/c-$svc.json")
case "$cmd" in
  pull) [ -f "$D/pullfail" ] && exit 1; printf "abcdef012345: Downloading [==>  ]  10.5MB/42MB\r\n"; [ -f "$D/newid" ] && { grep -v "^$ref " "$D/tags" > "$D/tags.n"; echo "$ref $(cat "$D/newid")" >> "$D/tags.n"; mv "$D/tags.n" "$D/tags"; } ;;
  up) id=$(awk -v r="$ref" '$1==r{print $2}' "$D/tags" | tail -1); echo "$id" > "$D/img-$svc"; echo running > "$D/st-$svc" ;;
esac
exit 0
STUB
cat > "$T/bin/mos-deploy_docker" <<'STUB'
#!/bin/bash
# fake MOS deploy: update_container pulls (via the docker stub) then recreates; recreate_container only recreates. Runs in the templates folder.
D=$DK_DIR; echo "mos-deploy $*" >> "$DK_LOG"
n=${1%.json}; ref=$(jq -r .repo "$1")
[ "$2" = update_container ] && "$MRB_DOCKER" pull "$ref"
id=$(awk -v r="$ref" '$1==r{print $2}' "$D/tags" | tail -1); echo "$id" > "$D/img-$n"; echo running > "$D/st-$n"
STUB
cat > "$T/bin/mos-api_cli" <<'STUB'
#!/bin/bash
echo "mos-api $*" >> "$DK_LOG"
STUB
chmod +x "$T/bin/docker" "$T/bin/docker-compose" "$T/bin/mos-deploy_docker" "$T/bin/mos-api_cli"
mkdir -p "$T/templates"; echo '[{"stack":"p"}]' > "$T/mos-compose-state"; echo '{"update_check":{"auto_update":{"enabled":false}}}' > "$T/mos-docker.json"
export MRB_MOS_DEPLOY=$T/bin/mos-deploy_docker MRB_TEMPLATES=$T/templates MRB_MOS_API=$T/bin/mos-api_cli MRB_MOS_COMPOSE_STATE=$T/mos-compose-state MRB_MOS_DOCKER_JSON=$T/mos-docker.json
export DK_DIR=$T/dk DK_LOG=$T/docker.log MRB_DOCKER=$T/bin/docker MRB_COMPOSE=$T/bin/docker-compose MRB_POOL_ROOT=$T MRB_HEALTH_WAIT=4 MRB_STABLE_SECONDS=1
: > "$DK_LOG"
# images: old1 (v1.0, remote has newer), plain image current, dep image
echo "ex/app1:latest sha256:old1" > "$T/dk/tags"; echo "ex/plain:latest sha256:plain1" >> "$T/dk/tags"; echo "ex/dep:latest sha256:dep1" >> "$T/dk/tags"
echo 1.0 > "$T/dk/ver-sha256:old1"; echo "ex/app1@sha256:d-old1" > "$T/dk/digest-sha256:old1"; echo sha256:d-new1 > "$T/dk/remote-ex_app1_latest"
echo 2.0 > "$T/dk/ver-sha256:new1"; echo "ex/app1@sha256:d-new1" > "$T/dk/digest-sha256:new1"
echo "ex/plain@sha256:d-plain1" > "$T/dk/digest-sha256:plain1"; echo sha256:d-plain1 > "$T/dk/remote-ex_plain_latest"
echo "ex/dep@sha256:d-dep1" > "$T/dk/digest-sha256:dep1"; echo sha256:d-dep1 > "$T/dk/remote-ex_dep_latest"
mkc() {   # mkc <name> <image ref> <image id> <bind or ""> <network mode> <compose yes|no> [extra labels json]
  local lab='{}'; [ "$6" = yes ] && lab=$(jq -nc --arg f "$T/compose.yaml" --arg n "$1" '{"com.docker.compose.project":"p","com.docker.compose.service":$n,"com.docker.compose.project.config_files":$f,"com.docker.compose.project.working_dir":"/x/compose_p"}')
  lab=$(echo "$lab" | jq -c --argjson x "${7:-{\}}" '. + $x')
  jq -nc --arg n "$1" --arg ref "$2" --arg b "$4" --arg nm "$5" --argjson l "$lab" '[{Name:("/"+$n),Image:"",Config:{Image:$ref,Labels:$l},State:{Status:"running"},HostConfig:{NetworkMode:$nm},Mounts:(if $b=="" then [] else [{Type:"bind",Source:$b}] end)}]' > "$T/dk/c-$1.json"
  echo "$3" > "$T/dk/img-$1"; echo running > "$T/dk/st-$1"; echo "$1 x" >> "$T/dk/containers"
}
mkc app1c ex/app1:latest sha256:old1 "$AD/app1" default yes
mkc depc ex/dep:latest sha256:dep1 "" container:app1c yes
mkc plainc ex/plain:latest sha256:plain1 "$AD/plain" default yes
mkc extc ex/plain:latest sha256:plain1 "" default no
btrfs subvolume create "$AD/tmpl" >/dev/null; echo t1 > "$AD/tmpl/t.txt"
echo "ex/tmpl:latest sha256:tmpl1" >> "$T/dk/tags"; echo 1.0 > "$T/dk/ver-sha256:tmpl1"; echo "ex/tmpl@sha256:d-tmpl1" > "$T/dk/digest-sha256:tmpl1"; echo sha256:d-tmpl2 > "$T/dk/remote-ex_tmpl_latest"
echo 2.0 > "$T/dk/ver-sha256:tmpl2"; echo "ex/tmpl@sha256:d-tmpl2" > "$T/dk/digest-sha256:tmpl2"
mkc tmplc ex/tmpl:latest sha256:tmpl1 "$AD/tmpl" default no
echo '{"name":"tmplc","repo":"ex/tmpl:latest"}' > "$T/templates/tmplc.json"
cat > "$T/settings.json" <<JSON
{"enabled":true,"log_dir":"$T/log","sources":{"appdata_dir":"$AD","extra_paths":[]},"alerts":{"notify":false},"snapshots":{"enabled":true,"min_free_percent":1}}
JSON
export MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json MRB_MAILBOX=$T/mb.json
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
U() { bash "$ENG/mrb-updates.sh" "$@" 2>&1 | tail -1; }
hist() { jq -r "$1" "$T/log/updates-history.json"; }

# ---- check ----
U check >/dev/null
C=$T/log/updates.json
t "an image with a newer digest is 'available'" available "$(jq -r '.containers[]|select(.name=="app1c").status' $C)"
t "an image whose digest matches is 'current'" current "$(jq -r '.containers[]|select(.name=="plainc").status' $C)"
t "version label is shown" 1.0 "$(jq -r '.containers[]|select(.name=="app1c").version' $C)"
t "dependants (shared network) are found" '["depc"]' "$(jq -c '.containers[]|select(.name=="app1c").dependants' $C)"
t "subvolume data folder is found" "[\"$AD/app1\"]" "$(jq -c '.containers[]|select(.name=="app1c").folders' $C)"
t "app1c can be updated" true "$(jq -r '.containers[]|select(.name=="app1c").can_update' $C)"
t "app on a plain folder is blocked" false "$(jq -r '.containers[]|select(.name=="plainc").can_update' $C)"
jq -r '.containers[]|select(.name=="plainc").blocked_because' $C | grep -q "not a snapshot subvolume" && ok "and says why" || bad "and says why"
t "a container without a compose file is not updatable" false "$(jq -r '.containers[]|select(.name=="extc").can_update' $C)"
t "a MOS template container is updatable by its template" mos "$(jq -r '.containers[]|select(.name=="tmplc").method' $C)"
t "compose containers say so" compose "$(jq -r '.containers[]|select(.name=="app1c").method' $C)"
jq -r '.containers[]|select(.name=="extc").blocked_because' $C | grep -q "made by hand" && ok "a hand-made container says why it cannot be updated" || bad "a hand-made container says why"
t "list merges check and history" 0 "$(bash "$ENG/mrb-updates.sh" list | jq '.history|length')"

# ---- update ----
t "refuses an app on a plain folder" "FAILED: its data folder $AD/plain is not a snapshot subvolume: convert it on the Snapshots tab first, so there is something to roll back to" "$(U update plainc)"
t "refuses a hand-made container" "FAILED: extc was made by hand (docker run): there is no compose file or MOS template to recreate it from" "$(U update extc)"
echo sha256:new1 > "$T/dk/newid"; echo one > "$AD/app1/a.txt"; : > "$DK_LOG"
OUT=$(U update app1c); case "$OUT" in "OK: app1c updated to 2.0"*) ok "update succeeds" ;; *) bad "update succeeds ($OUT)" ;; esac
t "container now runs the new image" sha256:new1 "$(cat "$T/dk/img-app1c")"
t "previous image is kept under a rollback tag" sha256:old1 "$(awk '$1 ~ /^mrb-rollback\/app1c:/{print $2}' "$T/dk/tags")"
t "history records version change" "1.0 2.0 ok" "$(hist '.[0]|"\(.version_from) \(.version_to) \(.state)"')"
SNAP=$(hist '.[0].snapshots[0].snapshot'); [ "$(cat "$SNAP/a.txt" 2>/dev/null)" = one ] && ok "data snapshot holds the data from before the update" || bad "data snapshot holds the data from before the update"
btrfs property get -ts "$SNAP" ro 2>/dev/null | grep -q true && ok "and is read-only" || bad "and is read-only"
L=$(grep -n -E '^docker stop' "$DK_LOG" | head -2 | tr '\n' ' '); echo "$L" | grep -q "depc.*app1c" && ok "dependant is stopped before the app" || bad "dependant is stopped before the app ($L)"
grep -q "^compose .* up -d --no-deps depc" "$DK_LOG" && ok "dependant is brought back after the app" || bad "dependant is brought back after the app"
[ "$(grep -n 'up -d --no-deps app1c' "$DK_LOG" | head -1 | cut -d: -f1)" -lt "$(grep -n 'up -d --no-deps depc' "$DK_LOG" | head -1 | cut -d: -f1)" ] && ok "in that order" || bad "in that order"
t "no progress marker is left behind" null "$(jq -r '.updates.run' "$T/log/status.json")"
H=$T/log/updates-history.json
t "the download output goes to the log and the download is reported finished" "yes" "$(grep -q "Downloading" "$T/log/updates.log" 2>/dev/null && jq -r '[.[]|select(.container=="app1c" and .state=="ok")][-1].log|map(.m)|if (map(test("download finished"))|any) then "yes" else "no" end' "$H")"
t "the update keeps a step-by-step log" "yes" "$(jq -r '[.[]|select(.container=="app1c" and .state=="ok")][-1].log|map(.m)|if (map(test("downloading"))|any) and (map(test("snapshot done"))|any) and (map(test("is healthy"))|any) then "yes" else "no" end' "$H")"
t "update with the same image is a no-op" "OK: app1c is already up to date" "$(U update app1c)"

# the compose update told MOS its stack is current (nothing else in the stack was waiting)
grep -q "^mos-api compose:sync-shas p$" "$DK_LOG" && ok "MOS's record of the stack is brought up to date" || bad "MOS's record of the stack is brought up to date"
t "the check list shows it current without another registry check" current "$(jq -r '.containers[]|select(.name=="app1c").status' "$C")"

# ---- rollback ----
echo two > "$AD/app1/a.txt"                       # data written after the update
t "rollback refuses unknown mode" "FAILED: unknown rollback mode 'sideways' (both or image)" "$(U rollback app1c sideways)"
OUT=$(U rollback app1c both); case "$OUT" in "OK: app1c is back on its previous version and its data"*) ok "rollback (data + image) succeeds" ;; *) bad "rollback succeeds ($OUT)" ;; esac
t "data is as before the update" one "$(cat "$AD/app1/a.txt")"
t "image is the previous one" sha256:old1 "$(cat "$T/dk/img-app1c")"
t "the state before the rollback is kept aside" 1 "$(ls -d "$AD"/.mrb-old-app1-* 2>/dev/null | wc -l)"
t "history says rolled back" rolled_back "$(hist '.[0].state')"
t "after a rollback the check list shows the update as available again" available "$(jq -r '.containers[]|select(.name=="app1c").status' "$C")"
t "the rollback keeps its log with the entry" "yes" "$(jq -r '[.[]|select(.container=="app1c" and .state=="rolled_back")][-1].rollback_log|map(.m)|if (map(test("putting the previous image back"))|any) and (map(test("rolled back"))|any) then "yes" else "no" end' "$H")"
t "nothing left to roll back" "FAILED: there is no update to roll back for app1c" "$(U rollback app1c both)"
btrfs subvolume show "$AD/app1" >/dev/null 2>&1 && ok "the folder is a subvolume again" || bad "the folder is a subvolume again"

# image-only rollback keeps the data
: > "$DK_LOG"; U update app1c >/dev/null; echo three > "$AD/app1/a.txt"
OUT=$(U rollback app1c image); case "$OUT" in "OK: app1c is back on its previous version"*) ok "image-only rollback succeeds" ;; *) bad "image-only rollback ($OUT)" ;; esac
t "image-only rollback keeps the new data" three "$(cat "$AD/app1/a.txt")"

# ---- MOS template container ----
echo sha256:tmpl2 > "$T/dk/newid"; echo t1 > "$AD/tmpl/t.txt"; : > "$DK_LOG"
OUT=$(U update tmplc); case "$OUT" in "OK: tmplc updated to 2.0"*) ok "template container: update succeeds" ;; *) bad "template container update ($OUT)" ;; esac
grep -q "^mos-deploy tmplc.json update_container" "$DK_LOG" && ok "recreated with MOS's own deploy script" || bad "recreated with MOS's own deploy script"
grep -q "^compose " "$DK_LOG" && bad "no compose call for a template container" || ok "no compose call for a template container"
t "template container runs the new image" sha256:tmpl2 "$(cat "$T/dk/img-tmplc")"
t "MOS's stack record is untouched for a template container" 0 "$(grep -c 'sync-shas' "$DK_LOG")"
echo t2 > "$AD/tmpl/t.txt"; : > "$DK_LOG"
OUT=$(U rollback tmplc both); case "$OUT" in "OK: tmplc is back on its previous version"*) ok "template container: rollback succeeds" ;; *) bad "template rollback ($OUT)" ;; esac
grep -q "^mos-deploy tmplc.json recreate_container" "$DK_LOG" && ok "rolled back with recreate_container (no pull)" || bad "rolled back with recreate_container"
t "template container is on the old image again" sha256:tmpl1 "$(cat "$T/dk/img-tmplc")"
t "and its data is back" t1 "$(cat "$AD/tmpl/t.txt")"
echo sha256:new1 > "$T/dk/newid"

# ---- failures ----
echo sha256:new1 > "$T/dk/health-app1c"; echo sha256:new1 > "$T/dk/newid"; echo "ex/app1:latest sha256:old1" | cat - <(grep -v '^ex/app1:latest ' "$T/dk/tags") > "$T/dk/tags.n"; mv "$T/dk/tags.n" "$T/dk/tags"; echo sha256:old1 > "$T/dk/img-app1c"
OUT=$(U update app1c); case "$OUT" in "FAILED: the new version did not become healthy"*"Roll back"*) ok "an unhealthy new version is reported with the way back" ;; *) bad "unhealthy update reported ($OUT)" ;; esac
t "history keeps the failed update so it can be rolled back" failed "$(hist '.[-1].state')"
rm -f "$T/dk/health-app1c"
OUT=$(U rollback app1c both); case "$OUT" in OK:*) ok "the failed update can be rolled back" ;; *) bad "failed update rolled back ($OUT)" ;; esac
touch "$T/dk/pullfail"; echo sha256:old1 > "$T/dk/img-app1c"; BEFORE=$(cat "$T/dk/tags" | wc -l)
OUT=$(U update app1c); case "$OUT" in "FAILED: the new image could not be downloaded"*) ok "a failed download changes nothing" ;; *) bad "failed download ($OUT)" ;; esac
t "and leaves no rollback tag" "$BEFORE" "$(wc -l < "$T/dk/tags")"
grep -q '^docker stop .*app1c' <(tail -5 "$DK_LOG") && bad "app was not stopped by a failed download" || ok "app was not stopped by a failed download"
rm -f "$T/dk/pullfail"

# ---- pruning: only the newest two updates per container keep their image and snapshot ----
echo sha256:old1 > "$T/dk/img-app1c"
for i in 1 2 3; do echo "$i" > "$T/dk/ver-sha256:new$i" 2>/dev/null; done
for i in 2 3 4; do
  echo "sha256:new$i" > "$T/dk/newid"; echo "ex/app1@sha256:d-new$i" > "$T/dk/digest-sha256:new$i"; echo "$i.0" > "$T/dk/ver-sha256:new$i"; sleep 1; U update app1c >/dev/null
done
t "older updates expire" 1 "$(hist '[.[]|select(.container=="app1c" and .state=="expired")]|length > 0 | if . then 1 else 0 end')"
t "at most two rollback tags remain" "true" "$([ "$(awk '$1 ~ /^mrb-rollback\/app1c:/' "$T/dk/tags" | wc -l)" -le 2 ] && echo true || echo false)"
t "at most two update snapshot folders remain" "true" "$([ "$(ls "$M/.snapshots/update/app1c" | wc -l)" -le 2 ] && echo true || echo false)"


# ---- scheduled job: modes, notifications, automatic rollback ----
mkimg() { echo "ex/$1:latest sha256:$1-1" >> "$T/dk/tags"; echo "$2" > "$T/dk/ver-sha256:$1-1"; echo "ex/$1@sha256:d-$1-1" > "$T/dk/digest-sha256:$1-1"; echo "$3" > "$T/dk/ver-sha256:$1-2"; echo "ex/$1@sha256:d-$1-2" > "$T/dk/digest-sha256:$1-2"; echo "sha256:d-$1-2" > "$T/dk/remote-ex_$1_latest"; }
for a in auto hold pin; do btrfs subvolume create "$AD/$a" >/dev/null; echo "$a-old" > "$AD/$a/f.txt"; done
mkimg auto 1.0 2.0; mkimg hold 1.0 2.0; mkimg pin 1.0 2.0
mkc autoc ex/auto:latest sha256:auto-1 "$AD/auto" default yes
mkc holdc ex/hold:latest sha256:hold-1 "$AD/hold" default yes '{"mos.no_autoupdate":"true"}'
mkc pinc ex/pin:latest sha256:pin-1 "$AD/pin" default yes
echo '[{"stack":"p","no_autoupdate":false}]' > "$T/mos-compose-state"
: > "$T/notify.log"; cat > "$T/bin/notify" <<'STUB'
#!/bin/bash
echo "$*" >> "$NOTIFY_LOG"
STUB
chmod +x "$T/bin/notify"; export MRB_NOTIFY=$T/bin/notify NOTIFY_LOG=$T/notify.log
sched_settings() {   # sched_settings <containers json> [auto_rollback true|false]
  cat > "$T/settings.json" <<JSON
{"enabled":true,"log_dir":"$T/log","sources":{"appdata_dir":"$AD","extra_paths":[]},"alerts":{"notify":false},"snapshots":{"enabled":true,"min_free_percent":1},
 "updates":{"enabled":true,"default_mode":"notify","auto_rollback":${2:-true},"notify":true,"pause_between_seconds":0,"containers":$1}}
JSON
}
R() { bash "$ENG/mrb-updates.sh" run 2>&1 | tail -1; }
rm -f "$T/dk/newid"; echo sha256:auto-2 > "$T/dk/newid"            # the registry's newest image for whatever is pulled next (stub pulls by ref below)
# the compose/docker stubs apply $D/newid to any ref: use per-ref ids instead
sed -i 's#\[ -f "\$D/newid" \] \&\& { grep -v "^\$ref " "\$D/tags" > "\$D/tags.n"; echo "\$ref \$(cat "\$D/newid")"#[ -f "$D/newid-$(echo "$ref" | tr "/:" "__")" ] \&\& { grep -v "^$ref " "$D/tags" > "$D/tags.n"; echo "$ref $(cat "$D/newid-$(echo "$ref" | tr "/:" "__")")"#' "$T/bin/docker" "$T/bin/docker-compose"
for a in auto hold pin; do echo "sha256:$a-2" > "$T/dk/newid-ex_${a}_latest"; done

sched_settings '{"autoc":{"mode":"auto"},"holdc":{"mode":"auto"},"pinc":{"mode":"pinned"}}'
U check >/dev/null
t "MOS's no_autoupdate label is seen" true "$(jq -r '.containers[]|select(.name=="holdc").mos_no_autoupdate' $C)"
R > "$T/run1.out"; cat "$T/run1.out" | grep -q "updated 1, rolled back 0" && ok "run 1: the automatic container was updated" || bad "run 1: the automatic container was updated ($(cat "$T/run1.out"))"
t "automatic container runs the new image" sha256:auto-2 "$(cat "$T/dk/img-autoc")"
t "a container held back by MOS was not touched" sha256:hold-1 "$(cat "$T/dk/img-holdc")"
t "a pinned container was not touched" sha256:pin-1 "$(cat "$T/dk/img-pinc")"
grep -q "Updated: autoc" "$T/notify.log" && ok "notification lists the update" || bad "notification lists the update"
grep -q "Held back by MOS (no_autoupdate): holdc" "$T/notify.log" && ok "and the one MOS holds back" || bad "and the one MOS holds back"
grep -q "pinc" "$T/notify.log" && bad "a pinned container is never mentioned" || ok "a pinned container is never mentioned"
: > "$T/notify.log"; R >/dev/null
grep -q "Updated" "$T/notify.log" && bad "run 2: nothing new, so no repeat of the update message" || ok "run 2: nothing new, so no repeat of the update message"

# a notify-only container is announced once per new version
sched_settings '{"pinc":{"mode":"notify"}}'; : > "$T/notify.log"; R >/dev/null
grep -q "Updates available: .*pinc" "$T/notify.log" && ok "notify mode: the new version is announced" || bad "notify mode: the new version is announced"
: > "$T/notify.log"; R >/dev/null
grep -q "pinc" "$T/notify.log" && bad "notify mode: not announced again" || ok "notify mode: not announced again"
t "notify mode never updates" sha256:pin-1 "$(cat "$T/dk/img-pinc")"

# a new version that does not start properly is rolled back by itself
mkimg bad 1.0 2.0; btrfs subvolume create "$AD/bad" >/dev/null; echo bad-old > "$AD/bad/f.txt"; mkc badc ex/bad:latest sha256:bad-1 "$AD/bad" default yes; echo "sha256:bad-2" > "$T/dk/newid-ex_bad_latest"
echo sha256:bad-2 > "$T/dk/health-badc"; sched_settings '{"badc":{"mode":"auto"}}'; : > "$T/notify.log"; U check >/dev/null
RO=$(R); echo "$RO" | grep -q "rolled back 1" && ok "unhealthy automatic update: rolled back by the job" || bad "unhealthy automatic update: rolled back by the job"
t "back on the old image" sha256:bad-1 "$(cat "$T/dk/img-badc")"
t "history marks the rollback as automatic" true "$(jq -r '[.[]|select(.container=="badc")]|last|.auto_rollback' "$T/log/updates-history.json")"
jq -e '.alerts.update_badc' "$T/log/status.json" >/dev/null && ok "a dashboard alert explains it" || bad "a dashboard alert explains it"
grep -q "Rolled back automatically.*badc" "$T/notify.log" && ok "and a notification" || bad "and a notification"
: > "$T/notify.log"; R >/dev/null; t "the failed version is not tried again" sha256:bad-1 "$(cat "$T/dk/img-badc")"
rm -f "$T/dk/health-badc"; echo "sha256:d-bad-3" > "$T/dk/remote-ex_bad_latest"; echo "ex/bad@sha256:d-bad-3" > "$T/dk/digest-sha256:bad-3"; echo sha256:bad-3 > "$T/dk/newid-ex_bad_latest"; echo 3.0 > "$T/dk/ver-sha256:bad-3"
U check >/dev/null; R >/dev/null; t "a newer version is tried, and now works" sha256:bad-3 "$(cat "$T/dk/img-badc")"
jq -e '.alerts.update_badc' "$T/log/status.json" >/dev/null && bad "the alert is cleared after a good update" || ok "the alert is cleared after a good update"

# automatic rollback switched off: the failure is reported, nothing is undone
mkimg off 1.0 2.0; btrfs subvolume create "$AD/off" >/dev/null; mkc offc ex/off:latest sha256:off-1 "$AD/off" default yes; echo sha256:off-2 > "$T/dk/newid-ex_off_latest"
echo sha256:off-2 > "$T/dk/health-offc"; sched_settings '{"offc":{"mode":"auto"}}' false; U check >/dev/null
R | grep -q "needs attention 1" && ok "auto_rollback off: reported as needing attention" || bad "auto_rollback off: reported as needing attention"
t "auto_rollback off: the new version is left for you to judge" sha256:off-2 "$(cat "$T/dk/img-offc")"
rm -f "$T/dk/health-offc"

# a running backup defers the update to the next run without marking the version as failed
mkimg wait 1.0 2.0; btrfs subvolume create "$AD/wait" >/dev/null; mkc waitc ex/wait:latest sha256:wait-1 "$AD/wait" default yes; echo sha256:wait-2 > "$T/dk/newid-ex_wait_latest"
sched_settings '{"waitc":{"mode":"auto"}}'; U check >/dev/null; : > "$T/notify.log"
( exec 9>/tmp/mrb-backup.lock; flock 9; sleep 8 ) & sleep 1
R >/dev/null; t "backup running: the update waits" sha256:wait-1 "$(cat "$T/dk/img-waitc")"
grep -q "Updates available: .*waitc" "$T/notify.log" && ok "and it is announced instead" || bad "and it is announced instead"
wait; R >/dev/null; t "next run, backup finished: it is updated" sha256:wait-2 "$(cat "$T/dk/img-waitc")"

# switched off
sched_settings '{}'; sed -i 's/"enabled":true,"default_mode"/"enabled":false,"default_mode"/' "$T/settings.json"
t "switched off: nothing happens" "OK: scheduled updates are off" "$(R)"

# cron entry
echo '[]' > "$T/cron.json"; sched_settings '{}'; MRB_CRON_JSON=$T/cron.json bash "$ENG/mrb-apply-schedule.sh" >/dev/null 2>&1
t "cron job exists, runs the scheduled job, and is enabled" "true /bin/bash $ENG/mrb-updates.sh run > /dev/null 2>&1" "$(jq -r '.[]|select(.name=="MOS Restic Backup: updates")|"\(.enabled) \(.command)"' "$T/cron.json")"
t "default time is 06:30 daily" "30 6 * * *" "$(jq -r '.[]|select(.name=="MOS Restic Backup: updates")|.schedule' "$T/cron.json")"

# ---- action layer ----
echo '{"enabled":true}' > "$T/mb.json"; act() { echo "{\"_action\":$1}" > "$T/mb.json"; bash "$ENG/mrb-action.sh" "$T/mb.json" >/dev/null 2>&1; jq -r ".actions[\"$2\"].state + \": \" + .actions[\"$2\"].message" "$T/log/status.json"; }
t "rollback of data needs the word ROLLBACK" "failed: to put the data back as well type ROLLBACK to confirm" "$(act '{"type":"update_rollback","container":"app1c","mode":"both"}' update_rollback)"
t "bad container names are refused" "failed: bad container name" "$(act '{"type":"update_run","container":"a;b"}' update_run)"
case "$(act '{"type":"update_check"}' update_check)" in "ok: checked"*) ok "check runs through the action layer" ;; *) bad "check through the action layer" ;; esac
[ $fail = 0 ] && echo "ALL UPDATE TESTS PASSED" || { echo "SOME UPDATE TESTS FAILED"; exit 1; }
