// strip.js - the tiles of the status strip on Home, from status.json (docs/redesign/SPEC.md, section d).
// A tile is a picture first: a symbol, a state badge, and a small "tested" mark. Features that are not in use are
// greyed out and carry no status at all. The order never changes, so people learn where things are.
import { destinationRows, snapshotHealth, ago } from '../status.js';
import { tests } from './health.js';
import { diskGroups } from './disks.js';
import { MODES, moverState, mediaIssues, fmtMediaBytes } from './media.js';

const HOUR = 3.6e6; const DAY = 864e5;
const nowOf = (s) => (s && s.now ? new Date(s.now).getTime() : Date.now());
const age = (iso, now) => (iso ? now - new Date(iso).getTime() : Infinity);

// a backup place: ok | run | wait | note | warn | bad
export function placeState(s, role) {
  const rows = destinationRows(s); const now = nowOf(s); const stale = (s.stale_hours || 36) * HOUR;
  const row = rows.find((r) => r.role === role); if (!row) return null;
  if (s.backup && s.backup.running) return { state: 'run', row };
  if (row.check && row.check.result === 'failed') return { state: 'bad', row, why: 'It failed its integrity check.' };
  if (!row.rec || !row.rec.result) return { state: 'wait', row, why: 'The first backup has not run yet.' };
  const fresh = !!row.lastOk && age(row.lastOk, now) <= stale;
  const anyFresh = rows.some((r) => r.lastOk && age(r.lastOk, now) <= stale);
  if (row.rec.result === 'ok') return fresh ? { state: 'ok', row } : { state: anyFresh ? 'warn' : 'bad', row, why: `The last good copy is ${ago(row.lastOk, s.now)}.` };
  if (role === 'local') return { state: fresh || anyFresh ? 'warn' : 'bad', row, why: 'The last backup failed.' };
  return fresh ? { state: 'note', row, why: 'The last copy did not finish; it tries again on the next run.' } : { state: anyFresh ? 'warn' : 'bad', row, why: `The last good copy is ${ago(row.lastOk, s.now)}.` };
}

// how a group of tests stands: seal (all passed) | half (some) | dashed (none yet) | fail | none (no test applies)
function testedMark(list) {
  if (!list.length) return 'none';
  if (list.some((t) => t.state === 'failed')) return 'fail';
  const ok = list.filter((t) => t.state === 'passed' || t.state === 'old').length;
  if (ok === list.length) return 'seal';
  return ok || list.some((t) => t.state === 'partly') ? 'half' : 'dashed';
}

const WHEN = { media: 'every week', config: 'every night', offsite: 'every week', apps: 'one app a night', pool: 'every month', spot: 'every month', compare: 'every week', boot: 'every week', bundle: 'every month', disks: 'set in MOS', kit: 'when you choose' };
const testLine = (t, s) => {
  const w = WHEN[t.id] || ''; const when = t.finished ? ` ${ago(t.finished, s.now)}` : '';
  const word = { passed: 'passed', old: 'passed', due: 'check due', failed: 'FAILED', waiting: 'waiting', notyet: 'not tested yet', partly: 'partly tested', you: 'you choose when', snoozed: 'failed, snoozed' }[t.state] || t.state;
  return `${t.title}: ${word}${t.state === 'passed' || t.state === 'old' || t.state === 'due' || t.state === 'failed' ? when : ''}${w ? ` · ${w}` : ''}`;
};

