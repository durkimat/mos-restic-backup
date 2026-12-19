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

## Not built yet (option B)
Per-container mode (notify only / auto-update in a window / pinned), automatic rollback when the health check fails, notifications, update-before-backup ordering.
