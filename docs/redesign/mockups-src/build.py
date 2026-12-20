#!/usr/bin/env python3
"""Assembles the self-contained mockups in docs/redesign/mockups from parts/ (no network, no side effects elsewhere)."""
import re, os, html

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'mockups')
BASE = open(os.path.join(HERE, 'parts/base.html')).read()
FOOT = open(os.path.join(HERE, 'parts/foot.html')).read()

def use(sym, cls='i', label=None, extra=''):
    a = f' role="img" aria-label="{html.escape(label)}"' if label else ' aria-hidden="true"'
    return f'<svg class="{cls}"{a}{extra}><use href="#{sym}"/></svg>'

# ---------------------------------------------------------------- chrome
NAV = [('home', 'Home', 'f-home', 'home-a.html'), ('apps', 'Apps', 'f-apps', 'apps.html'),
       ('restore', 'Restore', 'f-restore', 'recovery.html'), ('settings', 'Settings', 'f-tune', 'settings.html')]

CUR = ' aria-current="page"'
HID = ' class="hidden"'

def top(active, when='Checked 08:10'):
    tabs = ''.join(
        f'<a href="{h}"{CUR if k == active else ""}>{use(i)}{l}'
        + (' <span class="count" aria-label="2 updates ready">2</span>' if k == 'apps' else '') + '</a>'
        for k, l, i, h in NAV)
    return ('<div class="mos"><span class="logo">M</span><span>MOS</span><span>›</span><span>Plugins</span><span>›</span>'
            '<span style="color:var(--text)">Backup &amp; recovery</span></div>'
            f'<header class="apphead"><h1>Backup &amp; recovery</h1><span class="spacer"></span><span class="when">{when}</span></header>'
            f'<nav class="tabs" aria-label="Sections">{tabs}</nav>')

def bottom(active):
    items = ''.join(
        f'<a href="{h}"{CUR if k == active else ""}><span class="pill">{use(i)}'
        + ('<span class="count" aria-label="2 updates ready">2</span>' if k == 'apps' else '') + f'</span>{l}</a>'
        for k, l, i, h in NAV)
    return f'<nav class="bnav" aria-label="Sections">{items}</nav>'

# ---------------------------------------------------------------- chips
def chip(kind, sym, text, extra=''):
    return f'<span class="chip {kind} {extra}">{use(sym)}{text}</span>'

OK = lambda t: chip('ok', 's-ok', t)
NEU = lambda sym, t: chip('neu', sym, t)
SEAL = lambda t: chip('ok', 's-seal', t)
DASH = lambda t: chip('neu', 's-seal-dash', t)
PART = lambda t: chip('neu', 's-partial', t)
PAUSE = lambda t: chip('neu', 's-pause', t)
WARN = lambda t: chip('warn', 's-warn', t)
BAD = lambda t: chip('bad', 's-bad', t)
INFO = lambda t: chip('info', 's-info', t)
RUN = lambda t: f'<span class="chip run">{use("s-sync", "i spin")}{t}</span>'
ON = lambda t='On': chip('neu', 's-toggle', t)
OFF = lambda t='Not in use': chip('neu', 's-toggle-off', t)

def facets(setup, working=None, tested=None):
    rows = [('Set up', setup)]
    if working: rows.append(('Working', working))
    if tested: rows.append(('Tested', tested))
    return '<div class="stack" style="gap:2px">' + ''.join(
        f'<div class="facet"><span>{k}</span><span class="hstack" style="gap:6px">{v}</span></div>' for k, v in rows) + '</div>'