export function buildStrip(s, extra = {}) {
  if (!s) return [];
  const f = s.features || {}; const now = nowOf(s); const T = tests(s); const byId = (...ids) => T.filter((t) => ids.includes(t.id));
  const hidden = (s.ui && s.ui.hidden_safeguards) || [];
  const tiles = [];
  const add = (t) => { if (!hidden.includes(t.id)) tiles.push({ badge: null, tested: 'none', lines: [], link: null, count: 0, sum: '', ...t }); };

  // 1 app updates
  const upOn = extra.updatesOn !== false; const ready = extra.ready || 0;
  add({ id: 'updates', label: 'App updates', icon: 'mdi-arrow-up-circle-outline', use: upOn, badge: upOn ? 'ok' : null, count: ready,
    lines: upOn ? [ready ? `${ready} app update${ready === 1 ? '' : 's'} waiting. Nothing is wrong: this is just news.` : 'Every app is up to date.', 'Each update takes an undo point first and undoes itself if the app does not start.'] : ['Checking for app updates is switched off.'], link: { tab: 'apps' }, off: 'Turn on checking for updates' });
  // 2 undo points
  const sh = f.snapshots ? snapshotHealth(s) : null;
  const poolsFull = f.snapshots && s.snapshots && s.snapshots.summary ? (s.snapshots.summary.pools || []).filter((p) => p.free_percent != null && p.free_percent < 10) : [];
  const undoWarn = f.snapshots && (sh.rows.some((r) => r.level === 'warn') || poolsFull.length > 0);
  const newest = f.snapshots ? Math.max(0, ...(((s.snapshots || {}).summary || {}).policies || []).map((p) => p.newest_epoch || 0)) : 0;
  add({ id: 'undo', label: 'Undo points', icon: 'mdi-history', sum: newest ? `Newest ${ago(new Date(newest * 1000).toISOString(), s.now)}` : 'None yet', use: !!f.snapshots, badge: f.snapshots ? (undoWarn ? 'warn' : sh.rows.length ? 'ok' : 'wait') : null,
    lines: f.snapshots ? [sh.text || sh.title, ...sh.rows.filter((r) => r.level === 'warn').map((r) => `${r.name}: ${r.text}.`), ...poolsFull.map((p) => `${p.mount} has only ${p.free_percent}% free, so undo points are paused.`)] : ['Instant restore points for your app folders are switched off.'], link: { tab: 'settings', path: 'settings/undo' } });
  // 3 local backup, 4 off-site copy
  [['local', 'local', 'Local backup', 'mdi-database-outline', ['config', 'apps', 'pool', 'spot']], ['offsite', 'offsite', 'Off-site copy', 'mdi-cloud-outline', ['offsite']]].forEach(([id, role, label, icon, ids]) => {
    const p = placeState(s, role); const tl = byId(...ids);
    const sum = !p ? '' : p.state === 'run' ? 'Copying now' : p.state === 'wait' ? 'First run waiting' : p.row.lastOk ? `${p.state === 'ok' ? 'Backed up' : 'Last good'} ${ago(p.row.lastOk, s.now)}` : 'No backup yet';
    add({ id, label, icon, use: !!p, badge: p ? p.state : null, tested: p ? testedMark(tl) : 'none', sum,
      lines: p ? [p.state === 'ok' ? `Backed up ${ago(p.row.lastOk, s.now)}. ${p.row.stats && p.row.stats.snapshots ? `${p.row.stats.snapshots} restore points kept.` : ''}`.trim() : (p.why || p.row.text), ...tl.map((t) => testLine(t, s))] : [`No ${role === 'local' ? 'local' : 'off-site'} backup place is set up.`], link: { tab: 'home', path: 'home/places' } });
  });
  // 5 the media library: local staging + cloud, joined by mergerfs, kept in step by the mover
  {
    const m = s.media || {}; const mode = m.mode || f.media_mode || 'keep_both'; const mv = moverState(s); const is = mediaIssues(s); const worst = is.find((i) => i.level === 'bad') ? 'bad' : is.find((i) => i.level === 'warn') ? 'warn' : is.find((i) => i.level === 'note') ? 'note' : null;
    const ck = m.check; const totals = ck && ck.dirs ? Object.values(ck.dirs).reduce((a, d) => ({ l: a.l + (d.local_bytes || 0), c: a.c + (d.cloud_bytes || 0) }), { l: 0, c: 0 }) : null;
    const badge = !f.media ? null : mv.state === 'running' ? 'run' : worst || (mv.state === 'failed' ? 'warn' : (!ck && !(m.sync && m.sync.finished)) ? 'wait' : 'ok');
    add({ id: 'media', label: 'Media library', icon: 'mdi-movie-open-outline', use: !!f.media, badge, tested: f.media ? testedMark(byId('media')) : 'none', hereSum: totals ? `${fmtMediaBytes(totals.l)} here` : 'size not measured', cloudSum: totals ? `${fmtMediaBytes(totals.c)} in the cloud` : 'size not measured',
      sum: !f.media ? '' : mv.state === 'running' ? 'Copying now' : (ck && ck.result === 'ok') ? (mode === 'keep_both' ? 'Both copies match' : MODES[mode].short) : MODES[mode].short,
      lines: f.media ? [`${MODES[mode].title}.`, totals ? `${fmtMediaBytes(totals.l)} here, ${fmtMediaBytes(totals.c)} in the cloud.` : 'Sizes are measured by the weekly check.', `The mover: ${mv.title}${mv.detail ? `. ${mv.detail}` : ''}`, ...is.map((i) => i.why), ...byId('media').map((t) => testLine(t, s))] : ['Your media library (local disks plus the cloud, joined as one) is not managed here yet.'],
      link: { tab: 'media', path: 'media' }, off: 'Set up the media library' });
  }
  // 6 the disks, each with its own state (the same facts the picture draws)
  const groups = diskGroups(s); const every = groups.flatMap((g) => g.disks); const total = groups.reduce((n, g) => n + g.total, 0);
  // before the first disk check of this version the SMART list is not tied to a pool, so it is read on its own
  const rd = (s.readiness && s.readiness.disks) || {}; const loose = rd.all ? [] : (rd.smart || []).filter((d) => !d.ok);
  const worst = groups.some((g) => g.level === 'bad') ? 'bad' : loose.length || groups.some((g) => g.level === 'warn') ? 'warn' : 'ok';
  const troubled = every.filter((d) => d.level === 'bad' || d.level === 'warn').length + groups.reduce((n, g) => n + g.missing, 0);
  add({ id: 'disks', label: 'Disks', icon: 'mdi-harddisk', use: total > 0, badge: total ? worst : null, tested: testedMark(byId('disks')), count: troubled, groups: total ? groups : null,
    lines: total ? [...groups.map((g) => `${g.label}: ${g.fitted} of ${g.total} disk${g.total === 1 ? '' : 's'}${g.word ? `, ${g.word}` : ''}${g.free != null ? `, ${g.free}% free` : ''}.`), ...every.filter((d) => d.level === 'bad' || d.level === 'warn').map((d) => `${d.dev.split('/').pop()} (${d.model}): ${d.problem}`), ...loose.map((d) => `${d.model || d.dev}: ${d.problem}`), ...byId('disks').map((t) => testLine(t, s))] : ['No disk information yet.'], link: { tab: 'home', path: 'home/disks' } });
  // 6 spare boot flash
  const sy = s.flash && s.flash.sync; const syBad = f.second_flash && (!sy || sy.result !== 'ok' || age(sy.finished, now) > 48 * HOUR);
  add({ id: 'spare', label: 'Spare boot flash', icon: 'mdi-usb-flash-drive-outline', sum: sy && sy.finished ? `Synced ${ago(sy.finished, s.now)}` : 'Not synced yet', use: !!f.second_flash, badge: f.second_flash ? (s.flash && s.flash.boot && s.flash.boot.running_from_backup ? 'bad' : syBad ? 'warn' : 'ok') : null, tested: testedMark(byId('compare')),
    lines: f.second_flash ? [sy && sy.finished ? `Kept identical to the main flash; last updated ${ago(sy.finished, s.now)}.` : 'Not updated yet.', ...byId('compare').map((t) => testLine(t, s))] : ['No spare boot flash is set up.'], link: { tab: 'home', path: 'home/flash' }, off: 'Set up a spare boot flash' });
  // 7 weekly boot test
  const bt = byId('boot')[0]; const btRun = !!s.boot_test_run;
  add({ id: 'boot', label: 'Weekly boot test', icon: 'mdi-restart', use: !!f.boot_test, badge: f.boot_test ? (btRun ? 'run' : bt && bt.state === 'failed' ? 'warn' : bt && (bt.state === 'passed' || bt.state === 'old') ? 'ok' : 'wait') : null, tested: f.boot_test ? testedMark(byId('boot')) : 'none',
    lines: f.boot_test ? [btRun ? 'The NAS is starting from the spare flash and will return by itself.' : bt ? testLine(bt, s) : 'Not tested yet. Start the first one yourself, near the NAS.'] : ['Starts the NAS from the spare flash once a week to prove it works. Not switched on.'], link: { tab: 'home', path: 'home/flash' }, off: 'Turn on the weekly boot test' });
  // 8 off-site flash copy
  const bu = s.flash && s.flash.bundle; const buBad = f.flash_bundle && bu && (bu.result && bu.result !== 'ok' || age(bu.finished, now) > 10 * DAY);
  add({ id: 'flashcopy', label: 'Off-site flash copy', icon: 'mdi-cloud-lock-outline', sum: bu && bu.finished ? `Copied ${ago(bu.finished, s.now)}` : 'Not made yet', use: !!f.flash_bundle, badge: f.flash_bundle ? (buBad ? 'warn' : bu ? 'ok' : 'wait') : null, tested: f.flash_bundle ? testedMark(byId('bundle')) : 'none',
    lines: f.flash_bundle ? [bu && bu.finished ? `An encrypted copy of the boot flash was made ${ago(bu.finished, s.now)}.` : 'The first copy has not been made yet.', ...byId('bundle').map((t) => testLine(t, s))] : ['An encrypted copy of the boot flash is not being kept off-site.'], link: { tab: 'home', path: 'home/flash' }, off: 'Turn on the off-site flash copy' });
  // 9 test restores
  const trT = T.filter((t) => ['config', 'offsite', 'apps', 'pool', 'spot'].includes(t.id)); const trAny = trT.some((t) => t.state === 'passed' || t.state === 'old' || t.state === 'partly');
  const ra = s.rehearsal && s.rehearsal.apps; const proven = ra && ra.proven ? ra.proven.length : null;
  add({ id: 'testrestores', label: 'Test restores', icon: 'mdi-check-decagram-outline', sum: proven != null && ra.total ? `${proven} of ${ra.total} apps` : trAny ? 'Some passed' : 'None yet', use: f.rehearsal !== false, badge: f.rehearsal === false ? null : trT.some((t) => t.state === 'failed') ? 'warn' : trAny ? 'ok' : 'wait', tested: testedMark(trT),
    lines: f.rehearsal === false ? ['Practice restores are switched off.'] : trT.map((t) => testLine(t, s)), link: { tab: 'settings' }, off: 'Turn on practice restores' });
  // 10 the password kept outside the NAS
  const kit = byId('kit')[0];
  add({ id: 'kit', label: 'Password check', icon: 'mdi-key-outline', sum: kit && (kit.state === 'passed' || kit.state === 'old') ? 'Password proven' : kit && kit.state === 'failed' ? 'Did not open' : 'Not checked', use: true, badge: kit && kit.state === 'failed' ? 'warn' : 'you', tested: kit && (kit.state === 'passed' || kit.state === 'old') ? 'seal' : kit && kit.state === 'failed' ? 'fail' : 'dashed',
    lines: ['Everything off-site is encrypted with your backup password. Type the copy from your password manager to prove it opens the backups.', kit ? testLine(kit, s) : ''].filter(Boolean), link: { tab: 'home', anchor: 'rebuild' } });
  // 11 heat and power: what the NAS measures, plus the CPU speed limit if one is set
  const h = s.health || {}; const temps = (((s.readiness || {}).disks || {}).all || []).filter((d) => d.temp_c != null);
  const hotDisk = temps.filter((d) => d.temp_c >= (d.kind === 'hdd' ? 50 : 70));
  const heatBad = h.cpu_c >= 95 ? 'bad' : h.cpu_c >= 85 || hotDisk.length ? 'warn' : 'ok';
  add({ id: 'heat', label: 'Heat and power', icon: 'mdi-thermometer', use: h.cpu_c != null || !!f.cpu, badge: h.cpu_c != null || f.cpu ? heatBad : null, sum: h.cpu_c != null ? `Processor ${h.cpu_c} °C` : f.cpu ? 'Speed limit on' : '',
    lines: [...(h.cpu_c != null ? [`Processor ${h.cpu_c} °C.`] : []), ...(temps.length ? [`Disks ${Math.min(...temps.map((d) => d.temp_c))} to ${Math.max(...temps.map((d) => d.temp_c))} °C.`] : []), ...hotDisk.map((d) => `${d.dev.split('/').pop()} is running hot (${d.temp_c} °C).`), f.cpu ? 'The CPU speed limit is applied at every start to keep the NAS cool.' : 'No CPU speed limit is set.'], link: { tab: 'settings' }, off: 'Turn on heat and power control' });
  // 12 to 14 come from the hourly health check, so they appear once it has run
  if (!s.health) return tiles;
  // 12 cloud space
  const cl = h.cloud || []; const known = cl.filter((c) => c.used_percent != null);
  const clBad = known.some((c) => c.used_percent >= 95) ? 'bad' : known.some((c) => c.used_percent >= 80) || cl.some((c) => c.state === 'unreachable') ? 'warn' : known.length ? 'ok' : 'wait';
  const fullest = [...known].sort((a, b) => b.used_percent - a.used_percent)[0];
  const cloudLine = (c) => (c.state === 'ok' ? `${c.remote}: ${fmtMediaBytes(c.free)} free of ${fmtMediaBytes(c.total)} (${c.used_percent}% used).` : c.state === 'unsupported' ? `${c.remote}: this service does not say how much space is left.` : `${c.remote}: did not answer.`);
  add({ id: 'cloud', label: 'Cloud space', icon: 'mdi-cloud-percent-outline', use: cl.length > 0, badge: cl.length ? clBad : null, clouds: cl,
    sum: fullest ? `${fmtMediaBytes(fullest.free)} free` : cl.some((c) => c.state === 'unreachable') ? 'Cloud not answering' : cl.length ? 'Not reported' : '', lines: cl.length ? cl.map(cloudLine) : ['Cloud space is checked every hour; no result yet.'], link: { tab: 'settings', path: 'settings/places' } });
  // 13 network
  const n = h.net; const speed = n && n.speed_mbps > 0 ? (n.speed_mbps >= 1000 ? `${n.speed_mbps / 1000} Gb/s` : `${n.speed_mbps} Mb/s`) : '';
  const netBad = !n ? null : !n.up ? 'bad' : (n.speed_mbps > 0 && n.speed_mbps < 1000) || n.errors > 100 ? 'warn' : 'ok';
  add({ id: 'network', label: 'Network', icon: 'mdi-lan', use: !!n, badge: netBad, sum: !n ? '' : !n.up ? 'Link down' : speed || 'Connected',
    lines: n ? [`${n.iface || 'No default route'}: ${n.up ? `connected${speed ? ` at ${speed}` : ''}` : 'link down'}.`, ...(n.errors ? [`${n.errors} transmission errors since the NAS started.`] : [])] : ['The network is checked every 30 seconds; no result yet.'] });
  // 14 UPS
  const u = h.ups; const onBatt = u && u.present && /\bOB\b/.test(u.status); const lowBatt = u && u.present && /\bLB\b/.test(u.status);
  add({ id: 'ups', label: 'UPS', icon: 'mdi-battery-charging-outline', use: !!(u && u.present), badge: u && u.present ? (lowBatt ? 'bad' : onBatt ? 'warn' : 'ok') : null, offText: h.ups ? 'No UPS' : 'Not checked',
    sum: u && u.present ? `${onBatt ? 'On battery' : 'On mains'}${u.charge != null ? `, ${u.charge}%` : ''}` : '',
    lines: u && u.present ? [`${u.name}: ${onBatt ? 'running on the battery' : 'on mains power'}${u.charge != null ? `, ${u.charge}% charged` : ''}${u.runtime_s ? `, about ${Math.round(u.runtime_s / 60)} minutes left` : ''}.`] : ['No UPS is connected to the NAS, or MOS has not been set up to talk to it. A power cut stops the NAS at once.'] });
  return tiles;
}

// the one-line count under the strip
export function stripSummary(tiles, conf, s) {
  const used = tiles.filter((t) => t.use); const nb = (s && s.backup && s.backup.last_run) ? ago(s.backup.last_run, s.now) : '';
  return `${used.length} of ${tiles.length} in use${conf ? ` · proven ${conf.passed} of ${conf.total}` : ''}${nb ? ` · last backup ${nb}` : ''}`;
}
