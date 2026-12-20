# apps.html (list, list-detail on desktop) and app-detail.html (one app)

APPS_CSS = '''<style>
.ld { display:grid; gap:16px; align-items:start; }
.ld .detail { display:none; }
@container app (min-width:960px) { .ld { grid-template-columns:400px 1fr; } .ld .detail { display:grid; gap:14px; } }
.arow { display:flex; flex-wrap:wrap; gap:8px 12px; align-items:flex-start; padding:12px; border-radius:12px; text-decoration:none; color:inherit; min-height:64px; }
.arow:hover { background:var(--surface2); }
.arow[aria-current] { background:var(--primary-tint); }
.arow .main1 { display:flex; align-items:center; gap:8px; flex-wrap:wrap; }
.arow .name { font-weight:700; font-size:15px; }
.arow .ver { font-size:12px; color:var(--text2); }
.arow .grow { flex:1 1 130px; }
.arow .end { margin-left:auto; display:flex; align-items:center; gap:6px; flex:none; }
.list { display:grid; gap:2px; }
.filters { display:flex; gap:6px; flex-wrap:wrap; }
.filters button { border:1px solid var(--border); background:var(--surface); color:var(--text); border-radius:999px; padding:6px 12px; font-weight:600; font-size:13px; cursor:pointer; min-height:36px; }
.filters button[aria-pressed="true"] { background:var(--primary-tint); border-color:var(--primary); color:var(--primary); }
.sect { font-size:12px; font-weight:700; color:var(--text2); text-transform:uppercase; letter-spacing:.06em; padding:12px 12px 4px; }
.backlink { display:inline-flex; align-items:center; gap:4px; font-weight:600; text-decoration:none; }
@container app (min-width:960px) { .phone-only { display:none !important; } }
.apphdr { display:flex; gap:12px; align-items:center; }
.apphdr .av { width:52px; height:52px; font-size:22px; border-radius:14px; }
.apphdr h2 { font-size:22px; }
.ucard { border:2px solid var(--primary); }
.tl { display:grid; gap:0; }
.tl .ev { display:grid; grid-template-columns:28px 1fr; gap:10px; padding:10px 0; border-top:1px solid var(--border); }
.tl .ev:first-child { border-top:0; }
.tl .ev > svg { width:22px; height:22px; margin-top:1px; }
.undo { display:grid; grid-template-columns:20px 1fr auto; gap:10px; align-items:center; padding:9px 0; border-top:1px solid var(--border); font-size:13.5px; }
.undo:first-child { border-top:0; }
.undo > svg { width:18px; height:18px; color:var(--text2); }
.log { font:12px/1.5 ui-monospace, Menlo, monospace; background:var(--surface2); border-radius:8px; padding:8px 10px; white-space:pre-wrap; overflow-wrap:anywhere; max-height:200px; overflow:auto; }
.radio { display:flex; gap:10px; align-items:flex-start; padding:10px; border:1px solid var(--border); border-radius:10px; }
.radio input { margin-top:3px; }
.twocol { display:grid; gap:14px; }
@container app (min-width:1200px) { .twocol { grid-template-columns:1fr 1fr; } }
</style>'''

def facts(*items):
    return '<div class="facts">' + ''.join(f'<span>{use(s, "i " + c)}{t}</span>' for s, c, t in items) + '</div>'

UNDO = ('f-history', 'c-neu', 'Undo 04:05')
BAK = ('f-cloud', 'c-neu', 'Backed up 03:30')
T19 = ('s-seal', 'c-ok', 'Tested 19 Dec')
TNO = ('s-seal-dash', 'c-neu', 'Not tested yet')
TVPN = ('s-cancel', 'c-neu', 'Can’t be tested (VPN)')
NODATA = ('f-history', 'c-neu', 'No data to keep')
PARTB = ('f-cloud', 'c-neu', 'Backed up 03:30 · some folders left out')

ST = {
    'ready': chip('pri', 's-up', 'Update ready'),
    'uptodate': chip('neu plain', 's-check', 'Up to date'),
    'built': chip('neu plain', 's-tools', 'Built here'),
    'updating': f'<span class="chip run">{use("s-sync", "i spin")}Updating · 3 of 4</span>',
    'updated': chip('ok', 's-up-o', 'Updated 18:09'),
    'putback': chip('teal', 's-undo', 'Put back by itself'),
    'down': chip('bad', 's-bad', 'Not running'),
    'pinned': chip('neu plain', 's-pin', 'Stays on this version'),
    'auto': chip('neu plain', 's-bolt', 'Up to date · auto'),
    'unknown': chip('neu plain', 's-help', 'Couldn’t check'),
}

