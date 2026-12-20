# The media library (`mrb-media.sh`)

Many media servers share one layout: new files land in a **local staging folder** on a disk pool, the **cloud copy** is reached through an **rclone** mount, and a **mergerfs** pool (a MOS virtual pool) presents the two as one library to Jellyfin. This plugin owns the *policy* and the *status* of that arrangement. MOS owns the mount and the pool.

```
 Jellyfin and other apps
          │  see one library
 ┌────────▼───────────────────────────┐
 │ media-virtual-pool  (mergerfs)     │   create policy epff: new files go to the first branch with room
 └───────┬────────────────────┬───────┘   search policy ff: a file is read from the first branch that has it
   1st   │                    │  2nd
 ┌───────▼────────┐   ┌───────▼───────────┐
 │ local staging  │   │ cloud folder      │
 │ on HDD_raid1   │   │ (rclone mount)    │
 └───────┬────────┘   └───────┬───────────┘
         │  the mover         │ reads
         └────────►  OneDrive ◄┘
```

## Settings (`media.*`)
`enabled`, `mode`, `remote` (rclone remote with a colon), `staging`, `mount`, `pool`, `dirs`, `min_age`, `bandwidth_limit`, `max_duration`, `rc`, `rclone_binary`, `rclone_config`, `skip` (patterns never copied, such as `*.partial`). Nothing is hard-wired to one NAS.

**Modes.** `keep_both` (default): new files are copied up and the local copy stays. `cloud_only`: new files are moved, and the local file is removed only after rclone has verified the upload. `local_only`: nothing is sent.

## Commands
| Command | What it does |
|---|---|
| `status` | Read-only facts every 30 minutes: mount answering, rc answering, cloud reachable, how the pool is built (branches and policies, read from the mergerfs command line), free space. |
| `sync` | The mover. One run at a time (`/tmp/media-mover.lock`, the same lock the old script used). Skips files younger than `min_age`. Never overwrites a cloud file (`--ignore-existing`). Publishes what rclone is doing every 10 seconds (`.media.running`). |
| `pull` | Brings cloud-only files down. Never deletes. Refused in `cloud_only`. |
| `check` | Compares both sides by name and size, both ways, measures each side and lists the folders that are kept here only (such as `downloads`). Weekly. |
| `setup-plan` | Read-only checklist for a new system: rclone, remote, reachable, mount, staging folders, the combined pool, and any old mover job. |
| `mkdirs`, `retire-legacy` | The two safe fixes the plugin does itself: create the folders, switch off an older `media-mover.sh` cron entry. |

## What the plugin does not do
It does not start the rclone mount or create the mergerfs pool. Those are MOS's own features (the rclone plugin and Storage, virtual pools), and a second copy would fight MOS at every restart. The checklist says exactly what to create there. It never deletes a media file by itself, except `sync` in `cloud_only` after a verified upload.

## Status (`status.json` `.media`)
`health` (mount, rc, cloud, pool, staging), `sync`, `pull`, `check` (per folder: matching, only in the cloud, only here, sizes), `extras`, `running`, `deferred`, `setup`.
