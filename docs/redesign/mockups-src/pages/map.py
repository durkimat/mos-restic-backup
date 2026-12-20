# home-map.html: the pictorial system map Home option (with a Map | Tiles toggle).
# Desktop (>= 1000 px plugin width): one SVG, viewBox 0 0 1200 570, drawn 1:1 at 1280.
# 520-999: two zones built from crops of the same drawings, apps below. < 520: one column of the same crops.
# All coordinates below are absolute viewBox units; the overlap check in SPEC.md (m) uses these numbers.

M_CSS = '''<style>
.mapcard { display:grid; gap:14px; }
.viewtog { display:inline-flex; border:1px solid var(--border); border-radius:999px; overflow:hidden; }
.viewtog button { border:0; background:var(--surface); color:var(--text); padding:6px 14px; font-weight:600; font-size:13px; min-height:40px; cursor:pointer; display:inline-flex; gap:6px; align-items:center; }
.viewtog button svg { width:18px; height:18px; }
.viewtog button[aria-pressed="true"] { background:var(--primary-tint); color:var(--primary); }
.mapwrap { position:relative; }

/* ---------- SVG drawing styles ---------- */
.msvg { display:block; width:100%; height:auto; overflow:visible; }
.msvg text { fill:var(--text); font-family:Roboto, "Segoe UI", system-ui, sans-serif; }
.msvg .t2 { fill:var(--text2); }
.msvg .tb { font-weight:700; }
.msvg .tbad { fill:var(--bad); font-weight:700; }
.msvg .chassis { fill:var(--surface); stroke:var(--text2); stroke-width:2; }
.msvg .strip { fill:var(--surface2); }
.msvg .bay { fill:var(--surface2); stroke:var(--border); stroke-width:1.5; }
.msvg .bay.empty { fill:none; stroke:var(--neutral); stroke-dasharray:5 4; opacity:.6; }
.msvg .caddy { fill:var(--surface); stroke:var(--text2); stroke-width:1.5; }
.msvg .grill { stroke:var(--text2); stroke-width:1.2; opacity:.5; }
.msvg .port { fill:var(--text2); }
.msvg .port.empty { fill:none; stroke:var(--neutral); stroke-dasharray:3 2; }
.msvg .stickb { fill:var(--surface); stroke:var(--text2); stroke-width:1.5; }
.msvg .stickb.spare { fill:var(--surface2); }
.msvg .led { fill:var(--ok); } .msvg .led.off { fill:var(--neutral); opacity:.35; } .msvg .led.bad { fill:var(--bad); }
.msvg .panel { fill:var(--surface2); stroke:var(--border); stroke-width:1.5; stroke-dasharray:6 4; }
.msvg .panel.bad { stroke:var(--bad); stroke-width:2.5; stroke-dasharray:none; fill:var(--bad-tint); }
.msvg .card { fill:var(--surface); stroke:var(--text2); stroke-width:1.5; }
.msvg .card.gone { fill:none; stroke:var(--bad); stroke-dasharray:5 4; }
.msvg .chipr { fill:var(--surface); stroke:var(--border); stroke-width:1.2; }
.msvg .chipr.bad { fill:var(--bad-tint); stroke:var(--bad); }
.msvg .chipr.warn { fill:var(--warn-tint); stroke:var(--warn); }
.msvg .chipr.off { fill:none; stroke:var(--neutral); stroke-dasharray:4 3; }
.msvg .ic { fill:var(--neutral-tint); stroke:var(--text2); stroke-width:1; }
.msvg .mirror { fill:var(--surface); stroke:var(--text2); stroke-width:1.5; }
.msvg .bracket { fill:none; stroke:var(--text2); stroke-width:2; }
.msvg .cloudo { fill:var(--border); }
.msvg .cloudf { fill:var(--info-tint); }
.msvg .grp { fill:var(--surface); stroke:var(--border); stroke-width:1.5; }
.msvg .grp.open { stroke:var(--primary); }
.msvg .gic { fill:var(--primary-tint); }
.msvg .avc { stroke:var(--surface); stroke-width:2; }
.msvg .badgebg { fill:var(--surface); }
/* lines: solid = last copy ok; moving dashes = running; broken = failed; dotted = where data lives */
.msvg .fl { fill:none; stroke:var(--neutral); stroke-width:2.5; stroke-linecap:round; }
.msvg .fl.loc { stroke-dasharray:2 5; opacity:.75; }
.msvg .fl.run { stroke:var(--run); stroke-dasharray:8 6; animation:dash 0.9s linear infinite; }
.msvg .fl.bad { stroke:var(--bad); }
.msvg .fl.wait { stroke-dasharray:6 6; opacity:.6; }
@keyframes dash { to { stroke-dashoffset:-28; } }
.msvg .spin { transform-box:fill-box; transform-origin:center; }
@media (prefers-reduced-motion: reduce) { .msvg .fl.run { animation:none; } }
.msvg .hit { cursor:pointer; outline:none; }
.msvg .hitbox { fill:transparent; pointer-events:all; stroke:none; }
.msvg .hit:hover .hitbox, .msvg .hit:focus .hitbox { stroke:var(--primary); stroke-width:2; }
.msvg [data-apps] { display:none; } .msvg [data-apps].on { display:inline; }

/* ---------- layouts by plugin width ---------- */
.desk { display:none; }
.compact { display:grid; gap:12px; }
@container app (min-width:1000px) { .desk { display:block; } .compact { display:none; } }
.zone { border:1px solid var(--border); border-radius:16px; padding:12px; background:var(--surface); display:grid; gap:10px; min-width:0; }
.zone h3 { font-size:14px; display:flex; align-items:center; gap:8px; }
.zone h3 svg { width:20px; height:20px; color:var(--primary); }
.zone.cloudz { background:var(--info-tint); }
.pic { pointer-events:none; }
.pic text { display:none; }          /* words are in the chips below the picture */
.pic.nas { max-width:420px; margin:0 auto; }
.pic.nv { max-width:420px; margin:0 auto; }
.pic.cl { max-width:200px; margin:0 auto; }
.chips2 { display:grid; grid-template-columns:repeat(auto-fill, minmax(140px, 1fr)); gap:6px; }
.mchip { display:flex; align-items:center; gap:6px; min-height:44px; padding:6px 10px; border:1px solid var(--border); border-radius:12px; background:var(--surface); color:var(--text); font:inherit; font-size:12.5px; font-weight:600; text-align:left; cursor:pointer; min-width:0; }
.mchip svg { width:18px; height:18px; flex:none; }
.mchip .mt { flex:1; min-width:0; overflow-wrap:anywhere; }
.mchip.off { border-style:dashed; background:transparent; color:var(--text2); font-weight:500; }
.mchip.off svg { opacity:.6; }
.mchip.bad { border:2px solid var(--bad); background:var(--bad-tint); }
.mchip.warn { border-color:var(--warn); background:var(--warn-tint); }
.vflow { display:grid; gap:6px; }
.vf { display:flex; align-items:center; gap:10px; min-height:44px; padding:4px 10px; border:0; background:none; color:var(--text); font:inherit; font-size:12.5px; cursor:pointer; text-align:left; }
.vf .bar { width:4px; align-self:stretch; border-radius:2px; background:var(--neutral); opacity:.6; flex:none; }
.vf.run .bar { background:repeating-linear-gradient(180deg, var(--run) 0 6px, transparent 6px 10px); opacity:1; }
.vf.bad .bar { background:linear-gradient(180deg, var(--bad) 0 35%, transparent 35% 65%, var(--bad) 65%); opacity:1; }
.vf svg { width:18px; height:18px; flex:none; }
.compact .groups { display:grid; gap:8px; }
.zoneA { display:grid; gap:12px; }
@container app (min-width:520px) and (max-width:999px) {
  .zoneA { grid-template-columns:1fr 1fr; }
  .zoneA .cloudz { grid-column:1 / 3; grid-template-columns:200px 1fr; align-items:center; }
  .zoneA .cloudz h3 { grid-column:1 / 3; }
  .compact .groups { grid-template-columns:1fr 1fr; }
}

/* app groups (compact layouts) */
.grp2 { border:1px solid var(--border); border-radius:14px; background:var(--surface); overflow:hidden; }
.grp2 .gh { display:flex; align-items:center; gap:8px; padding:6px 6px 6px 12px; }
.grp2 .gicon { width:34px; height:34px; border-radius:10px; display:grid; place-items:center; background:var(--primary-tint); color:var(--primary); flex:none; }
.grp2 .gicon svg { width:20px; height:20px; }
.grp2 .gbtn { flex:1; min-width:0; text-align:left; background:none; border:0; color:inherit; font:inherit; cursor:pointer; padding:0; min-height:44px; }
.grp2 .gbtn b { display:block; font-size:14px; }
.grp2 .exp { width:44px; height:44px; border-radius:50%; border:0; background:transparent; color:var(--text2); cursor:pointer; display:grid; place-items:center; flex:none; }
.grp2 .exp svg { width:20px; height:20px; transition:transform .15s; }
.grp2[data-open="true"] .exp svg { transform:rotate(90deg); }
.grp2 .apps { display:none; border-top:1px solid var(--border); padding:4px 6px; }
.grp2[data-open="true"] .apps { display:grid; }
.app { display:flex; align-items:center; gap:8px; padding:6px; border:0; background:none; color:inherit; font:inherit; text-align:left; border-radius:10px; cursor:pointer; min-height:44px; width:100%; }
.app:hover, .app:focus-visible { background:var(--surface2); }
.app .av { width:28px; height:28px; font-size:13px; border-radius:8px; }
.app .an { flex:1; min-width:0; font-weight:600; font-size:13px; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
.app .ai { display:inline-flex; gap:5px; align-items:center; }
.app .ai svg { width:17px; height:17px; }
.sumrow { display:flex; flex-wrap:wrap; gap:4px 10px; font-size:12px; color:var(--text2); margin-top:2px; }
.sumrow span { display:inline-flex; gap:3px; align-items:center; }
.sumrow svg { width:15px; height:15px; }

/* pop-up */
.pop { position:absolute; z-index:30; width:320px; max-width:calc(100% - 8px); background:var(--surface); color:var(--text); border:1px solid var(--border); border-radius:14px; padding:14px; box-shadow:0 10px 30px rgba(0,0,0,.22); display:none; }
.pop.show { display:block; }
.pop .x { position:absolute; top:6px; right:6px; width:36px; height:36px; border:0; background:transparent; color:var(--text2); font-size:20px; cursor:pointer; border-radius:50%; }
.legend { font-size:12.5px; }
.legend .lg { display:grid; grid-template-columns:repeat(auto-fill, minmax(190px,1fr)); gap:6px 14px; margin-top:6px; }
.legend .lg span { display:flex; gap:6px; align-items:center; }
.legend .lg svg { width:18px; height:18px; flex:none; }
.lsw { width:34px; height:0; border-top:3px solid var(--neutral); opacity:.7; flex:none; }
.lsw.run { border-top:3px dashed var(--run); opacity:1; } .lsw.fail { border-top:3px dotted var(--bad); opacity:1; } .lsw.loc { border-top:3px dotted var(--neutral); opacity:.5; }
.textalt ul { margin:6px 0 0; padding-left:18px; font-size:13px; }
.textalt li { margin:3px 0; }
</style>'''

