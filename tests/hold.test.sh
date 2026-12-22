#!/bin/bash
# hold.test.sh - which apps the cloud rescue pauses: the user's choice per app, and the default for apps with no choice.
# docker is a stand-in. Touches nothing outside a temp folder.
HERE=$(dirname "$(readlink -f "$0")")
command -v jq >/dev/null || { echo "SKIP: needs jq"; exit 0; }
T=$(mktemp -d) || exit 1; trap 'rm -rf "$T"' EXIT
MRB_CFG=$T/settings.json; DK=true; FAILED=0
eval "$(sed -n '/^hold_apps() {/,/^}/p' "$HERE/../engine/mrb-mounts.sh")"
pool_apps() { printf '%s\t%s\n' downloader img/downloader manager img/manager media lscr.io/jellyfin newapp img/newapp; }
st_set() { local a; for a in "$@"; do :; done; echo "$a" >> "$T/held"; }   # the last argument is the app's name
log() { :; }
timeout() { return 0; }
check() {   # check <title> <media settings> <expected apps>
  echo "{\"media\":$2}" > "$MRB_CFG"; : > "$T/held"; hold_apps
  local got; got=$(tr '\n' ' ' < "$T/held"); got=${got% }
  if [ "$got" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$got', wanted '$3'"; FAILED=1; fi
}
check "with no choices every app but the players is paused" '{}' "downloader manager newapp"
check "a choice wins, and other apps keep the default" '{"rescue_apps":{"manager":false,"media":true}}' "downloader media newapp"
check "an old fixed list still works" '{"rescue_hold":["downloader"]}' "downloader"
check "a choice overrides the old list" '{"rescue_hold":["downloader"],"rescue_apps":{"downloader":false,"newapp":true}}' "newapp"
[ "$FAILED" = 0 ] && echo "ALL HOLD TESTS PASSED"
exit "$FAILED"
