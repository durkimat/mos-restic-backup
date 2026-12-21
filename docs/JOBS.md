# Running jobs

Every job that takes more than a few seconds says what it is doing. The **Running jobs** chip at the top of every page opens a sheet with one row per job: its name, "step n of N", what it is doing now, real counters when the job has them, and how long it has been running. The Home and Media pages show the same row in place of a bare progress bar.

| Job | Where the row comes from | What it shows |
|---|---|---|
| Backup | `backup.running` (`step`, `step_n`, `step_of`, `progress`) | step (getting ready, backing up to X, tidying, copying to Y); percent, files and bytes from restic's own status lines |
| Media sync, pull, check | `media.running` | folder n of N; "listing TV in the cloud" with a running count of names; rclone's files compared, files sent, bytes, speed |
| Everything else | `jobs.<id>` | the latest log line is the step |

* A **bar** is drawn only when the percentage is real. Otherwise the row shows the step and counters that visibly change.
* The page notes how long the numbers have stayed the same. After 5 minutes the row turns amber: "no change for 5 min".
* Engine side: `mrb_job <id> <name>` (in `mrb-lib.sh`) lists a script as a running job until it exits. After that every `log` line becomes its step (at most one update per 2 seconds). `job_step <text> [n of]` sets it by hand. A job killed by a reboot leaves an entry that the next job clears (it records its `pid`).
* The media and backup writers publish at most every 5 to 10 seconds, so progress reporting costs nothing noticeable.
