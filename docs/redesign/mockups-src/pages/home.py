# Home A, Home B and the side-by-side chooser.

HOME_CSS = '''<style>
.flow { display:grid; gap:10px; }
.flow .arrow { display:grid; place-items:center; color:var(--text2); }
.flow .arrow svg { width:22px; height:22px; transform:rotate(90deg); }
@container app (min-width:900px) { .flow { grid-template-columns:1fr 28px 1fr 28px 1fr; align-items:stretch; } .flow .arrow svg { transform:none; } }
.node { background:var(--surface); border:1px solid var(--border); border-radius:14px; padding:14px; box-shadow:var(--shadow); min-width:0; }
.node .head { display:flex; gap:12px; align-items:center; margin-bottom:8px; }
.node .big { width:48px; height:48px; border-radius:50%; display:grid; place-items:center; background:var(--primary-tint); color:var(--primary); flex:none; }
.node .big svg { width:28px; height:28px; }
.node .n { font-size:20px; font-weight:700; line-height:1.1; }
.mini { display:grid; grid-template-columns:20px 1fr auto; gap:8px; align-items:center; padding:7px 0; border-top:1px solid var(--border); font-size:13px; }
.mini > svg { width:18px; height:18px; color:var(--text2); }
.mini .t { min-width:0; }
.mini .t small { display:block; color:var(--text2); font-size:11.5px; }
.mini .s svg { width:18px; height:18px; display:block; }
.upd-row .av { --h:200; }
.bands { display:grid; gap:6px; }
.band { display:grid; gap:10px; padding:12px; border-radius:14px; background:var(--surface2); }
.band .bl { display:flex; align-items:center; gap:10px; }
.band .bl svg { width:26px; height:26px; color:var(--primary); }
.band .bl b { font-size:15px; display:block; }
.band .bl span { font-size:12px; color:var(--text2); }
.bands .strip { grid-template-columns:repeat(4, minmax(0,1fr)); }
.bands .down { display:grid; place-items:center; color:var(--text2); height:18px; }
.bands .down svg { width:18px; height:18px; }
@container app (min-width:900px) { .band { grid-template-columns:170px 1fr; align-items:center; } .bands .strip { grid-template-columns:repeat(8, minmax(0,1fr)); } }
</style>'''

def updates_card():
    return f'''<section class="card" aria-labelledby="updh">
  <div class="hstack" style="justify-content:space-between"><h2 class="h2" id="updh">{use('s-up','i c-pri')} 2 updates ready</h2><a class="btn text sm" href="apps.html">All apps {use('f-chev')}</a></div>
  <p class="safe" style="margin:6px 0 4px">{use('f-shield')}<span>An undo point is saved first. If an app doesn’t start properly, it is put back by itself.</span></p>
  <div class="row upd-row"><span class="av" style="--h:28">H</span><div class="grow"><b>holyarrs</b> <span class="muted small">1.4.8</span><div class="small muted">New version found today 06:30</div></div><a class="btn pri sm" href="app-detail.html#updating">{use('s-up-o')}Update</a></div>
  <div class="row upd-row"><span class="av" style="--h:150">G</span><div class="grow"><b>gluetun</b> <span class="muted small">latest</span><div class="small muted">Also restarts qbittorrent, prowlarr, flaresolverr</div></div><button class="btn pri sm">{use('s-up-o')}Update…</button></div>
  <div class="row"><div class="facts">{use('s-check','i c-neu')}<span>9 apps up to date · checked today 06:30</span></div></div>
</section>'''

def mini(sym, name, sub, state):
    return f'<div class="mini">{use(sym)}<span class="t">{name}<small>{sub}</small></span><span class="s">{state}</span></div>'

okb = lambda: use('s-ok', 'i c-ok', 'working')
seal = lambda: use('s-seal', 'i c-ok', 'tested')
dash = lambda: use('s-seal-dash', 'i c-neu', 'not tested yet')
part = lambda: use('s-partial', 'i c-neu', 'partly tested')
pau = lambda: use('s-pause', 'i c-neu', 'waiting')
offb = lambda: '<span class="chip plain tiny muted">Not in use</span>'

