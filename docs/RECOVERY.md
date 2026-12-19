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
