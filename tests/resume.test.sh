#!/bin/bash
# resume.test.sh - getting a paused or half-paused container running again. docker, /proc and cgroups are stand-ins.
HERE=$(dirname "$(readlink -f "$0")")
T=$(mktemp -d) || exit 1; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/proc/42" "$T/cg/docker/abc"; echo "0::/docker/abc" > "$T/proc/42/cgroup"; F=$T/cg/docker/abc/cgroup.freeze
export MRB_PROC=$T/proc MRB_CGROUP=$T/cg
eval "$(sed -n '/^freeze_file() {/,/^}/p;/^resume_container() {/,/^}/p' "$HERE/../engine/mrb-lib.sh")"
log() { :; }
cat > "$T/docker" <<STUB
#!/bin/bash
[ "\$1" = inspect ] || exit 1   # unpause always refuses, as docker does when it does not know of the pause
cat "$T/answer"; exit \$(cat "$T/rc")
STUB
chmod +x "$T/docker"; FAILED=0
check() {   # check <title> <inspect answer> <inspect exit> <freeze before> <expected result> <freeze after>
  echo "$2" > "$T/answer"; echo "$3" > "$T/rc"; echo "$4" > "$F"
  resume_container "$T/docker" app; local got="$? $(cat "$F")"
  if [ "$got" = "$5 $6" ]; then echo "ok   $1"; else echo "FAIL $1: got '$got', wanted '$5 $6'"; FAILED=1; fi
}
check "frozen while docker says running: thawed" "true false 42" 0 1 0 0
check "not frozen: nothing to do"                "true false 42" 0 0 0 0
check "docker still says paused: try later"      "true true 42"  0 1 1 1
check "stopped: nothing to hold"                 "false false 0" 0 0 0 0
check "removed: forgotten"                       "Error: No such object: app" 1 0 0 0
check "docker not answering: try later"          "Cannot connect to the Docker daemon" 1 1 1 1
[ "$FAILED" = 0 ] && echo "ALL RESUME TESTS PASSED"
exit "$FAILED"