SEG_TODAY = '<div class="seg" aria-hidden="true"><i class="p"></i><i class="p"></i><i class="p"></i><i class="h"></i><i class="w"></i><i class="n"></i><i class="n"></i><i class="n"></i><i class="n"></i></div>'

def path_a():
    protect = (mini('f-history', 'Undo points', '15 folders · newest 04:05', okb()) + mini('f-db', 'Local backup', 'HDD_raid1 · today 03:30', okb())
               + mini('f-cloud', 'Off-site copy', 'OneDrive · today 03:33', okb()) + mini('f-disks2', 'Mirrored disks', '2 pools · 4 disks', okb())
               + mini('f-usb', 'Spare boot flash', 'synced 07:00', okb()) + mini('f-cloud-lock', 'Off-site flash copy', 'today 05:47', okb()))
    test = (f'<div class="conf" style="margin-bottom:6px">{SEG_TODAY}<span class="small muted">3 passed · 1 partly · 1 waiting · 4 not yet</span></div>'
            + mini('f-disks2', 'Spare flash comparison', 'today 07:00 · weekly', seal()) + mini('f-db', 'New pool test', '19 Dec · monthly', seal())
            + mini('f-file', 'Spot check', '19 Dec · monthly', seal()) + mini('f-apps', 'App test restores', '8 of 9 apps · one a night', part())
            + mini('f-tune', 'Settings test', 'waiting for the library copy', pau()) + mini('f-cloud', 'Off-site test', 'first Fri 25 Dec', dash())
            + mini('f-disk', 'Disk check', 'first Wed 23 Dec (MOS)', dash()) + mini('f-cloud-lock', 'Flash copy check', 'first 3 Jan', dash())
            + mini('f-key', 'Password check', 'when you choose', dash()) + mini('f-restart', 'Boot test', 'switched off', offb()))
    recover = (mini('f-appbreak', 'An app breaks', 'undo point → back in seconds', okb()) + mini('f-disk', 'A disk dies', 'keeps running on its mirror; swap the disk', okb())
               + mini('f-db-off', 'A whole pool is lost', 'new disks; apps restore by themselves', okb()) + mini('f-usb', 'The boot flash dies', 'pick the spare in the boot menu', okb())
               + mini('f-gear-off', 'NAS settings are lost', 'restore from last night', okb()) + mini('f-house-bolt', 'Everything is lost', 'guide in OneDrive + your password', okb()))
    node = lambda sym, title, n, sub, body, extra='': (f'<div class="node"><div class="head"><span class="big">{use(sym)}</span><div><div class="n">{n}</div>'
                                                      f'<div class="small muted"><b style="color:var(--text)">{title}</b> · {sub}</div></div></div>{body}{extra}</div>')
    arrow = f'<div class="arrow">{use("f-arrow")}</div>'
    return (f'<section aria-labelledby="pathh" class="stack" style="gap:10px"><h2 class="h2" id="pathh">How you are covered</h2><div class="flow">'
            + node('f-shield', 'Protect', '6 copies', 'what is kept safe', protect) + arrow
            + node('f-test', 'Test', '3 of 9', 'how we know it works', test) + arrow
            + node('f-buoy', 'Recover', '6 ways back', 'if something breaks', recover, '<a class="btn tonal sm" style="margin-top:10px" href="recovery.html">Open the recovery guide</a>')
            + '</div></section>')

def status_card_a(k):
    return (f'<section class="card stack" style="gap:14px" aria-label="Status">{summary(k)}{strip(k)}'
            '<div class="hstack small" style="justify-content:space-between"><a class="legend-link" href="status-states.html">What do the symbols mean?</a>'
            '<span class="muted">Tap a tile for details</span></div></section>')

body_a = HOME_CSS + '''<div class="stage"><div class="device">{{TOP:home}}<main class="main" id="main">''' + scen_blocks(status_card_a) + updates_card() + path_a() + \
    '<p class="tiny muted">Checked 08:10 · refreshes by itself</p></main>{{BOTTOM:home}}</div></div>'