# ---------------------------------------------------------------- svg helpers
def T(x, y, s, size=13, cls='', anchor='start'):
    return f'<text x="{x}" y="{y}" font-size="{size}" class="{cls}" text-anchor="{anchor}">{s}</text>'

def I(sym, x, y, s=18, cls='c-ok', bg=True, spin=False):
    b = f'<circle class="badgebg" cx="{x + s / 2}" cy="{y + s / 2}" r="{s / 2 + 2}"/>' if bg else ''
    u = f'<use href="#{sym}" x="{x}" y="{y}" width="{s}" height="{s}" class="{cls}"/>'
    return b + (f'<g class="spin">{u}</g>' if spin else u)

POPS = {}   # id -> template html (one set per state)

def pop(pid, title, sym, what, facets_html, href, label):
    POPS[pid] = (f'<h2 class="h2" style="font-size:17px;margin:0 30px 6px 0">{use(sym, "i c-pri")} {title}</h2>'
                 f'<p class="small" style="margin-bottom:8px">{what}</p>{facets_html}'
                 f'<div style="margin-top:12px"><a class="btn pri sm" href="{href}">{label} {use("f-chev")}</a></div>')
    return pid

def H(pid, label, x, y, w, h, inner, live=True):
    if not live:
        return f'<g>{inner}</g>'
    return (f'<g class="hit" tabindex="0" role="button" aria-label="{label}" data-pop="{pid}">{inner}'
            f'<rect class="hitbox" x="{x}" y="{y}" width="{w}" height="{h}" rx="8"/></g>')

def schip(x, y, w, h, sym, symcls, text, cls='', spin=False, tsize=11.5):
    return (f'<rect class="chipr {cls}" x="{x}" y="{y}" width="{w}" height="{h}" rx="{h / 2}"/>'
            + I(sym, x + 6, y + (h - 16) / 2, 16, symcls, bg=False, spin=spin)
            + T(x + 27, y + h / 2 + 4, text, tsize, 'tbad' if cls == 'bad' else ''))

# ---------------------------------------------------------------- facts per state
def facts(k):
    prob, run = k == 'prob', k == 'running'
    return dict(prob=prob, run=run)

# ---------------------------------------------------------------- the NAS front view (abs coords, chassis at 330,40 size 390x260)
BAYX = [346, 432, 518, 604]

