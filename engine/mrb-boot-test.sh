#!/bin/bash
# mrb-boot-test.sh - proves the spare boot flash would really take over.
#   compare            read-only check of the spare flash against the live /boot (every file by checksum, the
#                      grub menu, the UEFI boot entry, the file system); sync first so a fresh change is not a difference
#   boot [--scheduled|--retry]
#                      compare, then boot the spare flash ONCE (UEFI BootNext), check the NAS from there and
#                      reboot back to the main flash. The result is shown on the page.
#   arrived            run at every boot (by mrb-boot-check.sh): carries a started test forward
# A marker file on the flash (config/mos-restic-backup/boot-test.json, copied to the spare) tells each side
# what to do, so nothing depends on the data pools being mounted. Phases: armed -> spare_running -> spare_done.
# Overrides for tests: MRB_BOOT_DIR MRB_SPARE_MNT MRB_SPARE_PART MRB_PRIMARY_MNT MRB_BOOT_LABEL MRB_EFIVARS
# MRB_REBOOT_CMD MRB_SKIP_SYNC MRB_BTIME.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init flash
BOOT=${MRB_BOOT_DIR:-/boot}
EFIVARS=${MRB_EFIVARS:-/sys/firmware/efi/efivars}
MARKER=$(dirname "$MRB_SETTINGS")/boot-test.json
REBOOT=${MRB_REBOOT_CMD:-reboot}
LABEL=$(cfg .second_flash.label); LABEL=${LABEL:-MOS_BACKUP}
now_iso() { date -Is; }

current_label() { if [ -n "${MRB_BOOT_LABEL:-}" ]; then echo "$MRB_BOOT_LABEL"; else blkid -s LABEL -o value "$(findmnt -n -o SOURCE /boot)" 2>/dev/null; fi; }
spare_part()    { echo "${MRB_SPARE_PART:-$(blkid -L "$LABEL" 2>/dev/null)}"; }
marker_get()    { jq -r "$1 // empty" "$MARKER" 2>/dev/null; }
marker_set()    { local t; t=$(mktemp); jq "$@" "$MARKER" > "$t" && cat "$t" > "$MARKER"; rm -f "$t"; sync; }

