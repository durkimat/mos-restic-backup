# status-states.html: every status state, light and dark side by side, plus the decision table.

G_CSS = '''<style>
.gallery { padding:16px; display:grid; gap:20px; max-width:1400px; margin:0 auto; }
.gallery > section > h2 { font-size:18px; margin-bottom:4px; }
.gallery > section > p { color:var(--text2); margin-bottom:10px; font-size:13px; max-width:900px; }
.duo { display:grid; gap:12px; }
@media (min-width:900px) { .duo { grid-template-columns:1fr 1fr; } }
.pane { container:app / inline-size; padding:14px; border-radius:14px; border:1px solid var(--border); background:var(--bg); color:var(--text); }
.pane > .cap { font-size:11px; font-weight:700; letter-spacing:.08em; text-transform:uppercase; color:var(--text2); margin-bottom:8px; }
.lgrid { display:grid; grid-template-columns:repeat(auto-fill, minmax(150px,1fr)); gap:10px; }
.lgrid figure { margin:0; display:grid; gap:6px; }
.lgrid figcaption { font-size:12px; color:var(--text2); }
.lgrid figcaption b { color:var(--text); display:block; font-size:12.5px; }
.lgrid .tile { width:96px; }
.sums { display:grid; gap:10px; }
.sums > div { background:var(--surface); border:1px solid var(--border); border-radius:12px; padding:12px; display:grid; gap:8px; }
.tbl { width:100%; border-collapse:collapse; font-size:13px; background:var(--surface); border-radius:12px; overflow:hidden; }
.tbl th, .tbl td { text-align:left; padding:8px 10px; border-top:1px solid var(--border); vertical-align:top; }
.tbl th { background:var(--surface2); font-size:12px; color:var(--text2); }
.tblwrap { overflow-x:auto; border:1px solid var(--border); border-radius:12px; }
.chips { display:flex; flex-wrap:wrap; gap:6px; }
.facetgrid { display:grid; gap:10px; }
.facetgrid > div { display:grid; gap:6px; }
.facetgrid b { font-size:13px; }
.wgrid { display:grid; grid-template-columns:repeat(auto-fill, minmax(260px,1fr)); gap:10px; }
.lvl { white-space:nowrap; }
</style>'''

def T(key, st, tm=None, word=None, num=None):
    s = dict(TODAY[key]); s.update(st=st)
    if tm is not None: s['tm'] = tm
    elif 'tm' in s and st in ('off',): s.pop('tm')
    if word is not None: s['word'] = word
    if num is not None: s['num'] = num
    return tile(key, s, 'g')

def fig(t, title, sub):
    return f'<figure>{t}<figcaption><b>{title}</b>{sub}</figcaption></figure>'

def legend():
    return ('<div class="lgrid">'
            + fig(T('off', 'ok', tm=''), 'In use, working', 'Green check in a circle')
            + fig(T('local', 'run', tm=''), 'Running now', 'Purple turning arrows')
            + fig(T('tests', 'wait', tm=''), 'Not run yet / waiting', 'Grey clock or pause. Calm.')
            + fig(T('pw', 'you', tm=''), 'You choose when', 'Grey person. Calm.')
            + fig(T('upd', 'note', tm=''), 'Note', 'Blue rounded square with i')
            + fig(T('off', 'warn', tm='', word='Late'), 'Needs attention', 'Amber triangle, tinted tile, 1 word')
            + fig(T('disks', 'bad', tm='', word='Disk missing'), 'Problem', 'Red octagon, thick red border')
            + fig(T('boot', 'off'), 'Not in use', 'Greyed, dashed, no badge, no colour')
            + '</div><div class="sep"></div><div class="lgrid">'
            + fig(T('spare', 'ok', tm='ok'), 'Tested', 'Green seal (bottom right)')
            + fig(T('off', 'ok', tm='dash'), 'Not tested yet', 'Dashed grey seal. Calm.')
            + fig(T('local', 'ok', tm='part'), 'Partly tested', 'Grey ring part-filled')
            + fig(T('tests', 'wait', tm='pause'), 'Test waiting', 'Grey pause')
            + fig(T('off', 'warn', tm='fail', word='Test failed'), 'Test failed', 'Amber triangle. The only test state that colours the tile.')
            + fig(T('upd', 'ok', num='2'), 'Count', 'Blue pill: updates ready (information)')
            + '</div>')

def sums():
    keys = ['today', 'count', 'rolled', 'running', 'attn', 'prob', 'first']
    extra = ('<div><div class="summary" role="status">' + use('sh-plus', 'shield c-pri') + '<div><h2>Not set up yet</h2><div class="sub">Choose where to keep your backups</div></div></div><div><button class="btn pri sm">Set up</button></div></div>'
             '<div><div class="summary" role="status">' + use('sh-q', 'shield c-neu') + '<div><h2>Can’t read the status right now</h2><div class="sub">The NAS did not answer. Not a data problem.</div></div></div><div><button class="btn sm">Retry</button></div></div>')
    return '<div class="sums">' + ''.join(f'<div>{summary(k)}</div>' for k in keys) + extra + '</div>'