# ---------------------------------------------------------------- tiles
# key: (label, symbol, sheet title, what it does)
TILES = [
    ('upd', 'Updates', 'f-upd', 'App updates', 'Checks every app for a new version each morning. You update with one tap: an undo point is saved first, and if the app does not start it is put back by itself.'),
    ('undo', 'Undo points', 'f-history', 'Undo points', 'Quick copies of each app’s data every 6 hours, kept on the same disks. Use them to undo a mistake in seconds.'),
    ('local', 'Local backup', 'f-db', 'Local backup', 'A full copy every night on HDD_raid1, a different pair of disks from your apps.'),
    ('off', 'Off-site', 'f-cloud', 'Off-site copy', 'A locked copy in OneDrive (MOS-NAS-Backups), safe from fire, theft or flood.'),
    ('disks', 'Disks', 'f-disks2', 'Mirrored disks', 'Each pool keeps the same data on two disks, so one disk can die without losing anything.'),
    ('spare', 'Spare flash', 'f-usb', 'Spare boot flash', 'A second boot stick inside the NAS, kept the same as the main one. If the main stick dies, the NAS can start from it.'),
    ('boot', 'Boot test', 'f-restart', 'Weekly boot test', 'Starts the NAS from the spare stick once a week, checks it, then switches back. The NAS is away for about 10 minutes on Saturday morning.'),
    ('flash', 'Flash copy', 'f-cloud-lock', 'Off-site flash copy', 'A locked copy of the boot flash kept with your off-site backup, so a new stick can be built even if the NAS is gone.'),
    ('tests', 'Test restores', 'f-test', 'Test restores', 'Practice restores into a spare folder, on a schedule, so you know the backups really work. They never touch your live files.'),
    ('pw', 'Password', 'f-key', 'Password check', 'You type the backup password from your password manager to prove it opens the backups. It is checked, then forgotten.'),
    ('heat', 'Heat', 'f-therm', 'Heat and power', 'Limits how fast the CPU may boost, so the NAS stays cool in its cupboard.'),
]
TD = {t[0]: t for t in TILES}

# state: dict(st=ok|run|wait|note|warn|bad|off|you, tm=None|ok|dash|part|pause|fail, word='', num='', body=html, btns=html)
TESTS_TODAY = ('<div class="stack" style="gap:4px">'
               + SEAL('New pool test · 19 Dec') + SEAL('Spot check · 19 Dec')
               + PART('App tests · 8 of 9 apps') + PAUSE('Settings test · waiting for the library copy')
               + DASH('Off-site test · first Fri 25 Dec') + DASH('Flash copy check · first 3 Jan') + '</div>')

TODAY = {
    'upd': dict(st='ok', num='2', body=facets(ON('Checks daily 06:30'), OK('Checked today 06:30'), None)
                + '<div class="facet"><span>Ready</span><span>' + chip('pri', 's-up', '2 updates: gluetun, holyarrs') + '</span></div>',
                btns='<a class="btn pri" href="apps.html">Open Apps</a>'),
    'undo': dict(st='ok', body=facets(ON('15 folders · every 6 h'), OK('Newest 04:05 · next 10:05'), NEU('s-person', 'Proven when you use one')),
                 btns='<a class="btn tonal" href="apps.html">Open Apps</a>'),
    'local': dict(st='ok', tm='part', body=facets(ON('HDD_raid1 · nightly 03:30'), OK('Today 03:30 · 17.1 GB · 5 kept'),
                  '<div class="stack" style="gap:4px">' + SEAL('New pool test · 19 Dec') + SEAL('Spot check · 19 Dec') + PART('App tests · 8 of 9 apps') + PAUSE('Settings test · waiting for the library copy') + '</div>'),
                  btns='<button class="btn tonal">Back up now</button>'),
    'off': dict(st='ok', tm='dash', body=facets(ON('OneDrive · nightly'), OK('Uploaded today 03:33'), DASH('Not tested yet · first test Fri 25 Dec')),
                btns='<button class="btn tonal">Test now</button>'),
    'disks': dict(st='ok', tm='dash', body=facets(ON('2 pools · 4 disks'), OK('All disks present and healthy'), DASH('Disk check: first run Wed 23 Dec (set in MOS)')),
                  btns='<button class="btn tonal">Open disks</button>'),
    'spare': dict(st='ok', tm='ok', body=facets(ON('SanDisk …2411'), OK('Synced today 07:00'), SEAL('Compared today 07:00 · 881 files match')),
                  btns='<button class="btn tonal">Open boot flash</button>'),
    'boot': dict(st='off', body=facets(OFF()) + '<p class="small muted" style="margin-top:6px">You start the first test yourself, near the NAS. After it passes, it runs by itself.</p>',
                 btns='<button class="btn pri">Turn on</button><button class="btn text">Don’t show this</button>'),
    'flash': dict(st='ok', tm='dash', body=facets(ON('Weekly · keeps 3'), OK('Made today 05:47 · 726 MB'), DASH('Not tested yet · first check 3 Jan')),
                  btns='<button class="btn tonal">Test now</button>'),
    'tests': dict(st='wait', tm='part', body=facets(ON('6 tests on a schedule'), NEU('s-clock', 'Running on schedule · 2 passed, 4 to come'), TESTS_TODAY),
                  btns='<button class="btn tonal">Test settings now</button>'),
    'pw': dict(st='you', tm='dash', body=facets(ON('Password is set'), None, DASH('Not checked yet · suggested once a year')),
               btns='<button class="btn tonal">Check now</button>'),
    'heat': dict(st='ok', body=facets(ON('Limited to 4.2 GHz'), OK('Applied at start · 52 °C now')),
                 btns='<a class="btn tonal" href="settings.html#nas">Change</a>'),
}