def arow(name, ver, hue, state, fx, cls='', btn='', cur=False, href='app-detail.html'):
    return (f'<a class="arow {cls}" href="{href}"{" aria-current=\"true\"" if cur else ""}><span class="av" style="--h:{hue}">{name[0].upper()}</span>'
            f'<div class="grow"><div class="main1"><span class="name">{name}</span><span class="ver">{ver}</span></div>{facts(*fx)}</div>'
            f'<div class="end">{ST[state]}{btn}</div></a>')

UPD_BTN = f'<span class="btn pri sm" role="button">{use("s-up-o")}Update</span>'

def app_list(examples=False):
    if not examples:
        top = (arow('holyarrs', '1.4.8', 28, 'ready', [UNDO, BAK, TNO], 'r-upd', cur=True)
               + arow('gluetun', 'latest', 150, 'ready', [UNDO, BAK, TVPN], 'r-upd'))
    else:
        top = (arow('holyarrs', '1.4.8 → new', 28, 'updating', [UNDO, BAK, TNO], 'r-upd', cur=True)
               + arow('freellmapi', 'v0.16.78', 190, 'putback', [('s-undo', 'c-teal', 'v0.16.80 didn’t start · back on v0.16.78'), BAK], 'r-look')
               + arow('uptime-kuma', '2', 350, 'down', [('s-bad', 'c-bad', 'Didn’t start after update; putting back failed'), BAK], 'r-look'))
    rest = [
        ('allegroscore', 'node 22', 260, 'uptodate', [UNDO, BAK, T19]),
        ('android-build', '22.04', 100, 'built', [PARTB, T19]),
        ('claude-workstation', '22.04', 300, 'built', [PARTB, T19]),
        ('flaresolverr', 'v3.5.2', 20, 'uptodate' if not examples else 'pinned', [NODATA, T19]),
        ('freellmapi', 'v0.16.78', 190, 'uptodate', [UNDO, BAK, T19]),
        ('jellyfin', '12.4-ls64', 270, 'uptodate' if not examples else 'auto', [UNDO, BAK, TNO]),
        ('prowlarr', '3.1.0-ls173', 40, 'uptodate' if not examples else 'unknown', [UNDO, BAK, T19]),
        ('qbittorrent', '5.3.1-ls494', 120, 'uptodate', [UNDO, BAK, T19]),
        ('uptime-kuma', '2', 350, 'uptodate', [UNDO, BAK, T19]),
    ]
    if examples:
        rest = [r for r in rest if r[0] not in ('freellmapi', 'uptime-kuma')] + [('gluetun', 'latest', 150, 'updated', [UNDO, BAK, TVPN])]
        rest.sort()
    sect1 = 'Needs you' if examples else 'Updates ready'
    out = f'<div class="sect">{sect1}</div>' + top.replace('</div></a>', '</div></a>', 1)
    if not examples:
        out = out.replace(f'{ST["ready"]}</div></a>', f'{ST["ready"]}{UPD_BTN}</div></a>')
    out += '<div class="sect">Up to date</div>' + ''.join(arow(*r) for r in rest)
    out += ('<div class="sect">Other protected folders</div>'
            + arow('tailscale', 'folder · no app', 210, 'uptodate', [UNDO, BAK]).replace(ST['uptodate'], '')
            + arow('media-mover', 'folder · script', 80, 'uptodate', [UNDO, BAK]).replace(ST['uptodate'], '')
            + arow('compose files', '7 folders', 230, 'uptodate', [UNDO, BAK]).replace(ST['uptodate'], ''))
    return f'<div class="list">{out}</div>'

