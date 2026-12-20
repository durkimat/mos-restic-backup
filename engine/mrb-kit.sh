#!/bin/bash
# mrb-kit.sh verify <password-file> - proves that the copy of the repository password kept OFF the NAS (password
# manager, paper) really opens the backups. The password is read from the file given and never stored.
# Result: status .kit={result,finished,repos,message}. Exit 0 when it opened every reachable repository.
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/mrb-lib.sh" || exit 1
mrb_log_init flash
[ "${1:-}" = verify ] && [ -s "${2:-}" ] || { echo "usage: $0 verify <password-file>" >&2; exit 1; }
PWF=$2
mrb_restic_prep || { log "kit check: backup settings incomplete"; exit 1; }
opened=0; failed=0; names=()
for k in "${!D_ID[@]}"; do
  if RESTIC_PASSWORD_FILE=$PWF dest_restic "$k" cat config >/dev/null 2>&1; then opened=$((opened+1)); names+=("${D_NAME[$k]}")
  elif dest_restic "$k" cat config >/dev/null 2>&1; then failed=$((failed+1))   # the NAS's own password works but this one does not
  fi                                                                              # (otherwise the repository is unreachable: not the password's fault)
done
if [ $failed -gt 0 ]; then
  status_set '.kit={result:"failed",finished:$t,repos:0,message:"That password does not open the backups. The copy in your password manager is wrong or out of date."}' --arg t "$(date -Is)"
  log "kit check FAILED: the typed password does not open $failed repositor$([ $failed = 1 ] && echo y || echo ies)"; mrb_alert kit "The password you typed does not open the backups: your off-NAS copy is wrong."; exit 1
fi
if [ $opened -eq 0 ]; then status_set '.kit={result:"failed",finished:$t,repos:0,message:"No backup could be reached to check the password against."}' --arg t "$(date -Is)"; exit 1; fi
status_set '.kit={result:"ok",finished:$t,repos:$n,message:("The password opened: " + $names)}' --arg t "$(date -Is)" --argjson n "$opened" --arg names "$(IFS=,; echo "${names[*]}")"
mrb_alert_clear kit; log "kit check ok: the typed password opens $opened repositor$([ $opened = 1 ] && echo y || echo ies)"