def merge(base, **over):
    d = {k: dict(v) for k, v in base.items()}
    for k, v in over.items():
        d[k] = {**d[k], **v}
    return d

ALLTESTED = merge(TODAY,
    local=dict(tm='ok'), off=dict(tm='ok', body=facets(ON('OneDrive · nightly'), OK('Uploaded today 03:33'), SEAL('Tested Fri 04:50 · 1,204 files match'))),
    disks=dict(tm='ok', body=facets(ON('2 pools · 4 disks'), OK('All disks present and healthy'), SEAL('Disk check Wed · no errors'))),
    flash=dict(tm='ok'), tests=dict(st='ok', tm='ok', body=facets(ON('6 tests on a schedule'), OK('All ran on time'), SEAL('All 6 passed · newest today 04:40'))),
    pw=dict(tm='ok', body=facets(ON('Password is set'), None, SEAL('Checked 2 Dec · opens the backups'))))
ATTN = merge(TODAY, off=dict(st='warn', word='Late', body=facets(ON('OneDrive · nightly'), WARN('Late: last upload Fri 03:33 (2 days)'), DASH('Not tested yet')),
                             btns='<button class="btn pri">Check the connection</button>'))
PROB = merge(TODAY, disks=dict(st='bad', word='Disk missing', body=facets(ON('2 pools · 4 disks'), BAD('NVME_raid1 is missing a disk'), DASH('Disk check: first run Wed 23 Dec')),
                               btns='<a class="btn pri" href="recovery.html">See what to do</a>'))
FIRST = merge(TODAY,
    upd=dict(num='', body=facets(ON('Checks daily 06:30'), NEU('s-clock', 'First check tomorrow 06:30'))),
    undo=dict(st='wait', body=facets(ON('Every 6 h'), NEU('s-clock', 'First ones within the hour'))),
    local=dict(st='wait', tm='dash', body=facets(ON('HDD_raid1 · nightly 03:30'), NEU('s-clock', 'First backup tonight 03:30'), DASH('Tests start after the first backup')),
               btns='<button class="btn pri">Back up now</button>'),
    off=dict(st='off', body=facets(OFF('Not set up')) + '<p class="small muted" style="margin-top:6px">Adds a copy away from home, safe from fire or theft.</p>',
             btns='<button class="btn pri">Set up</button><button class="btn text">Don’t show this</button>'),
    spare=dict(st='off', body=facets(OFF('Not set up')), btns='<button class="btn pri">Set up</button><button class="btn text">Don’t show this</button>'),
    flash=dict(st='off', body=facets(OFF('Not set up')) + '<p class="small muted" style="margin-top:6px">Needs an off-site copy first.</p>', btns='<button class="btn text">Don’t show this</button>'),
    tests=dict(st='wait', tm='dash', body=facets(ON('On'), NEU('s-clock', 'Start after the first backup'))),
    disks=dict(tm='dash'))
UPDATING = merge(TODAY, upd=dict(st='run', word='Updating', body=facets(ON('Checks daily 06:30'), RUN('Updating holyarrs · step 3 of 4'))))
ROLLED = merge(TODAY, upd=dict(st='note', body=facets(ON('Checks daily 06:30'), INFO('holyarrs 1.4.9 didn’t start, so it was put back to 1.4.8 by itself'))))
BACKINGUP = merge(TODAY, local=dict(st='run', body=facets(ON('HDD_raid1 · nightly 03:30'), RUN('Backing up now · 3 min'))))