def widgets():
    return '<div class="wgrid">' + ''.join(widget(k) for k in ['today', 'rolled', 'attn', 'prob', 'first', 'updating']) + '</div>'

def facetchips():
    return ('<div class="facetgrid">'
            '<div><b>Set up</b><div class="chips">' + ON('On') + OFF('Off') + chip('pri', 's-plus', 'Not set up · Set up') + chip('neu', 's-minus', 'Not available here') + chip('neu', 's-eyeoff', 'Hidden · Show again') + '</div></div>'
            '<div><b>Working</b><div class="chips">' + OK('Working · last run 03:30') + RUN('Running now') + PAUSE('Waiting for the library copy') + NEU('s-clock', 'First run tonight 03:30')
            + INFO('Missed once · tries again tonight') + WARN('Late: 2 days') + BAD('Missing a disk') + '</div></div>'
            '<div><b>Tested</b><div class="chips">' + SEAL('Tested 9 h ago · nightly') + chip('neu', 's-seal-o', 'Tested 12 days ago · weekly') + DASH('Not tested yet · first Fri 25 Dec')
            + PART('8 of 9 apps') + PAUSE('Waiting') + NEU('s-person', 'You test this · once a year') + NEU('s-cancel', 'Can’t be tested: VPN') + chip('info', 's-cal', 'Check due · weekly, 3 weeks ago')
            + WARN('Test failed · 2 files differ') + RUN('Testing now') + '</div></div>'
            '<div><b>App updates</b><div class="chips">' + chip('pri', 's-up', 'Update ready') + chip('neu', 's-check', 'Up to date') + '<span class="chip run">' + use('s-sync', 'i spin') + 'Updating · 2 of 4</span>'
            + chip('ok', 's-up-o', 'Updated 18:09') + chip('teal', 's-undo', 'Put back by itself') + BAD('Not running') + chip('neu', 's-bolt', 'Updates itself')
            + chip('neu', 's-pin', 'Stays on this version') + chip('neu', 's-tools', 'Built here') + chip('neu', 's-help', 'Couldn’t check') + chip('neu', 's-lock', 'Update in MOS') + '</div></div>'
            '</div>')

def duo(fn):
    return ('<div class="duo"><div class="pane force-light"><div class="cap">Light</div>' + fn() + '</div>'
            '<div class="pane force-dark"><div class="cap">Dark</div>' + fn() + '</div></div>')

ROWS = [
    ('P1', 'bad', 'NAS started from the spare boot flash', 'Problem: the NAS started from the spare boot flash.'),
    ('P2', 'bad', 'A pool is missing a disk, or is not mirrored', 'Problem: NVME_raid1 is missing a disk. Your data is still there.'),
    ('P3', 'bad', 'Disk error counters not zero / disk check found errors', 'Problem: the disks in HDD_raid1 report errors.'),
    ('P4', 'bad', 'No backup place has a success within 36 h (backups on)', 'Problem: nothing has been backed up for 3 days.'),
    ('P5', 'bad', 'A backup place failed its integrity check', 'Problem: the local copy failed its check.'),
    ('P6', 'bad', 'App down after update and could not be put back', 'Problem: holyarrs is not running after an update.'),
    ('A1', 'warn', 'Password check failed', 'Needs attention: your password does not open the backups.'),
    ('A2', 'warn', 'Latest run of any test FAILED', 'Needs attention: last night’s settings test found 2 files that differ.'),
    ('A3', 'warn', 'A backup place is late (> 36 h), another is fine', 'Needs attention: off-site copy late. Local is fine.'),
    ('A4', 'warn', 'Last night’s local backup failed (last good < 36 h)', 'Needs attention: last night’s backup failed. Tries again tonight.'),
    ('A5', 'warn', 'Spare flash sync failed or > 48 h old', 'Needs attention: spare boot flash not updated for 3 days.'),
    ('A6', 'warn', 'Off-site flash copy > 10 days old', 'Needs attention: off-site flash copy is 12 days old.'),
    ('A7', 'warn', 'Undo points stopped for an app, or paused (disk too full)', 'Needs attention: no new undo point for jellyfin for 16 h.'),
    ('A8', 'warn', 'A disk is wearing out, mirror complete', 'Needs attention: a disk in HDD_raid1 is wearing out.'),
    ('A9', 'warn', 'Automatic backups switched off after setup', 'Needs attention: automatic backups are off.'),
    ('N1', 'note', 'An update was put back by itself (old version healthy)', 'Everything is protected + note'),
    ('N2', 'note', 'Check due: last pass older than 2× cadence (min 7 days)', 'Everything is protected + note'),
    ('N3', 'note', 'A test has waited longer than 2× cadence (min 7 days)', 'Everything is protected + note'),
    ('N4', 'note', 'Off-site copy missed one night (< 36 h)', 'Everything is protected + note'),
    ('N5', 'note', 'MOS’s own app auto-update is on', 'Everything is protected + note'),
    ('G', 'ok', 'None of the above; a backup place succeeded inside its window', 'Everything is protected'),
    ('S1', 'start', 'Backups on, no success yet, first run not 36 h overdue', 'Getting started: first backup tonight 03:30'),
    ('S0', 'plus', 'No backup place set up', 'Not set up yet'),
    ('—', 'none', 'Not tested yet, tested a while ago, partly tested, waiting (under the limit), can’t be tested, tested by you, not in use, hidden, updates available', 'No effect on the line or the strip colour'),
]
LV = {'bad': ('s-bad', 'c-bad', 'Problem'), 'warn': ('s-warn', 'c-warn', 'Needs attention'), 'note': ('s-info', 'c-info', 'Note'), 'ok': ('s-ok', 'c-ok', 'Protected'),
      'start': ('sh-o', 'c-info', 'Getting started'), 'plus': ('sh-plus', 'c-pri', 'Not set up'), 'none': ('s-seal-dash', 'c-neu', 'No effect')}

