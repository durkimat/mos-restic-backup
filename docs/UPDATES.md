# Container updates with a snapshot and a way back

Tab **Updates** (engine `mrb-updates.sh`, helper `--updates`, actions `update_check`, `update_run`, `update_rollback`).

## What it does
- **Check**: for every container, the digest of the image it runs is compared with the registry's (`docker buildx imagetools inspect`). States: available, current, local (built here, nothing to compare) and unknown (registry did not answer).
- **Update** (one container, after a confirmation):
  1. keep the running image under `mrb-rollback/<container>:<time>` (so a moved `latest` tag cannot lose it);
  2. `docker-compose pull <service>` from the container's own compose files (read from its labels); nothing else has happened yet, so a failed download changes nothing;
  3. stop the containers that share its network (`network_mode: container:<name>`, e.g. everything behind the VPN) and then the container itself;
  4. take read-only snapshots of its data subvolumes in `<pool>/.snapshots/update/<container>/<time>/` (the app is stopped, so they are consistent);
  5. `docker-compose up -d --no-deps <service>`, wait for healthy (or a stable running state), then bring the dependants back;
  6. record the update in `updates-history.json` (versions, image ids, snapshots, state ok|failed).
- **Roll back** (last update of a container): "everything" puts the previous image back and the data as it was before the update (the current data is kept as `.mrb-old-*`, removable on the Snapshots tab; needs the word ROLLBACK); "image only" keeps the data.
- Only the two newest updates per container keep their image and snapshots; older ones expire.

## Which containers, and how they are recreated
- **compose** (the normal case on MOS): the container's own compose files, read from its labels (`docker-compose pull`, `up -d --no-deps <service>`).
- **mos** (MOS's own "template" containers): the recipe is `/boot/config/system/docker/templates/<name>.json`; the image is pulled, then MOS's `mos-deploy_docker <name>.json update_container` recreates it (rollback uses its `recreate_container`, which does not pull). MOS's own records stay correct because MOS writes them.
- **none** (made by hand with `docker run`): checked only. There is no recipe, and copying a container's settings from `docker inspect` can silently drop things, so it is not attempted.

## What MOS already does, and how this fits
MOS has an update check and one-click or scheduled update (both switched off on this NAS: `docker.json` `update_check`). For compose stacks it runs `down`, `pull`, `up -d` for the whole stack; for templates it pulls, removes and runs the container. It has no snapshot, health check, rollback, history or single-service update, which is what this adds. After a good compose update the stack's record in MOS (`compose:sync-shas`) is refreshed only when no other service of the stack is waiting for an update (the call marks the whole stack current). The tab warns if MOS's own auto-update is switched on, because it would bypass the snapshot.

## Rules and limits
- Every data folder the container uses under the app data folder must be a snapshot subvolume (Snapshots tab), otherwise the update is refused (there would be nothing to roll back to).
- Refuses to start while a backup runs, and a backup started during an update waits for it (same lock as conversions and rollbacks).
- An image rollback does not undo database migrations; that is what the data snapshot is for. Rolling the data back loses what the app saved after the update.
- Nothing here replaces the nightly backup.

## The scheduled job (option B)
`mrb-updates.sh run`, from cron entry "MOS Restic Backup: updates" (settings `schedule.updates`, default 06:30 daily; entry enabled when `updates.enabled`).
1. Check every container.
2. Per container mode (`updates.containers.<name>.mode`, default `updates.default_mode`):
   - **notify** (default): announced once per new version (digest), never updated by the job;
   - **auto**: updated by the job, one at a time with `pause_between_seconds` between them, each exactly as a manual update (snapshot first);
   - **pinned**: ignored.
   MOS's own flags win: a container with the label `mos.no_autoupdate=true`, or in a stack MOS marks `no_autoupdate`, is announced but never updated automatically.
3. If an automatic update leaves the app not healthy and `updates.auto_rollback` is on, the job rolls it back (data and image; image only if the data cannot be restored). If the old version is not healthy either, it says so and stops. The failed version is remembered (`updates-state.json`) and not tried again until a newer one appears.
4. A running backup (or another conversion/rollback) defers an update to the next run without marking the version failed.
5. Results: MOS notifications (`updates.notify`), dashboard alerts `update_<name>` (cleared by the next good update), `status.json` `.updates.last_run`, and the tab's history.

## Not built yet
Notification when a pinned app falls far behind, an update window that stops starting new updates after a given time, the "protect before change" action for VMs/LXC, cloning hand-made containers.

## Log of what happened

Every update and rollback records its steps with the time (kept the image, downloaded, stopped, snapshot taken, started, healthy, dependants started, and the reason for a failure). The dialog shows them live while it runs and keeps them when it finishes. The same steps are stored with the entry in the History list (`log`, and `rollback_log` once rolled back), where "Show log" opens them. The full engine output is still in `updates.log` in the log folder.

The download shows a progress bar and "x MB of y MB" while it runs. Docker only reports byte counts to a terminal, so the pull runs under `script`; without it the update still works, just without numbers.