# ---- compare -------------------------------------------------------------------------------------------
# compare: sets .flash.compare; returns 0 when the spare matches. Findings are listed in PROBLEMS.
PROBLEMS=()
compare() {
  PROBLEMS=()
  local part mnt files diffs out rc fsrc
  if [ -z "${MRB_SPARE_MNT:-}" ] && [ "$(findmnt -n -o SOURCE /boot)" = "$(spare_part)" ] && [ -n "$(spare_part)" ]; then
    log "compare: running from the spare flash, nothing to compare"; return 2
  fi
  if [ -z "${MRB_SKIP_SYNC:-}" ] && cfg_true .second_flash.enabled; then bash "$HERE/mrb-flash-sync.sh" >/dev/null 2>&1 || PROBLEMS+=("the nightly sync of the spare flash failed"); fi
  part=$(spare_part)
  [ -n "$part" ] || PROBLEMS+=("no flash labelled $LABEL is plugged in")
  mnt=${MRB_SPARE_MNT:-}
  if [ -z "$mnt" ] && [ -n "$part" ]; then
    if command -v fsck.vfat >/dev/null; then fsck.vfat -n "$part" >>"$MRB_LOG" 2>&1; fsrc=$?; [ $fsrc -le 1 ] || PROBLEMS+=("the file system on the spare flash has errors (fsck.vfat exit $fsrc)"); fi
    mnt=/tmp/mrb-spare-compare; mkdir -p "$mnt"
    if mount -o ro "$part" "$mnt" 2>>"$MRB_LOG"; then mrb_atexit 'umount /tmp/mrb-spare-compare 2>/dev/null; rmdir /tmp/mrb-spare-compare 2>/dev/null'; else PROBLEMS+=("the spare flash cannot be mounted"); mnt=; fi
  fi
  files=$(find "$BOOT" -type f 2>/dev/null | wc -l); diffs=0
  if [ -n "$mnt" ]; then
    out=$(rsync -rcn --delete --itemize-changes --exclude=/grub --exclude=/EFI --exclude=/config/system/mos.chk \
          --exclude='/System Volume Information' --exclude=/config/mos-restic-backup/boot-test.json "$BOOT"/ "$mnt"/ 2>&1); rc=$?
    if [ $rc -ne 0 ]; then PROBLEMS+=("the comparison itself failed (rsync exit $rc)")
    else
      diffs=$(echo "$out" | grep -c '^[<>c*][fd]\|^\*deleting'); diffs=${diffs:-0}
      while IFS= read -r l; do [ -n "$l" ] && PROBLEMS+=("differs: ${l#* }"); done < <(echo "$out" | grep '^[<>c*][f]\|^\*deleting' | head -5)
      [ "$diffs" -gt 5 ] && PROBLEMS+=("... and $((diffs-5)) more differences")
    fi
    norm() { sed -E 's/BOOT_LABEL=[^ "]+//g; s/ panic=[0-9]+//g; s/[[:space:]]+$//' "$1"; }
    if [ -f "$mnt/grub/grub.cfg" ]; then
      grep -q "BOOT_LABEL=$LABEL" "$mnt/grub/grub.cfg" || PROBLEMS+=("the spare's boot menu does not name its own flash ($LABEL)")
      # the early boot code reads the label up to the next "=", so anything after it on the line breaks the lookup
      grep -Eq "^[[:space:]]*linux[[:space:]].*BOOT_LABEL=$LABEL[[:space:]]*$" "$mnt/grub/grub.cfg" || PROBLEMS+=("the spare's boot menu has words after BOOT_LABEL, so the spare could not find itself when it starts")
      [ "$(norm "$mnt/grub/grub.cfg")" = "$(norm "$BOOT/grub/grub.cfg")" ] || PROBLEMS+=("the spare's boot menu differs from the main one")
    else PROBLEMS+=("the spare has no grub/grub.cfg"); fi
    # the spare's own boot loader files are made by grub-install and differ from the main flash on purpose
    [ -n "$(ls "$mnt/grub/x86_64-efi" 2>/dev/null)" ] || PROBLEMS+=("the spare's boot loader files (grub/x86_64-efi) are missing")
    [ -s "$mnt/EFI/BOOT/BOOTX64.EFI" ] || PROBLEMS+=("the spare has no EFI/BOOT/BOOTX64.EFI, so a PC cannot start from it")
  fi
  # let go of the read-only mount now: while it is held, the sync that follows would get the same read-only mount of the flash
  if [ -z "${MRB_SPARE_MNT:-}" ] && [ -n "$mnt" ]; then umount "$mnt" 2>/dev/null; rmdir "$mnt" 2>/dev/null; fi
  if [ -d "$EFIVARS" ] && [ -n "$part" ] && { [ -z "${MRB_SPARE_MNT:-}" ] || [ -n "${MRB_SPARE_PARTUUID:-}" ]; }; then
    local pu; pu=${MRB_SPARE_PARTUUID:-$(blkid -s PARTUUID -o value "$part" 2>/dev/null)}
    ENTRY=$(python3 -I "$HERE/mrb-efi-entry.py" "$pu" "$EFIVARS" 2>/dev/null) || ENTRY=
    [ -n "$ENTRY" ] || PROBLEMS+=("the firmware has no boot entry for the spare flash; boot test and automatic fallback cannot work")
  fi
  local res=ok; [ ${#PROBLEMS[@]} -eq 0 ] || res=failed
  status_set ".flash.compare={\"result\":\"$res\",\"finished\":\"$(now_iso)\",\"files\":$files,\"differing\":$diffs,\"entry\":\"${ENTRY:-}\",\"problems\":$(printf '%s\n' "${PROBLEMS[@]}" | jq -R . | jq -s 'map(select(length>0))')}"
  if [ "$res" = ok ]; then mrb_alert_clear flash_compare; log "compare: spare flash identical ($files files, boot entry ${ENTRY:-n/a})"; return 0; fi
  mrb_alert flash_compare "The spare boot flash does not match the main one: ${PROBLEMS[0]}"; log "compare FAILED: ${PROBLEMS[*]}"; return 1
}

# ---- boot ----------------------------------------------------------------------------------------------
busy_reason() {
  local f p url n locks=() procs=()
  mapfile -t locks < <(cfg_list .boot_test.defer_while); mapfile -t procs < <(cfg_list .boot_test.defer_processes)   # one per line: a pattern has spaces in it
  for f in "${locks[@]}" /tmp/mrb-backup.lock "$LOG_DIR/.rehearse.lock" "$LOG_DIR/.rehearse-app.lock" "$LOG_DIR/.rehearse-pool.lock"; do
    [ -n "$f" ] || continue
    [ -e "$f" ] || continue; ( exec 8>>"$f"; flock -n 8 ) || { echo "$(basename "$f") is held"; return; }
  done
  for p in "${procs[@]}"; do [ -n "$p" ] && pgrep -f -- "$p" >/dev/null && { echo "a job is running ($p)"; return; }; done
  url=$(cfg .boot_test.rclone_rc)
  if [ -n "$url" ]; then
    n=$(curl -s -m 5 -X POST "$url/core/stats" 2>/dev/null | jq -r '(.transferring // []) | length' 2>/dev/null)
    [ "${n:-0}" -gt 0 ] 2>/dev/null && { echo "a file copy is running ($n transfers)"; return; }
  fi
}

defer() { log "boot test deferred: $1"; status_set '.boot_test.deferred={"at":"'"$(now_iso)"'","mode":"'"${2:-}"'","reason":'"$(jq -Rn --arg r "$1" '$r')"'}'; }
# the page shows these steps until the NAS restarts
step() { status_set '.boot_test_run={"phase":"'"$1"'","started":"'"$STARTED"'","mode":"'"$MODE"'"}'; }
give_up() { status_set '.boot_test_run=null'; }

boot_test() {
  local mode=manual
  case "${1:-}" in --scheduled) mode=scheduled ;; --retry) mode=retry ;; esac
  cfg_true .second_flash.enabled || { log "boot test: no spare flash is set up"; return 1; }
  exec 9>/tmp/mrb-boot-test.lock; flock -n 9 || { log "boot test: already running"; return 0; }
  if [ "$mode" = retry ] && [ "$(jq -r '.boot_test.deferred // empty' "$STATUS_FILE" 2>/dev/null)" = "" ]; then return 0; fi
  if [ "$mode" != manual ] && ! cfg_true .boot_test.unattended; then
    defer "the first boot test has to be started by you from the page, while you are there to watch" "$mode"; return 0; fi
  [ "$(current_label)" != "$LABEL" ] || { log "boot test: already running from the spare flash"; return 1; }
  [ ! -s "$MARKER" ] || [ "$(marker_get .phase)" = "" ] || { log "boot test: a test is already in progress ($(marker_get .phase))"; return 1; }
  local why; why=$(busy_reason); if [ -n "$why" ]; then defer "$why" "$mode"; return 0; fi
  STARTED=$(now_iso); MODE=$mode; status_set 'del(.boot_test.deferred)'; step checking
  log "boot test ($mode): comparing the spare flash first"
  compare || { give_up; mrb_alert boot_test "Boot test not started: ${PROBLEMS[0]:-the spare flash check failed}"; return 1; }
  local part pu entry
  part=$(spare_part); pu=${MRB_SPARE_PARTUUID:-$(blkid -s PARTUUID -o value "$part" 2>/dev/null)}
  entry=$(python3 -I "$HERE/mrb-efi-entry.py" "$pu" "$EFIVARS" 2>/dev/null)
  [ -n "$entry" ] || { give_up; mrb_alert boot_test "Boot test not started: no UEFI boot entry for the spare flash"; log "no boot entry"; return 1; }
  local now epoch; now=$(now_iso); epoch=$(date +%s)
  jq -n --arg id "$epoch" --arg mode "$mode" --arg at "$now" --argjson ep "$epoch" --argjson dl "$((epoch + 10800))" \
        --arg sl "$LABEL" --arg sp "$part" --arg pl "$(current_label)" --arg pp "$(findmnt -n -o SOURCE /boot)" --arg e "$entry" \
        --arg k "$(uname -r)" --argjson ct "$(docker ps --format '{{.Names}}' 2>/dev/null | jq -R . | jq -s .)" \
        --argjson pools "$(findmnt -t btrfs -n -o TARGET 2>/dev/null | grep '^/mnt/' | jq -R . | jq -s .)" \
        --argjson w "$(cfg .boot_test.wait_containers_seconds)" --argjson o "$(cfg .boot_test.overall_seconds)" \
        '{id:$id,mode:$mode,phase:"armed",armed:$at,armed_epoch:$ep,deadline_epoch:$dl,spare_label:$sl,spare_part:$sp,primary_label:$pl,primary_part:$pp,entry:$e,kernel:$k,containers:$ct,pools:$pools,wait:$w,overall:$o}' > "$MARKER" || { log "cannot write the marker"; return 1; }
  # the spare flash gets the marker through the normal sync, which also proves the sync path
  step syncing
  if [ -z "${MRB_SKIP_SYNC:-}" ] && ! bash "$HERE/mrb-flash-sync.sh" >/dev/null 2>&1; then
    log "boot test: the marker could not be copied to the spare flash"; rm -f "$MARKER"; give_up
    mrb_alert boot_test "Boot test not started: the spare flash could not be updated"; return 1
  fi
  local bn="$EFIVARS/BootNext-8be4df61-93ca-11d2-aa0d-00e098032b8c" hexv
  hexv="07000000${entry:2:2}${entry:0:2}"     # attributes, then the entry number as a little-endian 16 bit value
  if [ -d "$EFIVARS" ]; then
    chattr -i "$bn" 2>/dev/null; rm -f "$bn"
    printf '%s' "$hexv" | xxd -r -p > "$bn" 2>>"$MRB_LOG"
    [ "$(xxd -p "$bn" 2>/dev/null)" = "$hexv" ] || { log "BootNext could not be set"; rm -f "$bn" "$MARKER"; give_up; mrb_alert boot_test "Boot test not started: the boot entry could not be set"; return 1; }
  fi
  status_set '.boot_test_run={"phase":"armed","started":"'"$now"'","mode":"'"$mode"'"}'
  log "boot test armed (entry $entry). Rebooting into the spare flash."
  sync; $REBOOT
}