def nas_front(k, live=True):
    f = facts(k); p = f'{k}-'
    o = []
    o.append('<rect class="chassis" x="330" y="40" width="390" height="260" rx="18"/>')
    o.append('<rect class="strip" x="331" y="41" width="388" height="30" rx="17"/><rect class="strip" x="331" y="56" width="388" height="15"/>')
    o.append(T(350, 61, 'This NAS', 13, 'tb') + T(416, 61, 'MOS', 12, 't2'))
    o.append(f'<circle class="led{" bad" if f["prob"] else ""}" cx="700" cy="56" r="5"/>')
    # bays: 1-2 empty, 3-4 hold HDD_raid1
    for i, x in enumerate(BAYX):
        if i < 2:
            o.append(f'<rect class="bay empty" x="{x}" y="82" width="74" height="160" rx="8"/>' + T(x + 37, 166, 'empty', 10.5, 't2', 'middle'))
        else:
            o.append(f'<rect class="bay" x="{x}" y="82" width="74" height="160" rx="8"/>'
                     f'<rect class="caddy" x="{x + 6}" y="88" width="62" height="148" rx="6"/>'
                     + ''.join(f'<line class="grill" x1="{x + 16}" y1="{yy}" x2="{x + 58}" y2="{yy}"/>' for yy in (104, 112, 120, 128))
                     + f'<circle class="led" cx="{x + 37}" cy="214" r="3"/>' + T(x + 37, 230, '8 TB', 10.5, 't2', 'middle')
                     + I('s-ok', x + 52, 86, 16, 'c-ok'))
    # activity LED row (one per bay)
    for i, x in enumerate(BAYX):
        o.append(f'<circle class="led{" off" if i < 2 else ""}" cx="{x + 37}" cy="268" r="4"/>')
    o.append(T(350, 290, 'drive activity', 10, 't2'))
    # right panel: two USB ports + power button
    o.append('<rect class="port" x="694" y="110" width="20" height="14" rx="2"/><rect class="port" x="694" y="176" width="20" height="14" rx="2"/>')
    o.append('<circle cx="704" cy="240" r="9" fill="none" stroke="var(--text2)" stroke-width="1.5"/><path d="M704 234v6" stroke="var(--text2)" stroke-width="1.5"/>')
    # flash sticks plugged in (protruding right)
    stick = lambda y, spare: (f'<rect class="stickb{" spare" if spare else ""}" x="714" y="{y}" width="56" height="22" rx="5"/>'
                              f'<rect class="ic" x="726" y="{y + 7}" width="20" height="8" rx="2"/>')
    pop(p + 'flash', 'Main boot flash (MOS)', 'f-usb', 'The USB stick MOS starts from. It holds all your settings.',
        facets(ON('In use · the NAS started from it'), OK('Healthy · copied to the spare at 07:00'), None), 'settings.html#flash', 'Open boot flash settings')
    o.append(H(p + 'flash', 'Main boot flash MOS: working', 706, 92, 74, 64,
               stick(106, False) + I('s-ok', 760, 94, 18, 'c-ok') + T(726, 146, 'MOS', 12, 'tb'), live))
    pop(p + 'spare', 'Spare boot flash (MOS_BACKUP)', 'f-usb', 'A second stick inside the NAS, kept the same as the main one. If the main stick dies, choose it in the boot menu.',
        facets(ON('SanDisk Ultra Fit …2411'), OK('Synced today 07:00'), SEAL('Compared today 07:00 · 881 files match')), 'settings.html#flash', 'Open boot flash settings')
    o.append(H(p + 'spare', 'Spare boot flash MOS_BACKUP: working, tested', 706, 160, 100, 58,
               stick(172, True) + I('s-ok', 760, 160, 18, 'c-ok') + I('s-seal', 762, 188, 16, 'c-ok') + T(726, 212, 'MOS_BACKUP', 12, 'tb'), live))
    # sync arrow between the sticks
    o.append('<path d="M788 130v38M783 162l5 6 5-6M783 136l5-6 5 6" fill="none" stroke="var(--ok)" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>')
    # boot test: not in use (greyed, dashed, no status)
    pop(p + 'boot', 'Weekly boot test', 'f-restart', 'Would start the NAS from the spare once a week to prove it works, then switch back. Not in use, so it has no status.',
        facets(OFF('Not in use')), 'settings.html#flash', 'Open boot flash settings')
    o.append(H(p + 'boot', 'Weekly boot test: not in use', 722, 222, 114, 40,
               '<rect class="chipr off" x="722" y="222" width="114" height="40" rx="10"/>' + T(732, 238, 'Boot test', 11, 't2') + T(732, 253, 'not in use', 11, 't2'), live))
    # HDD_raid1 mirror bracket under bays 3-4, label, local backup chip
    o.append('<path class="bracket" d="M555 300v8h86v-8"/>')
    o.append('<circle class="mirror" cx="598" cy="308" r="11"/><use href="#s-sync" x="590" y="300" width="16" height="16" class="c-neu"/>')
    pop(p + 'hdd', 'HDD_raid1 (big pool)', 'f-disks2', 'Two 8 TB hard disks holding the same data, in bays 3 and 4. It also holds your local backup, away from the disks your apps run on.',
        facets(ON('2 disks · mirrored (raid1) · 64 % free'), OK('Both disks present and healthy · 43 °C / 40 °C'), DASH('Disk check: first run Wed 23 Dec (set in MOS)')), 'settings.html#disks', 'Open disk settings')
    o.append(H(p + 'hdd', 'HDD_raid1: two disks, mirrored, healthy', 510, 78, 180, 266,
               I('s-ok', 512, 323, 18, 'c-ok') + T(536, 337, 'HDD_raid1 · mirrored · 8 TB', 12, 'tb'), live))
    pop(p + 'local', 'Local backup copy', 'f-db', 'Your nightly backups, kept on HDD_raid1: 5 restore points, 17.1 GB. Restoring from here takes minutes.',
        facets(ON('/mnt/HDD_raid1/backups/restic-local'), RUN('Backing up now') if f['run'] else OK('Today 03:30'),
               '<div class="stack" style="gap:4px">' + SEAL('New pool test · 19 Dec') + SEAL('Spot check · 19 Dec') + PART('App tests · 8 of 9') + PAUSE('Settings test · waiting for the library copy') + DASH('Integrity check · not run yet') + '</div>'),
        'recovery.html#files', 'Restore from here')
    o.append(H(p + 'local', 'Local backup on HDD_raid1: working, partly tested', 510, 343, 210, 26,
               '<rect class="chipr" x="510" y="343" width="210" height="26" rx="13"/>' + I('f-db', 516, 348, 16, 'c-pri', bg=False)
               + T(538, 360, 'Local backup · 03:30', 11.5) + I('s-ok', 668, 348, 16, 'c-ok', bg=False) + I('s-partial', 692, 348, 16, 'c-neu', bg=False), live))
    return ''.join(o)

