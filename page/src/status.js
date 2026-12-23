// Shared status helpers for the plugin page and the dashboard widget.
// The engine writes status.json; `mos-restic-backup --status` returns it with a few live facts.

const TOKEN = () => { try { return localStorage.getItem('authToken'); } catch (e) { return null; } };

async function post(url, body) {
  let res;
  try {
    res = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${TOKEN()}` },
      body: JSON.stringify(body),
    });
  } catch (e) { throw new Error('The NAS cannot be reached. Check the connection, then try again.'); }
  if (res.status === 401 || res.status === 403) throw new Error('Your MOS sign-in has expired. Reload the page and sign in again.');
  if (!res.ok) throw new Error(`The NAS answered with an error (HTTP ${res.status}). Try again in a moment.`);
  return res.json();
}

// The query endpoint's response envelope is not documented; accept the common shapes.
function unwrap(r) {
  let v = r && (r.data ?? r.output ?? r.result ?? r.stdout ?? r);
  if (typeof v === 'string') { try { v = JSON.parse(v); } catch (e) { /* leave as text */ } }
  return v;
}

// POST /mos/plugins/query answers { success, output, exit_code, duration_ms, timed_out }; with parse_json the
// output is already an object. A failed command returns its error text in output.
export async function queryHelper(args, timeout = 20) {
  const r = await post('/api/v1/mos/plugins/query', {
    command: 'mos-restic-backup', args, timeout, parse_json: true,
  });
  if (r && r.success === false) throw new Error(typeof r.output === 'string' ? r.output : 'command failed');
  return unwrap(r);
}

export const fetchStatus = () => queryHelper(['--status']);
export const fetchSettings = () => queryHelper(['--settings']);
export const fetchRemotes = () => queryHelper(['--remotes'], 30);
export const fetchContainers = () => queryHelper(['--containers'], 30);
export const fetchDisks = () => queryHelper(['--disks']);
export const fetchAppdata = () => queryHelper(['--appdata']);
export const fetchPools = () => queryHelper(['--pools']);
export const fetchSizes = () => queryHelper(['--sizes']);
export const fetchUpdates = () => queryHelper(['--updates'], 30);
export const fetchCpu = () => queryHelper(['--cpu'], 15);
export const fetchTree = (path) => queryHelper(['--tree', path], 30);
export const fetchSnapshots = (dest) => queryHelper(['--snapshots', dest], 120);
export const snapshotLs = (dest, snap, path) => queryHelper(['--snapshot-ls', dest, snap, path || '/'], 120);
export const fetchSnapList = () => queryHelper(['--snap-list'], 60);
export const snapLs = (policy, snap, path) => queryHelper(['--snap-ls', policy, snap, path || '/'], 60);
export const subvolPlan = (dir, back) => queryHelper([back ? '--subvol-plan-back' : '--subvol-plan', dir], 120);
export const listFolder = (path) => queryHelper(['--ls', path]);
export const passwordStatus = () => queryHelper(['--password-status']);
export const passwordShow = () => queryHelper(['--password-show']);
export const resticInfo = () => queryHelper(['--restic-info']);
export const testFolder = (path) => queryHelper(['--test-folder', path], 30);
export const testRclone = (remote, dir) => queryHelper(['--test-rclone', remote, dir || ''], 50);

// POST /mos/plugins/executefunction starts the function and answers { status: 'started' } at once.
// `name` makes MOS show start/finish notifications.
export async function runAction(fn, name) {
  return post('/api/v1/mos/plugins/executefunction', { plugin: 'mos-restic-backup', function: fn, name: name || fn });
}

// Saving = write the plugin's settings mailbox through the MOS settings API, then ask the plugin to validate
// and apply it (copies it to the authoritative file on the boot flash and refreshes the cron jobs).
export async function saveSettings(settings) {
  const payload = JSON.parse(JSON.stringify(settings));
  delete payload._action;
  await post('/api/v1/mos/plugins/settings/mos-restic-backup', payload);
  return runAction('apply_settings', 'Restic backup settings');
}

// Actions that need arguments (passwords, devices) cannot travel on a command line: they go into the settings
// mailbox as "_action", which the plugin removes immediately and performs. Resolves with the action's outcome.
const SLOW = ['restore', 'snapshot_restore', 'snapshot_rollback', 'recover_app', 'check'];   // listed under Running jobs
const MAX_MISSES = 60;   // about two minutes without an answer
export async function doAction(settings, action, label, timeoutMs = 600000) {
  const started = Date.now();
  const payload = JSON.parse(JSON.stringify(settings));
  payload._action = action;
  await post('/api/v1/mos/plugins/settings/mos-restic-backup', payload);
  await runAction('run_action', label || action.type);
  await new Promise((r) => setTimeout(r, 1500));
  let misses = 0;
  while (Date.now() - started < timeoutMs) {
    let st;
    try { st = await fetchStatus(); misses = 0; } catch (e) {
      // one missed check says nothing about the action, which carries on by itself on the NAS
      misses += 1;
      if (misses >= MAX_MISSES) return { state: 'failed', message: `${e.message || e} The result is not known and it may still be running on the NAS: ${SLOW.includes(action.type) ? 'check Running jobs' : 'give it time'} before starting it again.` };
    }
    const a = st && st.actions && st.actions[action.type];
    if (a && a.finished && new Date(a.finished).getTime() >= started - 2000 && a.state !== 'running') return a;
    await new Promise((r) => setTimeout(r, 2000));
  }
  return { state: 'failed', message: 'Gave up waiting for the result. It may still be running on the NAS: check the log there before starting it again.' };
}

import { nextRuns, describe, fromCron } from './lib/schedule.js';
import { headline } from './lib/health.js';

const ageHours = (iso, now) => (iso ? (new Date(now || Date.now()) - new Date(iso)) / 3.6e6 : Infinity);

export function ago(iso, now) {
  if (!iso) return 'never';
  const h = ageHours(iso, now);
  if (h < 0.02) return 'just now';
  if (h < 1) return `${Math.round(h * 60)} min ago`;
  if (h < 48) return `${Math.round(h)} h ago`;
  return `${Math.round(h / 24)} days ago`;
}

// One row per configured destination, with a health level and a plain-English line.
//   level: ok | warn | bad | none (never run) ; text: what the user reads
export function destinationRows(s) {
  if (!s) return [];
  const stale = s.stale_hours || 36;
  const recs = (s.backup && s.backup.destinations) || {};
  let list = s.destinations;
  if (!list) {   // an older helper: derive the two classic destinations from the status itself
    list = [];
    if (s.features && s.features.local) list.push({ id: 'local', name: 'Local backup', role: 'local' });
    if (s.features && s.features.cloud) list.push({ id: 'cloud', name: 'Cloud copy', role: 'offsite' });
  }
  const running = !!(s.backup && s.backup.running);
  return list.map((d) => {
    const rec = recs[d.id] || (d.id === 'local' ? s.backup && s.backup.local : d.id === 'cloud' ? s.backup && s.backup.cloud : null) || null;
    const row = { ...d, rec, stats: rec && rec.stats, check: rec && rec.check, lastOk: rec && (rec.last_ok || (rec.result === 'ok' ? rec.finished : null)) };
    const label = d.role === 'local' ? 'local backup' : 'copy';
    if (!rec || !rec.result) { row.level = 'none'; row.text = running ? 'The first backup is running now' : 'No backup yet. The first one runs on schedule.'; return row; }
    const age = ageHours(row.lastOk, s.now);
    if (rec.result === 'ok') {
      if (age > stale) { row.level = 'bad'; row.text = `Last successful ${label} is ${ago(row.lastOk, s.now)}`; } else { row.level = 'ok'; row.text = `Backed up ${ago(row.lastOk, s.now)}`; }
    } else if (d.role === 'local') { row.level = 'bad'; row.text = `The last ${label} failed${row.lastOk ? ` (last good one ${ago(row.lastOk, s.now)})` : ''}`; }
    else if (age > stale) { row.level = 'bad'; row.text = `${d.name} has not been updated for ${Math.round(age)} hours`; }
    else { row.level = 'warn'; row.text = `The last copy to ${d.name} failed. Your local backup is fine, it will retry on the next run.`; }
    if (row.check && row.check.result === 'failed') { row.level = 'bad'; row.text = `${d.name} failed its integrity check`; }
    return row;
  });
}

export function nextBackup(s, from) {
  const c = s && s.schedule && s.schedule.backup;
  if (!c || !s.enabled) return null;
  const r = nextRuns(c, 1, from || new Date(s.now || Date.now()));
  return r.length ? r[0] : null;
}

// level: ok | warn | bad | none, with the reasons shown to the user; running = a backup is in progress now.
// The rules live in lib/health.js (a test that has not run yet, or ran a while ago, never colours the answer).
export function summarize(s) {
  const h = headline(s);
  return { level: h.level, state: h.state, items: h.reasons, reasons: h.reasons.filter((r) => r.level !== 'note').map((r) => r.why), notes: h.reasons.filter((r) => r.level === 'note').map((r) => r.why), running: h.running, title: h.title, strips: h.strips, testsNote: h.testsNote };
}

// Scrub (disk integrity check) of one pool. MOS schedules it in its own pool settings; the engine reports the last run and that schedule.
// A scrub is "due" when the last one is older than one and a half schedule intervals (or older than 35 days with no schedule).
export function scrubInfo(p, now = Date.now()) {
  const sc = (p && p.scrub) || {}; const sch = sc.mos_schedule || {};
  const last = sc.started_epoch ? sc.started_epoch * 1000 : null;
  const running = /running/i.test(sc.status || '');
  let next = null; let interval = null;
  if (sch.enabled && sch.cron) { const r = nextRuns(sch.cron, 2, new Date(now)); if (r.length) next = r[0]; if (r.length > 1) interval = r[1] - r[0]; }
  const limit = interval ? interval * 1.5 : 35 * 864e5;
  const overdue = !running && last != null && now - last > limit;
  const errors = !!(sc.summary && /error/i.test(sc.summary) && !/no errors/i.test(sc.summary));
  const scheduleText = sch.enabled && sch.cron ? describe(fromCron(sch.cron)) : '';
  let level = 'ok'; let text;
  if (running) { level = 'run'; text = 'A scrub is running now'; }
  else if (errors) { level = 'bad'; text = `The last scrub found problems: ${sc.summary}`; }
  else if (last == null && !sch.enabled) { level = 'warn'; text = 'Never scrubbed, and no scrub is scheduled. Turn one on in the MOS pool settings.'; }
  else if (last == null) { level = 'none'; text = 'No scrub has run yet; the first is scheduled.'; }
  else if (overdue) { level = 'warn'; text = sch.enabled ? `A scrub is due: the last one was ${ago(new Date(last).toISOString(), now)}.` : `The last scrub was ${ago(new Date(last).toISOString(), now)} and none is scheduled. Turn one on in the MOS pool settings.`; }
  else text = `Last scrub ${ago(new Date(last).toISOString(), now)}${sc.summary ? `, ${sc.summary}` : ''}.`;
  return { level, text, last, running, overdue, errors, scheduled: !!sch.enabled, scheduleText, next, duration: sc.duration || '' };
}

// Snapshot health from status.json (.snapshots.summary is written by the hourly snapshot job).
//   level: ok | warn | bad | none ; rows: one per folder with scheduled snapshots
const epochIso = (e) => (e ? new Date(e * 1000).toISOString() : null);
export function snapshotHealth(s) {
  const f = (s && s.features) || {};
  if (!s || !f.snapshots) return { level: 'none', title: 'Undo points are off', text: 'Instant copies of your app folders. Set them up in Settings, Undo points.', rows: [], reasons: [] };
  const sm = s.snapshots && s.snapshots.summary;
  if (!sm) return { level: 'none', title: 'Waiting for the first undo points', text: 'The job runs every hour.', rows: [], reasons: [] };
  const reasons = []; let level = 'ok';
  const bump = (l, why) => { reasons.push(why); if (l === 'bad' || (l === 'warn' && level === 'ok')) level = l; };
  const rows = (sm.policies || []).filter((p) => p.enabled !== false).map((p) => {
    const name = p.path.split('/').filter(Boolean).pop();
    const iso = epochIso(p.newest_epoch); const age = ageHours(iso, s.now); const every = p.every_hours || 6;
    const r = { id: p.id, name, path: p.path, count: p.count || 0, newest: iso };
    if (!p.is_subvolume) { r.level = 'warn'; r.text = 'Not a subvolume yet: convert it to protect it'; }
    else if (!iso) { r.level = 'none'; r.text = 'No undo point yet'; }
    else if (age > Math.max(3, every * 2.5)) { r.level = 'warn'; r.text = `No new undo point for ${Math.round(age)} hours`; }
    else { r.level = 'ok'; r.text = `Latest ${ago(iso, s.now)}, ${r.count} kept`; }
    if (r.level === 'warn') bump('warn', `${name}: ${r.text}`);
    return r;
  });
  if (!rows.length) bump('warn', 'No folder has scheduled undo points yet');
  (sm.pools || []).forEach((p) => {
    if (p.device_errors > 0) bump('bad', `${p.mount}: the disks report errors (${p.device_errors} counters are not zero)`);
    const sc = scrubInfo(p, s.now ? new Date(s.now).getTime() : Date.now());
    if (sc.level === 'bad') bump('bad', `${p.mount}: ${sc.text}`); else if (sc.level === 'warn') bump('warn', `${p.mount}: ${sc.text}`);
    if (p.free_percent != null && p.free_percent < 10) bump('warn', `${p.mount} has only ${p.free_percent}% free: undo points are paused`);
  });
  const newest = rows.map((r) => r.newest).filter(Boolean).sort().pop();
  return { level, title: level === 'ok' ? 'Undo points are healthy' : 'Undo points need attention', text: newest ? `${rows.length} folder${rows.length === 1 ? '' : 's'} protected, newest undo point ${ago(newest, s.now)}` : '', rows, reasons, newest };
}

export const levelColor = { ok: 'success', warn: 'warning', bad: 'error', none: 'grey', run: 'info' };
export const levelWord = { ok: 'Healthy', warn: 'Warning', bad: 'Problem', none: 'Not run yet', run: 'In progress' };
export { fmtTime, fmtBytes } from './lib/format.js';