# ---- arrived (every boot) --------------------------------------------------------------------------------
check_add() { # id title required ok detail
  CHECKS=$(jq -c --arg id "$1" --arg t "$2" --argjson req "$3" --argjson ok "$4" --arg d "$5" '. + [{id:$id,title:$t,required:$req,ok:$ok,detail:$d}]' <<<"$CHECKS"); }

spare_checks() {
  CHECKS='[]'
  local lbl exp w t0 miss=() c p det
  lbl=$(current_label)
  check_add booted "Started from the spare flash" true "$([ "$lbl" = "$(marker_get .spare_label)" ] && echo true || echo false)" "label $lbl"
  check_add kernel "Same system version as the main flash" true "$([ "$(uname -r)" = "$(marker_get .kernel)" ] && echo true || echo false)" "$(uname -r)"
  for p in $(jq -r '.pools[]' "$MARKER"); do
    if findmnt -n "$p" >/dev/null 2>&1 && ! btrfs filesystem show "$p" 2>/dev/null | grep -qi missing; then check_add "pool$p" "Pool $p mounted with every disk" true true ""
    else check_add "pool$p" "Pool $p mounted with every disk" true false "not mounted or a disk is missing"; fi
  done
  w=$(marker_get .wait); w=${w:-600}; t0=$(date +%s)
  while :; do
    miss=(); for c in $(jq -r '.containers[]' "$MARKER"); do [ "$(docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" = true ] || miss+=("$c"); done
    [ ${#miss[@]} -eq 0 ] && break; [ $(( $(date +%s) - t0 )) -ge "$w" ] && break; sleep 15
  done
  check_add containers "The same containers are running" true "$([ ${#miss[@]} -eq 0 ] && echo true || echo false)" "$([ ${#miss[@]} -gt 0 ] && echo "not running: ${miss[*]}")"
  local gw; gw=$(ip route 2>/dev/null | awk '/^default/ {print $3; exit}')
  if [ -n "$gw" ] && ping -c1 -W3 "$gw" >/dev/null 2>&1; then det="gateway $gw answers"; check_add network "Network is up" true true "$det"; else check_add network "Network is up" true false "no answer from the gateway ${gw:-(none)}"; fi
  getent hosts github.com >/dev/null 2>&1 && check_add dns "Names resolve" false true "" || check_add dns "Names resolve" false false "github.com did not resolve"
  det=$(curl -s -m 8 -o /dev/null -w '%{http_code}' http://127.0.0.1/ 2>/dev/null)
  case "$det" in 2*|3*|401|403) check_add webui "The MOS web page answers" true true "HTTP $det" ;; *) check_add webui "The MOS web page answers" true false "HTTP ${det:-none}" ;; esac
  jq -e . "$MRB_SETTINGS" >/dev/null 2>&1 && check_add settings "Settings load" true true "" || check_add settings "Settings load" true false "settings.json is not readable"
}

arrived() {
  [ -s "$MARKER" ] || return 0
  local phase lbl spare; phase=$(marker_get .phase); lbl=$(current_label); spare=$(marker_get .spare_label)
  if [ "$lbl" = "$spare" ]; then
    case "$phase" in
      armed)
        [ "$(date +%s)" -le "$(marker_get .deadline_epoch)" ] || { log "boot test marker is stale; ignoring"; return 0; }
        spare_side ;;
      spare_done) log "boot test: booted the spare flash again after the test; the boot order may put it first"
                  mrb_alert boot_test "The NAS booted from the spare flash again after the boot test. Check the BIOS boot order: the main flash must come first." ;;
    esac
  else
    case "$phase" in
      spare_done) finish ;;
      armed|spare_running) lost "$phase" ;;
    esac
  fi
}

