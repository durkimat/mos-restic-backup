# settings.html: grouped by the thing protected, Advanced folds, schedules next to their features.

S_CSS = '''<style>
.sl { display:grid; gap:16px; align-items:start; }
.sidx { display:flex; gap:6px; overflow-x:auto; padding-bottom:4px; }
.sidx a { display:inline-flex; align-items:center; gap:6px; white-space:nowrap; padding:6px 12px; border-radius:999px; border:1px solid var(--border); background:var(--surface); color:var(--text); text-decoration:none; font-weight:600; font-size:13px; }
.sidx a svg { width:18px; height:18px; color:var(--primary); }
@container app (min-width:960px) { .sl { grid-template-columns:220px 1fr; } .sidx { flex-direction:column; position:sticky; top:12px; overflow:visible; } .sidx a { border-radius:10px; border-color:transparent; background:transparent; } .sidx a:hover { background:var(--surface2); } }
.set { display:grid; grid-template-columns:1fr auto; gap:2px 12px; padding:12px 0; border-top:1px solid var(--border); align-items:center; }
.set:first-of-type { border-top:0; }
.set .lab { font-weight:600; }
.set .what { grid-column:1; font-size:12.5px; color:var(--text2); }
.set .tech { grid-column:1; font-size:11px; color:var(--text2); opacity:.8; font-family:ui-monospace, Menlo, monospace; }
.set .ctl { grid-row:1 / span 3; grid-column:2; display:flex; gap:8px; align-items:center; flex-wrap:wrap; justify-content:flex-end; }
.set.below { grid-template-columns:1fr; }
.set.below .ctl { grid-row:auto; grid-column:1; justify-content:flex-start; margin-top:6px; }
 @container app (max-width:599px) { .set { grid-template-columns:1fr; } .set .ctl { grid-row:auto; grid-column:1; justify-content:flex-start; margin-top:6px; } }
.set.off .lab, .set.off .what { opacity:.6; }
.grp-h { display:flex; align-items:center; gap:10px; margin-bottom:4px; }
.grp-h svg { width:26px; height:26px; color:var(--primary); }
.grp-h h2 { font-size:18px; }
.grp-h + p { font-size:13px; color:var(--text2); margin-bottom:6px; }
.adv { margin-top:8px; border-top:1px dashed var(--border); padding-top:4px; }
.adv > summary { color:var(--primary); font-size:14px; }
.place { display:grid; grid-template-columns:36px 1fr auto; gap:10px; align-items:center; padding:10px; border:1px solid var(--border); border-radius:12px; }
.place .ico { width:36px; height:36px; border-radius:10px; background:var(--primary-tint); color:var(--primary); display:grid; place-items:center; }
.place .ico svg { width:22px; height:22px; }
.seg3 { display:inline-flex; border:1px solid var(--border); border-radius:999px; overflow:hidden; }
.seg3 button { border:0; background:var(--surface); color:var(--text); padding:6px 12px; font-weight:600; font-size:13px; min-height:36px; cursor:pointer; }
.seg3 button[aria-pressed="true"] { background:var(--primary-tint); color:var(--primary); }
.savebar { position:sticky; bottom:0; z-index:4; display:flex; align-items:center; gap:10px; flex-wrap:wrap; background:var(--surface); border:1px solid var(--border); border-radius:14px; padding:10px 14px; box-shadow:0 4px 18px rgba(0,0,0,.12); }
.night { display:grid; gap:0; }
.night div { display:grid; grid-template-columns:52px 22px 1fr; gap:8px; align-items:center; padding:6px 0; border-top:1px solid var(--border); font-size:13px; }
.night div:first-child { border-top:0; }
.night svg { width:18px; height:18px; color:var(--primary); }
</style>'''

def sw(on=True, label=''):
    return f'<button class="switch" role="switch" aria-checked="{"true" if on else "false"}" aria-label="{label}"></button>'

def st(lab, what, tech, ctl, cls=''):
    return f'<div class="set {cls}"><div class="lab">{lab}</div><div class="what">{what}</div><div class="tech">{tech}</div><div class="ctl">{ctl}</div></div>'