def update_card(v):
    sel = (f'<label class="small muted" for="mode-{v}">When a new version comes out</label>'
           f'<select id="mode-{v}"><option>Tell me</option><option>Update by itself</option><option>Stay on this version</option></select>')
    safe = f'<p class="safe">{use("f-shield")}<span>An undo point is saved first. If holyarrs doesn’t start properly, it is put back by itself.</span></p>'
    if v == 'ready':
        body = (f'<div class="hstack" style="justify-content:space-between"><div><b style="font-size:16px">A new version is ready</b>'
                f'<div class="small muted">Found today 06:30 · <a href="#">What changed {use("f-ext", "i")}</a></div></div>'
                f'<button class="btn pri" data-toggle="#upd-ready" onclick="document.getElementById(\'upd-updating\').classList.remove(\'hidden\')">{use("s-up-o")}Update now</button></div>'
                + safe + f'<div class="stack" style="gap:4px;max-width:340px">{sel}</div>')
    elif v == 'updating':
        body = (f'<div class="hstack"><span class="chip run">{use("s-sync", "i spin")}Updating holyarrs</span><span class="small muted">about a minute</span></div>'
                '<div class="stepper" role="progressbar" aria-valuemin="1" aria-valuemax="4" aria-valuenow="3" aria-valuetext="Step 3 of 4: restarting">'
                '<div class="done"><i></i>Download</div><div class="done"><i></i>Undo point saved</div><div class="now"><i></i>Restarting</div><div><i></i>Checking it works</div></div>'
                + safe +
                '<details><summary class="small">Show steps</summary><div class="log">18:09:16  kept the current version (to put back if needed)\n18:09:16  downloading the new version\n'
                '18:09:19  download finished (212 MB)\n18:09:19  stopped holyarrs\n18:09:19  saving an undo point of 1 data folder\n18:09:20  undo point saved\n18:09:20  starting holyarrs from the new version…</div></details>')
    elif v == 'done':
        body = (f'<div class="note ok">{use("s-ok")}<span><b>Updated to 1.4.9.</b> It started and passed its health check. <button class="btn sm" style="margin-left:6px" data-more>{use("s-undo")}Undo{UNDO_DLG}</button></span></div>'
                f'<div class="stack" style="gap:4px;max-width:340px">{sel}</div>')
    else:
        body = (f'<div class="note" style="background:var(--teal-tint)">{use("s-undo", "i c-teal")}<span><b>1.4.9 didn’t start, so holyarrs was put back to 1.4.8 by itself.</b> '
                'Its data is as it was at 06:31. It won’t try 1.4.9 again; you’ll be told when a newer version appears.</span></div>'
                '<details><summary class="small">Show what happened</summary><div class="log">06:31:02  downloading the new version\n06:31:09  undo point saved\n06:31:10  starting holyarrs 1.4.9\n'
                '06:33:10  not healthy after 2 minutes\n06:33:11  putting back 1.4.8 and its data\n06:33:20  holyarrs 1.4.8 is healthy</div></details>')
    return (f'<section class="card ucard stack" id="upd-{v}" data-upd="{v}" style="gap:12px"><h2>{use("f-upd")}Update</h2>{body}</section>')

UNDO_DLG = (f'<template class="more"><h2 class="h2" style="font-size:18px;margin-bottom:8px">{use("s-undo", "i c-teal")} Undo the update of holyarrs?</h2>'
            '<p class="muted" style="margin-bottom:10px">From yesterday 18:09 (1.4.7 → 1.4.8).</p>'
            '<div class="stack"><label class="radio"><input type="radio" name="u" checked><span><b>Everything (recommended)</b><br><span class="small muted">Version 1.4.7 and its data as it was at 18:09. What holyarrs saved since then is set aside as a hidden copy you can remove later.</span></span></label>'
            '<label class="radio"><input type="radio" name="u"><span><b>Old version only</b><br><span class="small muted">Keep today’s data.</span></span></label></div>'
            '<p class="small muted" style="margin-top:8px">holyarrs is stopped for about a minute.</p>'
            f'<div class="hstack" style="margin-top:12px"><button class="btn pri">{use("s-undo")}Undo update</button></div></template>')