spare_side() {
  log "boot test: running from the spare flash $(current_label); checking"
  marker_set '.phase="spare_running"'
  # whatever goes wrong below, the spare must not stay up forever
  ( sleep "$(marker_get .overall)"; log "boot test: time is up, forcing a reboot"; sync; $REBOOT -f ) >/dev/null 2>&1 &
  local wd=$!
  spare_checks
  pkill -P "$wd" 2>/dev/null; kill "$wd" 2>/dev/null
  marker_set --argjson c "$CHECKS" --arg at "$(now_iso)" '.phase="spare_done" | .checks=$c | .spare_finished=$at'
  # hand the result to the main flash, which is where the page reads it
  local pm=${MRB_PRIMARY_MNT:-/tmp/mrb-primary-flash} pp; pp=$(marker_get .primary_part)
  if [ -z "${MRB_PRIMARY_MNT:-}" ]; then
    mkdir -p "$pm"; mount "$pp" "$pm" 2>>"$MRB_LOG" || { log "boot test: cannot reach the main flash at $pp"; $REBOOT; return; }
  fi
  [ -f "$pm/config/mos-restic-backup/boot-test.json" ] && cp "$MARKER" "$pm/config/mos-restic-backup/boot-test.json"
  sync; [ -z "${MRB_PRIMARY_MNT:-}" ] && umount "$pm" 2>/dev/null
  log "boot test: results written, going back to the main flash"
  $REBOOT
}