def tm(v):
    return f'<input type="time" value="{v}" aria-label="Time">'

def adv(inner):
    return f'<details class="adv"><summary>Advanced</summary>{inner}</details>'

def group(gid, sym, title, sub, inner, status=''):
    return (f'<section class="card" id="{gid}"><div class="grp-h">{use(sym)}<h2>{title}</h2><span class="grow"></span>{status}</div><p>{sub}</p>{inner}</section>')

apps = group('apps', 'f-apps', 'Apps and updates', 'Used most. How new versions and undo points are handled for every app.',
    st('Look for new versions every day', 'Checks each app for a new version and tells you.', 'updates.enabled · schedule.updates', sw(True, 'Look for new versions') + tm('06:30'))
    + st('Put an app back by itself if an update fails', 'The old version and its data come back if the app doesn’t start properly.', 'updates.auto_rollback', sw(True, 'Put back by itself'))
    + st('New apps: when a new version comes out', 'You can change this for each app on its page.', 'updates.default_mode', '<select aria-label="Default"><option>Tell me</option><option>Update by itself</option><option>Stay on this version</option></select>', 'below')
    + st('Save undo points by themselves', 'A quick undo point of each app’s data every few hours.', 'snapshots.enabled · schedule.snapshots', sw(True, 'Undo points'))
    + st('Give new apps undo points by themselves', 'Prepares a new app’s folder within the hour. The app restarts once.', 'snapshots.auto_convert_new_apps', sw(True, 'New apps'))
    + adv(st('Wait between automatic updates', 'So two apps never restart at once.', 'updates.pause_between_seconds', '<select><option>1 minute</option><option>5 minutes</option></select>')
          + st('Undo points for new apps', 'Every 6 hours · keep 4 recent, 7 daily, 4 weekly.', 'snapshots.policies[].every_hours · keep', '<button class="btn sm">Change</button>')
          + st('App data folder', 'Every folder inside it is an app’s data. Normally taken from MOS.', 'sources.appdata_dir', '<span class="mono">/mnt/NVME_raid1/appdata</span>', 'below')),
    chip('ok', 's-ok', 'On'))