PUTBACK_DLG = (f'<template class="more"><h2 class="h2" style="font-size:18px;margin-bottom:8px">{use("f-history", "i c-pri")} Put holyarrs back to an undo point?</h2>'
               '<div class="stack">' + ''.join(f'<label class="radio"><input type="radio" name="p"{" checked" if i == 0 else ""}><span><b>{t}</b><br><span class="small muted">{s}</span></span></label>'
                                              for i, (t, s) in enumerate([('Today 04:05', '4 hours ago'), ('Yesterday 22:05', '10 hours ago'), ('Yesterday 18:09 · before update', 'version 1.4.7')])) +
               '</div><p class="small" style="margin-top:10px">holyarrs is stopped, its folder goes back to that moment, and it starts again. The folder as it is now is kept as a hidden copy, so you can change your mind.</p>'
               f'<div class="hstack" style="margin-top:12px"><button class="btn pri">Put back</button></div></template>')

def detail(show_back=True, variants=('ready',)):
    back = f'<a class="backlink phone-only" href="apps.html">{use("f-back")}Apps</a>' if show_back else ''
    upd = ''.join(update_card(v).replace('class="card', 'class="card' + ('' if i == 0 else ' hidden'), 1) for i, v in enumerate(variants))
    return (back +
        f'<div class="apphdr"><span class="av" style="--h:28">H</span><div class="grow"><h2>holyarrs</h2><div class="small muted">Running · version 1.4.8 · holyarrs/holyarrs:latest</div></div>{ST["ready"]}</div>'
        + upd +
        '<div class="twocol">'
        f'<section class="card stack" style="gap:8px"><h2>{use("f-history")}Undo points</h2>'
        '<p class="small muted">8 kept · one every 6 hours · on NVME_raid1 (same disks)</p><div>'
        f'<div class="undo">{use("f-history")}<span>Today 04:05</span><span class="small muted">4 h ago</span></div>'
        f'<div class="undo">{use("f-history")}<span>Yesterday 22:05</span><span class="small muted">10 h ago</span></div>'
        f'<div class="undo">{use("s-up-o")}<span>Yesterday 18:09 <span class="chip neu" style="margin-left:4px">before update</span></span><span class="small muted">1.4.7</span></div>'
        f'<div class="undo">{use("f-history")}<span>Yesterday 16:05</span><span class="small muted"></span></div></div>'
        f'<div class="hstack"><a class="btn tonal sm" href="recovery.html#files">{use("f-file")}Get files back</a><button class="btn sm" data-more>Put back…{PUTBACK_DLG}</button><button class="btn text sm">{use("f-camera")}Save one now</button></div></section>'
        f'<section class="card stack" style="gap:8px"><h2>{use("f-cloud")}Backups</h2>'
        f'<div class="hstack" style="gap:6px">{OK("Local copy · today 03:30")}{OK("Off-site · today 03:33")}</div>'
        '<div class="stack" style="gap:4px;max-width:340px"><label class="small muted" for="bm">During the nightly backup</label><select id="bm"><option>Pause for about a second (recommended)</option><option>Keep running</option><option>Stop for the whole backup</option></select></div>'
        f'<div class="hstack"><a class="btn tonal sm" href="recovery.html#files">Restore from a backup…</a><a class="btn text sm" href="recovery.html#app">Put the whole app back…</a></div></section>'
        f'<section class="card stack" style="gap:8px"><h2>{use("f-test")}Test restore</h2>'
        f'<div>{DASH("Not tested yet")}</div><p class="small muted">holyarrs is in the nightly line (one app a night), so expect it within 2 nights. A test restores its data into a spare folder and starts a copy with no network. Your live app is not touched.</p>'
        '<div><button class="btn tonal sm">Test now</button></div></section>'
        f'<section class="card stack" style="gap:4px"><h2>{use("f-timeline")}History</h2><div class="tl">'
        f'<div class="ev">{use("s-up-o", "i c-ok")}<div><b>Updated 1.4.7 → 1.4.8</b> <span class="small muted">· yesterday 18:09 · by you</span><div class="small muted">Started fine in 6 seconds.</div>'
        f'<div class="hstack" style="margin-top:4px"><button class="btn text sm" data-more>{use("s-undo")}Undo this update{UNDO_DLG}</button><details><summary class="small">Show steps</summary><div class="log">18:09:16  kept the current version\n18:09:19  download finished\n18:09:19  stopped holyarrs\n18:09:20  undo point saved\n18:09:25  holyarrs is healthy</div></details></div></div></div>'
        f'<div class="ev">{use("f-history", "i c-neu")}<div><b>Undo points set up</b> <span class="small muted">· 16 Dec 21:28</span><div class="small muted">holyarrs restarted once. The old folder is still kept (see Advanced).</div></div></div>'
        '</div></section></div>'
        f'<section class="card"><details><summary>{use("f-tune", "i c-pri")}Advanced</summary><div class="stack" style="gap:10px;margin-top:8px">'
        '<div class="kv"><span class="muted">Data folder</span><span class="mono">/mnt/NVME_raid1/appdata/holyarrs</span><span class="muted">Ready for undo points</span><span>Yes <span class="muted small">(subvolume)</span></span>'
        '<span class="muted">Set up from</span><span>a compose file</span><span class="muted">Undo point schedule</span><span>every 6 h · keep 4 recent, 7 daily, 4 weekly</span></div>'
        f'<div class="note neu">{use("f-folder")}<span>Old copy kept from 16 Dec (before undo points were set up). <button class="btn text sm danger">Remove</button></span></div>'
        '<div><button class="btn text sm danger">Delete all undo points…</button></div></div></details></section>')

