# Filesystem snapshots (0.3.0 design)

Goal: back up from a frozen, point-in-time view instead of stopping apps, and give people cheap, per-app rollback.
Works on btrfs today. bcachefs and other filesystems plug in through the same provider functions
(`engine/mrb-snap.sh`); until a provider exists the plugin falls back to the 0.2.0 behaviour.

## Concepts
- A **subvolume** looks like a normal folder but btrfs can snapshot it on its own. A plain folder cannot be snapshotted by itself.
- A **snapshot** is a read-only, instant, space-free copy that only grows as the original changes.
- Snapshots on the same pool do not protect against a dead disk. restic stays the real backup.

## Three jobs, kept apart
| Job | What | Lifetime | Where |
|---|---|---|---|
| Backup snapshot | frozen source for the nightly restic run | minutes, deleted afterwards | `<pool>/.snapshots/backup/` |
| Rollback snapshot | scheduled per-app history for fast recovery | hourly/daily/weekly/monthly retention | `<pool>/.snapshots/rollback/<id>/<time>_<tag>` |
| Manual snapshot | taken by the user ("before I upgrade") | until the user deletes it | same place, tag `manual` |

Retention only ever touches `*_auto` rollback snapshots. A backup snapshot is never pruned by retention.

## Backup from a snapshot
1. For each backup source on a snapshot-capable filesystem, find the subvolume that contains it (and any subvolumes nested below it).
2. Optionally pause the apps that use those folders (`docker pause`, about a second), snapshot read-only, unpause.
3. Run restic inside a private mount namespace (`unshare -m`) with each snapshot bind-mounted over the original path,
   so the repository records the real paths and incremental runs stay incremental (btrfs snapshots keep inode numbers).
4. Delete the backup snapshots. A crashed run is cleaned up by the next one.
5. If a snapshot cannot be taken, fall back to the old method (stop the app, back up live, restart) for that run.

Per-app modes (settings `snapshots.backup_source.container_mode` and `container_modes`):
`pause` (default), `live` (no interruption, crash-consistent), `stop` (old behaviour).
An app uses `pause` or `live` only if everything it has mounted under a backup source is covered by a snapshot; otherwise it is stopped as before.

## Per-app subvolumes
Rolling back one app needs that app's folder to be a subvolume.
- **Convert** (`engine/mrb-subvol.sh`, actions `subvol_plan` / `subvol_convert`): plan first (size, apps using it, hardlinks to the outside,
  reflink check), then stop only those apps, create a subvolume, `cp -a --reflink=always` into it (seconds, no extra space),
  compare, swap names, restart. The old folder stays as `.mrb-old-<name>-<time>` next to it until the user removes it.
- **New apps** appear as plain folders. The nightly reconcile lists them on the Snapshots tab; with `snapshots.auto_convert_new_apps`
  it converts them itself (the new app restarts once).
- **Hardlinks** do not work between subvolumes. The plan refuses to proceed when files in the folder are hardlinked to files outside it.
- **Convert back** is the same copy-and-swap in reverse (`subvol_unconvert`), after the folder's snapshots are accepted as lost.

## Rollback
- **Restore files**: browse a snapshot, copy chosen files to a staging folder or back over the live ones (typed confirmation).
- **Roll back the whole folder**: stop the apps using it, move the live subvolume aside (`.mrb-old-...`), create a writable snapshot of the chosen
  snapshot at the original path, start the apps. Nothing is deleted. Typed confirmation `ROLLBACK`.
- Neither runs while a backup is running.

## Health
`btrfs scrub` (optional monthly job) and `btrfs device stats` are shown per pool. Pool free space is watched: rollback snapshots are skipped,
and an alert raised, when free space drops below `snapshots.min_free_percent`.

## Settings (`snapshots` block)
```json
"snapshots": {
  "dir_name": ".snapshots",
  "min_free_percent": 10,
  "auto_convert_new_apps": false,
  "backup_source": { "enabled": false, "container_mode": "pause", "container_modes": {} },
  "policies": [ { "id": "appdata__jellyfin", "path": "/mnt/NVME_raid1/appdata/jellyfin", "enabled": true,
                   "every_hours": 6, "keep": { "hourly": 4, "daily": 7, "weekly": 4, "monthly": 0 } } ]
}
```
Schedules: `schedule.snapshots` (default hourly, takes a snapshot per policy when it is due), `schedule.scrub` (off unless enabled).

## Not in this release
bcachefs (no provider yet: it is detected and reported, nothing is attempted), per-snapshot exclusive space (needs btrfs quotas),
send/receive replication.
