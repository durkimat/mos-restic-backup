# mos-restic-backup page redesign: design spec

Status: proposal for the owner to review. Nothing in the plugin has been changed.
Mockups: `docs/redesign/mockups/` (see `README.md`). All example data is real data from this NAS on Sunday 20 December 2026, about 08:10.

**The short version**

1. **Four places instead of five tabs:** **Home** (is anything wrong, and what comes next), **Apps** (one row per app, with update state first), **Restore** (get things back, including "if the worst happens"), **Settings** (grouped by the thing being protected, with an Advanced fold).
2. **Every app has one page** that holds all of that app: update, undo points, backup, test restore and history. Today the same app turns up in 7 places across 4 tabs.
3. **Home is led by a status strip, not a sentence** (owner input, 20 Dec). It is one compact grid of icon tiles, one per feature (11 on this NAS). Each tile has a symbol, a colour and a tick-shaped badge. **Features not in use are greyed out and carry no status.** A one-line summary sits above the strip. Explanations are one tap away. See section (d) "The status strip".
4. **The status has three separate questions:** *Is it set up? Is it working? Has it been tested?* Only "set up and working" (plus a **failed** test) can change the headline. "Not tested yet" is grey information with a "Test now" button. It never turns anything amber.
5. **App updates lead.** The Apps tab carries a badge with the number of updates ready. Home shows the ready updates straight under the status banner. Updating takes one tap. One line explains the safety net: *"An undo point is saved first. If the app does not start properly, it is put back by itself."*
6. **Phone first.** Below 600 px wide there is a bottom bar with 4 items and everything is one column. On a computer the Apps tab is a list with the chosen app shown on the right. Recovery is a guided, step-by-step flow on a computer and a short "do this first" list on a phone.

---

## (a) What is wrong today (with evidence)

The page was built feature by feature, and the tabs follow that build order: Status, Restore, Snapshots, Updates, Setup.

### Counts per page (live NAS data, 20 Dec 2026)