SCEN = {
    'today': ('Today (calm: some tests not run yet)', TODAY),
    'count': ('Today, with a count in the line', TODAY),
    'all': ('Everything tested', ALLTESTED),
    'running': ('Backing up now', BACKINGUP),
    'updating': ('Updating an app', UPDATING),
    'rolled': ('Update put back by itself (note)', ROLLED),
    'attn': ('Needs attention: off-site late', ATTN),
    'prob': ('Problem: disk missing', PROB),
    'first': ('First day (several not in use)', FIRST),
}

SUMMARY = {
    'today': ('sh-ok', 'c-ok', 'Everything is protected', '10 of 11 in use · tested 3 of 9 · last backup 03:30', ''),
    'count': ('sh-ok', 'c-ok', 'Protected · 4 tests not run yet', '10 of 11 in use · last backup 03:30', ''),
    'all': ('sh-ok', 'c-ok', 'Everything is protected', '10 of 11 in use · tested 9 of 9 · last backup 03:30', ''),
    'running': ('sh-ok', 'c-ok', 'Everything is protected', '10 of 11 in use · tested 3 of 9', RUN('Backing up now · started 3 min ago')),
    'updating': ('sh-ok', 'c-ok', 'Everything is protected', '10 of 11 in use · tested 3 of 9', RUN('Updating holyarrs · step 3 of 4: restarting')),
    'rolled': ('sh-ok', 'c-ok', 'Everything is protected', '10 of 11 in use · tested 3 of 9',
               '<div class="note">' + use('s-info') + '<span>holyarrs 1.4.9 didn’t start, so it was put back to 1.4.8 by itself. <a href="app-detail.html">See holyarrs</a></span></div>'),
    'attn': ('sh-warn', 'c-warn', 'Needs attention: off-site copy late', 'Last upload Fri 03:33. Your local backup is fine.', '<button class="btn pri sm">Check the connection</button>'),
    'prob': ('sh-bad', 'c-bad', 'Problem: a disk is missing', 'NVME_raid1 runs on one disk. Your data is still there.', '<a class="btn pri sm" href="recovery.html">See what to do</a>'),
    'first': ('sh-o', 'c-info', 'Getting started', 'First backup tonight at 03:30 · 6 of 11 in use', '<button class="btn pri sm">Back up now</button>'),
}

BADGE = {'ok': ('s-ok', 'c-ok', 'working'), 'run': ('s-sync', 'c-run', 'running now'), 'wait': ('s-clock', 'c-neu', 'not run yet or waiting'),
         'note': ('s-info', 'c-info', 'note'), 'warn': ('s-warn', 'c-warn', 'needs attention'), 'bad': ('s-bad', 'c-bad', 'problem'),
         'you': ('s-person', 'c-neu', 'you choose when')}
TM = {'ok': ('s-seal', 'tm ok', 'tested'), 'dash': ('s-seal-dash', 'tm', 'not tested yet'), 'part': ('s-partial', 'tm', 'partly tested'),
      'pause': ('s-pause', 'tm', 'test waiting'), 'fail': ('s-warn', 'tm', 'test failed')}

def tile(key, s, uid):
    label, sym, title, what = TD[key][1:]
    st = s.get('st', 'ok')
    cls = 'tile' + {'off': ' off', 'warn': ' warn', 'bad': ' bad'}.get(st, '')
    aria = f'{title}: ' + ('not in use' if st == 'off' else BADGE[st][2]) + (f', {TM[s["tm"]][2]}' if s.get('tm') and st != 'off' else '')
    badge = ''
    if st != 'off':
        b = BADGE[st]
        badge = use(b[0], f'badge {b[1]}' + (' spin' if st == 'run' else ''))
    tm = use(TM[s['tm']][0], TM[s['tm']][1]) if s.get('tm') and st != 'off' else ''
    num = f'<span class="count num" aria-hidden="true">{s["num"]}</span>' if s.get('num') else ''
    word = s.get('word', 'Not in use' if st == 'off' else '')
    more = (f'<template class="more"><div class="hstack" style="gap:10px;margin-bottom:6px"><span class="sym-sm c-pri">{use(sym, "i")}</span>'
            f'<h2 class="h2" style="font-size:18px">{title}</h2></div><p class="muted" style="margin-bottom:10px">{what}</p>{s.get("body","")}'
            f'<div class="hstack" style="margin-top:14px">{s.get("btns","")}</div></template>')
    return (f'<button class="{cls}" type="button" aria-label="{html.escape(aria)}" data-more>{num}{badge}'
            f'<span class="sym">{use(sym)}{tm}</span><span class="lbl">{label}</span>'
            + (f'<span class="word">{word}</span>' if word else '') + f'{more}</button>')