page('home-a.html', 'Home A: strip then path', body_a, scen_select())

# ---------------- Home B: the strip is the path
RISKS = [('app', 'App breaks', 'f-appbreak', 'An app breaks', 'Put it back from an undo point in seconds, or from last night’s backup.', ['Undo points', 'Safe updates', 'App test restores']),
         ('disk', 'Disk dies', 'f-disk', 'A disk dies', 'The pool keeps running on the other disk. Swap the dead disk; nothing is lost.', ['Mirrored disks', 'Disk health', 'Disk check']),
         ('pool', 'Pool lost', 'f-db-off', 'A whole pool is lost', 'Put in new disks, make the pool in MOS; apps and data restore themselves.', ['Local backup', 'New pool test', 'Rebuild plan']),
         ('flash', 'Flash dies', 'f-usb', 'The boot flash dies', 'Restart and pick the spare stick (MOS_BACKUP) in the boot menu.', ['Spare boot flash', 'Weekly comparison', 'Boot test']),
         ('cfg', 'Settings lost', 'f-gear-off', 'NAS settings are lost', 'Restore the boot flash files and Docker settings from last night.', ['Local backup', 'Settings test restore']),
         ('all', 'All lost', 'f-house-bolt', 'Everything is lost', 'Follow the guide in OneDrive with your password; the NAS rebuilds itself.', ['Off-site copy', 'Off-site flash copy', 'Password check'])]

def risk_state(k, rid):
    if k == 'prob' and rid == 'disk': return 'bad', 'One disk is missing now'
    if k == 'attn' and rid == 'all': return 'warn', 'Off-site copy is late'
    if k == 'first' and rid in ('flash', 'all'): return 'off', ''
    if k == 'first': return 'wait', ''
    return 'ok', ''

def risk_tile(k, r):
    rid, short, sym, title, what, guards = r
    st, why = risk_state(k, rid)
    cls = 'tile' + {'off': ' off', 'warn': ' warn', 'bad': ' bad'}.get(st, '')
    badge = '' if st == 'off' else use({'ok': 's-ok', 'wait': 's-clock', 'warn': 's-warn', 'bad': 's-bad'}[st], 'badge ' + {'ok': 'c-ok', 'wait': 'c-neu', 'warn': 'c-warn', 'bad': 'c-bad'}[st])
    word = {'off': 'Not covered', 'warn': 'Weaker', 'bad': 'At risk'}.get(st, '')
    more = (f'<template class="more"><h2 class="h2" style="font-size:18px;margin-bottom:6px">{use(sym, "i c-pri")} {title}</h2>'
            f'<p style="margin-bottom:10px"><b>What would happen:</b> {what}</p>' + (f'<p class="small" style="margin-bottom:8px">{why}</p>' if why else '')
            + '<p class="small muted" style="margin-bottom:4px">Covered by</p><div class="stack" style="gap:4px">' + ''.join(f'<span>{OK(g)}</span>' for g in guards) + '</div>'
            + '<div class="hstack" style="margin-top:14px"><a class="btn tonal" href="recovery.html">Open the recovery guide</a></div></template>')
    label = {'off': 'not covered', 'ok': 'way back ready', 'wait': 'starting', 'warn': 'weaker', 'bad': 'at risk'}[st]
    return (f'<button class="{cls}" type="button" data-more aria-label="{title}: {label}">{badge}<span class="sym">{use(sym)}</span>'
            f'<span class="lbl">{short}</span>' + (f'<span class="word">{word}</span>' if word else '') + more + '</button>')

