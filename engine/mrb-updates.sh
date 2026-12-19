#!/bin/bash
# mrb-updates.sh - container image updates with a data snapshot first and a rollback afterwards.
#
#   check                      look for newer images (registry digest vs the image each container runs) and write $LOG_DIR/updates.json
#   list                       JSON: the last check plus the update history (read by the page)
#   run                        the scheduled job: check, tell about new updates, update the containers set to "update automatically"
#                              (one at a time) and roll one back by itself when the new version does not become healthy
#   update <container>         pull the new image, stop the app (and anything sharing its network), snapshot its data folders,
#                              recreate it from its compose file, wait until it is healthy, start the dependants
#   rollback <container> <both|image>   put the previous image back (and, for "both", the data folders as they were before the update)
# Two kinds of container can be recreated: ones made from a compose file, and MOS's own template containers (their recipe is
# /boot/config/system/docker/templates/<name>.json, recreated with MOS's mos-deploy_docker so MOS's records stay right).
# Containers made by hand with `docker run` have no recipe, so they are only checked.
# Data snapshots live in <pool>/.snapshots/update/<container>/<stamp>/ and are read-only. Final line of update/rollback: "OK: ..." or "FAILED: ...".
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
. "$HERE/mrb-snap.sh"
mrb_log_init updates
CMD=${1:-}
COMPOSE=${MRB_COMPOSE:-docker-compose}
MOS_DEPLOY=${MRB_MOS_DEPLOY:-/usr/local/bin/mos-deploy_docker}; TEMPLATES=${MRB_TEMPLATES:-/boot/config/system/docker/templates}
MOS_API=${MRB_MOS_API:-mos-api_cli}; MOS_DOCKER_JSON=${MRB_MOS_DOCKER_JSON:-/boot/config/docker.json}; MOS_COMPOSE_STATE=${MRB_MOS_COMPOSE_STATE:-/var/lib/docker/mos/compose-containers}
CACHE=$LOG_DIR/updates.json; HIST=$LOG_DIR/updates-history.json
HEALTH_WAIT=${MRB_HEALTH_WAIT:-180}
APPDATA=$(cfg .sources.appdata_dir); [ -z "$APPDATA" ] && APPDATA=$(jq -r '.appdata // empty' /boot/config/docker.json 2>/dev/null)

# RUNLOG: what happened during this update or rollback, one {t,m} per step; shown live on the page and kept with the history entry
RUNLOG='[]'
runlog_add() { RUNLOG=$(echo "$RUNLOG" | jq -c --arg t "$(date -Is)" --arg m "$1" '. + [{t:$t,m:$m}]'); }
die() { log "updates $CMD FAILED: $1"; if [ -n "${UPD_NAME:-}" ]; then runlog_add "FAILED: $1"; status_set '.updates.run.log=$l|.updates.run.failed=true' --argjson l "$RUNLOG"; fi; echo "FAILED: $1"; exit 1; }
step() { log "$*"; [ -n "${UPD_NAME:-}" ] || return 0; runlog_add "$*"; status_set '.updates.run={container:$c,step:$s,at:$t,log:$l}' --arg c "$UPD_NAME" --arg s "$*" --arg t "$(date -Is)" --argjson l "$RUNLOG"; }
insp()  { "$DOCKER" inspect "$1" 2>/dev/null | jq -c '.[0]'; }
iinsp() { "$DOCKER" image inspect "$1" 2>/dev/null | jq -c '.[0]'; }

