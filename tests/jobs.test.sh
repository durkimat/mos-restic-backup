#!/bin/bash
# jobs.test.sh - the running-jobs record the page shows (mrb_job, job_step, backup progress). Touches nothing outside a temp folder.
set -u
HERE=$(dirname "$(readlink -f "$0")"); ENG=$HERE/../engine
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; mkdir -p "$T/log"
echo "{\"enabled\":true,\"log_dir\":\"$T/log\"}" > "$T/settings.json"
export MRB_HOME=$ENG MRB_DEFAULTS=$ENG/settings.default.json MRB_SETTINGS=$T/settings.json
fail=0; ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$3', want '$2')"; }
S=$T/log/status.json

# a job that logs while it runs: the log line becomes the step, and the entry is gone afterwards
bash -c ". '$ENG/mrb-lib.sh'; mrb_log_init x; mrb_job demo 'Demo job'; log 'first phase' >/dev/null; sleep 2.2; log 'second phase' >/dev/null; jq -c '.jobs.demo|{name,step}' '$S' > '$T/mid'; job_step 'by hand' 2 5; jq -c '.jobs.demo|{step,step_n,step_of}' '$S' > '$T/hand'"
t "a job is listed with its name and its latest log line" '{"name":"Demo job","step":"second phase"}' "$(cat "$T/mid")"
t "a step can be set by hand with its place in the list" '{"step":"by hand","step_n":2,"step_of":5}' "$(cat "$T/hand")"
t "the entry is removed when the job ends" null "$(jq -c '.jobs.demo' "$S")"

# a job that was killed leaves an entry; the next job clears it
jq '.jobs.ghost={name:"Ghost",pid:999999,step:"x"}' "$S" > "$S.n" && mv "$S.n" "$S"
bash -c ". '$ENG/mrb-lib.sh'; mrb_log_init x; mrb_job live 'Live'" 
t "a leftover entry of a dead job is cleared" null "$(jq -c '.jobs.ghost' "$S")"