# ---------------------------------------------------------------- NVMe pool, drawn as an "inside the NAS" cut-away (330,430 390x130)
def nvme(k, live=True):
    f = facts(k); p = f'{k}-'
    o = [f'<rect class="panel{" bad" if f["prob"] else ""}" x="330" y="430" width="390" height="130" rx="14"/>']
    o.append(T(346, 452, 'Inside · NVME_raid1 · mirrored · 1 TB', 12, 'tb'))
    o.append(I('s-bad' if f['prob'] else 's-ok', 692, 438, 18, 'c-bad' if f['prob'] else 'c-ok'))
    def card(x, gone):
        if gone:
            return (f'<rect class="card gone" x="{x}" y="466" width="160" height="40" rx="4"/>' + T(x + 80, 491, 'Missing', 12, 'tbad', 'middle') + I('s-bad', x + 144, 458, 16, 'c-bad'))
        return (f'<rect class="card" x="{x}" y="466" width="160" height="40" rx="4"/>'
                f'<rect class="ic" x="{x + 10}" y="474" width="22" height="24" rx="2"/><rect class="ic" x="{x + 38}" y="474" width="34" height="24" rx="2"/><rect class="ic" x="{x + 78}" y="474" width="34" height="24" rx="2"/>'
                + ''.join(f'<line class="grill" x1="{x + 146 + d}" y1="472" x2="{x + 146 + d}" y2="500"/>' for d in (0, 4, 8))
                + T(x + 129, 490, '1 TB', 10, 't2', 'middle') + I('s-ok', x + 144, 458, 16, 'c-ok'))
    o.append(card(350, False) + card(540, f['prob']))
    o.append('<circle class="mirror" cx="525" cy="486" r="11"/><use href="#s-sync" x="517" y="478" width="16" height="16" class="c-neu"/>')
    pop(p + 'nvme', 'NVME_raid1 (fast pool)', 'f-disks2', 'Two NVMe disks inside the NAS holding the same data. One can die without losing anything. Your apps’ data and their undo points live here.',
        facets(ON('2 disks · mirrored (raid1) · 53 % free'), BAD('One disk is missing · running on the other') if f['prob'] else OK('Both disks present and healthy · checked 07:08'), DASH('Disk check: first run Wed 23 Dec (set in MOS)')),
        'recovery.html#worst' if f['prob'] else 'settings.html#disks', 'See what to do' if f['prob'] else 'Open disk settings')
    o = [H(p + 'nvme', 'NVME_raid1: ' + ('a disk is missing' if f['prob'] else 'two disks, mirrored, healthy'), 330, 430, 390, 84, ''.join(o), live)]
    pop(p + 'undo', 'Undo points', 'f-history', 'Instant copies of each app’s folder every 6 hours, on these same disks. Fast for mistakes; they do not protect against a dead pool.',
        facets(ON('15 folders · every 6 h'), OK('Newest 04:05 · next 10:05'), NEU('s-person', 'Proven when you use one')), 'apps.html', 'Open Apps')
    o.append(H(p + 'undo', 'Undo points: working, newest 04:05', 350, 522, 230, 26,
               '<rect class="chipr" x="350" y="522" width="230" height="26" rx="13"/>' + I('f-history', 356, 527, 16, 'c-pri', bg=False)
               + T(378, 539, 'Undo points · newest 04:05', 11.5) + I('s-ok', 556, 527, 16, 'c-ok', bg=False), live))
    return ''.join(o)

# ---------------------------------------------------------------- the cloud (rect 870..1190 x 90..430 + 3 bumps)
def cloud(k, live=True):
    f = facts(k); p = f'{k}-'
    shapes = lambda: ('<rect x="870" y="90" width="320" height="340" rx="36"/><circle cx="950" cy="100" r="46"/>'
                      '<circle cx="1040" cy="78" r="62"/><circle cx="1140" cy="104" r="44"/>')
    o = [f'<g class="cloudo" transform="translate(0,0)">{shapes().replace("/>", " stroke=\"var(--border)\" stroke-width=\"4\"/>")}</g>',
         f'<g class="cloudf">{shapes()}</g>']
    o.append(T(1040, 68, 'OneDrive', 14, 'tb', 'middle'))
    o.append(I('s-warn' if f['prob'] else 's-ok', 990, 79, 14, 'c-warn' if f['prob'] else 'c-ok', bg=False) + T(1010, 90, 'Off-site · late' if f['prob'] else 'Off-site · up to date', 11, 't2'))
    def card(pid, label, y, h, sym, title, sub, badges, cls=''):
        return H(pid, label, 894, y, 272, h,
                 f'<rect class="chipr {cls}" x="894" y="{y}" width="272" height="{h}" rx="12"/>' + I(sym, 904, y + 10, 20, 'c-pri', bg=False)
                 + T(934, y + 20, title, 12.5, 'tb') + T(934, y + 36, sub, 11, 't2') + badges, live)
    pop(p + 'cflash', 'Encrypted flash copy', 'f-cloud-lock', 'A locked copy of your boot flash. With your password it can make a new boot stick on any computer.',
        facets(ON('Weekly · 3 kept'), OK('Newest Sun 05:47 · 726 MB'), DASH('Not tested yet · first check 3 Jan')), 'recovery.html#worst', 'Open the recovery guide')
    o.append(card(p + 'cflash', 'Encrypted flash copy: working, not tested yet', 97, 44, 'f-cloud-lock', 'Encrypted flash copy', 'Sun 05:47 · 3 kept',
                  I('s-ok', 1118, 108, 16, 'c-ok', bg=False) + I('s-seal-dash', 1140, 108, 16, 'c-neu', bg=False)))
    pop(p + 'guide', 'Restore guide', 'f-file', 'Plain steps to rebuild, kept next to the off-site backups so you can read them without the NAS.',
        facets(ON('On'), NEU('s-help', 'No status reported yet'), None), 'recovery.html#worst', 'Open the recovery guide')
    o.append(card(p + 'guide', 'Restore guide: on, no status reported', 210, 44, 'f-file', 'Restore guide', 'On · no status reported', ''))
    pop(p + 'cback', 'Off-site backups', 'f-cloud', 'Copies of your nightly backups, locked with your password. This is what you would use if everything at home were lost.',
        facets(ON('5 restore points · 17.1 GB'), WARN('Late: last copy Fri 03:33') if f['prob'] else OK('Today 03:33'),
               '<div class="stack" style="gap:4px">' + DASH('Off-site test restore · first Fri 25 Dec') + DASH('Integrity check · not run yet') + '</div>'), 'recovery.html#worst', 'Open the recovery guide')
    o.append(card(p + 'cback', 'Off-site backups: ' + ('late' if f['prob'] else 'working') + ', not tested yet', 320, 72, 'f-cloud', 'Off-site backups',
                  'Late · last Fri 03:33' if f['prob'] else '5 points · 17.1 GB · 03:33',
                  I('s-warn' if f['prob'] else 's-ok', 1118, 330, 16, 'c-warn' if f['prob'] else 'c-ok', bg=False)
                  + I('s-seal-dash', 934, 368, 14, 'c-neu', bg=False) + T(952, 380, 'test', 10.5, 't2')
                  + I('s-seal-dash', 990, 368, 14, 'c-neu', bg=False) + T(1008, 380, 'integrity', 10.5, 't2'), 'warn' if f['prob'] else ''))
    return ''.join(o)

