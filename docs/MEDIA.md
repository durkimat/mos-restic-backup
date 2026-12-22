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
`enabled`, `mode`, `remote` (rclone remote with a colon), `staging`, `mount`, `pool`, `dirs`, `min_age`, `bandwidth_limit`, `max_duration`, `delete_warn_files`, `rc`, `rclone_binary`, `rclone_config`, `skip` (patterns never copied, such as `*.partial`). Nothing is hard-wired to one NAS.

**Modes.** `keep_both` (default): new files are copied up and the local copy stays. `cloud_only`: new files are moved, and the local file is removed only after rclone has verified the upload. `local_only`: nothing is sent.

## Commands
| Command | What it does |
|---|---|
| `status` | The watch. Read-only, every 10 minutes by default: the facts below plus the disk pools, the apps using the media pool and deleted files (see Watching). |
| `ack-deletes` | Clears the big delete warning ("That was me"). |
| `sync` | The mover. One run at a time (`/tmp/media-mover.lock`, the same lock the old script used). Skips files younger than `min_age`. Never overwrites a cloud file (`--ignore-existing`). Publishes what rclone is doing every 10 seconds (`.media.running`). In `keep_both` it keeps a saved list per folder (`state/media-manifest/<folder>.tsv`: path, size, time of every file known to be in the cloud) and only asks the cloud about files that are not on it, so a night with nothing new makes no cloud calls. Without a list it compares with the whole cloud folder once, then saves one. The list moves forward only after a clean run. |
| `pull` | Brings cloud-only files down. Never deletes. Refused in `cloud_only`. |
| `check` | Compares both sides by name and size, both ways, measures each side and lists the folders that are kept here only (such as `downloads`). One listing of each side per folder, compared locally (the cloud is several accounts joined, so each listing is slow, and one listing instead of four is a large saving). A folder with nothing only-local writes the saved list that `sync` uses; a folder with differences deletes it, so the next sync does the full comparison. Weekly. |
| `verify` | The same, but each file's QuickXorHash is compared too, which catches a copy whose size is right but whose content is not. The cloud stores the hash; the local side must read every file, so it is slow and run by hand ("Compare contents too" on the Media page). |
| `setup-plan` | Read-only checklist for a new system: rclone, remote, reachable, mount, staging folders, the combined pool, and any old mover job. |
| `mkdirs`, `retire-legacy` | The two safe fixes the plugin does itself: create the folders, switch off an older `media-mover.sh` cron entry. |

## Watching
The watch changes nothing on your storage. The Media screen shows each item as OK, Note, Needs attention or Problem, with a "Check now" button.

| Item | What is checked | Alerts when |
|---|---|---|
| Disk pools | Each pool MOS mounts at boot (`/boot/config/pools.json`) | one is not mounted |
| Media pool | The combined pool is mounted | it is not |
| Media apps | Containers that use the pool can see the same mount the NAS sees (catches an app left on an old mount) | one cannot |
| Cloud | rclone and the cloud answer | they fail two checks in a row |
| Deleted files | Local media files that have gone (a rename or move does not count), over 24 hours | the count reaches `media.delete_warn_files` (default 25, 0 = off) |

Files moved to the cloud by a sync in `cloud_only` are not counted as deleted.

## When the cloud stops answering

A job looks at the cloud folder every minute. You choose what it does, on the Media page:

| Choice | What happens |
| --- | --- |
| Just tell me (default) | An alert. Nothing is changed. |
| Fix it for me | The steps below. |
| Do nothing | No check. |

"Fix it for me":

1. The folder gets no answer twice in a row (20 seconds each).
2. If some files may exist only in the cloud, the apps that use the library are paused, so none of them treats those files as deleted. Players (Jellyfin, Plex, Emby) keep running unless you tick them. If the last check found nothing cloud-only, nothing is paused.
3. rclone is stopped, which releases every program stuck waiting on it, and the cloud folder is taken out of the running mergerfs pool. Local files work again.
4. rclone is started again with the command it was running with, which the job records while everything is healthy.
5. The cloud folder is added back, paused apps run again and you are told how long it took.

If the restart does not help, the cloud stays out, it tries again every ten minutes, and **Let them run now** releases the paused apps. MOS's saved pool settings are never changed. A folder that was unmounted cleanly is left alone.

Limits: expect a stall of a minute or two before the cloud is dropped. This reacts to a folder that hangs or has died, not to an internet outage that rclone still answers through (the status check reports that).

## When the NAS starts

**Set up startup…** on the Media page adds the plugin's block (between the `>>> mos-restic-backup boot >>>` lines) to `/boot/optional/scripts/mounted.sh`, creating the file if there is none. The cloud must be connected at that moment, so the command that started rclone can be recorded. Lines of your own already in the script stay and run after the block; if they also mount the cloud or the pool, take those out. **Remove…** takes the block out again (and the file, if nothing else is in it). Removing the plugin does the same.

1. The block calls `mrb-boot.sh start`. It waits for the disks, starts the media pool (local files work at once), then starts rclone with the recorded command, and adds the cloud.
2. If the cloud does not answer within `media.boot_wait` seconds (default 60), the NAS carries on, apps that need cloud-only files are paused, and it is tried again every minute, whatever the choice above.

If a disk is missing, nothing is mounted and you get an alert. Be at the NAS for the first restart.

## What the plugin does not do
It does not create the mergerfs pool or the rclone remote. Those stay with MOS (the rclone plugin and Storage, virtual pools); the checklist says exactly what to create there. It never deletes a media file by itself, except `sync` in `cloud_only` after a verified upload.

## Status (`status.json` `.media`)
`health` (mount, rc, cloud, pool, staging), `sync`, `pull`, `check` (per folder: matching, only in the cloud, only here, sizes), `extras`, `running`, `deferred`, `setup`, `watch` (pools, apps, deletes).