def table():
    rows = ''.join(f'<tr><td><b>{r}</b></td><td class="lvl"><span class="hstack" style="gap:6px;flex-wrap:nowrap">{use(LV[l][0], "i " + LV[l][1])}{LV[l][2]}</span></td><td>{f}</td><td>{w}</td></tr>' for r, l, f, w in ROWS)
    return f'<div class="tblwrap"><table class="tbl"><thead><tr><th>#</th><th>Level</th><th>Fact</th><th>Line above the strip</th></tr></thead><tbody>{rows}</tbody></table></div>'

CAD = [('Undo points', 'every 6 h', '— (proven by use)', '—'), ('Local backup', 'nightly 03:30', 'settings test nightly · app tests ≤ 30 d · pool test monthly · spot check monthly', '7 d / 60 d / 62 d / 62 d'),
       ('Off-site copy', 'nightly', 'off-site test weekly', '14 d'), ('Mirrored disks', 'daily facts', 'disk check (MOS, weekly here)', '2× its interval'),
       ('Spare boot flash', 'daily sync', 'comparison weekly', '14 d'), ('Boot test', '—', 'weekly once you start it', '14 d (never before the first)'),
       ('Off-site flash copy', 'weekly', 'flash copy check monthly', '62 d'), ('Password check', '—', 'you, about yearly', 'never a note; grey reminder after 12 months')]

def cad():
    rows = ''.join(f'<tr><td><b>{a}</b></td><td>{b}</td><td>{c}</td><td>{d}</td></tr>' for a, b, c, d in CAD)
    return f'<div class="tblwrap"><table class="tbl"><thead><tr><th>Feature</th><th>Working cadence</th><th>Test and cadence</th><th>Blue “check due” note after</th></tr></thead><tbody>{rows}</tbody></table></div>'

body = G_CSS + '''<main class="gallery">
<section><h1 style="font-size:24px;margin-bottom:6px">Status states</h1><p>Every state has a shape and a word, not just a colour. Try the “Greyscale test” button above. Grey and dashed means “not in use” or “not tested yet”: calm, never a fault.</p></section>
<section><h2>1 · Tiles in the status strip</h2><p>Badge (top right) answers “is it working?”. The small seal (bottom right of the symbol) answers “has it been tested?”. It stays grey unless a test failed.</p>''' + duo(legend) + '''</section>
<section><h2>2 · The status strip on real days</h2><p>Today on this NAS (boot test not in use, several tests not run yet), the first day after install (many features not in use), and a problem.</p>
<div class="duo"><div class="pane force-light"><div class="cap">Light · today</div>''' + summary('today') + '<div style="height:10px"></div>' + strip('today') + '''</div>
<div class="pane force-dark"><div class="cap">Dark · today</div>''' + summary('today') + '<div style="height:10px"></div>' + strip('today') + '''</div>
<div class="pane force-light"><div class="cap">Light · first day</div>''' + summary('first') + '<div style="height:10px"></div>' + strip('first') + '''</div>
<div class="pane force-dark"><div class="cap">Dark · problem</div>''' + summary('prob') + '<div style="height:10px"></div>' + strip('prob') + '''</div></div></section>
<section><h2>3 · The line above the strip</h2><p>Short. It names the reason only when something is actually wrong.</p>''' + duo(sums) + '''</section>
<section id="widget"><h2>4 · Dashboard widget</h2><p>Same rules and the same tiles, tiny. Greyed tiles are features not in use.</p>''' + duo(widgets) + '''</section>
<section><h2>5 · Facet and update chips</h2><p>Used inside tile details, app rows and Settings.</p>''' + duo(facetchips) + '''</section>
<section><h2>6 · Which facts give which line</h2><p>Checked top to bottom; the first level found sets the colour. Every match adds a reason (“+2 more”).</p>''' + table() + '''</section>
<section><h2>7 · How often each thing should be tested</h2><p>“Tested a while ago” (1× to 2× its cadence) stays calm and grey. Only beyond 2× (at least 7 days) is there a blue note, never amber.</p>''' + cad() + '''</section>
</main>'''
page('status-states.html', 'Status states', body)