backups = group('backups', 'f-db', 'Backups', 'Where copies of your data are kept, what goes in them, and the password that locks them.',
    st('Back up every night', 'Copies apps’ data and NAS settings to your backup places.', 'enabled · schedule.backup', sw(True, 'Back up every night') + tm('03:30'))
    + '<div class="set below"><div class="lab">Backup places</div><div class="what">Two is best: one at home, one away from home.</div><div class="ctl" style="display:grid;gap:8px;width:100%">'
    + f'<div class="place"><span class="ico">{use("f-db")}</span><div class="grow"><b>Local copy</b> <span class="small muted">on HDD_raid1</span><div class="tiny muted mono">/mnt/HDD_raid1/backups/restic-local</div></div>{OK("Today 03:30")}</div>'
    + f'<div class="place"><span class="ico">{use("f-cloud")}</span><div class="grow"><b>Off-site copy</b> <span class="small muted">OneDrive</span><div class="tiny muted mono">onedrive-matthew: MOS-NAS-Backups</div></div>{OK("Today 03:33")}</div>'
    + '<div><button class="btn text sm">+ Add a backup place</button></div></div></div>'
    + st('What is included', 'About 24 GB backed up. 150 GB left out on purpose (media library, build folders), each with a reason.', 'sources · excludes', '<button class="btn sm">Edit</button>')
    + st('Backup password', 'Locks the backups. Keep a copy in your password manager.', 'restic repository password', chip('ok', 's-ok', 'Set') + '<button class="btn sm">Show</button><button class="btn text sm">Change</button>')
    + st('Keep apps running during the backup', 'Copies from an undo point, so apps pause for about a second instead of minutes.', 'snapshots.backup_source', sw(True, 'Keep apps running'))
    + adv(st('How long to keep old backups', 'Local: 14 daily, 8 weekly, 6 monthly. Off-site: 7 daily, 4 weekly, 6 monthly.', 'destinations[].retention', '<button class="btn sm">Change</button>')
          + st('Upload speed limit', 'Keeps your internet usable while the off-site copy uploads.', 'bandwidth_limit', '<select><option>8 MB/s</option><option>No limit</option><option>2 MB/s</option><option>5 MB/s</option><option>20 MB/s</option></select>')
          + st('Weekly clean-up and check', 'Removes old backups and re-reads part of the data.', 'maintenance_weekday · local_check_percent', '<select><option>Sunday</option></select><select><option>5 %</option></select>')
          + st('Warn me when the newest backup is older than', 'Used by the status strip and the widget.', 'alerts.stale_hours', '<select><option>36 hours</option><option>48 hours</option></select>')
          + st('Restore guide', 'Keeps simple rebuild steps next to the off-site backups.', 'publish.enabled', sw(True, 'Restore guide'))
          + st('Backup program', 'restic 0.20.0 · checked against its official checksum.', 'restic_binary', '<button class="btn sm">Update</button>')
          + st('Wait for another job first', 'For example the media mover. Leave empty normally.', 'wait_for_lock.file · seconds', '<span class="mono">/tmp/media-mover.lock</span>', 'below')
          + st('Working space', 'Logs, status and temporary files (about 2 GB).', 'log_dir · state_dir · cache_dir', '<span class="mono">/mnt/NVME_raid1/backups/mos-restic-backup</span>', 'below')
          + st('Off-site connection files', 'From the MOS rclone plugin.', 'rclone.binary · rclone.config', '<span class="mono">/boot/optional/plugins/rclone/rclone.conf</span>', 'below')
          + st('Password file', 'Root-only file on the boot flash. Written for you.', 'password_file', '<span class="mono">/boot/config/mos-restic-backup/restic.pass</span>', 'below')),
    chip('ok', 's-ok', 'Working'))

disks = group('disks', 'f-disks2', 'Disks', 'Your two mirrored pools: NVME_raid1 (2 × 1 TB) and HDD_raid1 (2 × 8 TB).',
    st('Disk check', 'Reads every block to find hidden damage. It is set in MOS; first run Wed 23 Dec 04:00.', 'btrfs scrub · MOS pool settings', f'<a class="btn sm" href="#">Open MOS pools {use("f-ext")}</a>')
    + st('Pause undo points when a disk is this full', 'Stops new undo points so a pool never fills up.', 'snapshots.min_free_percent', '<select><option>10 % free</option><option>5 % free</option><option>15 % free</option></select>')
    + st('Free up space', '16 old copies kept from 16 Dec, when undo points were set up. Remove them once your apps work.', '.mrb-old-*', '<button class="btn sm">Review 16</button>')
    + adv(st('Undo point folder name', 'Read-only.', 'snapshots.dir_name', '<span class="mono">.snapshots</span>') + st('Undo points no schedule manages', 'None found.', 'unmanaged', '')),
    chip('ok', 's-ok', 'Working'))

