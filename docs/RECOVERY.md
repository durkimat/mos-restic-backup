# Recovery readiness

Goal: be able to say, with a date, how each kind of failure is recovered and when that way back was last **proven**. A backup that has never been restored is only a hope.

The Status tab lists six failure types. Each is *proven* (green), *overdue* (amber), *not proven yet* (grey, never amber) or a *problem* (red).

| Failure | Way back | Proven by |
|---|---|---|
| An app or its data goes wrong | snapshots, update rollback | newest snapshot |
| One disk fails | mirrored pools | SMART health, disks present, redundancy profile, last scrub, error counters (`mrb-readiness.sh`, scrub from MOS) |
| A whole pool is lost | restore from the backups | *not built yet* (restore an app into a scratch volume and start a copy) |
| The boot flash dies | boot the spare flash | weekly file-by-file comparison of the spare, and a weekly boot test of it (`mrb-boot-test.sh`) |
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

## The spare boot flash: comparison and boot test (`mrb-boot-test.sh`)

**`compare`** (Fridays 03:20, or "Check the spare flash now"). Syncs the spare, then reads it back without changing it: every file by checksum against `/boot`, the boot menu (it must name the spare itself and otherwise match the main one), `EFI/BOOT/BOOTX64.EFI`, the spare's own boot loader files, the FAT file system (`fsck.vfat -n`) and that the firmware has a boot entry for it. The `grub/` folder is left out of the byte comparison on purpose: `grub-install` makes it on the spare itself. Result in `.flash.compare`, alert `flash_compare`.

**`boot`** (Saturdays 05:30; retried 08:30, 11:30, 14:30 and 17:30 if it had to wait). Compares first, then writes a marker (`config/mos-restic-backup/boot-test.json`, copied to the spare by the normal sync), sets the UEFI one-shot `BootNext` to the spare's entry and reboots. The entry is found by the partition signature in the firmware's boot entries, not by name, because both flashes are called "SanDisk". On the spare, `mrb-boot-check.sh` hands over to `mrb-boot-test.sh arrived`, which waits for the apps and then checks: it really started from the spare, same system version, every pool mounted with all its disks, the same containers running as before, network, the MOS web page and the settings. It writes the answer to the main flash and reboots. `BootNext` is used up by the firmware, so the normal boot order brings the main flash back. The main flash records `.boot_test` (read by the readiness card) and alert `boot_test`.

Safety:
- the very first test must be started by you ("Boot-test the spare flash now"); after it passes, `boot_test.unattended` becomes true and the weekly one runs alone;
- it waits (and says why) while a file copy is running in rclone, the media mover or a backup or rehearsal holds its lock, so it never interrupts the library copy;
- a reboot is forced if the spare has not finished within `overall_seconds` (25 minutes), and the spare's boot menu carries `panic=60`, so a crash restarts the NAS instead of hanging;
- if the spare never reports back, the main flash notices on its next start (the marker is still armed and the boot is later than the marker) and records a failed test;
- a marker older than three hours is ignored, so a genuine failover to the spare is never mistaken for a test;
- what it cannot cover: a flash that does not start at all before Linux (firmware or boot loader hang, a BIOS that waits at a prompt). The machine would stay down until someone power cycles it; the first test is attended for that reason.

## Rebuilding from scratch: what is proven and what stays with you

Everything after the disks and a bootable flash exist is automatic (the restore flag makes `mrb-auto-restore.sh` wait for the pools, restore the apps and their data, and start them; `mrb-recover.sh` proves the same steps on a throw-away pool every month). What is left is checked by three small tools:

- **`mrb-kit.sh verify <file>`** ("The password you keep outside the NAS" on the Status page). Everything off-site is encrypted with the repository password, and a NAS that is gone cannot hand it over. You type the copy from your password manager; it is tried against every backup and then forgotten (never written to status, settings or logs). Result `.kit`, alert `kit`; due yearly.
- **`mrb-bundle-check.sh`** (monthly, 07:00 on the 3rd, or "Test the off-site boot flash copy now"). Downloads the newest encrypted flash bundle from the off-site destination at the lowest priority, checks its checksum, decrypts and unpacks it, and compares the settings and system files with the live `/boot`. A file changed on `/boot` since the bundle was made is not a difference; one that did not change but differs is. A bundle older than 10 days fails (it is made weekly). It waits while the library copy or the media mover is running unless you start it by hand. Result `.bundle_check`, alert `bundle_check`.
- **`mrb-rebuild.sh plan`** (daily, read-only, or "Work it out now"). Compares the pools MOS has on record (`/boot/config/pools.json`) with what is mounted, looks for empty disks (no partitions, no signature, not USB, not the boot flash) of at least the recorded size, and writes the exact steps. The pool layout (names, RAID profile, disk models, serials, sizes) is also kept as `layout.json` on the boot flash by the readiness job, so it travels with the flash bundle and the spare. Result `.rebuild.plan`.

Deliberately not automated: creating a storage pool or replacing a disk. Both erase disks and go through MOS's own bookkeeping, which cannot be exercised here without risking real data. The plan tells you exactly what to click; the rest follows by itself.