# ---------------------------------------------------------------- app groups
GROUPS = [
    ('media', 'Media and downloads', 'f-apps', [('jellyfin', 270, 'cur', 'no'), ('holyarrs', 28, 'upd', 'no'), ('prowlarr', 40, 'cur', 'ok'),
                                                ('qbittorrent', 120, 'cur', 'ok'), ('gluetun', 150, 'upd', 'cant'), ('flaresolverr', 20, 'cur', 'ok')]),
    ('tools', 'Tools', 'f-tune', [('allegroscore', 260, 'cur', 'ok'), ('uptime-kuma', 350, 'cur', 'ok'), ('freellmapi', 190, 'cur', 'ok'), ('tailscale', 210, 'none', 'cant')]),
    ('build', 'Build and workstation', 'f-computer', [('android-build', 100, 'built', 'ok'), ('claude-workstation', 300, 'built', 'ok')]),
]
TEST_TXT = {'ok': SEAL('Test restore passed 19 Dec'), 'no': DASH('Not tested yet · in the nightly line'), 'cant': NEU('s-cancel', 'Can’t be tested')}
UPD_TXT = {'upd': chip('pri', 's-up', 'Update ready'), 'cur': chip('neu', 's-check', 'Up to date'), 'built': chip('neu', 's-tools', 'Built here'), 'none': chip('neu', 's-help', 'No version check (not an app container)')}
TSYM = {'ok': ('s-seal', 'c-ok'), 'no': ('s-seal-dash', 'c-neu'), 'cant': ('s-cancel', 'c-neu')}

def gstats(apps):
    upd = sum(1 for a in apps if a[2] == 'upd'); tested = sum(1 for a in apps if a[3] == 'ok'); testable = sum(1 for a in apps if a[3] != 'cant')
    return upd, tested, testable

def app_pops(k):
    for gid, title, sym, apps in GROUPS:
        upd, tested, testable = gstats(apps)
        pop(f'{k}-g-{gid}', title, sym, f'{len(apps)} apps: ' + ', '.join(a[0] for a in apps) + '.',
            facets(chip('pri', 's-up', f'{upd} update{"s" if upd != 1 else ""} ready') if upd else chip('neu', 's-check', 'All up to date'), OK('All backed up today 03:30'),
                   SEAL(f'{tested} of {testable} test-restored') if tested == testable else PART(f'{tested} of {testable} test-restored')), 'apps.html', 'Open these apps')
        for name, hue, u, t in apps:
            pop(f'{k}-a-{name}', name, 'f-apps', 'Its data lives on NVME_raid1, has undo points every 6 hours, and is in every nightly backup.',
                facets(UPD_TXT[u], OK('Backed up today 03:30 · undo point 04:05'), TEST_TXT[t]), 'app-detail.html', 'Open ' + name)

