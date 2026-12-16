# mos-restic-backup

Backup and disaster-recovery tooling for [MOS](https://mos-official.net) NAS systems, built around
[restic](https://restic.net). **Status: early. The engine (shell scripts) works on one system; the MOS plugin
(status page, settings page and dashboard widget) is in alpha: install it from the MOS Hub by adding this repository URL.** Use with care and rehearse a restore before relying on it.

## Why
MOS runs from a RAM root with settings on a boot flash. If the flash fails, or a storage pool does, getting back
to a working NAS means rebuilding settings, containers and application data by hand. This project aims to make
that a short, mostly automatic process.

## What the engine does (`engine/`)
| Script | Job |
|---|---|
| `mrb-backup.sh` | Stop chosen containers, back up to a **local** restic repository, restart them, copy snapshots to a **cloud** repository (via the MOS rclone plugin), apply retention, weekly check |
| `mrb-flash-sync.sh` | Keep a **second internal boot flash** (made once with MOS's own installer) in sync and bootable |
| `mrb-flash-bundle.sh` | Weekly **encrypted archive of the boot flash** in the cloud, to build a new flash from |
| `mrb-restore-verify.sh` | Monthly proof that backups restore: restore random files from the repository and compare |
| `mrb-auto-restore.sh` | Restore appdata and Docker state after a rebuild; does nothing unless a flag file exists; dry-run mode |
| `mrb-boot-check.sh` | Alert when MOS booted from the backup flash |
| `mrb-apply-schedule.sh` | Create the MOS cron jobs from `settings.json` |
| `mrb-restic.sh` | Run restic against the local or cloud repository |

Everything is driven by one `settings.json` merged over `engine/settings.default.json`; nothing instance-specific is
hardcoded. Status for a UI or widget is written to `status.json`; alerts use MOS notifications.

## Design principles
- Every app folder under the Docker appdata path is included automatically, so new containers are covered.
- No unattended disk formatting, ever. A restore refuses to overwrite existing data without an explicit flag.
- The cloud copy is encrypted by restic; the flash bundle is encrypted with the same repository password.
- The restore path must work before any UI exists, so the engine is plain bash.

## Requirements
MOS (UEFI), the MOS **rclone** plugin with a configured remote for the cloud repository, `jq`, `rsync`, `openssl`
(all present on MOS), and the restic binary (checksum-verified, kept at `/boot/optional/bin/restic`).

## Install (manual, until the plugin package exists)
```bash
git clone https://github.com/durkimat/mos-restic-backup && cd mos-restic-backup && bash install.sh
```
Then follow the printed steps. Nothing runs until you create the password file and settings and apply the schedule.

## Plugin
Add `https://github.com/durkimat/mos-restic-backup` under MOS Settings > MOS Hub Settings, refresh, and install **Restic Backup**.
The page has a Status tab (results, run-now buttons) and a Settings tab (locations, cloud remote, containers to stop,
retention, schedules, second boot flash, with a coverage check that flags container folders that are not backed up).
A dashboard widget shows overall health.

## Roadmap
1. Engine on real hardware (in progress), rehearsed rebuilds
2. Plugin: status, settings, widget (alpha); restore page, flash page, generated restore guide (next)

## Licence
GPL-3.0, see `LICENSE`. Contributions welcome; please do not include personal data in issues.