def strip(scn, keys=None, cls='strip'):
    d = SCEN[scn][1]
    keys = keys or [t[0] for t in TILES]
    return f'<div class="{cls}">' + ''.join(tile(k, d[k], scn) for k in keys) + '</div>'

def summary(scn):
    sh, col, title, sub, extra = SUMMARY[scn]
    return (f'<div class="summary" role="status">{use(sh, "shield " + col)}<div class="grow"><h2>{title}</h2><div class="sub">{sub}</div></div></div>'
            + (f'<div>{extra}</div>' if extra else ''))

def scen_blocks(fn):
    """render one block per scenario; only the selected one is visible"""
    return ''.join(f'<div data-scn="{k}"{"" if k == "today" else HID}>{fn(k)}</div>' for k in SCEN)

def scen_select():
    opts = ''.join(f'<option value="{k}">{v[0]}</option>' for k, v in SCEN.items())
    return f'<span class="grp"><span>State</span><select id="scnSel" style="min-height:24px;font-size:12px;background:#1f2a36;color:#d8e0e8;border:1px solid #344457">{opts}</select></span>'

WSUM = {'today': ('Protected', 'Last backup 03:30 · both places'), 'count': ('Protected', '4 tests not run yet'), 'all': ('Protected', 'Last backup 03:30 · both places'),
        'running': ('Protected', 'Backing up now · 3 min'), 'updating': ('Protected', 'Updating holyarrs · step 3 of 4'),
        'rolled': ('Protected · 1 note', 'holyarrs update was put back by itself'), 'attn': ('Needs attention', 'Off-site copy late (2 days). Local is fine.'),
        'prob': ('Problem', 'NVME_raid1 is missing a disk'), 'first': ('Getting started', 'First backup tonight 03:30')}

def widget(k):
    sh, col = SUMMARY[k][0], SUMMARY[k][1]
    title, line = WSUM[k]
    d = SCEN[k][1]
    tiles = ''
    for key, label, sym, t, w in TILES:
        s = d[key]; st = s.get('st', 'ok')
        cls = 'wt' + {'off': ' off', 'warn': ' warn', 'bad': ' bad'}.get(st, '')
        b = '' if st == 'off' else use(BADGE[st][0], 'wb ' + BADGE[st][1])
        tiles += f'<span class="{cls}" title="{t}">{use(sym)}{b}</span>'
    upd = '' if k == 'first' else f'<div class="wl">{use("s-up", "i c-pri")}2 app updates ready</div>'
    return (f'<a class="widget" href="home-a.html" aria-label="Backup and recovery: {title}"><div class="w1">{use(sh, "shield " + col)}{title}{use("f-chev", "chev")}</div>'
            f'<div class="wl">{line}</div>{upd}<div class="wstrip" aria-hidden="true">{tiles}</div>'
            f'<div class="tiny muted">Tested 3 of 9 · next backup 03:30</div></a>')

# ---------------------------------------------------------------- page assembly
def render(body):
    def rep(m):
        kind, arg = m.group(1), m.group(2)
        if kind == 'TOP': return top(arg)
        if kind == 'BOTTOM': return bottom(arg)
        if kind == 'STRIP': return strip(arg)
        if kind == 'SUMMARY': return summary(arg)
        if kind == 'USE': return use(arg)
        raise KeyError(kind)
    return re.sub(r'\{\{(TOP|BOTTOM|STRIP|SUMMARY|USE):([\w\-]+)\}\}', rep, body)

def page(name, title, body, tools=''):
    out = BASE.replace('__TITLE__', title).replace('__TOOLS__', tools) + render(body) + FOOT
    open(os.path.join(OUT, name), 'w').write(out)
    print(name, len(out))

if __name__ == '__main__':
    import glob, sys
    only = sys.argv[1:]
    for p in sorted(glob.glob(os.path.join(HERE, 'pages/*.py'))):
        if only and os.path.basename(p)[:-3] not in only: continue
        g = dict(globals()); g['__name__'] = 'page'
        exec(compile(open(p).read(), p, 'exec'), g)
