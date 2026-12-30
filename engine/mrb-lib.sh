#!/bin/bash
# mrb-lib.sh - shared helpers for the mos-restic-backup scripts (source this file).
#
# Nothing instance-specific is hardcoded in the scripts. Every value comes from
# settings.json (edited in the plugin GUI); settings.default.json supplies defaults for
# anything not set. Arrays in settings.json replace the default array.

MRB_HOME=${MRB_HOME:-/boot/optional/mos-restic-backup}
MRB_SETTINGS=${MRB_SETTINGS:-/boot/config/mos-restic-backup/settings.json}
MRB_DEFAULTS=${MRB_DEFAULTS:-$MRB_HOME/settings.default.json}

_mrb_hooks=()
mrb_atexit() { _mrb_hooks+=("$1"); }                       # run in reverse order at exit
_mrb_run_hooks() { local i; for ((i=${#_mrb_hooks[@]}-1; i>=0; i--)); do eval "${_mrb_hooks[$i]}"; done; }
trap _mrb_run_hooks EXIT

MRB_CFG=$(mktemp /tmp/mrb-settings.XXXXXX)
mrb_atexit 'rm -f "$MRB_CFG"'
if [ -r "$MRB_SETTINGS" ]; then
  jq -s '.[0] * .[1]' "$MRB_DEFAULTS" "$MRB_SETTINGS" > "$MRB_CFG" 2>/dev/null || { echo "settings.json is not valid JSON: $MRB_SETTINGS" >&2; exit 1; }
else
  cp "$MRB_DEFAULTS" "$MRB_CFG"
fi

cfg()      { jq -r "$1 // empty" "$MRB_CFG"; }              # scalar ('' when unset)
cfg_list() { jq -r "($1 // [])[]" "$MRB_CFG"; }             # array, one per line
cfg_true() { [ "$(jq -r "$1 // false" "$MRB_CFG")" = true ]; }

# Locations are chosen by the user in the plugin settings. Until they are, use RAM so nothing is
# written to the boot flash; scripts that need a repository say so and stop.
# ---- destinations ----------------------------------------------------------------------------------
# settings.json v2 lists destinations; v1 (local_repo + cloud_repo) is converted in memory so old files keep working.
#   { id, name, role: local|offsite, type: folder|rclone, enabled,
#     path (folder) | remote, dir (rclone), bandwidth_limit, transactions_per_second, retention {daily,weekly,monthly} }
jq -f "$MRB_HOME/mrb-normalize.jq" "$MRB_CFG" > "$MRB_CFG.n" && mv "$MRB_CFG.n" "$MRB_CFG"

LOG_DIR=$(cfg .log_dir); [ -z "$LOG_DIR" ] && LOG_DIR=/tmp/mos-restic-backup
STATE_DIR=$(cfg .state_dir); [ -z "$STATE_DIR" ] && STATE_DIR=$LOG_DIR/state
mkdir -p "$LOG_DIR" "$STATE_DIR"
STATUS_FILE=$LOG_DIR/status.json

# mrb_log_init <name>: logging to $LOG_DIR/<name>.log
mrb_log_init() { MRB_LOG=$LOG_DIR/$1.log; }
JOB_ID=; JOB_AT=-9
log() { echo "$(date '+%F %T') $*" | tee -a "${MRB_LOG:-$LOG_DIR/mrb.log}"; [ -n "$JOB_ID" ] && [ $((SECONDS - JOB_AT)) -ge 2 ] && { JOB_AT=$SECONDS; job_step "$*"; }; return 0; }

# ---- status.json (read by the plugin page and the dashboard widget) -----------------------
# status_set '<jq filter>' [jq options such as --arg name value]  e.g. status_set '.backup.result="ok"'
mrb_size() { awk -v b="${1:-0}" 'BEGIN{ if (b>=1e9) printf "%.1f GB", b/1e9; else if (b>=1e6) printf "%.1f MB", b/1e6; else if (b>=1e3) printf "%.0f kB", b/1e3; else printf "%d bytes", b }'; }
status_set() {
  local flt=$1; shift
  (
    flock 7
    [ -s "$STATUS_FILE" ] || echo '{}' > "$STATUS_FILE"
    jq "$@" "$flt | .updated=\"$(date -Is)\"" "$STATUS_FILE" > "$STATUS_FILE.tmp" 2>/dev/null && mv "$STATUS_FILE.tmp" "$STATUS_FILE"
  ) 7>"$STATUS_FILE.lock"
}

# ---- running jobs (the page's Running jobs sheet) ----------------------------------------------
# mrb_job <id> <name>: list this script as a running job until it exits. From then on every log line becomes the job's
# current step, so a job needs no other change to show what it is doing. job_step <text> [n of] sets it by hand.
job_step() { [ -n "$JOB_ID" ] && status_set '.jobs[$i].step=$s|.jobs[$i].updated=$t|.jobs[$i]+=(if $n!="" then {step_n:($n|tonumber),step_of:($o|tonumber)} else {} end)' --arg i "$JOB_ID" --arg s "$1" --arg t "$(date -Is)" --arg n "${2:-}" --arg o "${3:-0}"; }
mrb_job() {
  local k p; JOB_ID=$1
  while read -r k p; do [ -n "$k" ] && ! kill -0 "$p" 2>/dev/null && status_set 'del(.jobs[$i])' --arg i "$k"; done < <(jq -r '(.jobs // {}) | to_entries[] | "\(.key) \(.value.pid // 0)"' "$STATUS_FILE" 2>/dev/null)   # left behind by a job that was killed or a reboot
  status_set '.jobs[$i]={name:$n,pid:($p|tonumber),started:$t,updated:$t,step:"Starting"}' --arg i "$1" --arg n "$2" --arg t "$(date -Is)" --arg p "$$"
  mrb_atexit "status_set 'del(.jobs[\$i])' --arg i '$1'"
}

# ---- notifications / alerts -----------------------------------------------------------------
# mrb_alert <key> <message> [priority]  raise (and record) an alert; mrb_alert_clear <key>
mrb_alert() {
  status_set ".alerts[\"$1\"]={\"message\":$(jq -Rn --arg m "$2" '$m'),\"since\":\"$(date -Is)\"}"
  cfg_true .alerts.notify && /usr/local/bin/notify -t "MOS Restic Backup" -m "$2" -p "${3:-alert}" >/dev/null 2>&1 || true
}
mrb_alert_clear() { status_set "del(.alerts[\"$1\"])"; }

# mrb_db_check <file>: 0 when the SQLite database passes its integrity check, 1 when not, 2 when there is no tool to check it
mrb_db_check() {
  local r
  if command -v sqlite3 >/dev/null 2>&1; then r=$(sqlite3 "file:$1?mode=ro" 'pragma integrity_check' 2>/dev/null | head -1)
  elif command -v python3 >/dev/null 2>&1; then r=$(python3 -I -c 'import sqlite3,sys; print(sqlite3.connect("file:"+sys.argv[1]+"?mode=ro", uri=True).execute("pragma integrity_check").fetchone()[0])' "$1" 2>/dev/null | head -1)
  else return 2; fi
  [ "$r" = ok ]
}

# ---- restic ---------------------------------------------------------------------------------------
# mrb_restic_prep: copies the restic binary to RAM (the USB is mounted non-executable), sets the environment and
# fills the destination arrays: D_ID D_NAME D_ROLE D_TYPE D_REPO (restic repository string) for enabled destinations.
RESTIC=/tmp/restic
D_ID=(); D_NAME=(); D_ROLE=(); D_TYPE=(); D_REPO=(); D_IDX=()
mrb_restic_prep() {
  local bin; bin=$(cfg .restic_binary)
  [ -r "$bin" ] || { echo "restic binary missing: $bin" >&2; return 1; }
  [ -x "$RESTIC" ] && cmp -s "$bin" "$RESTIC" || { cp "$bin" "$RESTIC" && chmod +x "$RESTIC"; } || return 1
  export RESTIC_PASSWORD_FILE; RESTIC_PASSWORD_FILE=$(cfg .password_file)
  export RESTIC_CACHE_DIR; RESTIC_CACHE_DIR=$(cfg .cache_dir); [ -z "$RESTIC_CACHE_DIR" ] && RESTIC_CACHE_DIR=/tmp/mos-restic-backup/cache; mkdir -p "$RESTIC_CACHE_DIR"
  [ -s "$RESTIC_PASSWORD_FILE" ] || { echo "password file missing or empty: $RESTIC_PASSWORD_FILE" >&2; return 1; }
  D_ID=(); D_NAME=(); D_ROLE=(); D_TYPE=(); D_REPO=(); D_IDX=()
  local n i t p rem dir
  n=$(jq '(.destinations // []) | length' "$MRB_CFG")
  for ((i=0; i<n; i++)); do
    [ "$(jq -r ".destinations[$i].enabled // true" "$MRB_CFG")" = true ] || continue
    t=$(jq -r ".destinations[$i].type" "$MRB_CFG")
    if [ "$t" = folder ]; then
      p=$(jq -r ".destinations[$i].path // empty" "$MRB_CFG")
      [ -z "$p" ] && { echo "destination $(jq -r ".destinations[$i].name" "$MRB_CFG"): folder path is not set (choose it in the plugin settings)" >&2; return 1; }
      D_REPO+=("$p")
    elif [ "$t" = rclone ]; then
      rem=$(jq -r ".destinations[$i].remote // empty" "$MRB_CFG"); dir=$(jq -r ".destinations[$i].dir // empty" "$MRB_CFG")
      [ -z "$rem" ] && { echo "destination $(jq -r ".destinations[$i].name" "$MRB_CFG"): rclone remote is not set" >&2; return 1; }
      D_REPO+=("rclone:$rem:$dir/repo")
    else echo "unknown destination type: $t" >&2; return 1; fi
    D_IDX+=("$i"); D_TYPE+=("$t")
    D_ID+=("$(jq -r ".destinations[$i].id // \"d$i\"" "$MRB_CFG")")
    D_NAME+=("$(jq -r ".destinations[$i].name // \"destination $i\"" "$MRB_CFG")")
    D_ROLE+=("$(jq -r ".destinations[$i].role // \"offsite\"" "$MRB_CFG")")
  done
  return 0
}

# dest_opts <k>: restic options for destination k (index into the D_* arrays) -> array DOPTS
dest_opts() {
  DOPTS=()
  [ "${D_TYPE[$1]}" = rclone ] || return 0
  local i=${D_IDX[$1]} bw tps
  bw=$(jq -r ".destinations[$i].bandwidth_limit // empty" "$MRB_CFG"); tps=$(jq -r ".destinations[$i].transactions_per_second // 5" "$MRB_CFG")
  DOPTS=(-o "rclone.program=$(cfg .rclone.binary)" -o "rclone.args=serve restic --stdio --config $(cfg .rclone.config) --tpslimit ${tps} ${bw:+--bwlimit $bw} --onedrive-chunk-size 10M")
}
# dest_restic <k> <restic args...>: run restic against destination k
dest_restic() { local k=$1; shift; dest_opts "$k"; "$RESTIC" -r "${D_REPO[$k]}" "${DOPTS[@]}" "$@"; }
# dest_retention <k> <daily|weekly|monthly>
dest_retention() { jq -r ".destinations[${D_IDX[$1]}].retention.$2 // .retention.${D_ROLE[$1]/offsite/cloud}.$2 // 0" "$MRB_CFG"; }
# first destination index with a given role ('' if none)
dest_first() { local k; for k in "${!D_ID[@]}"; do [ "${D_ROLE[$k]}" = "$1" ] && { echo "$k"; return; }; done; }
# dest_find <name|id|local|cloud|offsite>
dest_find() { local k; case "$1" in local) dest_first local; return ;; cloud|offsite) dest_first offsite; return ;; esac; for k in "${!D_ID[@]}"; do [ "${D_ID[$k]}" = "$1" ] && { echo "$k"; return; }; done; }

# record_stats <k>: snapshot count and stored size of destination k -> status.json (shown on the Status page)
record_stats() {
  local n sz
  n=$(dest_restic "$1" snapshots --json --no-lock 2>/dev/null | jq 'length') || return 1
  sz=$(dest_restic "$1" stats --mode raw-data --json --no-lock 2>/dev/null | jq '.total_size // null'); [ -n "$sz" ] || sz=null
  status_set ".backup.destinations[\"${D_ID[$1]}\"].stats={\"snapshots\":${n:-0},\"size_bytes\":$sz,\"measured\":\"$(date -Is)\"}"
}

# ---- file operations on a destination's side folder (flash bundles, published guide) ---------------------
# folder type: <path>/<sub>; rclone type: <remote>:<dir>/<sub>
dest_fpath() { local i=${D_IDX[$1]}; if [ "${D_TYPE[$1]}" = folder ]; then echo "$(jq -r ".destinations[$i].path" "$MRB_CFG")/$2"; else echo "$(jq -r ".destinations[$i].remote" "$MRB_CFG"):$(jq -r ".destinations[$i].dir" "$MRB_CFG")/$2"; fi; }
dest_put() {   # dest_put <k> <local file or dir> <sub>   (copies; dirs copy their contents)
  local tgt; tgt=$(dest_fpath "$1" "$3")
  if [ "${D_TYPE[$1]}" = folder ]; then mkdir -p "$tgt" && if [ -d "$2" ]; then cp -a "$2"/. "$tgt"/; else cp -f "$2" "$tgt"/; fi
  else local bw; bw=$(jq -r ".destinations[${D_IDX[$1]}].bandwidth_limit // empty" "$MRB_CFG")
    "$(cfg .rclone.binary)" --config "$(cfg .rclone.config)" copy "$2" "$tgt" --tpslimit 5 ${bw:+--bwlimit $bw}; fi
}
dest_sync() {  # mirror a directory (removes stale files in the target)
  local tgt; tgt=$(dest_fpath "$1" "$3")
  if [ "${D_TYPE[$1]}" = folder ]; then mkdir -p "$tgt" && rsync -a --delete "$2"/ "$tgt"/
  else "$(cfg .rclone.binary)" --config "$(cfg .rclone.config)" sync "$2" "$tgt" --tpslimit 5; fi
}
dest_list() {  # names in <sub>, one per line
  local tgt; tgt=$(dest_fpath "$1" "$2")
  if [ "${D_TYPE[$1]}" = folder ]; then ls -1 "$tgt" 2>/dev/null; else "$(cfg .rclone.binary)" --config "$(cfg .rclone.config)" lsf "$tgt" --tpslimit 5 2>/dev/null; fi
}
dest_size() {  # size in bytes of <sub>/<name>
  local tgt; tgt=$(dest_fpath "$1" "$2")
  if [ "${D_TYPE[$1]}" = folder ]; then stat -c %s "$tgt/$3" 2>/dev/null; else "$(cfg .rclone.binary)" --config "$(cfg .rclone.config)" lsjson "$tgt" --tpslimit 5 2>/dev/null | jq -r --arg n "$3" '.[]|select(.Name==$n)|.Size'; fi
}
dest_get() {   # dest_get <k> <sub> <name> <local dir>: fetch one file from a destination's side folder
  local src; src=$(dest_fpath "$1" "$2")/$3; mkdir -p "$4"
  if [ "${D_TYPE[$1]}" = folder ]; then cp -f "$src" "$4"/
  else local bw; bw=$(jq -r ".destinations[${D_IDX[$1]}].bandwidth_limit // empty" "$MRB_CFG")
    "$(cfg .rclone.binary)" --config "$(cfg .rclone.config)" copyto "$src" "$4/$3" --tpslimit 5 ${bw:+--bwlimit $bw}; fi
}
dest_delete() {  # delete <sub>/<name>
  local tgt; tgt=$(dest_fpath "$1" "$2")
  if [ "${D_TYPE[$1]}" = folder ]; then rm -f "$tgt/$3"; else "$(cfg .rclone.binary)" --config "$(cfg .rclone.config)" deletefile "$tgt/$3" --tpslimit 5 >/dev/null 2>&1; fi
}

# ---- settings update (used by actions): apply a jq filter to the authoritative settings.json and the UI mailbox ----------
MRB_MAILBOX=${MRB_MAILBOX:-/boot/optional/plugins/mos-restic-backup/settings.json}
settings_update() {   # settings_update '<jq filter>' [jq options such as --arg name value]
  local f flt=$1; shift
  for f in "$MRB_SETTINGS" "$MRB_MAILBOX"; do
    [ -f "$f" ] || continue
    jq "$@" "$flt" "$f" > "$f.tmp" 2>/dev/null && cat "$f.tmp" > "$f"; rm -f "$f.tmp"
  done
}

# ---- paused containers ------------------------------------------------------------------------------------------------
# A `docker pause` that fails (a process stuck on a dead mount does not freeze in time) can leave the container frozen
# while docker records it as running, so `docker unpause` refuses it. Look at the freezer itself and thaw it.
freeze_file() {   # freeze_file <pid> -> its cgroup.freeze (cgroup v2; nothing when it cannot be found)
  local rel; rel=$(sed -n 's/^0::\/*//p' "${MRB_PROC:-/proc}/$1/cgroup" 2>/dev/null)
  [ -n "$rel" ] && [ -f "${MRB_CGROUP:-/sys/fs/cgroup}/$rel/cgroup.freeze" ] && echo "${MRB_CGROUP:-/sys/fs/cgroup}/$rel/cgroup.freeze"
}
resume_container() {   # resume_container <docker> <name>: 0 once nothing holds it (also when stopped or gone), 1 to try again
  local dk=$1 n=$2 info running paused pid f
  timeout -k 5 30 "$dk" unpause "$n" >/dev/null 2>&1
  info=$(timeout -k 5 20 "$dk" inspect -f '{{.State.Running}} {{.State.Paused}} {{.State.Pid}}' "$n" 2>&1) || { [[ ${info,,} == *"no such"* ]]; return; }
  read -r running paused pid <<< "$info"
  [ "$paused" = true ] && return 1
  [ "$running" = true ] || return 0
  f=$(freeze_file "$pid")
  [ -n "$f" ] && [ "$(cat "$f")" = 1 ] || return 0
  log "$n was left frozen: thawing it"
  echo 0 > "$f" && [ "$(cat "$f")" = 0 ]
}