# ---- what a container is made of -------------------------------------------------------------------------------------
# binds_of <container json>: bind-mount sources
binds_of() { echo "$1" | jq -r '.Mounts[]?|select(.Type=="bind")|.Source'; }
# compute_roots <container json>: sets ROOTS (subvolumes that hold the app's data) and UNCOVERED (appdata folders that are not on a subvolume)
compute_roots() {
  local b root m; ROOTS=(); UNCOVERED=()
  [ -n "$APPDATA" ] || return 0
  while read -r b; do
    [ -n "$b" ] && [ -e "$b" ] || continue
    snap_supported "$b" || continue
    case "$b" in "$APPDATA"|"$APPDATA"/*) ;; *) continue ;; esac            # media and downloads are not app state
    root=$(snap_root_of "$b") || root=""; m=$(snap_mount "$b")
    if [ -n "$root" ] && [ "$root" != "$m" ]; then case " ${ROOTS[*]} " in *" $root "*) ;; *) ROOTS+=("$root") ;; esac
    else UNCOVERED+=("$b"); fi
  done < <(binds_of "$1")
}
# dependants_of <name>: containers that share this container's network (they must stop before it and start after it)
dependants_of() {
  local name=$1 id c j nm; id=$("$DOCKER" inspect -f '{{.Id}}' "$name" 2>/dev/null)
  for c in $("$DOCKER" ps -a --format '{{.Names}}' 2>/dev/null); do
    [ "$c" = "$name" ] && continue
    nm=$("$DOCKER" inspect -f '{{.HostConfig.NetworkMode}}' "$c" 2>/dev/null)
    case "$nm" in "container:$name"|"container:$id"|"container:${id:0:12}") echo "$c" ;; esac
  done
}
compose_args() {   # compose_args <container json> -> sets CARGS (array) and SVC; returns 1 when the container is not from a compose file
  local j=$1 files f; CARGS=()
  files=$(echo "$j" | jq -r '.Config.Labels["com.docker.compose.project.config_files"] // empty')
  SVC=$(echo "$j" | jq -r '.Config.Labels["com.docker.compose.service"] // empty')
  PROJ=$(echo "$j" | jq -r '.Config.Labels["com.docker.compose.project"] // empty')
  WDIR=$(echo "$j" | jq -r '.Config.Labels["com.docker.compose.project.working_dir"] // empty')
  [ -n "$files" ] && [ -n "$SVC" ] && [ -n "$PROJ" ] || return 1
  CARGS=(-p "$PROJ" --project-directory "${WDIR:-.}")
  local IFS=,; for f in $files; do [ -r "$f" ] || return 1; CARGS+=(-f "$f"); done
}
# how a container is recreated: compose (its compose files), mos (a MOS template) or none (made by hand)
method_of() {   # method_of <container json> <name> -> METHOD
  if compose_args "$1"; then METHOD=compose
  elif [ -f "$TEMPLATES/$2.json" ] && [ -x "$MOS_DEPLOY" ]; then METHOD=mos
  else METHOD=none; fi
}
# recreate_from_image <name>: create the container again from whatever image its reference now points to
recreate() {   # recreate <name> <pull|keep>   (METHOD, CARGS, SVC set by method_of)
  local n=$1 mode=$2
  case "$METHOD" in
    compose) if [ "$mode" = keep ]; then "$COMPOSE" "${CARGS[@]}" up -d --no-deps --force-recreate "$SVC" >>"$MRB_LOG" 2>&1; else "$COMPOSE" "${CARGS[@]}" up -d --no-deps "$SVC" >>"$MRB_LOG" 2>&1; fi ;;
    mos) ( cd "$TEMPLATES" && "$MOS_DEPLOY" "$n.json" "$([ "$mode" = keep ] && echo recreate_container || echo update_container)" ) >>"$MRB_LOG" 2>&1 ;;
    *) return 1 ;;
  esac
}
# pull_progress: reads the output of a pull (docker draws its progress bars with carriage returns when it thinks it has a terminal)
# and turns it into "<percent> <done MB> <total MB>" lines, at most one every 2 seconds
pull_progress() {
  awk '
    function bytes(t,  n, u) { n = t + 0; u = t; sub(/^[0-9.]+/, "", u); if (u ~ /^[kK]/) n *= 1e3; else if (u ~ /^M/) n *= 1e6; else if (u ~ /^G/) n *= 1e9; return n }
    { id = ""; for (i = 1; i <= NF; i++) { f = $i; sub(/:$/, "", f); if (length(f) == 12 && f ~ /^[0-9a-f]+$/) { id = f; break } }
      if (id == "") next
      if ($0 ~ /(Pull complete|Download complete|Already exists)/) { if (tot[id] > 0) cur[id] = tot[id]; seen[id] = 1 }
      for (i = 1; i <= NF; i++) if ($i ~ /^[0-9.]+[kKMG]?B\/[0-9.]+[kKMG]?B$/) { split($i, a, "/"); cur[id] = bytes(a[1]); tot[id] = bytes(a[2]); seen[id] = 1 } }
    { c = 0; t = 0; for (k in seen) { c += cur[k]; t += tot[k] }
      if (t > 0) { now = systime(); if (now - last >= 2) { last = now; printf "%d %d %d\n", c * 100 / t, c / 1e6, t / 1e6; fflush() } } }
  ' 2>/dev/null
}
# pull_run <command...>: run a pull and show its progress on the page (needs `script` for a terminal; without it the pull still works, just without numbers)
pull_run() {
  local rc pct done tot
  if ! command -v script >/dev/null 2>&1 || [ -n "${MRB_NO_PTY:-}" ]; then "$@" >>"$MRB_LOG" 2>&1; return $?; fi
  { script -qefc "$(printf '%q ' "$@")" /dev/null; echo "$?" > "$LOG_DIR/.pull-rc.$$"; } | tr '\r' '\n' | tee -a "$MRB_LOG" | pull_progress | while read -r pct done tot; do
    [ -n "${UPD_NAME:-}" ] && status_set '.updates.run.step=$s|.updates.run.pct=($p|tonumber)' --arg s "downloading the new image: $done MB of $tot MB" --arg p "$pct"
  done
  rc=$(cat "$LOG_DIR/.pull-rc.$$" 2>/dev/null); rm -f "$LOG_DIR/.pull-rc.$$"; return "${rc:-1}"
}
pull_new() {   # pull_new <container json> : download the newer image
  case "$METHOD" in
    compose) pull_run "$COMPOSE" "${CARGS[@]}" pull "$SVC" ;;
    mos) pull_run "$DOCKER" pull "$(echo "$1" | jq -r '.Config.Image')" ;;
    *) return 1 ;;
  esac
}
remote_digest() { timeout "${MRB_REGISTRY_TIMEOUT:-40}" "$DOCKER" buildx imagetools inspect "$1" --format '{{.Manifest.Digest}}' 2>/dev/null | head -1; }

# ---- check -------------------------------------------------------------------------------------------------------------
check_one() {   # check_one <container> -> one JSON object
  local n=$1 j img iid ij ref local_d remote="" st reason="" ver created src folders="[]" can=false why="" deps method=none
  j=$(insp "$n"); [ -n "$j" ] || return 1
  ref=$(echo "$j" | jq -r '.Config.Image'); iid=$(echo "$j" | jq -r '.Image'); ij=$(iinsp "$iid")
  ver=$(echo "$ij" | jq -r '.Config.Labels["org.opencontainers.image.version"] // empty'); created=$(echo "$ij" | jq -r '.Created // empty')
  src=$(echo "$ij" | jq -r '.Config.Labels["org.opencontainers.image.source"] // empty')
  local_d=$(echo "$ij" | jq -c '.RepoDigests // [] | map(split("@")[1])')
  if [ "$(echo "$local_d" | jq 'length')" = 0 ]; then st=local; reason="built on this NAS or loaded from a file: there is no registry to compare with"
  else
    remote=$(remote_digest "$ref")
    if [ -z "$remote" ]; then st=unknown; reason="the registry did not answer (offline, rate limit or login needed)"
    elif echo "$local_d" | jq -e --arg r "$remote" 'index($r)' >/dev/null; then st=current
    else st=available; fi
  fi
  method_of "$j" "$n"
  deps=$(dependants_of "$n" | jq -R . | jq -sc 'map(select(length>0))')
  local pinned=false stackn
  [ "$(echo "$j" | jq -r '.Config.Labels["mos.no_autoupdate"] // empty')" = true ] && pinned=true
  if [ "$METHOD" = compose ] && [ -s "$MOS_COMPOSE_STATE" ]; then stackn=$(basename "$WDIR" | sed 's/^compose_//'); [ "$(jq -r --arg s "$stackn" '[.[]|select(.stack==$s)|.no_autoupdate]|first // false' "$MOS_COMPOSE_STATE" 2>/dev/null)" = true ] && pinned=true; fi
  compute_roots "$j"
  folders=$(printf '%s\n' "${ROOTS[@]:-}" | jq -R . | jq -sc 'map(select(length>0))')
  if [ "$METHOD" = none ]; then why="it was made by hand (docker run), so there is no recipe to recreate it from"
  elif [ ${#UNCOVERED[@]} -gt 0 ]; then why="its data folder ${UNCOVERED[0]} is not a snapshot subvolume (convert it on the Snapshots tab first)"
  else can=true; fi
  jq -nc --arg n "$n" --arg ref "$ref" --arg st "$st" --arg reason "$reason" --arg ver "$ver" --arg created "$created" --arg src "$src" --arg remote "$remote" \
     --argjson folders "$folders" --argjson can "$can" --arg why "$why" --argjson deps "$deps" --argjson mospin "$pinned" --arg method "$METHOD" --arg project "$(echo "$j" | jq -r '.Config.Labels["com.docker.compose.project"] // empty')" --arg state "$(echo "$j" | jq -r '.State.Status')" \
     '{name:$n,image:$ref,state:$state,status:$st,reason:$reason,version:$ver,created:$created,source:$src,remote_digest:$remote,folders:$folders,can_update:$can,blocked_because:$why,dependants:$deps,method:$method,project:$project,mos_no_autoupdate:$mospin}'
}
check() {
  local out; out=$(mktemp); : > "$out.items"
  local n
  for n in $("$DOCKER" ps -a --format '{{.Names}}' 2>/dev/null); do check_one "$n" >> "$out.items" || true; done
  jq -s --arg now "$(date -Is)" '{checked:$now, containers:(sort_by(.name))}' "$out.items" > "$out" && mv "$out" "$CACHE"; rm -f "$out.items"
  log "update check: $(jq '[.containers[]|select(.status=="available")]|length' "$CACHE") of $(jq '.containers|length' "$CACHE") containers have a newer image"
  echo "OK: checked $(jq '.containers|length' "$CACHE") containers, $(jq '[.containers[]|select(.status=="available")]|length' "$CACHE") have a newer image"
}
list_json() {
  local c='{"checked":null,"containers":[]}' h='[]'; [ -s "$CACHE" ] && c=$(cat "$CACHE"); [ -s "$HIST" ] && h=$(cat "$HIST")
  local auto=false; [ "$(jq -r '.update_check.auto_update.enabled // false' "$MOS_DOCKER_JSON" 2>/dev/null)" = true ] && auto=true
  jq -n --argjson c "$c" --argjson h "$h" --argjson a "$auto" '$c + {history:($h|reverse), mos_auto_update:$a}'
}
# after a good update: show the container as current without another registry round trip, and keep MOS's own record right
# (MOS keeps "local" and "remote" digests per compose service; its sync marks the whole stack current, so only when nothing else in it is waiting)
after_update() {   # after_update <container> <version> <project> <stack dir>
  local n=$1 ver=$2 proj=$3 dir=$4 stack others
  [ -s "$CACHE" ] && jq --arg n "$n" --arg v "$ver" 'map_values(.)|.containers|=map(if .name==$n then .status="current"|(if $v!="" then .version=$v else . end) else . end)' "$CACHE" > "$CACHE.tmp" && mv "$CACHE.tmp" "$CACHE"
  [ "$METHOD" = compose ] || return 0
  stack=$(basename "$dir" | sed 's/^compose_//')
  [ -s "$MOS_COMPOSE_STATE" ] && jq -e --arg s "$stack" '.[]|select(.stack==$s)' "$MOS_COMPOSE_STATE" >/dev/null 2>&1 || return 0
  others=$(jq --arg p "$proj" --arg n "$n" '[.containers[]|select(.project==$p and .name!=$n and .status=="available")]|length' "$CACHE" 2>/dev/null)
  [ "${others:-1}" = 0 ] && "$MOS_API" compose:sync-shas "$stack" >/dev/null 2>&1 && log "MOS's record for stack $stack brought up to date"
  return 0
}

# ---- shared by update and rollback -----------------------------------------------------------------------------------
hist_add() { local cur='[]'; [ -s "$HIST" ] && cur=$(cat "$HIST"); echo "$cur" | jq --argjson r "$1" '(. + [$r])[-60:]' > "$HIST.tmp" && mv "$HIST.tmp" "$HIST"; }
hist_set() { jq --arg id "$1" "map(if .id==\$id then ($2) else . end)" "${@:3}" "$HIST" > "$HIST.tmp" && mv "$HIST.tmp" "$HIST"; }
hist_last() { [ -s "$HIST" ] && jq -c --arg n "$1" '[.[]|select(.container==$n and .state!="rolled_back")]|last // empty' "$HIST"; }

STOPPED_DEPS=()
stop_group() {   # stop_group <target> : dependants first, then the target
  local c; for c in $(dependants_of "$1"); do "$DOCKER" stop -t 60 "$c" >/dev/null 2>&1 && STOPPED_DEPS+=("$c") && step "stopped $c"; done
  "$DOCKER" stop -t 60 "$1" >/dev/null 2>&1 || true; step "stopped $1"
}
wait_healthy() {   # wait_healthy <container> -> 0 healthy/stable, 1 not
  local n=$1 t=0 h r0 r st stable=0
  r0=$("$DOCKER" inspect -f '{{.RestartCount}}' "$n" 2>/dev/null)
  while [ $t -lt "$HEALTH_WAIT" ]; do
    st=$("$DOCKER" inspect -f '{{.State.Status}}' "$n" 2>/dev/null); h=$("$DOCKER" inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$n" 2>/dev/null)
    r=$("$DOCKER" inspect -f '{{.RestartCount}}' "$n" 2>/dev/null)
    [ "$st" = running ] || { [ "$st" = exited ] || [ "$st" = dead ] && return 1; }
    [ "$r" = "$r0" ] || return 1
    if [ -n "$h" ]; then [ "$h" = healthy ] && return 0; [ "$h" = unhealthy ] && return 1
    else stable=$((stable+1)); [ $stable -ge "${MRB_STABLE_SECONDS:-20}" ] && return 0; fi
    sleep 1; t=$((t+1))
  done
  [ -n "$h" ] && return 1 || return 0
}
start_deps() {   # recreate or start the containers that share the network of the one just updated
  local c j
  for c in "${STOPPED_DEPS[@]}"; do
    j=$(insp "$c")
    if compose_args "$j"; then "$COMPOSE" "${CARGS[@]}" up -d --no-deps "$SVC" >>"$MRB_LOG" 2>&1 || "$DOCKER" start "$c" >>"$MRB_LOG" 2>&1
    else "$DOCKER" start "$c" >>"$MRB_LOG" 2>&1; fi
    step "started $c"
  done
  STOPPED_DEPS=()
}
snapshot_roots() {   # snapshot_roots <container> <stamp> <roots...> -> JSON array of {root,snapshot}
  local n=$1 stamp=$2; shift 2; local r d out='[]'
  for r in "$@"; do
    d="$(snap_dir "$r")/update/$n/$stamp/$(snap_id_for "$r")"
    mkdir -p "$(dirname "$d")" && snap_create_ro "$r" "$d" || return 1
    out=$(echo "$out" | jq -c --arg r "$r" --arg s "$d" '. + [{root:$r,snapshot:$s}]')
  done
  echo "$out"
}

# ---- update ------------------------------------------------------------------------------------------------------------
update() {
  local n=$1 j ref old_id stamp tag new_id roots=() SNAPS='[]' ver_from ver_to rec id
  UPD_NAME=$n
  [ -n "$n" ] && j=$(insp "$n") && [ -n "$j" ] || die "no such container: $n"
  method_of "$j" "$n"; [ "$METHOD" != none ] || die "$n was made by hand (docker run): there is no compose file or MOS template to recreate it from"
  lock_for_work
  ref=$(echo "$j" | jq -r '.Config.Image'); old_id=$(echo "$j" | jq -r '.Image'); stamp=$(date +%Y%m%dT%H%M%S); id="$n-$stamp"
  compute_roots "$j"; roots=("${ROOTS[@]}")
  [ ${#UNCOVERED[@]} -eq 0 ] || die "its data folder ${UNCOVERED[0]} is not a snapshot subvolume: convert it on the Snapshots tab first, so there is something to roll back to"
  local r fp; for r in "${roots[@]}"; do
    fp=$(snap_free_percent "$r"); [ -z "$fp" ] || [ "$fp" -ge "$(cfg .snapshots.min_free_percent || echo 10)" ] || die "not enough free space on the pool holding $r ($fp% free)"
  done
  local proj_n dir_n; proj_n=$PROJ; dir_n=$WDIR
  ver_from=$(iinsp "$old_id" | jq -r '.Config.Labels["org.opencontainers.image.version"] // empty')
  tag="mrb-rollback/$(echo "$n" | sed 's/[^A-Za-z0-9_.-]/_/g'):$stamp"
  iinsp "$tag" | jq -e . >/dev/null 2>&1 && { stamp="$stamp-$$"; id="$n-$stamp"; tag="mrb-rollback/$(echo "$n" | sed 's/[^A-Za-z0-9_.-]/_/g'):$stamp"; }     # never share a tag with another update
  step "keeping the current image as $tag"
  "$DOCKER" tag "$old_id" "$tag" || die "could not keep the current image"
  step "downloading the new image of $ref"
  if ! pull_new "$j"; then "$DOCKER" rmi "$tag" >/dev/null 2>&1; die "the new image could not be downloaded (see the log): nothing was changed"; fi
  step "download finished"
  new_id=$(iinsp "$ref" | jq -r '.Id')
  if [ "$new_id" = "$old_id" ]; then "$DOCKER" rmi "$tag" >/dev/null 2>&1; log "$n is already on the newest image"; echo "OK: $n is already up to date"; exit 0; fi
  ver_to=$(iinsp "$new_id" | jq -r '.Config.Labels["org.opencontainers.image.version"] // empty')
  stop_group "$n"
  if [ ${#roots[@]} -gt 0 ]; then
    step "taking a snapshot of ${#roots[@]} data folder(s)"
    SNAPS=$(snapshot_roots "$n" "$stamp" "${roots[@]}") || { start_deps_old "$n"; die "the snapshot failed: the app was started again with its old image"; }
  fi
  [ ${#roots[@]} -gt 0 ] && step "snapshot done: $(echo "$SNAPS" | jq -r 'map(.snapshot)|join(", ")')"
  step "starting $n from the new image"
  if ! recreate "$n" pull; then
    step "the new container could not be created: starting the old one again"
    "$DOCKER" start "$n" >>"$MRB_LOG" 2>&1 || { "$DOCKER" tag "$old_id" "$ref" && recreate "$n" keep; }; start_deps
    rec=$(jq -nc --arg id "$id" --arg n "$n" --arg ref "$ref" --arg oi "$old_id" --arg tag "$tag" --arg ni "$new_id" --arg vf "$ver_from" --arg vt "$ver_to" --argjson s "$SNAPS" --arg t "$(date -Is)" --argjson lg "$RUNLOG" \
      '{id:$id,container:$n,image:$ref,old_image:$oi,rollback_tag:$tag,new_image:$ni,version_from:$vf,version_to:$vt,snapshots:$s,state:"failed",finished:$t,note:"the new container could not be created",log:$lg}'); hist_add "$rec"
    die "the new container could not be created (see the log). The old one was started again."
  fi
  step "waiting for $n to be healthy"
  local state=ok note=""
  if wait_healthy "$n"; then step "$n is healthy"; else state=failed; note="the new version did not become healthy within ${HEALTH_WAIT}s"; step "$n did not become healthy"; fi
  start_deps
  rec=$(jq -nc --arg id "$id" --arg n "$n" --arg ref "$ref" --arg oi "$old_id" --arg tag "$tag" --arg ni "$new_id" --arg vf "$ver_from" --arg vt "$ver_to" --argjson s "$SNAPS" --arg st "$state" --arg note "$note" --arg t "$(date -Is)" --argjson lg "$RUNLOG" \
    '{id:$id,container:$n,image:$ref,old_image:$oi,rollback_tag:$tag,new_image:$ni,version_from:$vf,version_to:$vt,snapshots:$s,state:$st,finished:$t,note:$note,log:$lg}')
  hist_add "$rec"; prune_old "$n"
  [ "$state" = ok ] && after_update "$n" "$ver_to" "$proj_n" "$dir_n"
  status_set 'del(.updates.run)'
  [ "$state" = ok ] || die "$note. The previous version and a snapshot of its data are kept: use Roll back."
  log "updated $n ${ver_from:-?} -> ${ver_to:-?}"
  echo "OK: $n updated${ver_to:+ to $ver_to}. The previous version and a snapshot of its data are kept so you can roll back."
}
start_deps_old() { "$DOCKER" start "$1" >>"$MRB_LOG" 2>&1; start_deps; }
# keep the two newest updates per container (image tag and data snapshots); older ones and ones already rolled back are removed
prune_old() {
  local n=$1 keep=2 line
  [ -s "$HIST" ] || return 0
  while read -r line; do
    [ -n "$line" ] || continue
    echo "$line" | jq -r '.rollback_tag' | while read -r t; do "$DOCKER" rmi "$t" >/dev/null 2>&1; done
    echo "$line" | jq -r '.snapshots[]?.snapshot' | while read -r s; do [ -n "$s" ] && snap_delete "$s"; rmdir "$(dirname "$s")" 2>/dev/null; done
    hist_set "$(echo "$line" | jq -r .id)" '.state="expired"|.snapshots=[]'
  done < <(jq -c --arg n "$n" --argjson k $keep '([.[]|select(.container==$n and .state=="rolled_back")][]?), ([.[]|select(.container==$n and (.state=="ok" or .state=="failed"))] | .[:(length-$k)][]?)' "$HIST")
}

# ---- rollback ----------------------------------------------------------------------------------------------------------
rollback() {
  local n=$1 mode=$2 rec j ref tag old_id r s ts moved=() snaps=() x
  UPD_NAME=$n
  case "$mode" in both|image) ;; *) die "unknown rollback mode '$mode' (both or image)" ;; esac
  rec=$(hist_last "$n"); [ -n "$rec" ] || die "there is no update to roll back for $n"
  [ "$(echo "$rec" | jq -r .state)" != expired ] || die "the last update of $n is too old: its previous image was removed"
  tag=$(echo "$rec" | jq -r .rollback_tag); old_id=$(echo "$rec" | jq -r .old_image); ref=$(echo "$rec" | jq -r .image)
  iinsp "$old_id" | jq -e . >/dev/null || die "the previous image is no longer on this NAS"
  j=$(insp "$n"); [ -n "$j" ] || die "no such container: $n"
  method_of "$j" "$n"; [ "$METHOD" != none ] || die "$n has no compose file or MOS template to recreate it from"
  lock_for_work
  mapfile -t snaps < <(echo "$rec" | jq -r '.snapshots[]|"\(.root)\t\(.snapshot)"')
  if [ "$mode" = both ]; then
    for x in "${snaps[@]}"; do r=${x%%$'\t'*}; s=${x#*$'\t'}
      [ -d "$s" ] || die "the data snapshot $s is gone: use \"image only\" or restore from a backup"
      snap_is_subvol "$r" || die "$r is no longer a subvolume"
      [ -z "$(snap_nested "$r")" ] || die "$r holds subvolumes of its own, which a snapshot cannot restore: use \"image only\""
    done
  fi
  stop_group "$n"
  if [ "$mode" = both ]; then
    ts=$(snap_stamp)
    for x in "${snaps[@]}"; do r=${x%%$'\t'*}; s=${x#*$'\t'}
      step "putting the data of $(basename "$r") back as it was before the update"
      local old; old="$(dirname "$r")/.mrb-old-$(basename "$r")-$ts"
      mv "$r" "$old" || { start_deps_old "$n"; die "could not move $r aside"; }
      if ! snap_create_rw "$s" "$r"; then mv "$old" "$r"; start_deps_old "$n"; die "could not restore $r from its snapshot: it was put back as it was"; fi
      moved+=("$old")
    done
  fi
  step "putting the previous image back"
  "$DOCKER" tag "$old_id" "$ref" || die "could not re-tag the previous image"
  recreate "$n" keep || die "the container could not be recreated from the previous image (see the log)"
  local okh=true; step "waiting for $n to be healthy"
  if wait_healthy "$n"; then step "$n is healthy"; else okh=false; step "$n did not become healthy"; fi
  start_deps
  runlog_add "rolled back"
  hist_set "$(echo "$rec" | jq -r .id)" '.state="rolled_back"|.rolled_back=$t|.rollback_mode=$m|.rollback_log=$lg|.old_folders=$o' --argjson lg "$RUNLOG" --arg t "$(date -Is)" --arg m "$mode" --argjson o "$(printf '%s\n' "${moved[@]:-}" | jq -R . | jq -sc 'map(select(length>0))')"
  status_set 'del(.updates.run)'
  [ -s "$CACHE" ] && jq --arg n "$n" --arg v "$(echo "$rec" | jq -r '.version_from // empty')" '.containers|=map(if .name==$n then .status="available"|(if $v!="" then .version=$v else . end) else . end)' "$CACHE" > "$CACHE.tmp" && mv "$CACHE.tmp" "$CACHE"
  [ "$okh" = true ] || die "rolled back, but $n is not healthy yet (see the log)"
  log "rolled back $n ($mode)"
  echo "OK: $n is back on its previous version${moved:+ and its data as it was before the update (the data from after the update is kept as ${moved[0]}${moved[1]:+ and others}, remove it on the Snapshots tab when you are sure)}."
}

# ---- the scheduled job -----------------------------------------------------------------------------------------------
USTATE=$LOG_DIR/updates-state.json
ustate_get() { [ -s "$USTATE" ] && jq -r "$1 // empty" "$USTATE"; }
ustate_set() { local cur='{}'; [ -s "$USTATE" ] && cur=$(cat "$USTATE"); echo "$cur" | jq "$@" > "$USTATE.tmp" && mv "$USTATE.tmp" "$USTATE"; }
# unotify <priority> <message>: a MOS notification (when switched on in the tab)
unotify() { cfg_true .updates.notify || return 0; "${MRB_NOTIFY:-/usr/local/bin/notify}" -t "MOS Restic Backup: updates" -m "$2" -p "$1" >/dev/null 2>&1 || true; }
ualert() { status_set ".alerts[\"update_$1\"]={\"message\":$(jq -Rn --arg m "$2" '$m'),\"since\":\"$(date -Is)\"}"; }
uclear() { status_set "del(.alerts[\"update_$1\"])"; }
mode_of() {   # mode_of <container> -> notify | auto | pinned
  local m; m=$(jq -r --arg n "$1" '.updates.containers[$n].mode // empty' "$MRB_CFG"); [ -n "$m" ] || m=$(cfg .updates.default_mode); [ -n "$m" ] || m=notify
  case "$m" in notify|auto|pinned) echo "$m" ;; *) echo notify ;; esac
}
scheduled() {
  cfg_true .updates.enabled || { log "scheduled updates are switched off"; echo "OK: scheduled updates are off"; exit 0; }
  check >/dev/null
  local names n digest mode ok_n=() fail_n=() back_n=() avail_n=() held_n=() out rec rid pause first=1
  pause=$(cfg .updates.pause_between_seconds); pause=${pause:-60}
  mapfile -t names < <(jq -r '.containers[]|select(.status=="available")|.name' "$CACHE")
  for n in "${names[@]}"; do
    digest=$(jq -r --arg n "$n" '.containers[]|select(.name==$n)|.remote_digest' "$CACHE"); mode=$(mode_of "$n")
    [ "$mode" = pinned ] && continue
    if [ "$mode" = auto ] && [ "$(jq -r --arg n "$n" '.containers[]|select(.name==$n)|.mos_no_autoupdate' "$CACHE")" = true ]; then held_n+=("$n"); mode=notify; fi
    if [ "$mode" = auto ] && [ "$(jq -r --arg n "$n" '.containers[]|select(.name==$n)|.can_update' "$CACHE")" = true ]; then
      [ "$(ustate_get ".failed[\"$n\"]")" = "$digest" ] && { log "$n: this version already failed here, waiting for a newer one"; continue; }
      [ $first = 1 ] || sleep "$pause"; first=0
      log "updating $n automatically"
      out=$(bash "$0" update "$n" | tail -1)
      case "$out" in
        OK:*) ok_n+=("$n"); uclear "$n"; ustate_set --arg n "$n" 'del(.failed[$n])|del(.notified[$n])'; log "$n: ${out#OK: }" ;;
        *"a backup is running"*|*"another conversion"*) log "$n: deferred, $out"; avail_n+=("$n") ;;
        FAILED:*)
          rec=$(hist_last "$n"); rid=$(echo "$rec" | jq -r '.id // empty')
          if [ -n "$rec" ] && [ "$(echo "$rec" | jq -r .state)" = failed ] && [ "$(echo "$rec" | jq -r '.finished')" != "" ] && echo "$out" | grep -q "did not become healthy"; then
            ustate_set --arg n "$n" --arg d "$digest" '.failed[$n]=$d'
            if cfg_true .updates.auto_rollback; then
              log "$n: the new version is not healthy: rolling back"
              out=$(bash "$0" rollback "$n" both | tail -1)
              case "$out" in FAILED:*"rolled back, but"*) ;; FAILED:*) log "$n: data rollback not possible ($out): trying the image only"; out=$(bash "$0" rollback "$n" image | tail -1) ;; esac
              case "$out" in
                OK:*) back_n+=("$n"); hist_set "$rid" '.auto_rollback=true'; ualert "$n" "$n was updated, did not start properly and was rolled back automatically. It will not be tried again until a newer version appears." ;;
                *"rolled back, but"*) fail_n+=("$n"); hist_set "$rid" '.auto_rollback=true'; ualert "$n" "$n was updated, did not start properly and was rolled back, but the old version is not healthy either: please look at it." ;;
                *) fail_n+=("$n"); ualert "$n" "$n was updated, did not start properly and could NOT be rolled back automatically: ${out#FAILED: }" ;;
              esac
            else fail_n+=("$n"); ualert "$n" "$n was updated but did not start properly. Open the Updates tab to roll it back." ; fi
          else log "$n: ${out#FAILED: }"; fail_n+=("$n"); fi ;;
        *) fail_n+=("$n") ;;
      esac
    else
      # notify mode (or an automatic one that cannot be updated here): say so once per new version
      if [ "$(ustate_get ".notified[\"$n\"]")" != "$digest" ]; then avail_n+=("$n"); ustate_set --arg n "$n" --arg d "$digest" '.notified[$n]=$d'; fi
    fi
  done
  local msg=""
  [ ${#ok_n[@]} -gt 0 ] && msg="Updated: ${ok_n[*]}. "
  [ ${#back_n[@]} -gt 0 ] && msg="${msg}Rolled back automatically (the new version did not start properly): ${back_n[*]}. "
  [ ${#fail_n[@]} -gt 0 ] && msg="${msg}Needs attention: ${fail_n[*]}. "
  [ ${#avail_n[@]} -gt 0 ] && msg="${msg}Updates available: ${avail_n[*]}. "
  [ ${#held_n[@]} -gt 0 ] && msg="${msg}Held back by MOS (no_autoupdate): ${held_n[*]}. "
  local prio=info; [ ${#back_n[@]} -gt 0 ] && prio=normal; [ ${#fail_n[@]} -gt 0 ] && prio=alert
  [ -n "$msg" ] && unotify "$prio" "${msg% }"
  status_set '.updates.last_run={time:$t,updated:$u,rolled_back:$b,failed:$f,available:$a}' --arg t "$(date -Is)" \
     --argjson u "$(printf '%s\n' "${ok_n[@]:-}" | jq -R . | jq -sc 'map(select(length>0))')" --argjson b "$(printf '%s\n' "${back_n[@]:-}" | jq -R . | jq -sc 'map(select(length>0))')" \
     --argjson f "$(printf '%s\n' "${fail_n[@]:-}" | jq -R . | jq -sc 'map(select(length>0))')" --argjson a "$(printf '%s\n' "${avail_n[@]:-}" | jq -R . | jq -sc 'map(select(length>0))')"
  log "scheduled updates finished: updated ${#ok_n[@]}, rolled back ${#back_n[@]}, needs attention ${#fail_n[@]}, available ${#avail_n[@]}"
  echo "OK: updated ${#ok_n[@]}, rolled back ${#back_n[@]}, needs attention ${#fail_n[@]}"
}

case "$CMD" in
  check) check ;;
  run) scheduled ;;
  list) list_json ;;
  update) update "${2:-}" ;;
  rollback) rollback "${2:-}" "${3:-both}" ;;
  *) echo "usage: $0 check|run|list|update <container>|rollback <container> <both|image>" >&2; exit 1 ;;
esac
