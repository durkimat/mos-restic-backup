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
LOG_DIR=$(cfg .log_dir); [ -z "$LOG_DIR" ] && LOG_DIR=/tmp/mos-restic-backup
STATE_DIR=$(cfg .state_dir); [ -z "$STATE_DIR" ] && STATE_DIR=$LOG_DIR/state
mkdir -p "$LOG_DIR" "$STATE_DIR"
STATUS_FILE=$LOG_DIR/status.json

# mrb_log_init <name>: logging to $LOG_DIR/<name>.log
mrb_log_init() { MRB_LOG=$LOG_DIR/$1.log; }
log() { echo "$(date '+%F %T') $*" | tee -a "${MRB_LOG:-$LOG_DIR/mrb.log}"; }

# ---- status.json (read by the plugin page and the dashboard widget) -----------------------
# status_set '<jq filter>'  e.g. status_set '.backup.result="ok"'
status_set() {
  (
    flock 7
    [ -s "$STATUS_FILE" ] || echo '{}' > "$STATUS_FILE"
    jq "$1 | .updated=\"$(date -Is)\"" "$STATUS_FILE" > "$STATUS_FILE.tmp" 2>/dev/null && mv "$STATUS_FILE.tmp" "$STATUS_FILE"
  ) 7>"$STATUS_FILE.lock"
}

# ---- notifications / alerts -----------------------------------------------------------------
# mrb_alert <key> <message> [priority]  raise (and record) an alert; mrb_alert_clear <key>
mrb_alert() {
  status_set ".alerts[\"$1\"]={\"message\":$(jq -Rn --arg m "$2" '$m'),\"since\":\"$(date -Is)\"}"
  cfg_true .alerts.notify && /usr/local/bin/notify -t "MOS Restic Backup" -m "$2" -p "${3:-alert}" >/dev/null 2>&1 || true
}
mrb_alert_clear() { status_set "del(.alerts[\"$1\"])"; }

# ---- restic ---------------------------------------------------------------------------------
# mrb_restic_prep: copies the restic binary to RAM (the USB is mounted non-executable), sets env.
RESTIC=/tmp/restic
mrb_restic_prep() {
  local bin; bin=$(cfg .restic_binary)
  [ -r "$bin" ] || { echo "restic binary missing: $bin" >&2; return 1; }
  [ -x "$RESTIC" ] && cmp -s "$bin" "$RESTIC" || { cp "$bin" "$RESTIC" && chmod +x "$RESTIC"; } || return 1
  export RESTIC_PASSWORD_FILE; RESTIC_PASSWORD_FILE=$(cfg .password_file)
  export RESTIC_CACHE_DIR; RESTIC_CACHE_DIR=$(cfg .cache_dir); [ -z "$RESTIC_CACHE_DIR" ] && RESTIC_CACHE_DIR=/tmp/mos-restic-backup/cache; mkdir -p "$RESTIC_CACHE_DIR"
  [ -s "$RESTIC_PASSWORD_FILE" ] || { echo "password file missing or empty: $RESTIC_PASSWORD_FILE" >&2; return 1; }
  LOCAL_REPO=$(cfg .local_repo.path)
  if cfg_true .local_repo.enabled && [ -z "$LOCAL_REPO" ]; then echo "settings: local_repo.path is not set (choose it in the plugin settings)" >&2; return 1; fi
  cfg_true .local_repo.enabled || LOCAL_REPO=
  CLOUD_REPO=""; CLOUD_OPTS=()
  if cfg_true .cloud_repo.enabled; then
    local rem dir rb rc bw tps
    rem=$(cfg .cloud_repo.remote); dir=$(cfg .cloud_repo.dir)
    rb=$(cfg .cloud_repo.rclone_binary); rc=$(cfg .cloud_repo.rclone_config)
    bw=$(cfg .cloud_repo.bandwidth_limit); tps=$(cfg .cloud_repo.transactions_per_second)
    CLOUD_REPO="rclone:$rem:$dir/repo"
    CLOUD_OPTS=(-o "rclone.program=$rb" -o "rclone.args=serve restic --stdio --config $rc --tpslimit ${tps:-5}${bw:+ --bwlimit $bw} --onedrive-chunk-size 10M")
  fi
}
