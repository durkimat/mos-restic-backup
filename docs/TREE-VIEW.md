# What to back up: tree view (design, draft)

Problem: the current page shows three separate lists (app folders, extra folders, exclusions) plus automatic groups. When one extra
folder sits inside another, with exclusions lower down, it is hard to see what the backup will really contain.

## The idea
One tree that answers "what is in the backup?", starting at the storage pools and opening folder by folder. Every row shows its size
and one of five states:

| State | Look | Meaning |
|---|---|---|
| Included | ticked | in the backup |
| Partly | dash | included, but something below it is left out (a tooltip says what and how much) |
| Left out | empty, name struck through | excluded; the reason is shown under the name |
| Not covered | empty | not part of the backup and nothing says why |
| Managed elsewhere | greyed tick (or empty), lock icon, link | the Boot flash, Docker state and the app folders: switched in their own sections, shown so the whole picture is in one place. The link says "change in App data". |

A header line shows the total: "About 34 GB will be backed up, 1.6 GB left out on purpose, 330 GB on your pools is not covered".

## How a state is worked out (one rule engine, in the page, so edits show at once)
1. A path is *covered* when it is, or is below, an included root: an app folder not in `appdata_skip`, an `extra_paths` entry, the boot flash or Docker state.
2. It is *left out* when an exclusion matches it or any parent. Patterns are the ones the engine already uses: absolute paths, `**/name`, `*.ext`.
   The first matching exclusion's reason is shown.
3. *Partly* = covered, and at least one descendant that has been measured or listed is left out.
Restic applies exclusions to everything below a match and cannot re-include inside it, so the tree follows the same rule.

## Editing (phase 2)
- Tick an uncovered folder: adds it to `extra_paths` (or, if it sits inside an included folder, removes the exclusion that hides it).
- Untick a folder inside an included one: adds an exclusion and asks for a short reason (as today).
- Untick an extra root: removes it from `extra_paths`.
- Ticking something under a left-out parent is refused with "remove the exclusion on <parent> first": re-including inside an exclusion is not possible.
- Automatic groups (`node_modules`, caches, logs) stay as rules in their own list; the tree marks the rows where they match instead of adding rows.
- Nothing is saved until "Save and apply", as everywhere else.

## Sizes
- The tree needs a size for every row, so a size job measures one level at a time, in the background, when a folder is opened
  (`measure_tree {path}`, results cached in `tree-cache.json`; the page polls `--tree <path>`).
- Rows show "measuring..." until then. Huge folders give up after a time limit and say so.
- Cloud-backed or network storage (`fuse`, `nfs`, `cifs`) is listed but never measured or crawled.

## Data and helper
- `mos-restic-backup --tree <path>`: sub-folders of a path with cached size, filesystem type and a `measuring` flag. Read-only.
- Action `measure_tree {path}`: measures the children of a path (`du -sxb`, niced, per-child time limit) and writes the cache.
- Pattern matching in the page: a small glob-to-regex function with unit tests that load the engine's own sample patterns.

## Phones
Indent is capped, a row is: chevron, tick, name (wraps), size on the right; the reason and "managed elsewhere" notes sit under the name.
Tap targets are at least 40 px.

## Phases
1. Read-only "what is included" tree and the managed-elsewhere rows (no change to how settings are edited). **Built**: `page/src/lib/tree.js` (rules), `page/src/panels/BackupTree.vue`, `engine/mrb-tree.sh`, helper `--tree`, action `measure_tree`. The header total is still the existing line above it; a "not covered" total per pool is left for later.
2. Ticking and unticking, with the reason prompt and the conflict messages. **Built** (`editFor`/`applyEdit` in `page/src/lib/tree.js`).
3. A "Folder view / List" switch (remembered in the browser) that swaps the tree for the old extra-folders list; everything else on the page stays in both. **Built**. Pool rows also say how much of the pool is backed up.

## Tests
Rule engine unit tests (inclusion, nested extra folders, exclusions below, patterns, partly-included, managed rows);
component tests for opening a folder, ticking, the reason prompt and the refusal; helper test on a scratch tree; a screenshot check at 390 px.