| Tab | What is on it | Count |
|---|---|---|
| Status | Hero + "Recovery readiness" card (8 rows) + "If you had to rebuild" card + 2 backup-place cards + Snapshots card (15 folder dots + 2 scrub lines) + 3 "Protecting the NAS itself" cards (Boot flash, Restore test, Last restore) | **9 cards, 8 readiness rows, 17 separate status blocks** (the owner's "19" counts the 2 scrub lines as well); **18 buttons + 4 menu items**; 4 different status vocabularies (`Healthy/Warning/Problem/Not run yet`, `proven/overdue/not proven yet/problem`, `ok/failed/never run`, coloured dots without words) |
| Restore | 4 numbered step cards | 4 cards, 1 flow |
| Snapshots | Settings card (3 switches + 1 select), 2 pool cards, **15 folder cards**, "without snapshots" list, **16 left-over folders**, unmanaged list, 4 dialogs | 19+ cards |
| Updates | Settings card (3 switches), **11 app cards**, history (8 rows), 2 dialogs | 12 cards |
| Setup | 7 fold-out panels (Where, Password, What, When, Boot flash, CPU, Advanced), about **60 fields**. "When" holds up to **12 schedule cards**, kept apart from the features they belong to | 7 panels |

### The same app is listed in many places

Take **jellyfin**. It appears in 7 places across 4 tabs:

1. Updates: its own card (version, mode select, Update / Roll back).
2. Updates: History rows.
3. Snapshots: folder card "jellyfin" (Snapshot now, Get files back, schedule cog).
4. Status: the snapshots strip ("jellyfin: 4 h ago").
5. Status: the readiness text lists which apps have had a test restore.
6. Setup, What to back up: the app-data row with the "Stop it while copying" tick (`stop_containers`).
7. Restore: browsing `/mnt/NVME_raid1/appdata/jellyfin` inside a backup.

The same pattern holds for every app. Snapshot folders do not even line up with apps one to one: there are `compose_arrs-stack`, `compose_Tailscale`, `media-mover` and so on.

### Two ways to do the same job, with different words

- **Getting files back:** Restore tab (4 steps, "restore point") **and** a Snapshots dialog (3 steps, "snapshot").
- **Undoing:** Updates "Roll back…" (image or everything) **and** Snapshots "Whole folder → Roll back". Both need the word ROLLBACK typed.
- **Spare boot flash:** Status "Boot flash" card (Sync flash, Build bundle), Status readiness buttons (Check / Boot-test the spare flash), and Setup › Boot flash. Setup › Boot flash also holds the *restore test*, the *nightly rehearsal* and the *restore guide* switches, which have nothing to do with the boot flash.
- **Notifications:** two switches in two tabs (Updates `updates.notify`, Setup › Advanced `alerts.notify`).
- **"Stop while backing up":** Setup › What (`stop_containers`) **and** Snapshots › mode select (`backup_source.container_mode`). The two settings affect each other, and the only explanation is in caption text.

### Status that frightens without reason

The current code shows amber for things that are fine:

| Today (code) | Shows | Should be |
|---|---|---|
| `readiness.js` `proof()`: a test older than 1.5× its interval is `stale` | amber "overdue" | grey "Tested 12 days ago · weekly". A note only when the schedule looks broken. |
| `summarize()`: a backup place that has never run, when nothing is running | amber "Needs attention" | blue "Getting started: first backup tonight 03:30" |
| `summarize()`: one failed off-site upload | amber | blue note "It will try again tonight". Amber only after `stale_hours`. |
| `scrubInfo()`: never scrubbed and MOS has no scrub scheduled | amber | "Not set up" with an invitation, left out of the headline |
| `summarize()`: restore test older than 70 days | amber | grey, or a blue "Check due" note |
| `snapshotHealth()`: an app folder not yet converted | amber | "Undo points not set up for this app" with a Set-up button. Not amber. |
| Widget: a restore test that has never run (the owner's complaint) | amber "Needs attention" | green "Protected" |
| Hero while a backup runs | replaces the whole status with "Backing up now" | keep the status and add a "Backing up now" strip under it |

---

## (b) Information architecture

### Navigation (guideline: object-oriented UX, where the nouns are the navigation)

| Item | Icon (mdi) | Holds | Why it is a top-level item |
|---|---|---|---|
| **Home** | `mdi-home-outline` / `mdi-home` | Status banner, updates ready, "what could go wrong" tiles, Protect → Test → Recover path | Answers "is anything wrong?" and shows the next thing to do |
| **Apps** (badge = number of updates ready) | `mdi-apps` | One row per app (plus "Other protected folders"); each opens the **app page** | The most-used task (updates) and the main object |
| **Restore** | `mdi-backup-restore` | Get files back · Put an app back · If the worst happens · Last restore | The thing you need in a hurry, in one place |
| **Settings** | `mdi-tune-variant` | Grouped by the thing protected, with an Advanced fold in each group | Set once and leave. It is kept away from status. |

**Phone (< 600 px of plugin width): a bottom navigation bar.** It has 4 items, each with an icon and a label, 56 px tall, and it stays at the bottom of the plugin's area. *Reason:* thumbs can reach it, and with 4 items the labels never get cut off. Today's 5 tabs at 360 px drop their icons and scroll sideways.
*Risk:* the bar has to sit inside the MOS page. If MOS's own mobile layout already puts something at the bottom, fall back to a sticky top tab bar with the same 4 items. The mockups show the bottom bar.

**Desktop (≥ 600 px): top tabs with icon and label, under the page title.**
**I am changing the brief here.** The brief suggested a left rail. MOS already has its own left sidebar on desktop. A second vertical menu right next to it reads as one long confusing menu, and it takes width away from the Apps list-detail view, which needs that width. If the owner prefers a rail, it can be added later inside Apps only (as a list), without changing anything else.

**Object pages** (the app page, the backup-place page, the disks page and the boot-flash page) open on top of their tab:
- **Phone:** full screen, with a back arrow ("← Apps").
- **Desktop:** in the right-hand pane (Apps), or as a page with a breadcrumb (`Home › Boot flash`).
- They have their own URLs (`#/apps/holyarrs`), so the browser Back button works and a link can be shared.

### Page map

```
Home
 ├─ Status banner (one line) ─────────────────────► Risk sheet for the first reason
 ├─ Updates ready (0–n apps, one-tap Update) ─────► App page
 ├─ "What could go wrong" tiles (6) ──────────────► Risk sheet (the safeguards for that risk,
 │                                                    each with Set up / Working / Tested)
 │                                                    ├─► Backup place page (Local copy, Off-site copy)
 │                                                    ├─► Disks page (pools, disk health, disk check)
 │                                                    └─► Boot flash page (spare flash, off-site flash copy, boot test)
 └─ Protect → Test → Recover path ────────────────► same object pages; "Open the recovery guide" ► Restore
Apps
 ├─ Filter: All · Updates (2) · Needs a look
 ├─ App rows (11) + "Other protected folders" (tailscale, media-mover, compose folders)
 └─ App page: Update · Undo points · Backups · Test restore · History · Advanced
Restore
 ├─ Get files back (from an undo point or a backup)
 ├─ Put a whole app back (from an undo point or a backup)
 ├─ If the worst happens (guided recovery, best on a computer)
 └─ Last restore
Settings
 ├─ Apps and updates      (used most, so it comes first)
 ├─ Backups               (on/off and time, places, what is included, password)
 ├─ Disks
 ├─ Boot flash
 ├─ Tests                 (the test restores)
 ├─ This NAS              (heat and power)
 ├─ Notifications
 ├─ Hidden safeguards
 └─ Save or load settings
```

### Where did X go? (every current card, button, switch and setting)

**Plugin shell**

| Today | New home |
|---|---|
| Title "Restic Backup" | Page title **"Backup & recovery"** (plugin id unchanged) |
| Tabs Status / Restore / Snapshots / Updates / Setup | Home / Apps / Restore / Settings. Old deep links redirect: `status`→Home, `snapshots`→Apps, `updates`→Apps, `setup`→Settings |
| Dashboard widget | Same widget, new headline rules (section d) |

**Status tab**

| Today | New home |
|---|---|
| Hero (title, reasons, last/next backup) | Home › status banner (one sentence, plus "+2 more" when there are several reasons) |
| Back up now | Home banner (secondary button) and the Backup place page |
| Local copy only | Backup place page "Local copy" › ⋮ menu › "Back up to this place only" |
| "Recovery readiness" card, 8 rows | Home › 6 risk tiles. Each tile opens a Risk sheet listing its safeguards with three facets |
| Check settings restore now | Risk sheet "NAS settings are lost" › **Test now**; Settings › Tests |
| Rehearse the next app now | Apps › ⋮ › "Test-restore the next app"; each app page › Test restore › **Test now** (needs one engine change, see k) |
| Rebuild a test pool now | Risk sheet "A whole pool is lost" › Test now |
| Check the spare flash now | Boot flash page › "Compare now" |
| Boot-test the spare flash now (+ confirm dialog) | Boot flash page › "Start a boot test" (same dialog text) |
| "If you had to rebuild" plan steps + Work it out now | Restore › If the worst happens › step 1, and Risk sheet "A whole pool is lost" |
| Test the off-site boot flash copy now | Boot flash page and Risk sheet "Everything is lost" › Test now |
| Password kept outside the NAS (field + Check) | Restore › If the worst happens › "Check your password" step; Risk sheet "Everything is lost"; Settings › Backups › Password |
| Backup place cards (state, restore points, space, last added, last check) | Backup place page (opened from Home path "Protect" and Settings › Backups) |
| Maintenance menu: Quick check / Deep check / Remove stale locks / Refresh | Backup place page › "Check this backup" (quick or deep) and ⋮ › "Unlock" and "Refresh numbers" (Advanced) |
| Restore from here | Backup place page › "Restore from here" (opens Restore with this place chosen) |
| Snapshots card + Open | Home path "Protect › Undo points" and the app-row icons; scrub lines go to the Disks page |
| "Last backup was copied from a snapshot" | Backup place page detail line "Apps kept running: copied from undo points" |
| Boot flash card (running from, second flash, bundle, Sync flash, Build bundle) | Boot flash page |
| Restore test card + Run restore test | Risk sheet "A whole pool is lost" › "Spot check" (Advanced safeguard); Settings › Tests |
| Last restore card | Restore › "Last time you restored" |
| "Status as of" | Home footer "Checked 08:10 · refreshes by itself" |

**Restore tab**

| Today | New home |
|---|---|
| 1 Choose a restore point (place select + list) | Restore › Get files back › step 1 "From when?" lists **undo points and backups together**, newest first, each labelled with where it is kept |
| 2 Choose what (browser, ticks, chips) | Step 2 (same) |
| 3 Where should the files go (separate folder / original, overwrite rule, stop apps, RESTORE) | Step 3 (same choices; "If a file is already there" goes into a small fold) |
| 4 Check and restore (checks, summary, Preview, Restore) | Step 4 (same) |

**Snapshots tab**

| Today | New home |
|---|---|
| Intro text | Glossary tip on "Undo points" |
| Keep scheduled snapshots of my app folders | Settings › Apps and updates › "Save undo points by themselves" |
| Back up from a snapshot instead of stopping my apps | Settings › Backups › Advanced › "Keep apps running during the backup" |
| Mode select for listed apps (pause / live / stop) | Same place (default), plus app page › Backups › "During the nightly backup" (per app, `container_modes`) |
| Protect new app folders automatically | Settings › Apps and updates › "Give new apps undo points by themselves" |
| Pool cards (free %, error counters, scrub, schedule) | Disks page (Home tile "A disk dies") |
| Folder cards (latest, every, keeps) | App page › Undo points. Folders with no app: Apps › "Other protected folders" › folder page (same block) |
| Snapshot now | App page › "Save an undo point now" |
| Get files back (dialog) | App page › "Get files back" (opens Restore with the app preset) |
| Schedule cog (enabled, every, keep counts) | App page › Undo points › "How often" (in the Advanced fold) |
| Stop snapshots and delete them (DELETE) | App page › Advanced › "Delete all undo points" (still typed) |
| Convert it first / Protect it… (plan dialog) | App page banner "Undo points are not set up for this app" › **Set up** (same plan dialog; "the app restarts once") |
| Add another folder… | Apps › Other protected folders › "Add a folder" |
| Left-over folders + Remove | App page › "Old copy kept from 16 Dec · Remove"; Settings › Disks › "Free up space" (all 16) |
| Snapshots no schedule manages | Settings › Disks › Advanced |
| Restore dialog tab "Whole folder" (ROLLBACK) | App page › Undo points › "Put the app back to this point" |
| Delete one snapshot | Undo-point row › ⋮ › Delete |

**Updates tab**

| Today | New home |
|---|---|
| Intro paragraph | One line under the Update button |
| MOS auto-update warning | Apps list top note + Home note (blue, section d) |
| Update alerts (`update_*`) | App row state + headline rules |
| Look for updates every day and tell me | Settings › Apps and updates › "Look for new versions every day at 06:30" |
| Undo an automatic update by itself | Settings › Apps and updates (basic, because it is the promise behind updates) |
| Send me a MOS notification | Settings › Notifications › "Tell me about new app versions" |
| Last scheduled run | Apps header "Checked today 06:30 · 2 updates ready" |
| Check for updates | Apps header › "Check now" |
| Container cards | App rows + App page |
| Version / image / method / "What changed" | App page › Update card (method in Advanced) |
| "Cannot be updated here: …" | App page › Update card, grey, with the reason |
| Mode select (Tell me / Update automatically / Never) | App page › "When a new version comes out" |
| Update… dialog (steps, progress, log) | One-tap Update with live progress in the row and on the app page (section f) |
| Roll back… dialog | App page › History › "Undo this update" (section f) |
| History + Show log | App page › History (per app); Apps › ⋮ › "All updates" (whole list) |

**Setup tab**

| Today | New home |
|---|---|
| Intro, "To fix before saving" and "Worth knowing" alerts | Top of Settings (same validator) |
| Step chips 1–5 | "Finish setting up" checklist at the top of Settings and Home, shown only until done |
| Run backups automatically | Settings › Backups › "Back up every night" (with the time next to it) |
| Sticky Save bar | Kept (Settings only) |
| 1 Where: each place (name, role, type, pool, folder, Browse, remote, dir, Test, In use, Remove) | Settings › Backups › Backup places |
| … retention (daily/weekly/monthly), upload speed limit, transactions/s | Same place › Advanced fold |
| Add a local / off-site copy | Settings › Backups › "Add a backup place" |
| 2 Password (status, Show, Change, Generate, own, saved tick) | Settings › Backups › Password |
| 3 What: tree/list, sizes, Measure | Settings › Backups › "What is included" |
| … Boot flash and MOS settings / MOS Docker state ticks | Same place |
| … App data rows (include, stop while copying) | Same place; the per-app tick is also on the app page |
| … Other folders, folders needing a decision, exclusion groups, own exclusions with reason | Same place |
| 4 When (12 schedule cards) | **Each time sits next to its feature.** A read-only "Tonight's timeline" in Settings › Advanced shows every job on one line |
| 5 Boot flash: second flash set up / remove / sync now / keep updated | Settings › Boot flash › Spare flash |
| … Store an encrypted copy off-site, how many to keep | Settings › Boot flash › Off-site flash copy |
| … Weekly boot test of the spare flash | Settings › Boot flash › Boot test |
| … Regularly prove backups can be restored (restore test, file count) | Settings › Tests › Spot check (Advanced) |
| … Nightly restore rehearsal | Settings › Tests › Settings test restore |
| … Keep a restore guide next to the off-site backups | Settings › Backups › Advanced › "Restore guide" (also linked from Restore) |
| CPU power and heat (switch, boost, cap, energy, live reading) | Settings › This NAS › Heat and power |
| Advanced: restic installed/version/Install/Update, program path | Settings › Backups › Advanced |
| Advanced: password file | Settings › Backups › Advanced |
| Advanced: rclone program, rclone connections file | Settings › Backups › Advanced (under Off-site) |
| Advanced: Send a MOS notification when something goes wrong | Settings › Notifications |
| Advanced: Warn when the last backup is older than (hours) | Settings › Backups › Advanced |
| Advanced: Docker app data folder | Settings › Apps and updates › Advanced |
| Advanced: Save / Load settings file | Settings › "Save or load settings" (bottom) |
| Advanced: wait for another job (lock file, seconds) | Settings › Backups › Advanced |
| Advanced: weekly clean-up day, % to re-check | Settings › Backups › Advanced |

**Settings that exist in `settings.default.json` but have no control today.** They all go into an Advanced fold, and some are read-only:

| Setting | New home |
|---|---|
| `updates.default_mode` | Settings › Apps and updates › "New apps: when a new version comes out" (basic) |
| `updates.pause_between_seconds` | Apps and updates › Advanced |
| `snapshots.min_free_percent` | Disks › "Pause undo points when a disk is this full" |
| `snapshots.dir_name` | Disks › Advanced (read-only) |
| `snapshots.backup_source.container_modes` | App page › Backups (per app) |
| `rehearsal.include`, `defer_while`, `scratch_dir`, `max_app_mb`, `sandbox_memory`, `pool_test_mb`, `source` | Tests › Advanced |
| `boot_test.defer_while`, `defer_processes`, `wait_containers_seconds`, `overall_seconds`, `rclone_rc`, `unattended` | Boot flash › Boot test › Advanced (`unattended` is shown as "Runs by itself: yes, after the first test passed") |
| `restore_verify.max_file_bytes` | Tests › Spot check › Advanced |
| `auto_restore.*` (flag file, source, boot files, post commands, waits) | Restore › If the worst happens (the "Restore on start" step) › Advanced |
| `local_repo` / `cloud_repo` (old format) | Not shown (migrated to `destinations`) |
| `log_dir`, `state_dir`, `cache_dir` (working space) | Backups › Advanced › "Working space" |

---

## (c) Object model

| Object | What it is (plain) | Owned by (page) | Shown on | Its actions |
|---|---|---|---|---|
| **App** | One container with its data folders (from `updates.json` `folders`, the compose working folder and binds under app data) | **App page** (Apps) | Home updates strip, Apps rows, Restore pickers | Update, Undo update, Save undo point, Get files back, Put app back, Test restore, change update mode |
| **Other protected folder** | A folder with undo points but no app (tailscale, media-mover, compose_* files) | Folder page (Apps › Other protected folders) | Apps list footer | Save undo point, Get files back, Put back |
| **Undo point** (snapshot) | An instant copy of one app's folder, kept on the same disks | App page | Restore › Get files back | Get files back, Put app back to it, Delete |
| **Backup place** (destination) | Where backups are kept: Local copy (HDD_raid1), Off-site copy (OneDrive) | **Backup place page** | Home path "Protect", Restore step 1, Settings › Backups | Back up now (to here), Check, Restore from here, Unlock, Refresh |
| **Backup** (restic snapshot) | One night's copy in a backup place | Backup place page | Restore step 1 | Browse, Restore |
| **Disk / pool** | A mirrored pair of disks (NVME_raid1, HDD_raid1) | **Disks page** | Home tile "A disk dies" | Open MOS pool settings (disk check schedule), Free up space |
| **Boot flash** | The USB stick MOS starts from, its spare, and its off-site copy | **Boot flash page** | Home tile "The boot flash dies" | Sync now, Compare now, Start a boot test, Make off-site copy now, Test the off-site copy |
| **Safeguard** | One layer of protection (for example "Spare flash" or "Off-site copy") | Its object page; listed in a **Risk sheet** | Home tiles, Risk sheets | Set up · Test now · Don't show this |
| **Risk** | A way things can go wrong (6) | Home (tile → Risk sheet) | Home, Restore › If the worst happens | Opens the safeguards that cover it |

Rule: **an object is shown in many places but edited in one.** Every other place links to that one page.

---

## (d) The status model

### Three questions, never merged into one colour

Each **safeguard** answers three questions, and each answer has its own row on screen:

| Question | Facet | Can it change the headline? |
|---|---|---|
| Is it set up? | **Set up** | Only if the user turned on backups themselves and then turned them off. Everything that is not set up is left out. |
| Is it working? (did its last real run succeed, and is it on time?) | **Working** | **Yes**, when the user has it switched on |
| Has it been tested? (when did a test last pass, and how often should it be tested?) | **Tested** | **Only when a test FAILED**, or as a blue *note* when the schedule looks broken |

### Facet states (icon + shape + colour + words; colour is never the only signal)

Guideline: Carbon status indicators. Every state has a distinct **shape** and a **text label**, and the colour only adds to them. Icons are 20 px in lists and 40 px in the banner, and a label always sits next to them.

**Set up**

| State | mdi icon | Shape | Colour (light / dark) | Label |
|---|---|---|---|---|
| On | `mdi-toggle-switch` | pill | neutral `#5f6b7a` / `#9aa5b1` | "On" |
| Off (user turned it off) | `mdi-toggle-switch-off-outline` | hollow pill | neutral | "Off" |
| Not set up | `mdi-plus-circle-outline` | hollow circle with + | primary `#1867c0` / `#64a3f5` | "Not set up · Set up" |
| Not available on this NAS | `mdi-minus-circle-outline` | hollow circle with − | neutral | "Not available here (needs btrfs)" |
| Hidden by you | `mdi-eye-off-outline` | eye | neutral | "Hidden · Show again" |

**Working**

| State | mdi icon | Shape | Colour | Label example |
|---|---|---|---|---|
| Working | `mdi-check-circle` | filled circle, check | success `#2e7d32` / `#5fbf6a` | "Working · last run 03:30" |
| Running now | `mdi-sync` (turns; still when reduced motion is on) | arrows | running `#6a3fc9` / `#b39dfa` | "Running now · 3 min" |
| Waiting | `mdi-pause-circle-outline` | hollow circle, bars | neutral | "Waiting for the library copy to finish" |
| First run not yet due | `mdi-clock-outline` | hollow clock | neutral | "First run tonight 03:30" |
| Missed once (note) | `mdi-information-slab-box` (rounded square, i) | rounded square | info `#0b6bcb` / `#6cb0ff` | "Last night's copy did not finish · tries again tonight" |
| Late / failed (needs attention) | `mdi-alert` | triangle, ! | warning `#b26a00` / `#f0b44c` | "Late: last success 2 days ago" |
| Broken (problem) | `mdi-alert-octagon` | octagon, ! | error `#c62828` / `#ff7b72` | "Missing a disk" |

**Tested**

| State | mdi icon | Shape | Colour | Label example |
|---|---|---|---|---|
| Tested (within its cadence) | `mdi-check-decagram` | **seal**, check | success | "Tested 9 h ago · every night" |
| Tested a while ago (between 1× and 2× cadence) | `mdi-check-decagram-outline` | seal outline | neutral | "Tested 12 days ago · weekly · next Fri" |
| Not tested yet | `mdi-decagram-outline` drawn **dashed** | dashed seal | neutral | "Not tested yet · first test Fri 25 Dec" |
| Partly tested | `mdi-progress-check` | ring partly filled | neutral | "8 of 9 apps tested · jellyfin, holyarrs next" |
| Waiting | `mdi-pause-circle-outline` | hollow circle, bars | neutral | "Waiting for the library copy" |
| Tested when you choose | `mdi-account-check-outline` | person | neutral | "You test this · we suggest once a year" |
| Cannot be tested | `mdi-cancel` | slashed circle | neutral | "Can't be tested: needs VPN rights" |
| Check due (note) | `mdi-calendar-alert` | calendar | info | "Check due · weekly, last passed 3 weeks ago" |
| Test failed | `mdi-alert` | triangle | warning | "Test failed 19 Dec · 2 files differ" |
| Testing now | `mdi-sync` | arrows | running | "Testing now" |

Why a **seal** for "tested" and a **circle** for "working": a seal reads as "certified", which is a different idea from "it ran". The two never get mixed up, even in greyscale.

### The status strip (the main element of Home; owner input)

The overall status is shown **as a picture first**: one strip of icon tiles, one per feature, with a one-line summary above it. Sentences appear only when the user taps a tile (on a phone a bottom sheet, on a computer a popover on hover or focus), and in the summary line when something is actually wrong.

**The 11 tiles on this NAS** (in order: the daily things first, then backups, then the hardware layers, then the tests):

| # | Tile label (short) | Symbol (mdi) | In use on this NAS today | Badge today | Tested mark today |
|---|---|---|---|---|---|
| 1 | App updates | `mdi-arrow-up-circle-outline` | yes | ✓ working, plus a blue count pill "2" (updates ready = information, not a fault) | — |
| 2 | Undo points | `mdi-history` | yes (15 folders) | ✓ working | — (proven by use) |
| 3 | Local backup | `mdi-database-outline` | yes (HDD_raid1) | ✓ working | half ring: 2 of 4 tests passed, apps partly, settings test waiting |
| 4 | Off-site copy | `mdi-cloud-outline` | yes (OneDrive) | ✓ working | dashed seal: first test Fri 25 Dec |
| 5 | Mirrored disks | `mdi-harddisk` | yes (2 pools, 4 disks) | ✓ working | dashed seal: first disk check Wed 23 Dec |
| 6 | Spare boot flash | `mdi-usb-flash-drive-outline` | yes | ✓ working | seal ✓: compared today 07:00 |
| 7 | Weekly boot test | `mdi-restart` | **no** (`boot_test.enabled` is false) | **greyed out, no badge** | — |
| 8 | Off-site flash copy | `mdi-cloud-lock-outline` | yes | ✓ working | dashed seal: first check 3 Jan |
| 9 | Test restores | `mdi-check-decagram-outline` | yes | neutral clock "partly run" (no tick until all have run; never amber) | progress ring: 2 of 6 passed (app tests 8 of 9) |
| 10 | Password check | `mdi-key-outline` | yes (you do it) | neutral person "you choose when" | dashed seal: not checked yet |
| 11 | Heat and power | `mdi-thermometer` | yes (limited to 4.2 GHz) | ✓ working | — |

**Anatomy of a tile** (72 × 84 px on a phone and 96 × 96 px on a computer; the whole tile is the tap target):

```
 ┌──────────────┐
 │    ╭───╮  ●  │  ● = state badge (top right): shape + colour, 18 px
 │    │ ⌂ │     │  ⌂ = feature symbol, 28 px, in a tinted circle
 │    ╰───╯  ✪  │  ✪ = tested mark (bottom right of the circle), 14 px, neutral unless failed
 │  Off-site    │  label: 1–2 short words, 12 px
 └──────────────┘
```

| Tile state | Feature symbol | Badge (shape) | Tile background / border | Text under the label |
|---|---|---|---|---|
| **In use, working** | full colour (primary tint) | green **check in a circle** | surface, solid border | none |
| **In use, running now** | full colour | purple **turning arrows** | surface | none |
| **In use, not run yet / waiting / tested rarely** | full colour | grey **clock** or **pause** (hollow circle) | surface | none (the detail is in the tap) |
| **In use, note** (check due, missed once, put back by itself) | full colour | blue **rounded square with i** | surface | none |
| **In use, needs attention** | full colour | amber **triangle with !** | amber tint, amber border | one or two words: "Late", "Test failed" |
| **In use, problem** | full colour | red **octagon with !** | red tint, thick red border | one or two words: "Disk missing" |
| **Not in use** | **grey, 45 % opacity** | **none** | transparent, **dashed** border | "Not in use" (small, grey) |
| **Hidden by you** | not shown at all (listed in Settings) | — | — | — |

Rules:
- **Not in use = no status.** It has no tick, no colour and no warning, and it is excluded from the summary and the overall result. Tapping it opens a short "What this does" with **Turn on** and **Don't show this**.
- **The tested mark never sets the tile colour.** A dashed seal (not tested yet) or a half ring (partly tested) is grey. Only a **failed** test turns the badge amber.
- **Order is fixed**, so the owner learns positions (recognition over recall). A tile never moves because its state changed.
- **The summary line** above the strip: an icon and at most ~8 words: "Everything is protected" / "Needs attention: off-site copy late" / "Problem: disk missing in NVME_raid1". Under it, in small grey type: "10 of 11 in use · tested 3 of 9 · last backup 03:30".
- **Legend:** a "What do the symbols mean?" link under the strip opens a one-screen key (the same one as in `status-states.html`).
- The tile badge follows exactly the facet and decision rules below. The strip is the picture, and the decision table decides the colours.

### Headline levels

| Level | Banner title | mdi icon | Shape | Colour | When |
|---|---|---|---|---|---|
| **Problem** | "Problem: ‹one sentence›" + fix button | `mdi-shield-off` | shield with a slash, octagon badge | error red | Something is broken now, and one more failure would lose data |
| **Needs attention** | "Needs attention: ‹one sentence›" | `mdi-shield-alert` | shield with !, triangle badge | warning amber | Something you switched on has stopped working, or a test FAILED, but another layer still covers you |
| **Protected, with a note** | "Everything is protected" + a blue note line under it | `mdi-shield-check` + `mdi-information-slab-box` on the note | shield check + rounded square | green + info blue | Information worth seeing that is not a fault |
| **Protected** | "Everything is protected" | `mdi-shield-check` | shield with check | success green | Normal |
| **Getting started** | "Getting started: ‹first backup tonight 03:30›" | `mdi-shield-outline` | hollow shield | info blue | Turned on, first backup not done yet, still on time |
| **Not set up** | "Not set up yet: choose where to keep backups" | `mdi-shield-plus-outline` | hollow shield with + | primary | Nothing set up |
| **Can't read status** | "Can't read the status right now" | `mdi-shield-sync-outline` | hollow shield | neutral grey | The helper did not answer |

Shown **next to** the headline, never instead of it: a progress strip "Backing up now · 3 min", "Updating gluetun · step 2 of 4", "Boot test in progress: the NAS will restart twice".

**Recommendation on the calm wording** (the brief asked me to compare options): the banner says **"Everything is protected"** even when tests are waiting for their first run. The testing story lives in the separate confidence bar under it: **"Tested: 3 of 9 ways back · newest today 07:00"**. *Reason:* any extra words in the headline ("Protected, **but** 6 not tested") read as a fault. Home mockup state "Calm, with a count" shows the alternative so the owner can choose by looking.

### Headline decision table

The rows are checked in this order. The **first level found** sets the colour. Every match adds its sentence to the list of reasons, so the banner shows the most important reason and "+n more". Facts come from `status.json` (field names in brackets).

| # | Fact (field) | Level | Banner sentence (and button) |
|---|---|---|---|
| P1 | NAS started from the spare boot flash (`flash.boot.running_from_backup`) | Problem | "Problem: the NAS started from the spare boot flash. The main one may have failed." [See what to do] |
| P2 | A pool is missing a disk, or is not mirrored (`readiness.disks.pools[].missing>0`, `present<devices`, profile not raid1/10/5/6/dup) | Problem | "Problem: NVME_raid1 is missing a disk. Your data is still there, but one more failure would lose it." [See what to do] |
| P3 | Disk error counters not zero, or the last disk check found errors (`snapshots.summary.pools[].device_errors`, scrub summary) | Problem | "Problem: the disks in HDD_raid1 report errors." [See details] |
| P4 | Backups are on and **no** backup place has a success within its window (newest `last_ok` > `alerts.stale_hours`, 36 h) | Problem | "Problem: nothing has been backed up for 3 days." [Back up now] |
| P5 | A backup place failed its integrity check (`destinations.*.check.result = failed`) | Problem | "Problem: the local copy failed its check. Some backups may be damaged." [Check again] |
| P6 | An app is not running after an update and could not be put back (history `failed`, plus the rollback failed or the old version is not healthy) | Problem | "Problem: holyarrs is not running after an update." [Open holyarrs] |
| A1 | The password you keep elsewhere did not open the backups (`kit.result = failed`) | Needs attention | "Needs attention: the password you keep elsewhere does not open the backups." [Check again] |
| A2 | Any test **failed** at its latest run (settings, off-site, app, new pool, flash comparison, boot test, flash copy check, spot check) | Needs attention | "Needs attention: last night's settings test restore found 2 files that did not match." [See what happened] |
| A3 | A backup place you turned on is late (> 36 h) while another place is fine | Needs attention | "Needs attention: the off-site copy has not updated for 2 days. Your local backup is fine." [Check the connection] |
| A4 | Last night's local backup failed, last good one < 36 h ago | Needs attention | "Needs attention: last night's backup failed. Your last good one is from yesterday 03:30. It tries again tonight." [Back up now] |
| A5 | Spare flash sync failed or is > 48 h old (`flash.sync`) | Needs attention | "Needs attention: the spare boot flash has not been updated for 3 days." [Sync now] |
| A6 | Off-site flash copy older than 10 days (`flash.bundle`, weekly) | Needs attention | "Needs attention: the off-site boot flash copy is 12 days old." [Make one now] |
| A7 | An app's undo points stopped (> 2.5× its interval), or undo points are paused because a disk is too full (`free_percent < min_free_percent`) | Needs attention | "Needs attention: no new undo point for jellyfin for 16 hours." |
| A8 | A disk reports wear or SMART trouble, mirror still complete | Needs attention | "Needs attention: one disk in HDD_raid1 is wearing out. Plan to replace it." |
| A9 | Automatic backups switched off after setup (`enabled=false`, with destinations) | Needs attention | "Needs attention: automatic backups are off. The newest backup is from Friday." [Turn on] |
| N1 | An update was put back by itself, and the old version is healthy (history `rolled_back`, by the job) | Note | "holyarrs 1.4.9 did not start, so it was put back to 1.4.8 by itself." (clears after it has been seen, or after 7 days) |
| N2 | A test is **check due**: last pass older than **2× its cadence (at least 7 days)**, and it is not waiting | Note | "Check due: the off-site test restore last passed 3 weeks ago. It normally runs weekly." [Test now] |
| N3 | A test has been **waiting** for longer than 2× its cadence (at least 7 days) | Note | "The nightly settings test has waited 9 days for the library copy to finish." |
| N4 | The off-site copy missed one night (< 36 h since its last success) | Note | "Last night's off-site copy did not finish. It tries again tonight." |
| N5 | MOS's own app auto-update is on (`mos_auto_update`) | Note | "MOS's own auto-update is on. It updates apps without an undo point." [How to turn it off] |
| G | None of the above, and at least one backup place has a success inside its window | Protected | "Everything is protected" · "Last backup 03:30 today, to both places. Next tonight 03:30." |
| S1 | Backups on, no success yet, and the first scheduled run has not passed by more than 36 h | Getting started | "Getting started: your first backup runs tonight at 03:30." [Back up now] |
| S0 | No backup place set up | Not set up | "Not set up yet: choose where to keep your backups." [Set up] |
| — | Not tested yet · tested a while ago · partly tested · waiting (under 2× cadence) · can't be tested · tested by you · not set up · hidden · off (except backups) · **app updates available** | **No effect** | Shown on the tiles, the sheets and the confidence bar only |

**The edge cases from the brief:**

| Situation | Result |
|---|---|
| First day after install, backups on, nothing run yet | **Getting started** (blue): "Your first backup runs tonight at 03:30." Confidence bar: "Tests start after the first backup." No amber anywhere. |
| Off-site copy unreachable for 2 days, local fine | Night 1: **Protected + note** (N4). After 36 h: **Needs attention** (A3) "…off-site copy has not updated for 2 days. Your local backup is fine." |
| Library copy running, nightly tests waiting | **Protected**. Tests show grey "Waiting for the library copy" (pause icon). After 7 days of waiting: blue note N3. |
| Spare flash boot test waiting for a week | **Protected**. Tile: "Boot test waiting: library copy running". Note N3 only after 14 days (2× weekly). |
| A disk missing | **Problem** (P2), red. The banner says the data is still there, and the button opens the disk-swap steps. |
| An update rolled back by itself | **Protected + note** (N1). The safety net worked, and that is not a fault. If the old version does not start either: **Problem** (P6). |
| A test restore failed | **Needs attention** (A2), never red. *(Proposed change: the current code makes these red.)* |
| Backup running | Headline unchanged, plus a purple "Backing up now" strip |
| Boot test in progress | Headline unchanged, plus a purple strip "Boot test in progress: the NAS will restart twice (about 10 min)" |
| Status helper not answering | Grey "Can't read the status right now", with Retry. Not red: a network blip is not a data problem. |

### Cadence per safeguard

"Check due" (a blue note) = last pass older than **2× cadence, at least 7 days**. "Waiting" uses the same limit. Between 1× and 2× the wording is calm: "next test Friday".

| Risk | Safeguard (plain) | Technical | Working check | Amber / red when | Test | Cadence | Note "check due" after | Schedule (defaults) |
|---|---|---|---|---|---|---|---|---|
| An app breaks | Undo points | btrfs snapshots, `snapshots.policies` | newest per app | > 2.5× its interval (15 h for 6 h) → amber A7 | proven by use (no automatic test) | — | — | hourly :05, each app every 6 h |
| An app breaks | Safe updates | `mrb-updates.sh` | each update's health check | app down after an update and rollback failed → red P6 | each update | per update | — | check daily 06:30 |
| An app breaks / pool lost | App test restore | `mrb-recover.sh rehearse` | — | failed → amber A2 | one app a night, oldest first | every app within 30 days | 60 days | nightly 04:40 |
| A disk dies | Mirrored disks | raid1 profile, disks present | daily facts 04:55 | missing / not mirrored → red P2 | Disk check (scrub, set in MOS) | per MOS schedule (weekly, Wed 04:00 here) | 2× interval; no schedule = "Not set up" | MOS |
| A disk dies | Disk health | SMART, error counters | daily | errors → red P3; wear → amber A8 | — | — | — | 04:55 |
| A whole pool is lost | Local backup | restic, `destinations.local` | `last_ok` | failed → amber A4; > 36 h and nothing else fresh → red P4 | Settings test restore, App test restore, Spot check | see rows | — | nightly 03:30 |
| A whole pool is lost | Backup integrity check | `restic check` | weekly | failed → red P5 | — | weekly (Sunday) | — | Sunday |
| A whole pool is lost | New pool test | `rehearse-pool` | — | failed → amber A2 | monthly | 31 d | 62 d | 1st, 03:30 |
| A whole pool is lost | Rebuild plan | `mrb-rebuild.sh plan` | read-only | — | — | daily | — | 04:58 |
| A whole pool is lost | Spot check (old restore test) | `restore_verify` | — | failed → amber A2 | monthly | 31 d | 62 d | 1st, 06:00 |
| The boot flash dies | Spare flash | `second_flash`, sync | daily sync | failed or > 48 h → amber A5 | Spare flash comparison | weekly | 14 d | sync 05:15, compare Fri 03:20 |
| The boot flash dies | Spare flash boot test | `mrb-boot-test.sh boot` | — | failed → amber A2 | **you start the first one**, then weekly | weekly after the first | 14 d (never before the first) | Sat 05:30, retries 08:30–17:30 |
| NAS settings are lost | Settings test restore | `rehearse --repo local` | — | failed → amber A2 | nightly | 1 d | 7 d | 04:20 |
| Everything is lost | Off-site copy | `destinations.cloud` | `last_ok` | one miss → note N4; > 36 h → amber A3 | Off-site test restore | weekly | 14 d | nightly 03:30, test Fri 04:50 |
| Everything is lost | Off-site flash copy | `flash_bundle` | weekly | > 10 d → amber A6 | Flash copy check | monthly | 62 d | Sun 05:45, check 3rd 07:00 |
| Everything is lost | Password kept elsewhere | `mrb-kit.sh verify` | — | failed → amber A1 | **you, when you choose** | suggested yearly | never a note: from 12 months the tile shows a grey "Suggested: check once a year" | — |
| (comfort) | Heat and power | `cpu` | applied at start | not applied → note | — | — | — | at start |
| (comfort) | Update check | `updates.last_run` | daily | not run for 3 days while on → note | — | — | — | 06:30 |

### The confidence bar (secondary, shaped like progress)

- Placed **under** the banner (and in the Test column of the path). It is never inside the banner.
- One segment per test that is switched on and not hidden (9 on this NAS; the weekly boot test is not in use, so it has no segment). The segment styles are: filled seal colour = passed within cadence; filled neutral = passed a while ago; half-filled = partly (apps 8 of 9); striped = waiting; dashed outline = not yet; amber with a triangle = failed (that also shows in the headline).
- Words: **"Tested: 3 of 9 ways back · newest today 07:00 · 1 waiting, 4 not yet"**. "of" is a count, never a grade. There is no percentage and no "score".
- On this NAS today: passed = new pool test (19 Dec), spare flash comparison (today 07:00) and spot check (19 Dec). Partly = app test restores (8 of 9; gluetun can't be tested). Waiting = settings test (library copy). Not yet = off-site test (Fri 25 Dec), disk check (Wed 23 Dec), flash copy check (3 Jan) and password check (when you choose).

### "Don't show this"

- Every safeguard that is **Not set up** shows an invitation ("Set up a spare boot flash: it starts the NAS if the main stick dies") with two buttons: **Set up** and **Don't show this**.
- Hidden safeguards are left out of tiles, sheets, the confidence bar and the headline. They are listed in Settings › Hidden safeguards with "Show again". This needs a new setting `ui.hidden_safeguards: []`.
- A safeguard that **is** set up cannot be hidden. To stop it, switch it off (the setting carries the warning).

### The dashboard widget (same rules)

- Line 1: icon + short headline: "Protected" / "Protected · 1 note" / "Needs attention" / "Problem" / "Getting started".
- Line 2: the first reason, in the same sentence as the banner, or "Last backup 03:30 · both places" when all is fine.
- Line 3 (only when > 0): "↑ 2 app updates ready".
- Line 4 (small, grey): "Tested 3 of 9 · next backup 03:30".
- Under the lines: a **mini strip**, the same tiles at 16 px with their badges and the not-in-use ones greyed, so the widget and Home look alike.
- The per-place dots are removed: they were one more status vocabulary. Clicking the widget opens Home (it does this today, without a reload).

---

## (e) Protect → Test → Recover on Home

**Updated after the owner's input.** Both Home options are built around the status strip. They differ only in **how the strip and the Protect → Test → Recover path are arranged**:

| | **Home A: strip, then path** (recommended) | **Home B: the strip *is* the path** |
|---|---|---|
| Top | Summary line + **flat strip of 11 tiles** (4 per row on a phone, one row on a computer) | Summary line + strip **split into three labelled bands**: **Protect** (updates, undo points, local, off-site, disks, spare flash, flash copy, heat) → **Test** (test restores, boot test, password check) → **Recover** (6 small "way back" symbols, one per risk, each marked ready / not set up) |
| Next | **Updates ready** card (one-tap Update) | **Updates ready** card |
| Then | A small **diagram**: three connected circles Protect → Test → Recover, each showing a count ("8 copies", "3 of 9 tested", "6 ways back"); tap a circle to open its detail list | "If something breaks": the 6 risks as short rows, each with symbols (risk → way back) |
| Reads as | "Here is everything at a glance; the story is below if I want it." | "Everything at a glance, already sorted into the story." |
| Phone | Strip of 3 rows × 4 tiles, then cards | Three bands stacked, each a row of tiles with an arrow down between them |

**Recommendation: A.** The flat strip keeps every tile in one fixed place and is the fastest to scan. B is more explanatory but longer on a phone, and it splits the strip into groups the owner has to learn.

The text below describes the path content, which both options share.

The visual follows one sentence the owner can repeat: **"This is what is protected, this is how we know it works, this is what happens if it breaks."**

Home A (recommended) shows it as **three columns with arrows** on a computer and **three stacked steps with a line between them** on a phone:

1. **Protect** (`mdi-shield-check-outline`): the copies that exist, newest first, each with a "Working" chip. *Undo points: 15 folders, newest 04:05 · Local copy: HDD_raid1, 03:30 · Off-site copy: OneDrive, 03:33 · Spare boot flash: synced 07:00 · Off-site flash copy: Sunday 05:47.*
2. **Test** (`mdi-check-decagram-outline`): the confidence bar, then the 10 tests each with its seal state. Grey "not yet" items name the date of their first run so they read as "planned", not "missing".
3. **Recover** (`mdi-lifebuoy`): one line per risk saying what *would* happen, in the future tense, plus "Open the recovery guide". *An app breaks → put it back from an undo point in seconds. A disk dies → the NAS keeps running on its mirror; swap the disk. The boot flash dies → choose the spare in the boot menu. Everything is lost → follow the guide in your OneDrive folder; you will need your password.*

The six **risks** ("An app breaks", "A disk dies", "A whole pool is lost", "The boot flash dies", "NAS settings are lost", "Everything is lost") are no longer the headline tiles; the feature strip is. They appear in the **Recover** part (Home A: inside the Recover circle's list; Home B: the Recover band and the "If something breaks" rows). Each opens a **Risk sheet**: the safeguards for that risk as rows with the three facets, plus **Test now**, **Set up** or **Don't show this**.

---

## (f) The app page and the update flow

Guideline: list-detail. On the phone the list and the app page are two full screens. On a computer the list is 360 px on the left and the app page fills the right.

### Apps list

- Header: **"Apps"** · "Checked today 06:30 · **2 updates ready**" · [Check now] · ⋮ (All updates history · Test-restore the next app).
- Filter chips: **All (11)** · **Updates (2)** · **Needs a look (0)**.
- Sort: updating → needs a look → update ready → the rest A–Z.
- **Row** (2 lines, at least 64 px tall, the whole row is the tap target):
  - Line 1: app initial tile · **name** · version (small) · update-state chip on the right.
  - Line 2: three small facts, each an icon **with words**: `mdi-history` "Undo 04:05" · `mdi-cloud-check-outline` "Backed up 03:30" · `mdi-check-decagram` "Tested 19 Dec" (or a dashed seal "Not tested yet", or `mdi-cancel` "Can't be tested").
  - When an update is ready: an **[Update]** button on the row itself.
- **Update states** (chip; icon + shape + words):

| State | mdi | Shape | Colour | Chip text |
|---|---|---|---|---|
| Update ready | `mdi-arrow-up-circle` | filled circle, up arrow | primary blue | "Update ready" |
| Up to date | `mdi-check` | plain check, no fill | neutral | "Up to date" |
| Updating | `mdi-sync` | arrows | running purple | "Updating · 2 of 4" |
| Updated (last 24 h) | `mdi-arrow-up-circle-outline` | outline circle | success | "Updated 18:09" |
| Put back by itself | `mdi-undo-variant` | curved arrow | teal `#00796b` / `#4fc3b5` | "Put back · 1.4.9 didn't start" |
| Not running after update | `mdi-alert-octagon` | octagon | error | "Not running" |
| Updates itself | `mdi-lightning-bolt` (small, after the state) | bolt | neutral | "Auto" |
| Stays on this version | `mdi-pin-outline` | pin | neutral | "Pinned" |
| Built on this NAS | `mdi-hammer-wrench` | tools | neutral | "Built here" |
| Couldn't check | `mdi-help-circle-outline` | hollow circle, ? | neutral | "Couldn't check" |
| Can't update here | `mdi-lock-outline` | lock | neutral | "Update in MOS" |

### App page (example: holyarrs)

Sections, top to bottom. Each is a card with an icon and a plain title.

1. **Header:** H tile · **holyarrs** · "Running · version 1.4.8" · state chip. On a phone, a back arrow.
2. **Update** (`mdi-arrow-up-circle`):
   - "A new version is ready (found today 06:30)." [**Update now**] · "What changed ↗"
   - Safety line (always visible): *"An undo point is saved first. If holyarrs doesn't start properly, it is put back by itself."*
   - "When a new version comes out: **Tell me** ▾" (Tell me / Update by itself / Stay on this version).
   - "Also stops for a moment: qbittorrent, prowlarr, flaresolverr" (only for gluetun-like apps).
3. **Undo points** (`mdi-history`): "8 undo points · every 6 hours · newest 04:05". The last 4 are listed (the one taken before an update is tagged "before update"). [Get files back] [Put holyarrs back to a point…] [Save one now].
4. **Backups** (`mdi-cloud-check-outline`): "In every nightly backup · Local copy 03:30 ✓ · Off-site copy 03:33 ✓". "During the backup: paused for about a second ▾". [Restore from a backup…] [Put the whole app back from a backup…] (`recover_app`, which has no button today).
5. **Test restore** (`mdi-check-decagram-outline`): "Not tested yet. holyarrs is in the nightly line (one app a night), so expect it within 2 nights." [Test now]. Grey, calm.
6. **History** (`mdi-timeline-clock-outline`): updates, put-backs, test restores, file restores and manual undo points. Each has an icon, a time and plain words; "Show steps" opens the log.
7. **Advanced** (folded): data folders and their undo-point readiness, compose file / MOS template, undo-point schedule (every, keep), old copy kept from 16 Dec [Remove], Delete all undo points (typed DELETE).

### One-tap update (the primary daily task)

1. **Tap Update** (on the Home strip, the Apps row or the app page). The update **starts at once** when the app stops no other app. It asks first only when (a) other apps will be stopped too (gluetun → 3 apps behind the VPN) or (b) the app is set to "Stay on this version". *Reason:* the owner asked for one tap, and the update can always be undone. One minute of downtime is a fair price for a mis-tap.
2. **While updating**, the row and the page show a 4-step progress strip:
   ① **Downloading** (MB of MB bar) → ② **Saving an undo point** → ③ **Restarting** → ④ **Checking it works** (waits until healthy).
   Footnote: "Nothing has changed yet" during step 1. "Show steps" opens the live log (today's runlog). The Home banner gets a purple strip "Updating holyarrs · step 3 of 4".
3. **Result:**
   - OK: green toast and row "Updated to 1.4.9 · [Undo]". The Undo stays available on the app page for the two newest updates.
   - Did not start, put back by itself: teal row "1.4.9 didn't start, so holyarrs was put back to 1.4.8. It won't try 1.4.9 again." Home shows a blue note (N1).
   - Put-back failed: red "holyarrs is not running", with a Problem headline (P6) and a [See what to do] button.
4. **Undo this update** (from History or the result toast) opens one dialog:
   - (●) **Everything (recommended):** "Old version, and holyarrs's data as it was at 18:09 yesterday. Anything it saved since then is set aside (kept as a hidden copy you can remove later)."
   - ( ) **Old version only:** "Keep today's data."
   - Button [Undo update]. **Recommendation:** stop asking people to type ROLLBACK for this, because it can be undone and the old data is kept. Keep typed words only for actions that destroy something: erasing a USB stick (type its serial), deleting undo points (DELETE), putting files over live files (RESTORE). The page still sends `confirm: ROLLBACK` to the engine.
5. **Update all** (Apps header, when 2 or more are ready): "Update 2 apps, one at a time". It confirms once and lists any apps that also stop. *(Needs a small engine change, see k.)*

---

## (g) Recovery

### On a computer: "If the worst happens" (Restore › If the worst happens)

A guided flow with a step list on the left and the current step on the right:

**Step 0: What happened?** Five big choices, each an icon and a plain sentence:
- One app is broken → opens "Put an app back".
- A disk died, the NAS still works → disk swap steps (from the rebuild plan and the MOS pool page).
- A whole pool is gone → the rebuild steps.
- The NAS won't start → boot flash steps.
- Everything is gone (fire, theft, flood) → the full rebuild.

**Example: "Everything is gone"**

| Step | What the page shows | Built from | Tested? (badge) |
|---|---|---|---|
| 1 Get the hardware | "You need 2 disks of at least 1 TB for **NVME_raid1** and 2 of at least 8 TB for **HDD_raid1**, plus a USB stick of 16 GB." Models and serials are shown as a reminder. | `rebuild.plan`, `layout.json` | Rebuild plan worked out today 07:08 |
| 2 Make a boot stick | Two paths: "Use your spare stick (it was in sync at 07:00)" **or** "Build one from the off-site flash copy (Sunday 05:47, 726 MB)". | flash sync, bundle | Comparison passed today 07:00 · copy check not tested yet |
| 3 Check your password | The field from today's Status card. "It is checked, then forgotten." | `verify_kit` | Not checked yet |
| 4 Make the pools in MOS | The exact names and RAID level. "MOS does this step; we can't do it for you, because it erases disks." | `layout.json` | New pool test passed 19 Dec |
| 5 Turn on "Restore on start" and restart | What it does: waits for the pools, restores apps and data from the off-site copy, starts them. Time estimate: "about 24 GB to download at your connection speed". | `auto_restore` | Off-site test restore not tested yet |
| 6 Check your apps | A checklist of the 11 apps with "Open" links once they are back | containers | App test restores 8 of 9 |

Each step has a **Tested** badge that uses the same seal icons, which is how the Test column meets the Recover column. Footer: "This guide is also kept off the NAS: **OneDrive › MOS-NAS-Backups › RESTORE-GUIDE.md**" [Download a copy] [Print].

### On a phone: the emergency list (shown first on Restore at phone width)

**"If something has gone wrong, do these first"**

1. **Don't wipe or reformat anything.** Your backups are on HDD_raid1 and in OneDrive.
2. **One app is broken?** Apps › the app › Undo points › Put back. It takes seconds.
3. **A disk is missing?** The NAS keeps working on the other disk. Order a disk of at least the same size, then follow the steps on a computer.
4. **The NAS won't start?** Restart it and choose the spare stick (*MOS_BACKUP*) in the boot menu.
5. **Everything is gone?** You need your backup password (password manager) and the guide in OneDrive › MOS-NAS-Backups.
6. **Big recovery?** Use a computer: Restore › If the worst happens.

*Important:* if the NAS is down, this page does not load. So the list ends with "Keep a copy off the NAS: [Download this list]". The restore guide (`publish.enabled`) is already written to the off-site place.

---

## (h) Copy deck

### Writing rules applied (GOV.UK style)

1. **Important words first.** "Off-site copy: late", not "There is a delay with the off-site copy".
2. **Use the user's own words.** "boot flash", "app", "disk", "update", "undo", "test". Not "container", "repository", "rehearsal", "snapshot".
3. **The technical term comes after the plain label**, in small grey text: "Undo points · *snapshots*".
4. **One idea per sentence, 20 words or fewer.** Aim for roughly a 12-year-old's reading level.
5. **Say what happens, not how it works.** "Starts the NAS from the spare stick, checks it, and switches back" rather than "sets BootNext".
6. **Never alarm for "not tested yet".** Use a date ("first test Fri 25 Dec"), not a deficit ("not proven").
7. **Buttons are verbs plus a noun:** "Update now", "Test now", "Put back", "Get files back". There is no "OK".
8. **Times are local and relative to today:** "today 03:30", "yesterday 18:09", "Fri 25 Dec". Never ISO.
9. **Problem sentences say what is still safe:** "…Your local backup is fine."
10. **Sentence case**, no exclamation marks, no "please".

### Features and settings

| Plain label | What it does (1 sentence) | If I turn it on (1 sentence) | Technical name (secondary) |
|---|---|---|---|
| **Back up every night** | Copies your apps' data and the NAS settings to your backup places. | It runs every night at the time you choose (now 03:30). | `enabled`, `schedule.backup` |
| Local copy | A fast copy on another disk in this NAS. | You can restore in minutes; pick a different disk from your apps. | destination `local` (restic repository) |
| Off-site copy | A copy kept away from home, locked with your password. | You are covered against fire or theft; it uploads every night. | destination `cloud` via rclone |
| How long to keep old backups | How many daily, weekly and monthly backups to keep. | More kept means you can go further back, but it uses more space. | `retention` |
| Upload speed limit | Caps how fast the off-site copy uploads. | Your internet stays usable while it uploads. | `bandwidth_limit` |
| What is included | Chooses which folders are backed up and which are left out. | Anything you leave out is not protected, so you note why. | `sources`, `excludes` |
| Stop this app while copying | Stops or pauses an app while its data is copied. | Databases are copied whole, not half-written. | `stop_containers`, `container_modes` |
| Keep apps running during the backup | Copies from an undo point instead of stopping apps. | Apps pause for about a second instead of minutes. | `snapshots.backup_source` |
| Backup password | Locks your backups so only you can open them. | Without it nobody, including you, can open the backups. | restic repository password |
| **Look for new versions every day** | Checks every app for a newer version each morning. | You are told about new versions, and "update by itself" apps are updated. | `updates.enabled`, `schedule.updates` |
| When a new version comes out (per app) | Chooses what happens when a new version appears. | "Tell me" waits for you; "Update by itself" does it each morning; "Stay" never updates. | `updates.containers.<app>.mode` |
| **Put an app back by itself if an update fails** | Undoes an automatic update when the app does not start properly. | The old version and its data come back, and that version is not tried again. | `updates.auto_rollback` |
| Save undo points by themselves | Takes a quick undo point of each app's data every few hours. | You can undo a mistake from a few hours ago in seconds. | `snapshots.enabled`, policies |
| How often (undo points, per app) | Chooses how often undo points are taken and how many are kept. | More often means smaller losses, at the cost of a little more disk space. | `every_hours`, `keep` |
| Give new apps undo points by themselves | Sets up undo points for a new app within the hour. | The new app restarts once while its folder is prepared. | `auto_convert_new_apps` (subvolume) |
| Pause undo points when a disk is this full | Stops new undo points when free space runs low. | Your disk never fills up with undo points. | `min_free_percent` |
| **Spare boot flash** | A second USB stick inside the NAS, kept the same as the main one. | If the main stick dies, the NAS can start from the spare. | `second_flash`, `flash_sync` |
| Weekly comparison | Checks every file on the spare stick against the main one. | You find out early if the spare would not work. | `flash_compare` |
| Weekly boot test | Starts the NAS from the spare once a week, checks it, then switches back. | The NAS is away for about 10 minutes on Saturday morning; you start the first one yourself. | `boot_test`, BootNext |
| Off-site flash copy | Stores a locked copy of the boot flash with your off-site backups. | You can build a new boot stick even if the NAS is gone. | `flash_bundle` |
| Restore guide | Keeps simple rebuild steps next to your off-site backups. | You can follow them even when the NAS is gone. | `publish` |
| **Settings test restore** | Each night, restores the NAS settings to a spare folder and compares every file. | A broken backup of the NAS itself shows up the next morning. | rehearsal `local` |
| Off-site test restore | Each week, does the same from the off-site copy. | You know the off-site copy really works; it downloads about 1 GB. | rehearsal `cloud` |
| App test restore | Each night, restores one app to a spare folder and starts a copy of it with no network. | Every app is proven to come back within a couple of weeks. | `rehearse` apps |
| New pool test | Each month, builds a pretend new pool, restores small apps into it and removes a "disk". | You know a blank pool can be rebuilt from your backups. | `rehearse-pool` |
| Flash copy check | Each month, downloads the off-site flash copy and checks it against the real one. | You know a new boot stick could be built from it. | `bundle_check` |
| Password check | You type the password from your password manager and it is tried on the backups. | You know you could open the backups without this NAS. It is never stored. | `verify_kit` |
| Spot check | Restores a few random files and compares them. | A small extra check; the test restores above cover more. | `restore_verify` |
| Wait for these jobs | Tests and boot tests wait while these jobs run. | Your library copy and media mover are never slowed down. | `defer_while` |
| Disk check | Reads every block on a pool to find hidden damage. | Set in MOS; we show when it last ran. | btrfs scrub |
| **Heat and power** | Limits how fast the CPU may boost. | The NAS runs cooler; very short jobs may be a little slower. | `cpu.boost`, `max_mhz`, `energy` (amd-pstate-epp) |
| Tell me when something goes wrong | Sends a MOS notification for problems and failed tests. | You hear about problems without opening this page. | `alerts.notify` |
| Tell me about new app versions | Sends a MOS notification once for each new version. | You hear about updates on your phone. | `updates.notify` |
| Warn me when the newest backup is older than | How late a backup may be before it counts as a problem. | A shorter time warns sooner. | `stale_hours` |
| Weekly clean-up and check | Removes old backups and checks part of the data once a week. | Keeps the backups tidy and catches damage early. | `forget/prune`, `restic check --read-data-subset` |
| Restore on start | After a rebuild, puts apps and data back by itself when the NAS starts. | Used only during recovery; switched off again afterwards. | `auto_restore`, `RESTORE_ON_BOOT` |
| Backup program | The program that makes the backups. | "Update" downloads the official version and checks it. | restic binary |
| Save or load settings | Saves your choices to a file without passwords. | Loading only fills in the page until you press Save. | export/import |

### Status words (exact strings)

Headline: "Everything is protected" · "Needs attention: …" · "Problem: …" · "Getting started: …" · "Not set up yet: …" · "Can't read the status right now".
Working: "Working · last run 03:30" · "Running now" · "Waiting for the library copy to finish" · "First run tonight 03:30" · "Late: last success 2 days ago" · "Failed last night".
Tested: "Tested 9 h ago · every night" · "Tested 12 days ago · weekly · next Fri" · "Not tested yet · first test Fri 25 Dec" · "8 of 9 apps tested" · "Can't be tested: needs VPN rights" · "You test this · suggested once a year" · "Check due · weekly, last passed 3 weeks ago" · "Test failed 19 Dec · 2 files differ".

### Glossary (jargon → plain words)

| Jargon | Plain words used in the UI |
|---|---|
| Snapshot (btrfs) | **Undo point**: an instant copy on the same disks |
| Restic snapshot / restore point | **Backup** (from a date): "Backup from today 03:30" |
| Repository | **Backup place** |
| Destination | Backup place |
| rclone remote | Off-site connection (for example "OneDrive") |
| Subvolume | "Ready for undo points" (shown only in Advanced) |
| Convert to subvolume | **Set up undo points** (the app restarts once) |
| Rehearsal | **Test restore** |
| Readiness | **What could go wrong** |
| Proven | **Tested** |
| Stale / overdue | "Tested a while ago" (calm) or "Check due" (note) |
| Scrub | **Disk check** |
| SMART | Disk health |
| RAID1 / mirrored pool | **Mirrored disks**: two disks hold the same data |
| Degraded | Missing a disk |
| Boot flash | **Boot flash** (the USB stick MOS starts from) |
| Second flash / spare | **Spare boot flash** |
| Flash bundle | **Off-site flash copy** |
| BootNext | (not shown) "starts once from the spare" |
| Kit / verify_kit | **Password check** |
| Container | **App** |
| Image / digest | **Version** |
| Compose stack | (Advanced only) "set up from a compose file" |
| Roll back | **Put back** (whole app) / **Undo update** |
| Prune / forget | Clean-up of old backups |
| Lock (restic) | "Unlock" (Advanced) |
| EPP / boost | Energy preference / boost (Heat and power) |

---

## (i) Icon set (mdi names)

| Meaning | mdi | Where |
|---|---|---|
| Home / Apps / Restore / Settings | `mdi-home-outline` · `mdi-apps` · `mdi-backup-restore` · `mdi-tune-variant` | Navigation |
| Protected / attention / problem / getting started / not set up | `mdi-shield-check` · `mdi-shield-alert` · `mdi-shield-off` · `mdi-shield-outline` · `mdi-shield-plus-outline` | Banner, widget |
| Working / problem / attention / note | `mdi-check-circle` · `mdi-alert-octagon` · `mdi-alert` · `mdi-information-slab-box` | Facets |
| Tested / tested a while ago / not tested yet / partly | `mdi-check-decagram` · `mdi-check-decagram-outline` · `mdi-decagram-outline` (dashed) · `mdi-progress-check` | Tested facet |
| Waiting / running / first run later | `mdi-pause-circle-outline` · `mdi-sync` · `mdi-clock-outline` | Working and tested |
| Can't be tested / tested by you / check due | `mdi-cancel` · `mdi-account-check-outline` · `mdi-calendar-alert` | Tested |
| Set up / hidden / not available | `mdi-plus-circle-outline` · `mdi-eye-off-outline` · `mdi-minus-circle-outline` | Set up facet |
| Risk: an app breaks | `mdi-application-brackets-outline` | Tiles |
| Risk: a disk dies | `mdi-harddisk` | Tiles |
| Risk: a whole pool is lost | `mdi-database-off-outline` | Tiles |
| Risk: the boot flash dies | `mdi-usb-flash-drive-outline` | Tiles |
| Risk: NAS settings are lost | `mdi-cog-off-outline` | Tiles |
| Risk: everything is lost | `mdi-home-lightning-bolt-outline` | Tiles |
| Undo points | `mdi-history` | Apps, app page |
| Local copy / Off-site copy | `mdi-database-check-outline` · `mdi-cloud-check-outline` | Protect column, app rows |
| Update ready / updating / put back / pinned / auto / built here | `mdi-arrow-up-circle` · `mdi-sync` · `mdi-undo-variant` · `mdi-pin-outline` · `mdi-lightning-bolt` · `mdi-hammer-wrench` | Apps |
| Protect / Test / Recover | `mdi-shield-check-outline` · `mdi-check-decagram-outline` · `mdi-lifebuoy` | Home path |
| Password | `mdi-key-outline` | Settings, recovery |
| Heat and power | `mdi-thermometer` | Settings |
| Notifications | `mdi-bell-outline` | Settings |
| Files / folder | `mdi-file-outline` · `mdi-folder-outline` | Restore |
| History | `mdi-timeline-clock-outline` | App page |

The mockups draw simplified versions of these as inline SVG, because there is no network access. The real page uses Vuetify's mdi font as today.

---

## (j) Accessibility and responsive rules

- **Colour is never alone.** Every state has an icon *shape* and a *word*. Checked in greyscale: the mockup gallery has a "greyscale" switch.
- **Contrast:** text ≥ 4.5:1 and icons ≥ 3:1 against their tint, in light and dark. State colours have separate dark-mode values (section d). Amber text uses `#8a5300` on a light tint, because `#b26a00` is only used for icons.
- **Touch targets** ≥ 44 × 44 px (the whole list row is a target, and icon buttons are 44 px).
- **Width:** readable at **360 px with 16 px gutters**, with no sideways scroll except inside code or log blocks. Long paths wrap (`overflow-wrap: anywhere`).
- **Breakpoints** (plugin width, not window): < 600 phone (one column, bottom bar, full-screen object pages, dialogs become full-screen sheets) · 600–959 tablet (top tabs, two-column tiles) · ≥ 960 desktop (list-detail in Apps, 3-column path, 6 tiles in one row).
- **Headings:** one `h1` (page), `h2` per card. The banner is `role="status"` with `aria-live="polite"`. Problem banners use `role="alert"` only when the level changes while the page is open.
- **Progress:** the update stepper uses `aria-valuenow` and plain text "Step 2 of 4: saving an undo point".
- **Motion:** the spinning sync icon and the progress stripes stop under `prefers-reduced-motion`.
- **Focus:** a visible 2 px focus ring in the primary colour; the tab order follows the reading order; a "Skip to content" link.
- **Language:** each state chip has a full-sentence `aria-label` ("Off-site copy: working, last run today 03:30").
- **Dark mode:** follows MOS / Vuetify's theme. The mockups follow `prefers-color-scheme` and have a switch.
- **Typed confirmations** stay only for destructive actions (section f).

---

## (k) Phased plan (small releases, tests stay meaningful)

Each phase can be shipped by itself. The existing `data-test` names stay unless a phase says otherwise.

| Phase | What ships | Code | Tests |
|---|---|---|---|
| **1. Status model** (fixes the owner's complaint first) | New pure module `lib/health.js`: safeguards with `setup / working / tested` facets, `headline(status)` and `confidence(status)`. `readiness()` and `summarize()` become thin adapters over it. The widget and the current Status hero use `headline()`. | `lib/health.js`, `status.js`, `Widget.vue`, `Status.vue` hero only | New `health.spec.js` with **one test per row of the decision table** (P1–S0) and per edge case. These readiness/status tests change meaning and must be rewritten, not deleted: "turns amber when the nightly rehearsal is overdue", "the off-site rehearsal … twelve days is overdue", "the old restore test only turns amber when it is overdue", "a monthly new-pool rehearsal … overdue", "turns amber when only the cloud copy failed", snapshot health "amber when stale", scrubInfo "warns when none is scheduled". |
| **2. Shell** | 4 places (Home / Apps / Restore / Settings), bottom bar on a phone and top tabs on a computer. Old pages are mounted in the new places: Home = Status (unchanged below the hero), Apps = Updates page, Settings = Setup + Snapshots options. Hash routes. | `Plugin.vue`, small router | "has Status, Restore, Snapshots, Updates and Setup tabs" becomes "has Home, Apps, Restore and Settings; old names redirect". |
| **3. Apps list + app page** | Rows with update state first, one-tap update with live steps, Undo update dialog without typing, the per-app aggregate (undo points from the snap list, backup facts, test restore from `rehearse-apps.json`). | `Apps.vue`, `AppPage.vue`, `lib/apps.js` (join containers ↔ folders ↔ policies ↔ rehearsals) | Move the `updates.spec.js` tests to the new components (same actions and payloads). Add join tests for odd folders (`compose_*`, `media-mover`, `tailscale`). |
| **4. Home** | Banner, updates strip, risk tiles + Risk sheets, Protect → Test → Recover path, confidence bar. | `Home.vue`, `RiskSheet.vue` | Snapshot tests from fixtures: "calm, not tested yet" shows no amber anywhere. |
| **5. Restore hub** | Get files back (undo points + backups in one list), Put an app back (`recover_plan` / `recover_app`), Last restore. | `Restore.vue` merged with the Snapshots restore dialog | Keep the RESTORE/ROLLBACK tests, and add `recover_app`. |
| **6. Settings by object** | Groups and Advanced folds, schedules next to their features, Hidden safeguards, Notifications merged. | `Settings.vue` reusing the panels | The `setup.spec.js` payload test stays (same settings shape). The SchedulePanel test moves. |
| **7. Recovery guide + emergency list + object pages** | Backup place page, Disks page, Boot flash page, guided recovery, emergency list, download/print. | new pages | Render tests from fixtures. |

**Engine or helper changes needed** (small; listed so the owner can decide):
1. `ui.hidden_safeguards` (settings, pass-through).
2. An action to test-restore **one named app**: `rehearse_app {container}` (the script already takes a name).
3. History entries need a `by: job|you` field, so the UI can say "put back by itself".
4. Optional: `update_run {containers:[…]}` for "Update all, one at a time" (or a client-side queue).
5. Optional: `rehearsal.local.waiting_since` (otherwise "waited 9 days" is worked out from the last pass).

**Risks**
- **Federated module inside MOS:** a bottom bar or full-screen sheets may clash with the MOS layout on a phone. Test this early in phase 2, and fall back to top tabs.
- **Joining app ↔ folder** is not one-to-one (compose folders, stacks, apps with no data). The "Other protected folders" group makes sure nothing disappears.
- **Changed status meaning:** the owner gets fewer warnings. This is intended, but every downgrade is listed in the decision table and covered by a test, so no real fault is silenced.
- **Scope:** phase 1 alone fixes the most important complaint. Phases 3 and 4 give the biggest everyday win.

---

## (l) Open questions for the owner

**Decided by the owner (20 Dec 2026):**
- **Home A** is the Home layout (the system map is an extra view, shown by default on a computer).
- **Headline wording:** the honest form. The banner stays green and says "Everything is protected", and the not-yet-run tests are counted in the same banner in a calm neutral line ("5 tests not run yet · 1 waiting"). This is what phase 1 ships (`lib/health.js`, `headline().testsNote`).
- **One-tap update** starts at once; it asks only when other apps will stop too.
- **A failed test is amber** ("Needs attention"), never red.
- Not yet decided: whether an amber item can be dismissed (phase 1 does not offer dismissal), and the other items below.

**Phase 1 (status model) status:** shipped in `lib/health.js` for rows P1 to P5, A1 to A9, N2 to N4, G, S0, S1 and the "can't read" state. Not yet possible because `status.json` has no data for them: P6 and N1 (an update that failed or was put back by itself) and N5 (MOS's own auto-update); they arrive with the Apps phase.

1. **Home A or Home B?** Both lead with the status strip. A is a flat strip with the path below it (recommended); B sorts the strip into Protect / Test / Recover bands. Open `mockups/home.html` to see both side by side.
1b. **Which features get a tile?** The proposal has 11 (section d). Should "Heat and power" have one, given that it is comfort rather than protection? Should the boot test be its own tile or a mark on "Spare boot flash"?
2. **Calm headline wording:** plain "Everything is protected" with a separate test bar (recommended), or "Protected. 6 tests haven't run yet"? (Home A has both as states.)
3. **One-tap update:** start at once, and ask only when other apps stop too (recommended), or always ask once?
4. **Failed test colour:** amber "Needs attention" (recommended), or red "Problem"?
5. **Desktop navigation:** top tabs (recommended, because MOS already has a left sidebar), or a left rail as in the brief?
6. **Typing ROLLBACK:** drop it for "Undo update" and "Put app back", because both keep the old data (recommended)?
7. **Spot check (old restore test):** keep it as an Advanced test, or retire it now that the test restores cover more?
8. **Can a "Needs attention" be dismissed?** For example "I know the boot test fails because of my BIOS". Proposal: "Dismiss until the next result" turns it into a note. Red cannot be dismissed.
9. **Page title:** "Backup & recovery"? (The plugin id does not change.)
10. **"Update all" button:** wanted?

---

## (m) System map Home option

Mockup: `mockups/home-map.html`. It has a **Map | Tiles** switch and three states: Today, Backing up now, and Problem (a disk missing plus the off-site copy failing). Toolbar buttons open the pop-ups on the spare flash, the cloud line and an app group. The generator is `mockups-src/pages/map.py`.

### What it is

A **picture of this NAS**. A front view of a small 4-bay desktop NAS shows its two USB boot flashes plugged into the front ports. The two HDDs sit in bays 3 and 4, joined by a mirror bracket. A cut-away "inside" panel shows the two NVMe cards, also joined by a mirror symbol. A cloud shape stands for OneDrive, with three objects inside it. A cluster of app groups sits on the left. Arrowed lines run between the real objects. Every object and every line carries the agreed status symbols (icon + shape + colour + short word, never colour alone).

### Layout by plugin width

| Width | Layout |
|---|---|
| **≥ 1000 px** (desktop, 1:1 at 1280) | One SVG drawing, `viewBox 0 0 1200 570`. Apps cluster on the left (x 20–262), NAS front view and inside panel in the centre (x 330–806), cloud on the right (x 870–1190). It never scales below 0.77, so text stays at 8.5 px or more. *I moved the switch from the brief's ~900 px to 1000 px: at 900 the drawing would shrink to 0.68 and the 11 px labels would fall to about 7.5 px.* |
| **520–999 px** (tablet) | Two zones. **Zone A, the NAS:** the front view and the inside panel side by side, with the cloud underneath across both columns (picture on the left, its chips on the right). **Zone B, the apps:** the app groups below, in two columns. |
| **< 520 px** (phone) | One column of the same drawings: NAS front view → inside (fast pool) → cloud → apps. |

On tablet and phone the drawings are **crops of the same SVG** (the same function draws them), shown small and **without their text**. The words and the tap targets move into chips under each picture (at least 44 px tall). The lines become short vertical "flow" rows with the same line styles (solid, moving, broken). So nothing is cut off, there is no sideways scroll, and no tiny text.

### Object → picture

| Real object (data) | Picture | Status shown |
|---|---|---|
| NAS (`hostname`, MOS) | Chassis front with a top strip ("This NAS · MOS") and a power LED. The LED colour and the summary line carry the level | — |
| Drive bays (`layout.json`) | 4 bays. **Bays 3–4: HDD caddies** (grille, LED, "8 TB"), each with a badge. **Bays 1–2: dashed and empty.** A row of activity LEDs, one per bay (green in use, grey empty, red missing) | Badge per disk |
| HDD_raid1 | A mirror bracket under bays 3–4 with the mirror symbol, then "HDD_raid1 · mirrored · 8 TB" with the pool badge | Pool badge |
| Local backup (`destinations.local`) | A chip under HDD_raid1: "Local backup · 03:30" | Working tick + partly-tested ring |
| Boot flash MOS (`flash.boot`) | A small stick plugged into the upper front USB port | Working badge on the stick |
| Spare MOS_BACKUP (`flash.sync/compare`) | A paler stick in the lower port, with a two-way "sync" arrow to the main stick | Working badge + tested seal. **With no spare:** a dashed empty port and a dashed stick outline, "Spare · not set up", with no status |
| Weekly boot test (`boot_test.enabled=false`) | Dashed grey chip "Boot test · not in use" | None (greyed, left out of everything) |
| NVME_raid1 | Dashed "Inside" cut-away panel with two slim NVMe cards (chips, connector teeth, "1 TB") joined by a mirror symbol | Pool badge + one badge per card. A **missing card** is drawn as a dashed red outline with an octagon and "Missing", and the panel turns red |
| Undo points | A chip in the panel: "Undo points · newest 04:05" | Working tick |
| OneDrive (`destinations.cloud`) | A cloud shape (a rounded body with three bumps) with "OneDrive" and "Off-site · up to date" | Header badge |
| Encrypted flash copy (`flash.bundle`) | A card in the cloud, level with the main flash | Tick + dashed seal |
| Restore guide (`publish`) | A card in the cloud: "On · no status reported" | **None.** Nothing reports whether it was written, so it gets no tick |
| Off-site backups | A card in the cloud, level with the local backup | Tick (or amber "Late") + dashed seals marked "test" and "integrity" |
| Apps (12 containers) | Three group cards. **One group is open at a time**: its apps appear as round icons with their names. Closed groups show stacked app dots plus summary badges | Per group: ↑ count, backed-up tick, tested n/m. Per app: an update arrow on the icon and a test seal |

### Lines (arrowheads; status by style + icon + word)

| From → to | Meaning | Drawn as |
|---|---|---|
| Apps → NVME_raid1 | Where the apps' data **lives** (not a copy) | A dotted grey bracket and arrow, with an "app data" chip. **Never a tick** |
| NVME_raid1 → local backup | Nightly backup | Solid line going up, with a chip "Nightly · 03:30" and a tick |
| Main flash ↔ spare | Daily sync | Green two-way arrow (detail in the pop-up) |
| Main flash → encrypted flash copy | Weekly flash copy | Solid line, chip "Sun 05:47" and a tick |
| Local backup → off-site backups | Off-site copy | Solid line, chip "Off-site · 03:33" and a tick |
| Mirror pairs | Two disks hold the same data | Bracket or circle with the mirror symbol |

Line states:
- **Solid** = the last copy succeeded (the chip says when).
- **Moving purple dashes + a turning spinner in the chip** = copying now. Both are still under reduced motion.
- **Broken** (a gap with a red octagon) + a red chip "Failed · last Fri" = failed.
- **Grey dashed** = waiting ("After the backup").
- Dotted = where data lives.

### Pop-ups (plain English; each ends with one "Open …" button)

The same content appears for hover and keyboard focus on a computer (a card beside the object; a click pins it; Esc or × closes it) and for a tap on a phone or tablet (a bottom sheet). Each pop-up has: an icon and title, one sentence, the rows Set up / Working / Tested, then **Open …**.

| Element | Sentence | Open → |
|---|---|---|
| Main flash | "The USB stick MOS starts from. It holds all your settings." | Settings › Boot flash |
| Spare flash | "A second stick inside the NAS, kept the same as the main one. If the main stick dies, choose it in the boot menu." | Settings › Boot flash |
| HDD_raid1 / NVME_raid1 | "Two … disks holding the same data. One can die without losing anything." | Settings › Disks (problem: the recovery guide) |
| Local backup | "Your nightly backups, kept on HDD_raid1 … Restoring from here takes minutes." | Restore › Get files back |
| Each line (example: the cloud line) | "After the local backup, the new data is copied to OneDrive, locked with your password before it leaves the NAS." | Settings › Backups |
| Cloud objects | "Copies of your nightly backups … what you would use if everything at home were lost." | Restore › If the worst happens |
| App group / app | "6 apps: …" / "Its data lives on NVME_raid1, has undo points every 6 hours, and is in every nightly backup." | Apps / the app page |

### How it scales

- **More apps:** still one open group at a time. A closed group shows up to 5 app dots plus "+n". Any fault in a member is lifted to the group badge. Groups come from the compose project or stack, or a user-chosen group, otherwise "Other apps".
- **More than 4 bays or a third pool:** bays are drawn from `layout.json`. An extra NVMe pool gets a second inside panel, which pushes the drawing taller (the viewBox height grows; the widths stay fixed).
- **No spare flash:** a dashed empty port. **No off-site place:** the cloud is drawn grey and dashed ("Off-site · not set up") with no lines.
- **Unmirrored pool:** no bracket and a "single disk" label. If the user chose that on purpose, it is neutral.

### How it stays honest

1. Objects come from data only (`layout.json`, `readiness`, `destinations`, `features`). Nothing is drawn "for looks".
2. A tick or seal appears only where a real result exists. The restore guide shows "On" with no tick.
3. The "lives here" line is dotted and never has a tick.
4. No shield artwork, glow or "secure" wording.
5. Everything else is calm: neutral grey lines and white objects. In the Problem state the dashed red missing NVMe card, the red pool panel and the broken red cloud line are the only red on the screen.

### Accessibility

- Every object, line and app in the drawing is a focusable `<g role="button" tabindex="0">` with a full-sentence `aria-label`. Enter or Space opens the pop-up. Tab order: lines, apps, NAS, inside, cloud.
- The compact layouts use real `<button>` chips.
- **"Show the map as a list"** under the map gives the same facts as plain text, for screen readers and for anyone who prefers words.
- Hit areas are at least 44 × 40 in drawing units (a minimum of 34 px when scaled to 0.77 on desktop, where a mouse is used). On touch layouts the chips are the targets, at least 44 px.
- Colour is never alone, and the greyscale test works.

### What I checked, and how (no browser could reach this NAS)

I verified it by calculation from the coordinates in `map.py` and the CSS. An automated check found no missing icons, no pop-up without content, no nested buttons and no duplicate ids; the arrow markers are defined once in a hidden SVG that stays rendered.

**1280 (SVG width = 1280 − 2×24 page padding − 2×16 card padding = 1200 → scale 1.0)**

| Area | Checked |
|---|---|
| Columns | Apps 20–262 │ NAS 330–806 │ cloud 870–1190 (cloud stroke to 1192) are separate. viewBox height 570; the lowest object is the inside panel bottom at 560; the highest point is the top of the cloud bump at 14 |
| Bays | x 346/432/518/604, each 74 wide, ending at 678; the ports start at 694 |
| Flash sticks | MOS 714–780 × 92–156, MOS_BACKUP 706–806 × 160–218, boot-test chip 722–836 × 222–262: no overlaps. The sync arrow at x 783–793 clears the MOS badge (which ends at x 780) |
| HDD labels | Bracket and mirror circle at y 297–319; HDD label 323–341; local-backup chip 343–369 |
| Inside panel | Title (≈ x 346–596, baseline 452) clears the disk badges (top 456); the mirror circle 514–536 sits in the 510–540 gap between the cards |
| Nightly line | x 615, from 428 to 374, ends just below the local-backup chip (369). Its chip 476–604 × 388–412 sits between y 369 and 430 |
| Flash line | y 117, from 772 to 890, passes under the MOS badge (ends y 112). Its chip 784–856 × 84–106 is left of the cloud body (870) and of the first bump (904 at that height) |
| Cloud line | y 356, from 722 to 890. Its chip 740–866 × 318–342. The cloud cards start at x 894 |
| Cloud | Title "OneDrive" (≈ 1007–1073) and the status row (≈ 990–1115 × 79–93) sit inside the bumps. The flash card at y 97 is below the status row |
| Apps | The longest closed-group title ("Build and workstation", ≈ 64–202) clears the 44 × 44 expand control at 206–250. Open-group icon labels (≤ 12 characters at 10.5 px) fit 77-px columns between x 22 and 248. Each variant ends at y 410, so the bracket (y 80–495) and the "app data" chip (268–324 × 466–486) never move |

**768 (tablet):** the card's content box is 688 px, so the two zone columns are 338 px each (314 px inside). The NAS crop (530 × 342 units) is drawn at 314 px, about 203 px tall. Chips sit in 2 columns of about 154 px. The cloud zone is 200 px of picture beside the chips.

**360 (phone):** the content box is 296 px and 272 px inside a zone. The pictures are 272 px wide: NAS front about 176 px tall, inside panel about 94 px tall, cloud capped at 200 px wide (about 257 px tall). Chips fall to one column of 272 px. The text inside the pictures is hidden, so no tiny text and nothing cut off. App rows are 44 px. There is no element with a fixed width above 272 px, so there is no sideways scroll.

**Not checked without a browser:** actual font metrics (text widths above are estimated at about 0.55–0.6 em per character), and the pop-up position near the right edge (it is clamped by script).

### Which view should be the default?

- **Computer: Map.** At 1280 it fits on one screen at full scale and shows how things connect.
- **Phone: Tiles.** The map becomes several screens of small pictures; the strip answers "is anything wrong?" without scrolling.
- **Tablet: Map**, if the owner likes it.

The choice is remembered per device. The widget always uses the mini strip.

### Data it needs (gaps in `status.json`)

1. **Bay and slot per disk, with state:** which bay holds which disk, and `pools[].devices[] = {model, serial, slot, present, smart_ok}`. The layout knows models and serials, but nothing links a device to a pool and a bay.
2. **Restore guide result:** `.publish = {result, finished}`.
3. **Integrity check per place, always present:** `destinations.*.check`, or "not run yet".
4. **Running phase:** whether the local or the off-site step is running (decides which line moves).
5. **App groups:** the compose project or stack label per container, plus an optional user group.
6. **USB port per flash** (optional): today's flash records only say main or spare, which is enough to draw the upper and lower ports.

### My honest recommendation

**It is a good extra view and the right default on a computer, but it should not replace the strip.** It is the clearest way to understand the whole system and to see where a fault sits, which suits this owner. The strip stays better on a phone and for the daily glance.

Downsides, plainly:
- **The most work in the redesign:** a hand-laid drawing, pre-computed app-group layouts, pop-ups and edge cases (other bay counts, more pools, no cloud). Schedule it after phases 1–4.
- **It needs the data above.** Without the device-to-bay and device-to-pool links it would have to guess, which breaks the honesty rule.
- **A drawing looks authoritative,** so every tick must come from a fact.
- **It is generic, not the AOOSTAR's exact front.** Bay and port positions follow the data, not the real case, so the owner may notice differences.
- **The desktop drawing needs at least 1000 px.** Narrower screens get the simpler zone layout.
- **Not render-checked.** Look at it at 1280, 768 and 360 before deciding.

---

## (n) What is built (0.12.0)

All seven phases of section (k) are in, plus the system map. Differences from this spec, so nobody is surprised:

- **Home:** the banner and strip follow section (d). The system map (`panels/SystemMap.vue`) is the default on a computer, the tiles on a phone; the choice is remembered per device (`mrb.homeView`). The map draws pools and disks from `readiness.disks.pools` only, because `status.json` does not say which disk sits in which bay; it therefore draws pools as mirrored pairs, not individual bays. The lines show the real state of the copies they stand for.
- **Failed tests:** from the banner a person can run the test again, snooze it until the next result (`ui.snoozed`, keyed to the failed result so a new result ends it), or switch the test off. Nothing can be dismissed for good.
- **Apps:** one-tap update, the four-step strip, "Undo the last update" without typing, and per-app practice restore (`rehearse_app` action).
- **Restore:** Get files back (from a backup or from an undo point), Put an app back (`recover_plan`, `recover_app`), If the worst happens (built from the rebuild plan), Last restore, and the phone emergency list.
- **Settings:** Apps and updates, Where backups are kept, Password, What to back up, Schedules, Boot flash, Practice restores and the recovery guide, Heat and power, Advanced (with hidden safeguards).
- **Object pages:** Backups (`#/home/places`), Disks and pools (`#/home/disks`), Boot flash (`#/home/flash`); the six risks open a sheet listing their safeguards.
- **Not built:** "Update all", a count of undo points per app in the app list beyond the folder match, and moving the Snapshots page's folder management (conversion, policies) into the app pages. That stays under Settings, Undo points.

## (o) Data as tables, text only where it earns its place (0.15.0)

Rule for every page: numbers and status are shown as a table row or an icon, never as a sentence. A sentence is only for an action the person must take. An explanation sits behind an information icon. Done in 0.15.0: Media is its own tab (spinner while the mover works, amber mark when it needs a look; `#/home/media` still opens it), the Media page (last sync / last check / next sync table, a folders table with totals, a compact set-up checklist), and on Home the hero facts as chips and the recovery readiness list as a table. Still to convert: destinations, tests, schedule, undo points, sources and the per-app list.