body = APPS_CSS + '''<div class="stage"><div class="device">{{TOP:apps}}<main class="main" id="main">
<div class="hstack" style="justify-content:space-between"><div><h2 class="h2" style="font-size:20px">Apps</h2><div class="small muted">Checked today 06:30 · <b style="color:var(--text)">2 updates ready</b></div></div>
<div class="hstack"><button class="btn sm">''' + use('f-search') + '''Check now</button><button class="btn pri sm">''' + use('s-up-o') + '''Update both</button></div></div>
<p class="safe">''' + use('f-shield') + '''<span>Every update saves an undo point first. If an app doesn’t start properly, it is put back by itself.</span></p>
<div class="ld"><div class="stack" style="gap:8px">
<div class="filters" data-choice=".list .arow"><button aria-pressed="true" data-show=".arow">All 11</button><button aria-pressed="false" data-show=".r-upd">Updates 2</button><button aria-pressed="false" data-show=".r-look">Needs a look 0</button></div>
<div class="card" style="padding:6px" id="listToday">''' + app_list() + '''</div>
<div class="card hidden" style="padding:6px" id="listEx">''' + app_list(True) + '''</div>
<div class="tiny muted" style="padding:0 6px">Tip: on a phone, a tap opens the app page full-screen; on a computer it opens on the right.</div>
</div><div class="detail">''' + detail(False) + '''</div></div>
</main>{{BOTTOM:apps}}</div></div>'''
tools = '<span class="grp"><button onclick="document.getElementById(\'listToday\').classList.toggle(\'hidden\');document.getElementById(\'listEx\').classList.toggle(\'hidden\');this.setAttribute(\'aria-pressed\',this.getAttribute(\'aria-pressed\')===\'true\'?\'false\':\'true\')" aria-pressed="false">Show example states</button></span>'
page('apps.html', 'Apps list', body, tools)

dtools = ('<span class="grp"><span>Update card</span>'
          + ''.join(f'<button data-upd-show="{k}" aria-pressed="{"true" if k == "ready" else "false"}">{t}</button>' for k, t in [('ready', 'Ready'), ('updating', 'Updating'), ('done', 'Done'), ('rolled', 'Put back by itself')])
          + '</span>')
dscript = '''<script>
document.querySelectorAll('[data-upd-show]').forEach(function(b){b.addEventListener('click',function(){
  var v=b.getAttribute('data-upd-show');
  document.querySelectorAll('[data-upd]').forEach(function(c){c.classList.toggle('hidden', c.getAttribute('data-upd')!==v);});
  document.querySelectorAll('[data-upd-show]').forEach(function(x){x.setAttribute('aria-pressed', x===b?'true':'false');});
});});
(function(){var m=location.hash.match(/updating|done|rolled/); if(m){var b=document.querySelector('[data-upd-show="'+m[0]+'"]'); if(b) b.click();}})();
</script>'''
dbody = APPS_CSS + '''<div class="stage"><div class="device">{{TOP:apps}}<main class="main" id="main" style="max-width:1000px;width:100%;margin:0 auto">''' + \
    detail(True, ('ready', 'updating', 'done', 'rolled')) + '''</main>{{BOTTOM:apps}}</div></div>''' + dscript
page('app-detail.html', 'App page: holyarrs', dbody, dtools)