# desktop cluster: origin (20,40), width 230; open group 170 high, closed 80, gap 20 -> always ends at y=410
def svg_group(k, g, y, open_):
    gid, title, sym, apps = g
    upd, tested, testable = gstats(apps)
    o = [f'<rect class="grp{" open" if open_ else ""}" x="20" y="{y}" width="230" height="{170 if open_ else 80}" rx="14"/>']
    o.append(H(f'{k}-g-{gid}', f'{title}: {len(apps)} apps, {upd} updates ready, all backed up, {tested} of {testable} tested', 20, y, 186, 48,
               f'<circle class="gic" cx="42" cy="{y + 24}" r="14"/><use href="#{sym}" x="33" y="{y + 15}" width="18" height="18" class="c-pri"/>'
               + T(64, y + 22, title, 12.5, 'tb') + T(64, y + 38, f'{len(apps)} apps', 10.5, 't2')
               + (I('s-up', 116, y + 28, 14, 'c-pri', bg=False) + T(133, y + 40, str(upd), 10.5, 'tb') if upd else '')
               + I('s-ok', 146, y + 28, 14, 'c-ok', bg=False)
               + I('s-seal' if tested == testable else 's-partial', 166, y + 28, 14, 'c-ok' if tested == testable else 'c-neu', bg=False) + T(184, y + 40, f'{tested}/{testable}', 10.5, 't2')))
    # expand / collapse control (44 x 44)
    o.append(f'<g class="hit" tabindex="0" role="button" aria-label="{"Hide" if open_ else "Show"} the apps in {title}" data-openapps="{"" if open_ else gid}">'
             f'<use href="#f-chev" x="218" y="{y + 14}" width="20" height="20" class="c-neu" transform="rotate({90 if open_ else 0} 228 {y + 24})"/>'
             f'<rect class="hitbox" x="206" y="{y + 2}" width="44" height="44" rx="8"/></g>')
    if open_:
        for i, (name, hue, u, t) in enumerate(apps):
            cx = 58 + (i % 3) * 77; cy = y + 78 + (i // 3) * 52
            tsym, tcls = TSYM[t]
            label = name if len(name) <= 12 else name[:11] + '…'
            o.append(H(f'{k}-a-{name}', f'{name}: {"update ready, " if u == "upd" else ""}backed up, {"tested" if t == "ok" else "not tested yet" if t == "no" else "cannot be tested"}',
                       cx - 36, cy - 20, 72, 50,
                       f'<circle class="avc" cx="{cx}" cy="{cy}" r="16" fill="hsl({hue} 42% 44%)"/><text x="{cx}" y="{cy + 5}" font-size="14" font-weight="700" text-anchor="middle" style="fill:#fff">{name[0].upper()}</text>'
                       + (I('s-up', cx + 8, cy - 20, 13, 'c-pri') if u == 'upd' else '')
                       + I(tsym, cx - 21, cy + 6, 12, tcls) + T(cx, cy + 28, label, 10.5, '', 'middle')))
    else:
        for i, (name, hue, u, t) in enumerate(apps[:5]):
            o.append(f'<circle class="avc" cx="{40 + i * 18}" cy="{y + 62}" r="11" fill="hsl({hue} 42% 44%)"/>')
        if len(apps) > 5:
            o.append(T(40 + 5 * 18 + 4, y + 66, f'+{len(apps) - 5}', 10.5, 't2'))
    return ''.join(o)

def svg_apps(k):
    out = []
    for open_id in [g[0] for g in GROUPS]:
        y = 40; parts = []
        for g in GROUPS:
            o = g[0] == open_id; parts.append(svg_group(k, g, y, o))
            parts.append(f'<line class="bracket" x1="250" y1="{y + (85 if o else 40)}" x2="262" y2="{y + (85 if o else 40)}"/>')
            y += (170 if o else 80) + 20
        out.append(f'<g data-apps="{open_id}"{" class=\"on\"" if open_id == "media" else ""}>' + ''.join(parts) + '</g>')
    return ''.join(out)

# ---------------------------------------------------------------- lines between the real objects
MARK = ('<defs><marker id="ah-n" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" style="fill:var(--neutral)"/></marker>'
        '<marker id="ah-r" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" style="fill:var(--run)"/></marker>'
        '<marker id="ah-b" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" style="fill:var(--bad)"/></marker></defs>')

def lines(k, live=True):
    f = facts(k); p = f'{k}-'
    o = []
    # apps -> NVME_raid1 (where data lives): bracket x=262 from y=80 to 495, then to the pool at x=330
    pop(p + 'lnA', 'Where the apps keep their data', 'f-folder', 'Every app keeps its data in its own folder on NVME_raid1 (15 folders). This line shows where it lives; it is not a copy.',
        facets(ON('15 folders'), None, None), 'settings.html#apps', 'Open app settings')
    o.append(H(p + 'lnA', 'Apps keep their data on NVME_raid1 (not a copy)', 256, 462, 70, 40,
               '<path class="fl loc" d="M262 80V495H326" marker-end="url(#ah-n)"/>' + '<rect class="chipr" x="268" y="466" width="56" height="20" rx="10"/>' + T(296, 480, 'app data', 10, 't2', 'middle'), live))
    # NVME_raid1 -> local backup on HDD_raid1 (nightly)
    pop(p + 'bk', 'Nightly backup', 'f-db', 'Each night the apps’ data and the NAS settings are copied from NVME_raid1 into the local backup on HDD_raid1. Apps keep running (copied from undo points).',
        facets(ON('Every night 03:30'), RUN('Backing up now · started 3 min ago') if f['run'] else OK('Today 03:30 · took 7 min · 1.3 GB new'), PART('2 of 4 tests passed · settings test waiting')), 'settings.html#backups', 'Open backup settings')
    o.append(H(p + 'bk', 'Nightly backup from NVME_raid1 to the local backup: ' + ('running now' if f['run'] else 'today 03:30'), 472, 372, 156, 58,
               f'<path class="fl{" run" if f["run"] else ""}" d="M615 428V374" marker-end="url(#ah-{"r" if f["run"] else "n"})"/>'
               + schip(476, 388, 128, 24, 's-sync' if f['run'] else 's-ok', 'c-run' if f['run'] else 'c-ok', 'Backing up now' if f['run'] else 'Nightly · 03:30', spin=f['run']), live))
    # boot flash -> encrypted flash copy (weekly)
    pop(p + 'lnF', 'Boot flash → encrypted flash copy', 'f-cloud-lock', 'Every Sunday the boot flash is packed, locked with your password and uploaded, so a new stick can be built even if the NAS is gone.',
        facets(ON('Weekly · keeps 3'), OK('Uploaded Sun 05:47 · 726 MB'), DASH('Flash copy check: first run 3 Jan')), 'settings.html#flash', 'Open boot flash settings')
    o.append(H(p + 'lnF', 'Boot flash to encrypted flash copy: Sunday 05:47', 776, 80, 118, 46,
               '<path class="fl" d="M772 117H890" marker-end="url(#ah-n)"/>' + schip(784, 84, 72, 22, 's-ok', 'c-ok', 'Sun 05:47', tsize=10.5), live))
    # local backup -> off-site backups (nightly, after the backup)
    if f['prob']:
        line = ('<path class="fl bad" d="M722 356H778" /><path class="fl bad" d="M838 356H890" marker-end="url(#ah-b)"/>'
                + I('s-bad', 799, 347, 18, 'c-bad') + schip(740, 318, 126, 24, 's-bad', 'c-bad', 'Failed · last Fri', 'bad'))
        pop(p + 'lnR', 'Local backup → off-site backups', 'f-cloud', 'The copy to OneDrive has failed for 2 nights (OneDrive did not answer). Your local backup is fine.',
            facets(ON('Every night after the backup'), WARN('Failed 2 nights · last good Fri 03:33'), DASH('Off-site test: not run yet')), 'settings.html#backups', 'Check the connection')
        lab = 'Off-site copy failed, last good Friday'
    elif f['run']:
        line = '<path class="fl wait" d="M722 356H890" marker-end="url(#ah-n)"/>' + schip(740, 318, 126, 24, 's-clock', 'c-neu', 'After the backup')
        pop(p + 'lnR', 'Local backup → off-site backups', 'f-cloud', 'Starts as soon as tonight’s local backup is done.',
            facets(ON('Every night after the backup'), NEU('s-clock', 'Waiting for the local backup'), DASH('Off-site test: first run Fri 25 Dec')), 'settings.html#backups', 'Open backup settings')
        lab = 'Off-site copy waiting for the backup'
    else:
        line = '<path class="fl" d="M722 356H890" marker-end="url(#ah-n)"/>' + schip(740, 318, 126, 24, 's-ok', 'c-ok', 'Off-site · 03:33')
        pop(p + 'lnR', 'Local backup → off-site backups', 'f-cloud', 'After the local backup, the new data is copied to OneDrive, locked with your password before it leaves the NAS.',
            facets(ON('Every night after the backup'), OK('Uploaded today 03:33 · took 3 min'),
                   '<div class="stack" style="gap:4px">' + DASH('Off-site test restore · first Fri 25 Dec') + DASH('Integrity check · not run yet') + '</div>'), 'settings.html#backups', 'Open backup settings')
        lab = 'Off-site copy today 03:33'
    o.append(H(p + 'lnR', lab, 722, 314, 168, 56, line, live))
    return ''.join(o)

def desk_svg(k):
    app_pops(k)
    return (f'<svg class="msvg" viewBox="0 0 1200 570" role="group" aria-label="System map of this NAS">'
            + lines(k) + svg_apps(k) + nas_front(k) + nvme(k) + cloud(k) + '</svg>')

# ---------------------------------------------------------------- compact layouts (< 1000): crops of the same drawings + chips
def pic(cls, vb, inner):
    return f'<svg class="msvg pic {cls}" viewBox="{vb}" aria-hidden="true" focusable="false">{inner}</svg>'

def mchip(pid, syms, text, cls=''):
    return f'<button class="mchip {cls}" type="button" data-pop="{pid}">{syms}<span class="mt">{text}</span></button>'

def vf(pid, cls, syms, text):
    return f'<button class="vf {cls}" type="button" data-pop="{pid}"><span class="bar"></span>{syms}<span>{text}</span></button>'

def html_groups(k):
    out = []
    for i, (gid, title, sym, apps) in enumerate(GROUPS):
        upd, tested, testable = gstats(apps)
        summ = (f'<span class="sumrow">' + (f'<span>{use("s-up", "i c-pri")}{upd} update{"s" if upd > 1 else ""}</span>' if upd else '')
                + f'<span>{use("s-ok", "i c-ok")}backed up</span><span>{use("s-seal" if tested == testable else "s-partial", "i " + ("c-ok" if tested == testable else "c-neu"))}{tested} of {testable} tested</span></span>')
        rows = ''.join(f'<button class="app" type="button" data-pop="{k}-a-{n}"><span class="av" style="--h:{h}">{n[0].upper()}</span><span class="an">{n}</span><span class="ai">'
                       + (use('s-up', 'i c-pri') if u == 'upd' else '') + use('s-ok', 'i c-ok') + use(*((TSYM[t][0], 'i ' + TSYM[t][1]))) + '</span></button>' for n, h, u, t in apps)
        out.append(f'<div class="grp2" data-open="false"><div class="gh"><span class="gicon">{use(sym)}</span>'
                   f'<button class="gbtn" type="button" data-pop="{k}-g-{gid}"><b>{title} <span class="muted small" style="font-weight:500">· {len(apps)}</span></b>{summ}</button>'
                   f'<button class="exp" type="button" aria-expanded="false" aria-label="Show the apps in {title}" data-exp>{use("f-chev")}</button></div><div class="apps">{rows}</div></div>')
    return '<div class="groups">' + ''.join(out) + '</div>'

def compact(k):
    f = facts(k); p = f'{k}-'
    nasz = ('<div class="zone"><h3>' + use('f-disks2') + 'This NAS · front</h3>'
            + pic('nas', '322 34 530 342', nas_front(k, False))
            + '<div class="chips2">'
            + mchip(p + 'flash', use('s-ok', 'i c-ok'), 'MOS · main flash') + mchip(p + 'spare', use('s-ok', 'i c-ok') + use('s-seal', 'i c-ok'), 'MOS_BACKUP · spare')
            + mchip(p + 'boot', use('f-restart'), 'Boot test · not in use', 'off') + mchip(p + 'hdd', use('s-ok', 'i c-ok'), 'HDD_raid1 · mirrored')
            + mchip(p + 'local', use('s-ok', 'i c-ok') + use('s-partial', 'i c-neu'), 'Local backup · 03:30') + '</div></div>')
    nvz = ('<div class="zone"><h3>' + use('f-disks2') + 'Inside · fast pool</h3>'
           + pic('nv', '326 426 398 138', nvme(k, False))
           + '<div class="chips2">' + mchip(p + 'nvme', use('s-bad', 'i c-bad') if f['prob'] else use('s-ok', 'i c-ok'), 'NVME_raid1 · ' + ('disk missing' if f['prob'] else 'mirrored'), 'bad' if f['prob'] else '')
           + mchip(p + 'undo', use('s-ok', 'i c-ok'), 'Undo points · 04:05') + '</div>'
           + '<div class="vflow">' + vf(p + 'bk', 'run' if f['run'] else '', use('s-sync', 'i c-run spin') if f['run'] else use('s-ok', 'i c-ok'),
                                          'Nightly backup → local backup · ' + ('running now' if f['run'] else '03:30')) + '</div></div>')
    flows = ('<div class="vflow">' + vf(p + 'lnF', '', use('s-ok', 'i c-ok'), 'Boot flash → flash copy · Sun 05:47')
             + (vf(p + 'lnR', 'bad', use('s-bad', 'i c-bad'), 'Local backup → off-site · failed, last Fri') if f['prob']
                else vf(p + 'lnR', '', use('s-clock', 'i c-neu'), 'Local backup → off-site · after the backup') if f['run']
                else vf(p + 'lnR', '', use('s-ok', 'i c-ok'), 'Local backup → off-site · 03:33')) + '</div>')
    clz = ('<div class="zone cloudz"><h3>' + use('f-cloud') + 'OneDrive · off-site</h3>'
           + pic('cl', '864 10 332 426', cloud(k, False))
           + '<div class="stack" style="gap:6px">' + flows + '<div class="chips2">'
           + mchip(p + 'cback', (use('s-warn', 'i c-warn') if f['prob'] else use('s-ok', 'i c-ok')) + use('s-seal-dash', 'i c-neu'), 'Off-site backups' + (' · late' if f['prob'] else ''), 'warn' if f['prob'] else '')
           + mchip(p + 'cflash', use('s-ok', 'i c-ok') + use('s-seal-dash', 'i c-neu'), 'Encrypted flash copy')
           + mchip(p + 'guide', use('f-file'), 'Restore guide · on') + '</div></div></div>')
    apps = '<div class="zone"><h3>' + use('f-apps') + 'Apps · 12 in 3 groups</h3>' + html_groups(k) + '</div>'
    return f'<div class="compact"><div class="zoneA">{nasz}{nvz}{clz}</div>{apps}</div>'

# ---------------------------------------------------------------- page
SUMMAP = {
    'today': summary('today'),
    'running': summary('running'),
    'prob': ('<div class="summary" role="status">' + use('sh-bad', 'shield c-bad') + '<div class="grow"><h2>Problem: a disk is missing</h2>'
             '<div class="sub">NVME_raid1 runs on one disk. +1 more: off-site copy failing.</div></div></div><div><a class="btn pri sm" href="recovery.html#worst">See what to do</a></div>'),
}
legend = ('<details class="legend"><summary class="small">' + use('s-help', 'i c-neu') + 'What the symbols and lines mean</summary><div class="lg">'
          f'<span>{use("s-ok", "i c-ok")}Working</span><span>{use("s-seal", "i c-ok")}Tested</span><span>{use("s-seal-dash", "i c-neu")}Not tested yet (calm)</span>'
          f'<span>{use("s-partial", "i c-neu")}Partly tested</span><span>{use("s-cancel", "i c-neu")}Can’t be tested</span><span>{use("s-up", "i c-pri")}Update ready</span>'
          f'<span>{use("s-warn", "i c-warn")}Needs attention</span><span>{use("s-bad", "i c-bad")}Problem</span>'
          '<span><i class="lsw"></i>Copy made (solid, with time)</span><span><i class="lsw run"></i>Copying now (moving + spinner)</span><span><i class="lsw fail"></i>Copy failed (broken)</span>'
          '<span><i class="lsw loc"></i>Where data lives (dotted, never a tick)</span><span><span class="chip neu" style="border:1px dashed var(--border);background:transparent">Not in use</span> Dashed, grey, no status</span>'
          f'<span>{use("s-sync", "i c-neu")}Mirror: two disks, same data</span></div></details>')
textalt = ('<details class="textalt"><summary class="small">' + use('f-timeline', 'i c-pri') + 'Show the map as a list</summary><ul>'
           '<li><b>Main boot flash MOS</b>: working. <b>Spare MOS_BACKUP</b>: synced 07:00, tested 07:00. Weekly boot test: not in use.</li>'
           '<li><b>HDD_raid1</b> (bays 3–4): 2 disks, mirrored, healthy. Holds the <b>local backup</b>: 5 points, today 03:30, partly tested. Bays 1–2 empty.</li>'
           '<li><b>NVME_raid1</b> (inside): 2 disks, mirrored, healthy. Holds app data and undo points (newest 04:05). Disk checks not run yet.</li>'
           '<li><b>Nightly backup</b> NVME_raid1 → local backup: today 03:30.</li>'
           '<li><b>Off-site copy</b> local backup → OneDrive: today 03:33. Off-site test restore and integrity check not run yet.</li>'
           '<li><b>Encrypted flash copy</b> boot flash → OneDrive: Sun 05:47. Check not run yet. <b>Restore guide</b>: on, no status reported.</li>'
           '<li><b>Apps</b> (12, in 3 groups): all backed up today 03:30. 2 updates ready (holyarrs, gluetun). 8 of 10 testable apps test-restored.</li></ul></details>')

def block(k):
    d = desk_svg(k); c = compact(k)
    tpls = ''.join(f'<template id="pop-{pid}">{h}</template>' for pid, h in POPS.items() if pid.startswith(k + '-'))
    return (f'<section class="card mapcard" aria-label="Status">{SUMMAP[k]}'
            '<div class="hstack" style="justify-content:space-between"><div class="viewtog" role="group" aria-label="View">'
            f'<button type="button" aria-pressed="true" data-view="map">{use("f-disks2")}Map</button><button type="button" aria-pressed="false" data-view="tiles">{use("f-apps")}Tiles</button></div>'
            '<span class="small muted">Hover, tap or Tab to any object for details</span></div>'
            f'<div class="v-map"><div class="mapwrap"><div class="desk">{d}</div>{c}<div class="pop" role="dialog" aria-label="Details"><button class="x" type="button" aria-label="Close">×</button><div class="popbody"></div></div></div></div>'
            f'<div class="v-tiles hidden">{strip(k)}</div>{legend}{textalt}{tpls}</section>')

MSCEN = {'today': 'Today (calm)', 'running': 'Backing up now', 'prob': 'Problem: disk missing + off-site failing'}
tools = ('<span class="grp"><span>State</span><select id="mSel" style="min-height:24px;font-size:12px;background:#1f2a36;color:#d8e0e8;border:1px solid #344457">'
         + ''.join(f'<option value="{k}">{v}</option>' for k, v in MSCEN.items()) + '</select></span>'
         '<span class="grp"><span>Pop-up</span><button data-demo="spare">Flash</button><button data-demo="lnR">Cloud line</button><button data-demo="g-media">App group</button></span>')

script = r'''<script>
(function(){
  var dev = document.querySelector('.device');
  function desk(){ return dev.getBoundingClientRect().width >= 1000; }
  function blk(){ return document.querySelector('[data-mscn]:not(.hidden)'); }
  function tpl(el){ var t = document.getElementById('pop-' + el.getAttribute('data-pop')); return t ? t.innerHTML : ''; }
  function showPop(el, pin){
    var wrap = el.closest('.mapwrap'); if (!wrap) return;
    if (!desk()) { if (pin) window.openSheet(tpl(el), el); return; }
    var p = wrap.querySelector('.pop'); p.querySelector('.popbody').innerHTML = tpl(el);
    var w = wrap.getBoundingClientRect(), r = el.getBoundingClientRect();
    p.classList.add('show'); p.dataset.pinned = pin ? '1' : '';
    var pw = p.offsetWidth, ph = p.offsetHeight;
    var left = Math.min(Math.max(r.left - w.left, 4), w.width - pw - 4), top = r.bottom - w.top + 8;
    if (top + ph > w.height && r.top - w.top - ph - 8 > 0) top = r.top - w.top - ph - 8;
    p.style.left = left + 'px'; p.style.top = top + 'px';
  }
  function hidePop(force){ document.querySelectorAll('.pop.show').forEach(function(p){ if (force || !p.dataset.pinned) p.classList.remove('show'); }); }
  function act(el){ hidePop(true); showPop(el, true); }
  document.querySelectorAll('[data-pop]').forEach(function(el){
    el.addEventListener('mouseenter', function(){ if (desk()) showPop(el, false); });
    el.addEventListener('mouseleave', function(){ hidePop(false); });
    el.addEventListener('focus', function(){ if (desk()) showPop(el, false); });
    el.addEventListener('blur', function(){ hidePop(false); });
    el.addEventListener('click', function(e){ e.preventDefault(); act(el); });
    el.addEventListener('keydown', function(e){ if ((e.key === 'Enter' || e.key === ' ') && el.tagName.toLowerCase() === 'g') { e.preventDefault(); act(el); } });
  });
  document.querySelectorAll('.pop .x').forEach(function(x){ x.addEventListener('click', function(){ hidePop(true); }); });
  document.addEventListener('keydown', function(e){ if (e.key === 'Escape') hidePop(true); });
  // desktop app cluster: one group open at a time (pre-drawn variants, fixed coordinates)
  function openApps(svg, id){ svg.querySelectorAll('[data-apps]').forEach(function(g){ g.classList.toggle('on', g.getAttribute('data-apps') === id); }); var f = svg.querySelector('[data-apps="' + id + '"] [data-openapps=""]'); if (f) f.focus(); }
  document.querySelectorAll('[data-openapps]').forEach(function(b){
    function go(){ var svg = b.closest('svg'); var id = b.getAttribute('data-openapps'); if (!id) { var order = ['media','tools','build']; var cur = b.closest('[data-apps]').getAttribute('data-apps'); id = order[(order.indexOf(cur) + 1) % 3]; } openApps(svg, id); }
    b.addEventListener('click', go); b.addEventListener('keydown', function(e){ if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); go(); } });
  });
  document.querySelectorAll('[data-exp]').forEach(function(b){ b.addEventListener('click', function(){ var g = b.closest('.grp2'); var o = g.getAttribute('data-open') !== 'true'; g.setAttribute('data-open', o ? 'true' : 'false'); b.setAttribute('aria-expanded', o ? 'true' : 'false'); }); });
  document.querySelectorAll('[data-view]').forEach(function(b){ b.addEventListener('click', function(){
    var card = b.closest('.mapcard'), v = b.getAttribute('data-view');
    card.querySelector('.v-map').classList.toggle('hidden', v !== 'map'); card.querySelector('.v-tiles').classList.toggle('hidden', v !== 'tiles');
    card.querySelectorAll('[data-view]').forEach(function(x){ x.setAttribute('aria-pressed', x === b ? 'true' : 'false'); });
  }); });
  var sel = document.getElementById('mSel');
  function scn(v){ hidePop(true); document.querySelectorAll('[data-mscn]').forEach(function(d){ d.classList.toggle('hidden', d.getAttribute('data-mscn') !== v); }); }
  var q = (location.hash.match(/state=(\w+)/) || [])[1]; if (q && sel) sel.value = q;
  if (sel) { scn(sel.value); sel.addEventListener('change', function(){ scn(sel.value); }); }
  document.querySelectorAll('[data-demo]').forEach(function(b){ b.addEventListener('click', function(){
    var B = blk(); var k = B.getAttribute('data-mscn'); var id = k + '-' + b.getAttribute('data-demo');
    var cands = B.querySelectorAll('[data-pop="' + id + '"]'); var el = null;
    cands.forEach(function(c){ if (!el && c.getBoundingClientRect().width > 0) el = c; });
    if (el) { B.querySelector('[data-view="map"]').click(); el.scrollIntoView({block:'center'}); setTimeout(function(){ hidePop(true); showPop(el, true); }, 250); }
  }); });
})();
</script>'''

body = M_CSS + '<svg width="0" height="0" style="position:absolute" aria-hidden="true">' + MARK + '</svg><div class="stage"><div class="device">{{TOP:home}}<main class="main" id="main">' + \
    ''.join(f'<div data-mscn="{k}"{"" if k == "today" else HID}>{block(k)}</div>' for k in MSCEN) + \
    '</main>{{BOTTOM:home}}</div></div>' + script
page('home-map.html', 'Home: system map', body, tools)
