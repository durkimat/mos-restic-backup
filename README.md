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
| `mrb-backup.sh` | Back up to a **local** restic repository (from read-only snapshots when enabled, pausing chosen containers for a second; otherwise stopping them and restarting afterwards), copy snapshots to a **cloud** repository (via the MOS rclone plugin), apply retention, weekly check |
| `mrb-flash-sync.sh` | Keep a **second internal boot flash** (made once with MOS's own installer) in sync and bootable |
| `mrb-flash-bundle.sh` | Weekly **encrypted archive of the boot flash** in the cloud, to build a new flash from |
| `mrb-restore-verify.sh` | Monthly proof that backups restore: restore random files from the repository and compare |
| `mrb-auto-restore.sh` | Restore appdata and Docker state after a rebuild; does nothing unless a flag file exists; dry-run mode |
| `mrb-boot-check.sh` | Alert when MOS booted from the backup flash |
| `mrb-apply-schedule.sh` | Create the MOS cron jobs from `settings.json` |
| `mrb-restic.sh` | Run restic against the local or cloud repository |
| `mrb-snap.sh` | Snapshot provider functions (btrfs only today), shared by the next two |
| `mrb-snapshots.sh` | Scheduled rollback snapshots, retention, browse, file restore, whole-folder rollback, scrub |
| `mrb-subvol.sh` | Convert app folders to subvolumes and back (plan, swap, cleanup), find new app folders |
| `mrb-browse.sh` | Read-only look inside a repository for the Restore page: restore points and the files in each |
| `mrb-action.sh` | Actions from the page: restore (staging folder or in place, with dry run), integrity check, unlock, refresh sizes, password, second flash |

Everything is driven by one `settings.json` merged over `engine/settings.default.json`; nothing instance-specific is
hardcoded. Status for a UI or widget is written to `status.json`; alerts use MOS notifications.

## The plugin pages
- **Status**: one health banner (protected / needs attention / problem / backing up now), a tile per backup location (last backup, restore points,
  space used, last integrity check, maintenance menu), boot flash and restore-test tiles, next scheduled run. A failed cloud copy is a *warning* while the local backup is fine.
- **Restore**: pick a restore point, browse and tick what you need, restore into a separate staging folder (the default) or back over the live files
  (needs `RESTORE` typed; apps using those files are stopped and restarted; choose what happens to existing files), preview first.
- **Snapshots** (btrfs pools): instant per-folder restore points, with scheduled history and retention; browse a snapshot and copy files back,
  or roll a whole folder back (typed confirmation, the previous state is kept); convert app folders into subvolumes with a plan and a hardlink check;
  optional backups taken from a snapshot so apps are not stopped; disk-error and scrub health. See `docs/SNAPSHOTS.md`.
- **Setup**: step-by-step sections with a progress strip; settings can be saved to / loaded from a file (no secrets in it).
- **Dashboard widget**: the same health, one line per backup location, next run.

## Snapshots
Needs a btrfs pool (other filesystems are detected and left alone; bcachefs is planned). Three jobs, kept apart: short-lived *backup snapshots*
(the nightly run reads from them through a private mount namespace, so the repository still records the real paths and stays incremental),
scheduled *rollback snapshots* (retention only ever touches the automatic ones) and snapshots you take by hand (never removed automatically).
Apps are paused for about a second while a backup snapshot is taken, or left running, or stopped as before: set per app. Anything that cannot be
snapshotted falls back to the old stop-copy-start method. `engine/mrb-snap.sh` is the only place that talks to btrfs.
Tested on a throw-away btrfs image: `sudo bash tests/snapshots.test.sh`.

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
- **Status**: results for every backup location, run-now buttons, restore-test result, boot flash state.
- **Setup** (plain-language, with required fields marked and validation):
  1. *Where backups are kept*: any number of **local** and **off-site** locations. A location is a **folder** (a disk or pool, a USB drive,
     a mounted network share, another NAS) or a **cloud/remote** service through the MOS rclone plugin (OneDrive, Google Drive, Dropbox, S3, WebDAV, SFTP, ...).
     Pool and folder pickers, a **Test** button, retention presets (editable), and working-space choice.
  2. *Encryption password*: set, view and change it in the page (the plugin re-keys every repository safely).
  3. *What to back up*: boot flash, MOS state, every app-data folder with its size, extra folders, a "stop the app while copying" option,
     exclusions with sizes and a reason for each, and a list of folders your apps use that are **not** backed up with a decision for each.
  4. *When*: friendly schedule picker (daily, chosen weekdays, monthly, every few hours) with the next run times; cron text shown, custom cron allowed.
  5. *Boot flash protection*: create and maintain a second internal boot flash (USB picker, size check, typed confirmation, safe removal),
     encrypted flash bundle off-site, regular restore test, published restore guide.
- A **dashboard widget** shows overall health.

Everything is configured in the page; nothing instance-specific is built in. Settings live in `/boot/config/mos-restic-backup/settings.json`.

## Development
`cd page && npm install && npm test` runs the component tests (jsdom + Vuetify) against sample data; `node tests/lib.test.mjs` tests the schedule and validation code.
Real captures from a NAS can be placed in `page/tests/fixtures/` (git-ignored) to test against real data.
`page/.harness/` (git-ignored) is a dev-only page that mounts the real plugin with canned data, to screenshot the layout at any width in headless Chrome; build it with `HARNESS_OUT=/some/dir npx vite build --config .harness/vite.config.js` and open `?view=status|restore|snapshots|setup`.

## Roadmap
1. Engine on real hardware (in progress), rehearsed rebuilds
2. Plugin: status, setup, widget (alpha, installed on one system); a restore page and a generated generic restore guide are next

## Licence
GPL-3.0, see `LICENSE`. Contributions welcome; please do not include personal data in issues.
