# Restic Backup plugin: UI redesign (draft)

Goal: someone who has never used restic or cron can set this up correctly on any MOS system, whatever their
pools, mount paths or containers, and understand what is protected and what is not.

## What MOS already gives the UI (no custom code needed)
- `GET /mos/pools`: the user's storage pools (name, mount path, type, free space) for pool pickers.
- `GET /mos/fsnavigator?path=...`: a folder browser (directories only, optional restricted roots).
- `POST /mos/fsnavigator/calc {path}`: folder size in bytes, so the UI can show how big each item is.
- `GET /mos/settings/docker`: the Docker appdata folder. Containers, rclone remotes and USB disks come from our helper.

## Principles
1. **Plain language.** Every setting has a one-line "what is this" and, where it matters, "why". No jargon without an explanation.
2. **Pick, don't type.** Pool dropdowns, folder browsers, container pickers, tick boxes, time pickers. Free text only under "Advanced".
3. **Show sizes.** Every backed-up item and every exclusion shows its size; the page shows the total that will be backed up.
4. **Safe defaults, explained.** Recommended choices are pre-selected with the reason next to them.
5. **Nothing instance-specific hardcoded**; everything is derived from the user's MOS configuration.
6. **Cannot lose data by mistake**: destructive actions (formatting a flash) need an explicit confirmation naming the device.

## Structure
**First-run setup wizard** (shown until set up; re-runnable): 1 Where to keep backups, 2 Encryption password,
3 What to back up, 4 When, 5 Boot flash protection (optional), 6 Review and turn on.
**Tabs afterwards:** Status | Setup (same steps as editable sections) | Restore (later) | Boot flash (later).

### 1. Where to keep backups (replaces "Locations")
- *Local copy*: "A fast copy on one of your own disks. Use a different disk from the one your apps live on, so one failure cannot lose both."
  Pool dropdown (name, free space, warning if it is the same pool as the appdata) + folder name (default `restic-backups`). Resulting path is shown.
- *Cloud copy (optional)*: "An off-site copy, encrypted before it leaves your NAS, so your cloud provider cannot read it."
  Remote dropdown (from the MOS rclone plugin; link to set one up), folder name, **Test connection** button (shows free space), upload speed limit as a dropdown (No limit / 2 / 5 / 8 / 20 MB/s / custom).
- *Working space*: one dropdown (pool) for logs, status and temporary files. Explained as "needs about 2 GB free; do not use the boot flash".
- Everything else (restic program, rclone paths, request rate) in a collapsed **Advanced** box; the restic program gets an Install/Update button with the version shown.

### 2. Encryption password (set in the GUI, no command line)
- "Your backups are encrypted with a password. **If you lose it the backups cannot be opened.** Store it in your password manager."
- Choices: **Generate a strong password** (shown once with a Copy button and a required "I have saved it" tick), or **Use my own** (entered twice, strength hint), or **Use the password of an existing backup** (verified against the repository before saving).
- The password is written by a plugin function to the password file on the boot flash (root-only) and removed from the settings mailbox immediately. The UI never displays it again.
- Changing the password later is a separate, explained action (restic key change), not part of first setup.

### 3. What to back up (replaces "What to back up" and "Coverage check")
One table, grouped, with sizes (cached, refreshable via the calc endpoint):
- **System** (tick boxes): Boot flash; MOS Docker state. Each with a one-line explanation and size.
- **App data**: one row per folder in the Docker appdata folder: [x] include | folder | size | apps using it | "Stop the app while copying" tick (databases) | note.
  New apps appear automatically, ticked.
- **Other folders**: your own folders added with the folder browser; size; remove button.
- **Not covered**: ONE short list "Folders your apps use that are not backed up", each with a dropdown *Back it up / Leave it out on purpose / Decide later*
  and a suggested default with a reason (e.g. media or downloads: "large and replaceable"). Collapsed by default with a count badge. This replaces the confusing coverage panel.
- **Total** at the top: "About 21 GB will be backed up, 150 GB is left out."

### Exclusions (what is skipped, why, how much)
- Ticked **recommended groups**, each with a reason and the detected size saved: Caches and temporary files ("rebuilt automatically"),
  Transcoding and thumbnails folders ("rebuilt automatically"), Developer build folders such as node_modules ("re-downloaded by npm"), Log files.
- **Custom exclusions**: pick a folder or type a pattern, plus a required short reason so the list stays understandable later.
- Settings change from `["pattern", ...]` to `[{ "pattern": "...", "reason": "..." }]` (old strings are migrated).

### 4. When (friendly schedule picker)
For each job: **How often** dropdown (Every day / On chosen days / Once a week / Once a month / Every few hours / Custom) +
**time picker** + weekday tick boxes where relevant. Shows a sentence ("Every day at 03:30") and the **next 3 run times**; the cron text is shown
read-only underneath, and "Custom" lets advanced users edit it. Sensible defaults and a note that jobs run one after another.
Wait-for-another-job is hidden under Advanced.

### Retention
Presets with plain descriptions (Light: 7 days + 4 weeks, Standard: 14 days + 8 weeks + 6 months, Extended) plus Custom. Shows an estimate of how many restore points are kept.

### 5. Boot flash protection
Plain explanation of the boot flash and what the two protections do. A **second flash** picker listing USB disks (boot device greyed out) with a guided
"Create second flash" action (explains it will erase the chosen device, requires typing its serial to confirm). Bundle and monthly restore test as tick boxes with explanations.

## Cross-cutting
- Inline validation with explanations; a sticky **Save** bar showing "unsaved changes" and a Discard button.
- Help (i) icons with the "why"; links to the guide.
- **Export/Import settings** (no secrets) to move setups between machines.
- Responsive layout (cards stack on narrow screens); consistent spacing; consistent button styles.
- All text in locale files for translation.
- Dashboard widget links to the page and shows the next run.
- Dry-run preview button: "What would be backed up tonight?" with totals.

## Engine/helper work this needs
`--pools`, `--sizes` (cached, async), `--suggest-excludes`, `--restic-info`, `--test-cloud`; plugin functions `set_password`, `generate_password`,
`install_restic`, `compute_sizes`, `create_second_flash`; engine reads `appdata_skip`, exclusion objects, per-folder stop list.

## Open questions
1. Wizard plus tabs, or tabs only? 2. Password: generate and show once (recommended) or allow viewing later? 3. Second flash creation from the GUI or just document it?
4. Keep the first version English only? 5. Should presets (retention, schedules) be fixed or editable?