record() { # result message checks-json
  local started; started=$(marker_get .armed)
  status_set ".boot_test={\"result\":\"$1\",\"finished\":\"$(now_iso)\",\"started\":\"$started\",\"mode\":\"$(marker_get .mode)\",\"seconds\":$(( $(date +%s) - $(marker_get .armed_epoch) )),\"message\":$(jq -Rn --arg m "$2" '$m'),\"checks\":$3} | del(.boot_test_run)"
  jq -c --arg r "$1" --arg m "$2" '. + {result:$r,message:$m}' "$MARKER" >> "$STATE_DIR/boot-test-history.jsonl" 2>/dev/null
  rm -f "$MARKER"
}

finish() {
  local bad c mode; c=$(marker_get .checks); c=${c:-[]}; mode=$(marker_get .mode)
  bad=$(jq -r '[.[] | select(.required and (.ok|not)) | .title + (if .detail != "" then " (" + .detail + ")" else "" end)] | join("; ")' <<<"$c")
  if [ -z "$bad" ]; then
    record ok "The spare flash started the NAS and everything came up." "$c"; mrb_alert_clear boot_test; mrb_alert_clear boot_device
    log "boot test PASSED"
    if [ "$mode" = manual ] && ! cfg_true .boot_test.unattended; then settings_update '.boot_test.unattended=true'; log "first boot test passed: the weekly one may now run without you"; fi
  else
    record failed "Booted from the spare flash, but: $bad" "$c"; mrb_alert boot_test "Boot test FAILED: $bad"; log "boot test FAILED: $bad"
  fi
}

lost() {
  local why="the spare flash did not report back"; [ "$1" = spare_running ] && why="the spare flash started but did not finish its checks"
  local bt=${MRB_BTIME:-$(awk '/^btime/ {print $2}' /proc/stat)}
  [ "${bt:-0}" -lt "$(marker_get .armed_epoch)" ] && return 0      # this boot began before the test was armed
  record failed "The boot test failed: $why. The NAS came back on the main flash by itself." '[]'
  mrb_alert boot_test "Boot test FAILED: $why. The NAS is running from the main flash again."; log "boot test FAILED: $why"
  [ -z "${MRB_SKIP_SYNC:-}" ] && bash "$HERE/mrb-flash-sync.sh" >/dev/null 2>&1   # removes the leftover marker on the spare
}

case "${1:-}" in
  compare) mrb_job flash-compare "Spare flash check"; compare; rc=$?; [ $rc -eq 2 ] && rc=0; exit $rc ;;
  boot)    shift; boot_test "$@"; exit $? ;;
  arrived) arrived; exit 0 ;;
  *) echo "usage: $0 compare | boot [--scheduled|--retry] | arrived" >&2; exit 1 ;;
esac
