# recovery.html: Restore hub (files, whole app), the guided "if the worst happens" flow, and the phone emergency list.

R_CSS = '''<style>
.doors { display:grid; gap:10px; }
@container app (min-width:700px) { .doors { grid-template-columns:repeat(3,1fr); } }
.door { display:flex; gap:12px; align-items:flex-start; padding:14px; border:1px solid var(--border); border-radius:14px; background:var(--surface); text-decoration:none; color:inherit; box-shadow:var(--shadow); }
.door:hover { border-color:var(--primary); }
.door .ico { width:44px; height:44px; border-radius:12px; display:grid; place-items:center; background:var(--primary-tint); color:var(--primary); flex:none; }
.door .ico svg { width:26px; height:26px; }
.door b { font-size:15px; display:block; }
.emerg ol { margin:0; padding:0; list-style:none; counter-reset:e; display:grid; gap:0; }
.emerg li { counter-increment:e; display:grid; grid-template-columns:30px 1fr; gap:10px; padding:10px 0; border-top:1px solid var(--border); }
.emerg li:first-child { border-top:0; }
.emerg li::before { content:counter(e); width:28px; height:28px; border-radius:50%; background:var(--primary); color:var(--on-primary); display:grid; place-items:center; font-weight:700; }
.emerg li b { display:block; }
.guide { display:grid; gap:16px; }
@container app (min-width:960px) { .guide { grid-template-columns:280px 1fr; align-items:start; } }
.pick { display:grid; gap:6px; }
.pick button { display:flex; align-items:center; gap:10px; text-align:left; padding:10px 12px; border:1px solid var(--border); border-radius:12px; background:var(--surface); color:var(--text); cursor:pointer; font-weight:600; min-height:48px; }
.pick button svg { width:22px; height:22px; color:var(--primary); flex:none; }
.pick button[aria-pressed="true"] { border:2px solid var(--primary); background:var(--primary-tint); }
.gstep { display:grid; grid-template-columns:36px 1fr; gap:12px; padding:14px 0; border-top:1px solid var(--border); }
.gstep:first-child { border-top:0; }
.gstep .num { width:32px; height:32px; border-radius:50%; display:grid; place-items:center; font-weight:700; border:2px solid var(--primary); color:var(--primary); }
.gstep.cur .num { background:var(--primary); color:var(--on-primary); }
.gstep h3 { font-size:15px; margin-bottom:4px; }
.gstep .tb2 { margin-top:6px; display:flex; gap:6px; flex-wrap:wrap; }
.pts { display:grid; gap:0; }
.pt { display:grid; grid-template-columns:22px 1fr auto; gap:10px; align-items:center; padding:10px; border-radius:10px; cursor:pointer; }
.pt:hover { background:var(--surface2); }
.pt[aria-pressed="true"] { background:var(--primary-tint); }
.pt svg { width:20px; height:20px; color:var(--text2); }
.emerg-desk { display:none; }
@container app (min-width:960px) { .emerg-phone { display:none; } .emerg-desk { display:block; } }
.stepsmall { display:flex; gap:6px; align-items:center; font-size:12.5px; color:var(--text2); flex-wrap:wrap; }
.stepsmall b { color:var(--text); }
</style>'''

emerg_list = '''<ol>
<li><span><b>Don’t wipe or reformat anything.</b><span class="small muted">Your backups are on HDD_raid1 and in OneDrive.</span></span></li>
<li><span><b>One app is broken?</b><span class="small muted">Apps › the app › Undo points › Put back. It takes seconds.</span></span></li>
<li><span><b>A disk is missing?</b><span class="small muted">The NAS keeps working on the other disk. Order one of at least the same size, then follow the steps on a computer.</span></span></li>
<li><span><b>The NAS won’t start?</b><span class="small muted">Restart it and choose the spare stick <b>MOS_BACKUP</b> in the boot menu.</span></span></li>
<li><span><b>Everything is gone?</b><span class="small muted">You need your backup password (password manager) and the guide in OneDrive › MOS-NAS-Backups.</span></span></li>
<li><span><b>Big recovery?</b><span class="small muted">Use a computer: Restore › If the worst happens.</span></span></li>
</ol>'''

emerg = ('<section class="card emerg" aria-labelledby="emh"><h2 id="emh">' + use('f-buoy') + 'If something has gone wrong, do these first</h2>' + emerg_list
         + '<div class="note neu" style="margin-top:8px">' + use('f-phone') + '<span>If the NAS is down, this page won’t open. Keep a copy: <button class="btn text sm">' + use('f-dl') + 'Download this list</button></span></div></section>')