# backup progress: restic's status lines are published at most every 5 seconds and passed on
src=$(sed -n '/^bk_progress()/,/^}/p' "$ENG/mrb-backup.sh")
out=$(bash -c ". '$ENG/mrb-lib.sh'; mrb_log_init x; status_set '.backup.running={started:\"t\"}'; $src
printf '%s\n' '{\"message_type\":\"status\",\"percent_done\":0.25,\"files_done\":5,\"total_files\":20,\"bytes_done\":100,\"total_bytes\":400,\"seconds_remaining\":30}' '{\"message_type\":\"summary\",\"snapshot_id\":\"abc\"}' | bk_progress")
t "the lines are passed on untouched" 2 "$(echo "$out" | wc -l)"
t "the percentage and counters are published" '{"percent":25,"files_done":5,"total_files":20,"bytes_done":100,"total_bytes":400,"eta":30}' "$(jq -c '.backup.running.progress' "$S")"
# a slow action asked for by the page is listed while it runs, and removed when it ends
echo '{"_action":{"type":"check","dest":"none"}}' > "$T/mb.json"
bash -x "$ENG/mrb-action.sh" "$T/mb.json" >/dev/null 2>"$T/trace"
grep -q "mrb_job check 'Backup check'" "$T/trace" && ok "a backup check is registered as a running job" || bad "a backup check is registered as a running job"
t "and is gone from the list once it has ended" null "$(jq -c '.jobs.check' "$S")"
t "with its outcome recorded" '"failed"' "$(jq -c '.actions.check.state' "$S")"

# the media sync must not stay "running" when the last folder has nothing new to send (a stand-in rclone that succeeds)
printf '#!/bin/sh\nexit 0\n' > "$T/rclone"; chmod +x "$T/rclone"; mkdir -p "$T/staging/movies" "$T/cloud" "$T/mount"; echo x > "$T/staging/movies/a.mkv"; touch -d '5 hours ago' "$T/staging/movies/a.mkv"; : > "$T/rclone.conf"
jq -n --arg t "$T" '{enabled:true,log_dir:($t+"/log"),alerts:{notify:false},media:{enabled:true,mode:"keep_both",remote:($t+"/cloud/"),staging:($t+"/staging"),mount:($t+"/mount"),pool:($t+"/pool"),dirs:["movies"],min_age:"2h",bandwidth_limit:"off",max_duration:"1h",rc:"127.0.0.1:59999",rclone_binary:($t+"/rclone"),rclone_config:($t+"/rclone.conf")}}' > "$T/media.json"
media() { MRB_SETTINGS=$T/media.json MRB_POOLS_JSON=/nonexistent MRB_DOCKER=/nonexistent MRB_MEDIA_LOCK=$T/lock MRB_MEDIA_YIELD=$T/yield MRB_MEDIA_PORT=25582 MRB_MEDIA_NOMOUNTCHECK=1 MRB_CRON_JSON=$T/cron.json MRB_VPOOLS_JSON=$T/vpools.json bash "$ENG/mrb-media.sh" "$@" >>"$T/media.out" 2>&1; }
media sync; media sync
grep -q "nothing new since the last run" "$T/media.out" && ok "the second sync finds nothing new" || bad "the second sync finds nothing new"
t "and leaves no running record behind" null "$(jq -c '.media.running' "$S")"
jq '.media.running={kind:"sync",dir:"movies",started:"t"}' "$S" > "$S.n" && mv "$S.n" "$S"
( exec 9>"$T/lock"; flock 9; media status )
t "a status check leaves a running job's record alone" '"movies"' "$(jq -c '.media.running.dir' "$S")"
media status
t "and clears one that no job owns" null "$(jq -c '.media.running' "$S")"

# a comparison that found files only here is brought up to date once a sync has run cleanly over that folder
jq '.media.check={result:"differences",only_cloud:0,only_local:1,differ:0,message:"0 file(s) only in the cloud, 1 only here.",dirs:{movies:{matching:2,only_cloud:0,only_local:1,differ:0,local_files:3,cloud_files:2,local_bytes:30,cloud_bytes:20}}}|.alerts.media_check={message:"x"}' "$S" > "$S.n" && mv "$S.n" "$S"
mv "$T/log/state/media-manifest/movies.tsv" "$T/kept.tsv"; media status
t "with no clean sync since, the comparison stands" 1 "$(jq -c '.media.check.only_local' "$S")"
media sync
t "after one, nothing is only here" '{"result":"ok","only_local":0}' "$(jq -c '.media.check|{result,only_local}' "$S")"
t "the folder counts follow" '{"matching":3,"cloud_files":3,"cloud_bytes":30}' "$(jq -c '.media.check.dirs.movies|{matching,cloud_files,cloud_bytes}' "$S")"
t "and its alert is gone" null "$(jq -c '.alerts.media_check' "$S")"
jq '.media.check={result:"differences",only_cloud:0,only_local:1,dirs:{movies:{matching:2,only_cloud:0,only_local:1,local_files:3,cloud_files:2,local_bytes:30,cloud_bytes:20}}}|.alerts.media_check={message:"x"}' "$S" > "$S.n" && mv "$S.n" "$S"
media status
t "a comparison saved by an older version (no differ count) is settled too" '{"result":"ok","alert":null}' "$(jq -c '{result:.media.check.result,alert:.alerts.media_check}' "$S")"
jq '.alerts.media_check={message:"x"}' "$S" > "$S.n" && mv "$S.n" "$S"; media status
t "a warning left over a settled comparison is cleared" null "$(jq -c '.alerts.media_check' "$S")"

# after a restart, nothing from before it is still running
after() { jq -c --argjson boot "$(date -d '2026-12-23T08:00:00+00:00' +%s)" -f "$ENG/mrb-after-boot.jq"; }
old='{"backup":{"running":{"started":"2026-12-23T03:30:00+00:00"}},"updates":{"run":{"container":"a","at":"2026-12-23T08:30:00+01:00"}},"jobs":{"x":{"started":"2026-12-23T07:00:00+00:00"}},"actions":{"restore":{"state":"running","finished":"2026-12-23T07:00:00+00:00"}}}'
t "records from before the start are dropped" '{"backup":{},"updates":{},"jobs":{},"actions":{"restore":{"state":"failed","finished":"2026-12-23T07:00:00+00:00","message":"Interrupted by a restart of the NAS."}}}' "$(echo "$old" | after)"
new='{"backup":{"running":{"started":"2026-12-23T09:00:00+00:00"}},"updates":{"run":{"at":"2026-12-23T09:30:00+01:00"}},"jobs":{"x":{"started":"2026-12-23T08:05:00+00:00"}},"actions":{"restore":{"state":"running","finished":"2026-12-23T08:05:00+00:00"}}}'
t "records from after it are kept" "$new" "$(echo "$new" | after)"

[ $fail = 0 ] && echo "ALL JOBS TESTS PASSED"; exit $fail