flash = group('flash', 'f-usb', 'Boot flash', 'The USB stick MOS starts from. If it dies, these get the NAS running again.',
    st('Spare boot flash', 'SanDisk Ultra Fit …2411, inside the NAS. Kept the same as the main stick every day.', 'second_flash · schedule.flash_sync', sw(True, 'Spare flash') + tm('05:15') + '<button class="btn text sm">Sync now</button>')
    + st('Weekly comparison', 'Checks every file on the spare against the main stick. Changes nothing.', 'schedule.flash_compare', sw(True, 'Comparison') + '<select><option>Fridays 03:20</option></select>')
    + st('Weekly boot test', 'Starts the NAS from the spare, checks it, and switches back. The NAS is away about 10 minutes. You start the first one yourself, near the NAS.', 'boot_test.enabled · BootNext', sw(False, 'Boot test') + '<span class="chip neu">' + use('s-toggle-off') + 'Not in use</span>', 'off')
    + st('Off-site flash copy', 'A locked copy of the stick kept with the off-site backup. About 0.7 GB each.', 'flash_bundle · schedule.flash_bundle', sw(True, 'Flash copy') + '<select><option>Sundays 05:45</option></select><select><option>keep 3</option></select>')
    + adv(st('Boot test waits for', 'Media mover, file copies in rclone, a running backup or test.', 'boot_test.defer_while · defer_processes', '<button class="btn sm">Change</button>')
          + st('Give up and restart after', 'If the spare has not finished.', 'boot_test.overall_seconds', '<select><option>25 minutes</option></select>')
          + st('Try again the same day at', '08:30, 11:30, 14:30, 17:30 when it had to wait.', 'schedule.boot_test_retry', '<button class="btn sm">Change</button>')
          + f'<div class="set below"><div class="lab danger" style="color:var(--bad)">Remove the spare boot flash</div><div class="what">Stops updating it, or erases it. You type its serial number to confirm.</div><div class="ctl"><button class="btn sm danger">Remove…</button></div></div>'),
    chip('ok', 's-ok', 'Working'))

tests = group('tests', 'f-test', 'Tests', 'Practice restores that prove the backups work. They use a spare folder, run at the lowest priority, and never touch your live files.',
    st('Settings test restore', 'Restores the NAS settings and compares every file.', 'rehearsal · schedule.rehearsal', sw(True, 'Settings test') + '<select><option>Every night 04:20</option></select>')
    + st('App test restores', 'Restores one app a night and starts a copy with no network.', 'schedule.rehearsal_apps', sw(True, 'App tests') + '<select><option>Every night 04:40</option></select>')
    + st('New pool test', 'Builds a pretend new pool, restores small apps, removes a “disk”.', 'schedule.rehearsal_pool', sw(True, 'Pool test') + '<select><option>Monthly, 1st 03:30</option></select>')
    + st('Off-site test restore', 'The settings test, from the off-site copy (downloads about 1 GB).', 'schedule.rehearsal_cloud', sw(True, 'Off-site test') + '<select><option>Fridays 04:50</option></select>')
    + st('Flash copy check', 'Downloads the off-site flash copy and compares it with the real stick.', 'schedule.bundle_check', sw(True, 'Flash copy check') + '<select><option>Monthly, 3rd 07:00</option></select>')
    + st('Password check reminder', 'Reminds you to type your password once a year to prove it opens the backups.', 'verify_kit', sw(True, 'Password reminder') + '<select><option>Once a year</option></select>')
    + adv(st('Spot check', 'Restores 20 random files and compares them. The tests above cover more.', 'restore_verify', sw(True, 'Spot check') + '<select><option>Monthly, 1st 06:00</option></select>')
          + st('Tests wait while these run', 'Library copy, media mover. Your big jobs are never slowed down.', 'rehearsal.defer_while', '<button class="btn sm">Change</button>')
          + st('Biggest app to test', 'Bigger apps are skipped (shown as “too big to test”, never as a fault).', 'rehearsal.max_app_mb', '<select><option>30 GB</option></select>')
          + st('Memory for the test copy', '', 'rehearsal.sandbox_memory', '<select><option>2 GB</option></select>')
          + st('New pool test size', 'Small apps up to this size are used.', 'rehearsal.pool_test_mb', '<select><option>1.5 GB</option></select>')
          + st('What the settings test restores', '/boot and /var/lib/docker/mos', 'rehearsal.include', '<button class="btn sm">Change</button>')),
    chip('neu', 's-partial', '3 of 9 passed'))