doors = ('<div class="doors">'
         f'<a class="door" href="#files"><span class="ico">{use("f-file")}</span><span><b>Get files back</b><span class="small muted">From an undo point (seconds) or a backup.</span></span></a>'
         f'<a class="door" href="#app"><span class="ico">{use("f-apps")}</span><span><b>Put a whole app back</b><span class="small muted">Its data as it was at a chosen time.</span></span></a>'
         f'<a class="door" href="#worst"><span class="ico">{use("f-buoy")}</span><span><b>If the worst happens</b><span class="small muted">Step by step. Easier on a computer.</span></span></a></div>')

def pt(sym, when, what, where, on=False):
    return f'<div class="pt" role="button" tabindex="0" aria-pressed="{"true" if on else "false"}">{use(sym)}<span><b>{when}</b> <span class="small muted">· {what}</span></span><span class="small muted">{where}</span></div>'

files = ('<section class="card stack" id="files" style="gap:10px"><h2>' + use('f-file') + 'Get files back</h2>'
         '<div class="stepsmall"><b>1 From when?</b>' + use('f-chev', 'i') + '2 What?' + use('f-chev', 'i') + '3 Where to?' + use('f-chev', 'i') + '4 Check and restore</div>'
         '<div class="hstack"><select aria-label="App"><option>All apps and folders</option><option>holyarrs</option><option>jellyfin</option></select></div>'
         '<div class="pts">' + pt('f-history', 'Today 04:05', 'undo point', 'instant · NVME_raid1', True) + pt('f-db', 'Today 03:30', 'backup', 'Local copy') + pt('f-cloud', 'Today 03:33', 'backup', 'Off-site copy')
         + pt('f-history', 'Yesterday 22:05', 'undo point', 'instant') + pt('f-db', 'Yesterday 03:30', 'backup', 'Local copy') + '</div>'
         '<p class="small muted">Undo points are fastest. Backups go back further: 14 days, 8 weeks, 6 months.</p>'
         '<div class="hstack"><button class="btn pri">Next: choose files</button></div></section>')

putapp = ('<section class="card stack" id="app" style="gap:10px"><h2>' + use('f-apps') + 'Put a whole app back</h2>'
          '<div class="hstack"><label class="small muted" for="pa">App</label><select id="pa"><option>holyarrs</option><option>jellyfin</option><option>prowlarr</option></select></div>'
          '<div class="stack"><label class="radio"><input type="radio" name="src" checked><span><b>From an undo point</b> <span class="small muted">· seconds · newest today 04:05</span></span></label>'
          '<label class="radio"><input type="radio" name="src"><span><b>From the local backup</b> <span class="small muted">· minutes · today 03:30</span></span></label>'
          '<label class="radio"><input type="radio" name="src"><span><b>From the off-site copy</b> <span class="small muted">· if the local one is gone</span></span></label></div>'
          '<p class="small">The app is stopped, its data goes back, and it starts and is checked. The data as it is now is kept as a hidden copy.</p>'
          '<div class="hstack"><button class="btn">Check first (changes nothing)</button><button class="btn pri">Put back</button></div></section>')

def gstep(n, title, text, badges, cur=False, extra=''):
    return (f'<div class="gstep{" cur" if cur else ""}"><span class="num">{n}</span><div><h3>{title}</h3><div class="small">{text}</div>{extra}'
            f'<div class="tb2">{badges}</div></div></div>')

everything = ('<div data-sc="all">'
    '<div class="hstack" style="justify-content:space-between;margin-bottom:6px"><h3 style="font-size:17px">Everything is gone</h3><span class="small muted">About half a day, most of it waiting</span></div>'
    + gstep(1, 'Get the hardware', 'You need <b>2 disks of at least 1 TB</b> for NVME_raid1, <b>2 of at least 8 TB</b> for HDD_raid1, and a <b>USB stick of 16 GB</b>.'
            '<div class="tiny muted" style="margin-top:4px">Were: WD Blue SN580 1TB ×2 · TOSHIBA HDWN180 ×2 · SanDisk Ultra Fit</div>', SEAL('Rebuild plan worked out today 07:08'))
    + gstep(2, 'Make a boot stick', 'Use your <b>spare stick</b> if you still have it (it was the same as the main one at 07:00). Otherwise <b>build one from the off-site flash copy</b> (Sun 05:47, 726 MB).',
            SEAL('Spare compared today 07:00') + DASH('Flash copy check: not tested yet'))
    + gstep(3, 'Check your password', 'Type the backup password from your password manager. It is checked, then forgotten.',
            DASH('Not checked yet'), True,
            '<div class="hstack" style="margin-top:8px;max-width:460px"><input type="password" placeholder="Password from your password manager" aria-label="Backup password" style="flex:1;min-width:0"><button class="btn pri sm">Check</button></div>')
    + gstep(4, 'Make the pools in MOS', 'Create <b>NVME_raid1</b> (btrfs, raid1) and <b>HDD_raid1</b> (btrfs, raid1). MOS does this, because it erases disks.', SEAL('New pool test passed 19 Dec'))
    + gstep(5, 'Turn on “Restore on start” and restart', 'The NAS waits for the pools, restores apps and their data from the off-site copy (about 24 GB), and starts them.',
            DASH('Off-site test restore: first Fri 25 Dec'))
    + gstep(6, 'Check your apps', '11 apps come back. Open each one once.', PART('App test restores: 8 of 9 apps'))
    + '<div class="note neu" style="margin-top:8px">' + use('f-cloud') + '<span>This guide is also kept off the NAS: <b>OneDrive › MOS-NAS-Backups › RESTORE-GUIDE.md</b>. <button class="btn text sm">' + use('f-dl') + 'Download</button><button class="btn text sm">' + use('f-print') + 'Print</button></span></div>'
    '</div>')

