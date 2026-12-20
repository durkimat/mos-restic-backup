# Page redesign: design proposal

This is a design proposal only. Nothing in the plugin has changed. The example data is real data from this NAS (20 Dec 2026).

## Files

| File | What it is |
|---|---|
| `SPEC.md` | The design spec, in these sections: what is wrong today, the new structure and a table showing where every current card, button and setting has gone, the objects, the status model and status strip (with the decision table and the test cadence per feature), Protect → Test → Recover, the app page and the update flow, recovery, the copy deck and glossary, icons, accessibility, the phased plan, and open questions. |
| `mockups/home.html` | **Start here.** Home A, Home B and the system map side by side at phone width, plus the dashboard widget. |
| `mockups/home-a.html` | Home A (recommended): a flat status strip, then updates ready, then the Protect → Test → Recover diagram. |
| `mockups/home-b.html` | Home B: the status strip is sorted into Protect / Test / Recover bands. |
| `mockups/home-map.html` | The system map Home option: a picture of the NAS. It shows the front view with two USB boot flashes, the HDD pair in bays 3–4, an inside panel with the mirrored NVMe cards, the OneDrive cloud with its three objects, and app groups, with arrowed status lines between them. It has hover, focus and tap pop-ups, a Map / Tiles switch, and Today, Backing up and Problem states. Desktop drawing from 1000 px; two zones at 520–999 px; one column on phones. See SPEC.md section (m). |
| `mockups/apps.html` | The Apps list with the update state first. On a computer it shows a list and details side by side. "Show example states" shows every update state. |
| `mockups/app-detail.html` | One app (holyarrs): update, undo points, backups, test restore, history and advanced. The toolbar switches the update card between Ready, Updating, Done and Put back by itself. |
| `mockups/settings.html` | Settings grouped by the thing being protected, each group with an Advanced fold. Each schedule sits next to its feature. |
| `mockups/recovery.html` | Restore: get files back, put an app back, and "if the worst happens" as guided steps on a computer, with a short emergency list on a phone. |
| `mockups/status-states.html` | A gallery of every status state in light and dark: the tiles, the line above the strip, the widget, the chips, the decision table and the test cadence table. |
| `mockups-src/` | The small Python script that generated the mockups (`python3 mockups-src/build.py`). It is only needed to change them. |

## How to open the mockups

1. Open any file in `mockups/` in a browser by double-clicking it. You do not need a server, a network connection or a build step.
2. The dark bar at the top is for reviewing only and is not part of the design. It has these controls:
   - **Width:** *Phone 360* shows exactly what a 360 px phone sees. *Desktop 1280* shows the computer layout. *Fit* follows your window.
   - **Theme:** Auto (follows your system), Light or Dark.
   - **Greyscale test:** shows that no status depends on colour alone.
   - **State** (Home pages): switches between real situations. These are today, everything tested, backing up, updating an app, an update put back by itself, off-site copy late, disk missing, and first day.
3. Tap or click any tile to see its plain-English details.

The mockups were checked by reading the code and with an automated HTML structure check. They were not rendered in a browser, because no browser could reach this NAS. Please look at them at both widths before deciding.