nas = group('nas', 'f-therm', 'This NAS', 'Comfort settings for the machine itself.',
    st('Heat and power', 'Limits how fast the CPU may boost, so the NAS stays cool in its cupboard.', 'cpu.enabled', sw(True, 'Heat and power') + chip('neu', 'f-therm', '52 °C · 4.2 GHz'))
    + '<div class="set below"><div class="lab">Boost</div><div class="what">Off is coolest. Limited is a good middle. Full is fastest and hottest.</div><div class="tech">cpu.boost · cpu.max_mhz</div>'
      '<div class="ctl"><span class="seg3" data-choice=".none"><button aria-pressed="false">Off</button><button aria-pressed="true">Limited</button><button aria-pressed="false">Full</button></span><select aria-label="Limit"><option>4.2 GHz</option><option>4.5 GHz</option></select></div></div>'
    + adv(st('Energy preference', 'How eagerly the CPU speeds up.', 'cpu.energy (amd-pstate-epp)', '<select><option>Balanced, save power</option><option>Save power</option><option>Balanced, performance</option><option>Performance</option><option>Leave as it is</option></select>')))

notes = group('notify', 'f-bell', 'Notifications', 'MOS notifications on your phone or desktop.',
    st('Tell me when something goes wrong', 'Problems and failed tests. Never for “not tested yet”.', 'alerts.notify', sw(True, 'Problems'))
    + st('Tell me about new app versions', 'Once for each new version.', 'updates.notify', sw(True, 'Versions')))

hidden = group('hidden', 'f-tune', 'Hidden features', 'Features you said you will not use. They show no status anywhere.',
    '<p class="small muted" style="padding:8px 0">None hidden. When you choose “Don’t show this” on a feature you don’t use, it is listed here with “Show again”.</p>')

night = ('<section class="card"><details><summary>' + use('f-timeline', 'i c-pri') + 'Tonight at a glance <span class="small muted" style="font-weight:400">every job, in order</span></summary><div class="night" style="margin-top:6px">'
         + ''.join(f'<div><b>{t}</b>{use(s)}<span>{n}</span></div>' for t, s, n in [
             ('03:30', 'f-db', 'Backup (local, then off-site)'), ('04:05', 'f-history', 'Undo points (every hour at :05 when due)'), ('04:20', 'f-test', 'Settings test restore'),
             ('04:40', 'f-test', 'App test restore (one app)'), ('04:55', 'f-disks2', 'Disk health facts'), ('04:58', 'f-buoy', 'Rebuild plan'), ('05:15', 'f-usb', 'Spare flash sync'),
             ('06:30', 'f-upd', 'Look for new app versions')])
         + '</div><p class="tiny muted">Fridays also 03:20 spare flash comparison and 04:50 off-site test. Sundays 05:45 off-site flash copy. 1st of the month 03:30 new pool test.</p></details></section>')

files = ('<section class="card"><div class="grp-h">' + use('f-dl') + '<h2>Save or load settings</h2></div><p>A file with your choices, without passwords or logins. Loading fills in this page; nothing changes until you save.</p>'
         '<div class="hstack" style="margin-top:8px"><button class="btn sm">' + use('f-dl') + 'Save to a file</button><button class="btn text sm">Load from a file</button></div></section>')

idx = ''.join(f'<a href="#{g}">{use(s)}{t}</a>' for g, s, t in [('apps', 'f-apps', 'Apps and updates'), ('backups', 'f-db', 'Backups'), ('disks', 'f-disks2', 'Disks'),
              ('flash', 'f-usb', 'Boot flash'), ('tests', 'f-test', 'Tests'), ('nas', 'f-therm', 'This NAS'), ('notify', 'f-bell', 'Notifications'), ('hidden', 'f-tune', 'Hidden')])

body = S_CSS + '''<div class="stage"><div class="device">{{TOP:settings}}<main class="main" id="main">
<div class="sl"><nav class="sidx" aria-label="Settings groups">''' + idx + '''</nav><div class="stack" style="gap:16px">''' + apps + backups + disks + flash + tests + nas + notes + hidden + night + files + \
'''<div class="savebar">''' + use('s-ok', 'i c-ok') + '''<span class="grow">All changes saved</span><button class="btn text sm" disabled>Discard</button><button class="btn pri sm" disabled>Save and apply</button></div>
</div></div></main>{{BOTTOM:settings}}</div></div>'''
page('settings.html', 'Settings', body)