others = (
    '<div data-sc="app" class="hidden"><h3 style="font-size:17px;margin-bottom:6px">One app is broken</h3>'
    + gstep(1, 'Put it back from an undo point', 'Pick the app and a time before it broke. Takes seconds.', SEAL('Undo points: newest 04:05'), True, '<div style="margin-top:6px"><a class="btn pri sm" href="#app">Put an app back</a></div>')
    + gstep(2, 'Still broken? Use last night’s backup', 'Same screen, choose “From the local backup”.', PART('App test restores: 8 of 9')) + '</div>'
    '<div data-sc="disk" class="hidden"><h3 style="font-size:17px;margin-bottom:6px">A disk died, the NAS still works</h3>'
    + gstep(1, 'Nothing is lost yet', 'The pool runs on its other disk. Avoid heavy jobs until it is fixed.', OK('Mirror: other disk healthy'), True)
    + gstep(2, 'Get a replacement', 'At least the same size: 1 TB for NVME_raid1, 8 TB for HDD_raid1.', '')
    + gstep(3, 'Swap it in MOS', 'Pool settings › replace disk. MOS copies the data back onto it.', DASH('Disk check: first Wed 23 Dec')) + '</div>'
    '<div data-sc="pool" class="hidden"><h3 style="font-size:17px;margin-bottom:6px">A whole pool is gone</h3>'
    + gstep(1, 'New disks', 'Same as the rebuild plan says.', SEAL('Rebuild plan today 07:08'), True)
    + gstep(2, 'Make the pool in MOS', 'Same name and RAID level.', SEAL('New pool test 19 Dec'))
    + gstep(3, 'Restore on start', 'Apps and data come back from the local backup.', SEAL('Spot check 19 Dec')) + '</div>'
    '<div data-sc="flash" class="hidden"><h3 style="font-size:17px;margin-bottom:6px">The NAS won’t start</h3>'
    + gstep(1, 'Start from the spare stick', 'Restart, open the boot menu and choose MOS_BACKUP.', SEAL('Spare compared today 07:00') + chip('neu', 's-toggle-off', 'Boot test: not in use'), True)
    + gstep(2, 'Replace the main stick later', 'Make a new spare from Settings › Boot flash.', '') + '</div>')

picker = ('<div class="pick" data-choice="[data-sc]">'
          + ''.join(f'<button aria-pressed="{"true" if k == "all" else "false"}" data-show="[data-sc=\'{k}\']">{use(s)}{t}</button>'
                    for k, s, t in [('app', 'f-appbreak', 'One app is broken'), ('disk', 'f-disk', 'A disk died'), ('pool', 'f-db-off', 'A whole pool is gone'),
                                    ('flash', 'f-usb', 'The NAS won’t start'), ('all', 'f-house-bolt', 'Everything is gone')]) + '</div>')

worst = ('<section class="card" id="worst"><h2 style="margin-bottom:10px">' + use('f-buoy') + 'If the worst happens</h2><div class="guide">'
         '<div class="stack"><div class="small muted"><b style="color:var(--text)">What happened?</b></div>' + picker
         + '<details class="emerg-desk"><summary class="small">Short version (for a phone)</summary><div class="emerg">' + emerg_list + '</div></details></div>'
         '<div>' + everything + others + '</div></div>'
         '<div class="note neu" style="margin-top:12px">' + use('f-computer') + '<span>A big recovery is easier on a computer. Each step shows how recently it was tested (the same seal symbols as Home).</span></div></section>')

last = ('<section class="card"><h2>' + use('f-restore') + 'Last time you restored</h2><p class="small" style="margin-top:4px">16 Dec 21:23: 647 items (58 MB) into <span class="mono">/mnt/NVME_raid1/restore-test-0.3</span>, checked against the backup.</p></section>')

body = R_CSS + '''<div class="stage"><div class="device">{{TOP:restore}}<main class="main" id="main">
<div class="emerg-phone">''' + emerg + '''</div>''' + doors + files + putapp + worst + last + '''</main>{{BOTTOM:restore}}</div></div>'''
page('recovery.html', 'Restore and recovery', body)
