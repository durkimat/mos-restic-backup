# Recovery readiness

Goal: be able to say, with a date, how each kind of failure is recovered and when that way back was last **proven**. A backup that has never been restored is only a hope.

The Status tab lists six failure types. Each is *proven* (green), *overdue* (amber), *not proven yet* (grey, never amber) or a *problem* (red).

| Failure | Way back | Proven by |
|---|---|---|
| An app or its data goes wrong | snapshots, update rollback | newest snapshot |
| One disk fails | mirrored pools | SMART health, disks present, redundancy profile, last scrub, error counters (`mrb-readiness.sh`, scrub from MOS) |
| A whole pool is lost | restore from the backups | *not built yet* (restore an app into a scratch volume and start a copy) |
| The boot flash dies | boot the spare flash | spare in sync; *a boot test is not built yet* |
| Settings and the boot flash restore exactly | restic | nightly rehearsal from the local backup |
| Everything is lost | off-site backup | weekly rehearsal from the off-site copy |

## The rehearsal (`mrb-rehearse.sh --repo local|cloud`)
Restores `rehearsal.include` (default `/boot` and `/var/lib/docker/mos`) from the newest snapshot into a scratch folder on a pool (`$LOG_DIR/rehearse-tmp`), then:
- compares every file with the live one (files changed since the snapshot are skipped and counted);
- checks that restored JSON files parse and SQLite files pass `integrity_check` (when `sqlite3` is installed);
- lists files older than the snapshot that are on the NAS but not in the backup ("left out").

A restore that fails or a restored file that differs is a **failure** (red, notification). It runs at the lowest CPU and disk priority and **does nothing while** a lock listed in `rehearsal.defer_while` is held (default: the library copy and the media mover), so it never slows another job; the next scheduled run tries again.

Schedules: local nightly 04:20, off-site Fridays 04:50, disk facts daily 04:55. An old result turns amber only when overdue (local after 36 h, off-site after 10 days).

The older sample restore test (20 random files, monthly) stays; it now turns the page amber only when it is more than 70 days old.

Tests: `tests/rehearse.test.sh`, `page/tests/readiness.spec.js`.

## Recovering an app, and rehearsing it (`mrb-recover.sh`)
`mrb-recover.sh app <container> [--source local|cloud|auto] [--snapshot ID] [--plan]` puts one app's data back from a backup: it stops the app (and any app sharing its network), restores the app's appdata folders into a scratch folder, builds the new folder as a fresh subvolume, swaps it in (the old folder stays as `.mrb-old-*`, removed from the Snapshots tab), starts the app and waits until it is healthy. The page sends it as the actions `recover_plan` and `recover_app` (the latter needs the word RECOVER).

`mrb-recover.sh rehearse [<container>]` runs the same restore into a scratch folder instead of swapping, compares every file that has not changed since the snapshot (logs, caches, rotated files and databases excluded; databases get an integrity check), then starts **a copy of the container on the restored data with no network** and waits until it is healthy or steady. Folders the app writes outside the appdata folder get an empty folder of the same owner, never the real one; read-only folders (the media library) are mounted read-only. With no name it picks the app rehearsed longest ago, so one app a night covers everything within a couple of weeks (04:40).

Not rehearsed (marked "skipped", never red): privileged apps, apps that control Docker, and apps that need network administration (a VPN such as gluetun). An app that needs the internet to start (a build, a download) counts as "data only": the files are proven but the app could not be started offline. Apps over `rehearsal.max_app_mb` (30 GB) are skipped.

`mrb-recover.sh rehearse-pool` (monthly, 03:30 on the 1st) builds a brand-new two-disk btrfs raid1 pool on loop files, creates the app folders as subvolumes the way a recovery does, restores the smallest apps (up to `rehearsal.pool_test_mb`, 1500 MB) from the backup into it, compares, starts one app from it, then detaches one "disk", mounts what is left degraded and reads everything again. It proves a blank pool can be restored onto and that the mirror survives losing a disk.

All three do nothing while a lock in `rehearsal.defer_while` is held (the library copy, the media mover) or a backup is running, run at the lowest CPU and disk priority, and a run started by hand from the Status page waits only for a running backup.

Tests: `tests/recover.test.sh` (fake Docker, loopback btrfs, real restic), `page/tests/readiness.spec.js`.