def status_card_b(k):
    seg = SEG_TODAY if k not in ('all',) else '<div class="seg" aria-hidden="true">' + '<i class="p"></i>' * 9 + '</div>'
    return (f'<section class="card stack" style="gap:12px" aria-label="Status">{summary(k)}<div class="bands">'
            f'<div class="band"><div class="bl">{use("f-shield")}<div><b>Protect</b><span>what is kept safe</span></div></div>'
            + strip(k, ['upd', 'undo', 'local', 'off', 'disks', 'spare', 'flash', 'heat']) + '</div>'
            f'<div class="down">{use("f-down")}</div>'
            f'<div class="band"><div class="bl">{use("f-test")}<div><b>Test</b><span>how we know it works</span></div></div><div class="stack" style="gap:8px">'
            + strip(k, ['tests', 'boot', 'pw']) + f'<div class="conf">{seg}<span class="tiny muted">Tested 3 of 9 · newest today 07:00</span></div></div></div>'
            f'<div class="down">{use("f-down")}</div>'
            f'<div class="band"><div class="bl">{use("f-buoy")}<div><b>Recover</b><span>ways back if it breaks</span></div></div>'
            '<div class="strip">' + ''.join(risk_tile(k, r) for r in RISKS) + '</div></div>'
            '</div><div class="hstack small" style="justify-content:space-between"><a href="status-states.html">What do the symbols mean?</a><a href="recovery.html">Recovery guide</a></div></section>')

body_b = HOME_CSS + '''<div class="stage"><div class="device">{{TOP:home}}<main class="main" id="main">''' + scen_blocks(status_card_b) + updates_card() + \
    '<p class="tiny muted">Checked 08:10 · refreshes by itself</p></main>{{BOTTOM:home}}</div></div>'
page('home-b.html', 'Home B: strip as path', body_b, scen_select())

# ---------------- chooser
choose = '''<style>
.cmp { display:grid; gap:16px; padding:16px; grid-template-columns:repeat(auto-fit, minmax(380px, 1fr)); }
.cmp figure { margin:0; background:var(--surface); border:1px solid var(--border); border-radius:14px; padding:12px; }
.cmp figcaption { display:flex; justify-content:space-between; align-items:baseline; gap:8px; margin-bottom:8px; flex-wrap:wrap; }
.cmp iframe { width:376px; max-width:100%; height:760px; border:8px solid #1d2127; border-radius:28px; display:block; margin:0 auto; background:var(--bg); }
.cmp ul { margin:8px 0 0; padding-left:18px; font-size:13px; }
.intro { padding:16px 16px 0; max-width:900px; }
</style>
<div class="intro"><h1 style="font-size:22px;margin-bottom:6px">Home: choose A or B</h1>
<p class="muted">Both lead with the status strip: one tile per feature, colour + symbol + tick, greyed out when not in use. They differ in how the strip and the Protect → Test → Recover path are arranged. Each frame is a real 360 px phone view; open one full size to try the computer layout and the state switcher.</p></div>
<div class="cmp">
 <figure><figcaption><b>A · Strip, then the path</b><span><span class="chip ok">''' + use('s-ok') + '''Recommended</span> <a href="home-a.html">Open full size</a></span></figcaption>
 <iframe src="home-a.html#w=fit" title="Home A at phone width"></iframe>
 <ul><li>Every tile has one fixed place: the fastest glance.</li><li>The story (Protect → Test → Recover) sits below as three linked boxes.</li></ul></figure>
 <figure><figcaption><b>B · The strip is the path</b><a href="home-b.html">Open full size</a></figcaption>
 <iframe src="home-b.html#w=fit" title="Home B at phone width"></iframe>
 <ul><li>Tiles are sorted into Protect, Test and Recover bands.</li><li>Explains more, but is longer on a phone.</li></ul></figure>
 <figure><figcaption><b>Map · a picture of the NAS</b><a href="home-map.html">Open full size</a></figcaption>
 <iframe src="home-map.html#w=fit" title="System map at phone width"></iframe>
 <ul><li>The NAS, its flashes, mirrored disks, app groups and the cloud, with status on every object and line.</li><li>Has a Map / Tiles switch.</li></ul></figure>
 <figure><figcaption><b>Dashboard widget</b><a href="status-states.html#widget">All widget states</a></figcaption>
 <div class="force-light" style="padding:12px;border-radius:12px">WIDGET</div></figure>
</div>'''
page('home.html', 'Home: compare A and B', choose.replace('WIDGET', widget('today')))
