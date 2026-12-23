// health.js - the one place that decides what the page and the dashboard widget say about overall health.
//
// Rules (docs/redesign/SPEC.md, section d):
//   * Three questions are kept apart: is it set up, is it working, has it been proven by a test.
//   * The headline only reacts to what is SET UP and WORKING, and to a test that FAILED.
//   * "Not tested yet", "tested a while ago" and "waiting" are calm information: they never colour the headline.
//   * A test that is overdue by far more than its own rhythm is a blue NOTE ("check due"), never a warning.
//   * Red is for a fault that leaves data one failure away from loss; amber is for something switched on that has
//     stopped working, or a test that failed (another layer still covers you).
// Everything is a pure function of status.json, so it can be tested row by row.
import { destinationRows, nextBackup, snapshotHealth, scrubInfo, ago } from '../status.js';
import { mediaIssues, waitingOnly } from './media.js';

const HOUR = 3.6e6; const DAY = 864e5;
const nowOf = (s) => (s && s.now ? new Date(s.now).getTime() : Date.now());
const ageMs = (iso, now) => (iso ? now - new Date(iso).getTime() : Infinity);

// How a test stands. cadenceDays = how often it is meant to run; null = "when you choose".
//   passed | old (passed, between 1x and 2x its rhythm) | due (check due) | failed | waiting | notyet | partly | you
// What the spare flash boot test is doing, in words, from the moment it is asked for until the NAS restarts.
// A test asked for by hand that cannot start says why, so the button never seems to do nothing.
const BOOT_STEPS = {
  checking: 'Boot test starting: checking the spare flash matches the main one.',
  syncing: 'Boot test starting: bringing the spare flash up to date.',
  armed: 'Boot test: the NAS is restarting into the spare flash now. It checks itself, then returns to the main flash, in about 10 minutes.',
};
export function bootTestNote(s) {
  if (!s) return null;
  const run = s.boot_test_run;
  if (run) return { type: 'info', busy: true, text: BOOT_STEPS[run.phase] || 'Boot test in progress: the NAS will restart twice (about 10 minutes).' };
  const bt = s.boot_test || {}; const d = bt.deferred;
  // the spinner above ends when the engine clears boot_test_run, so a test you started yourself says how it went for a few hours
  const nowMs = new Date(s.now || Date.now()).getTime();
  const fin = bt.finished ? new Date(bt.finished).getTime() : 0;
  const deferredAt = d && d.at ? new Date(d.at).getTime() : 0;
  if (bt.mode === 'manual' && bt.result && fin && nowMs - fin < 6 * 36e5 && fin >= deferredAt) {
    return bt.result === 'ok'
      ? { type: 'success', busy: false, text: `The boot test passed. ${bt.message || ''}`.trim() }
      : { type: 'error', busy: false, text: `The boot test FAILED. ${bt.message || ''}`.trim() };
  }
  if (!d || (d.mode && d.mode !== 'manual')) return null;
  const at = new Date(d.at).getTime(); const now = new Date(s.now || Date.now()).getTime();
  if (bt.finished && new Date(bt.finished).getTime() > at) return null;
  if (!d.mode && now - at > 36e5) return null;   // an older note from before the page could tell who asked
  return { type: 'warning', busy: false, text: `The boot test did not start: ${d.reason}. Nothing was restarted. Try again when that has finished.` };
}

// after "Start the test", look again soon and often for a minute, so each step shows as it happens
export function watchBootTest(load) { [2, 5, 9, 14, 20, 28, 40, 55].forEach((sec) => setTimeout(load, sec * 1000)); }

export function testState(rec, cadenceDays, now) {
  const deferred = rec && rec.deferred && (!rec.finished || new Date(rec.deferred.at) > new Date(rec.finished));
  if (!rec || !rec.finished) return { state: deferred ? 'waiting' : (cadenceDays == null ? 'you' : 'notyet'), reason: deferred ? rec.deferred.reason : '' };
  if (rec.result === 'failed') return { state: 'failed', finished: rec.finished, message: rec.message || '' };
  if (rec.result !== 'ok') return { state: deferred ? 'waiting' : 'notyet', reason: deferred ? rec.deferred.reason : '' };
  if (cadenceDays == null) return { state: 'passed', finished: rec.finished };
  const age = ageMs(rec.finished, now); const cad = cadenceDays * DAY; const limit = Math.max(2 * cad, 7 * DAY);
  let state = age <= cad ? 'passed' : age <= limit ? 'old' : 'due';
  if (deferred) return { state: age > limit ? 'due' : 'waiting', finished: rec.finished, reason: rec.deferred.reason, waitingLong: age > limit };
  return { state, finished: rec.finished };
}

// What the person can do about a test, from the banner: run it again, switch it off, or look at its settings.
//   fn = the plugin function that runs it; confirm = ask first (it restarts the NAS); off = the setting that switches it off
export const TEST_ACTIONS = {
  config: { fn: 'run_rehearsal', off: ['rehearsal', 'enabled'] },
  offsite: { fn: 'run_rehearsal_cloud', off: ['rehearsal', 'enabled'] },
  apps: { fn: 'run_rehearsal_apps', off: ['rehearsal', 'enabled'] },
  pool: { fn: 'run_rehearsal_pool', off: ['rehearsal', 'enabled'] },
  spot: { fn: 'run_restore_verify', off: ['restore_verify', 'enabled'] },
  compare: { fn: 'run_flash_compare', off: ['second_flash', 'enabled'] },
  boot: { fn: 'run_boot_test', confirm: true, off: ['boot_test', 'enabled'] },
  bundle: { fn: 'run_bundle_check', off: ['flash_bundle', 'enabled'] },
  media: { fn: 'run_media_check', off: ['media', 'enabled'] },
  disks: { page: 'settings' },
  kit: { page: 'home' },
};

// The tests that are switched on for this NAS, each with where it stands. This is the "confidence" list.
export function tests(s) {
  const now = nowOf(s); const f = (s && s.features) || {}; const reh = (s && s.rehearsal) || {}; const out = [];
  const add = (id, title, how, t) => out.push({ id, title, how, ...t });
  if (f.rehearsal !== false) {
    add('config', 'Settings test restore', 'every night', testState(reh.local, 1, now));
    if (f.cloud) add('offsite', 'Off-site test restore', 'every week', testState(reh.cloud, 7, now));
    const a = reh.apps;
    if (a) {
      let t = testState(a, 30, now);
      const n = (v) => (Array.isArray(v) ? v.length : v || 0);
      if (n(a.failed) > 0) t = { state: 'failed', finished: a.finished, message: a.message || `${n(a.failed)} app${n(a.failed) === 1 ? '' : 's'} did not come back` };
      const skipped = n(a.skipped); const proven = n(a.proven); const total = a.total || 0;
      if (t.state === 'passed' || t.state === 'old' || t.state === 'due') t = total && proven < total - skipped ? { ...t, state: 'partly' } : t;
      add('apps', 'App test restores', 'one app a night', { ...t, detail: total ? `${proven} of ${total - skipped} apps` : '' });
    } else add('apps', 'App test restores', 'one app a night', { state: 'notyet' });
    add('pool', 'New pool test', 'every month', testState(reh.pool, 31, now));
  }
  if (f.restore_verify) add('spot', 'Spot check restore', 'every month', testState(s.restore_verify, 31, now));
  if (f.second_flash) add('compare', 'Spare flash comparison', 'every week', testState(s.flash && s.flash.compare, 7, now));
  if (f.boot_test) add('boot', 'Spare flash boot test', 'every week', testState(s.boot_test, 7, now));
  if (f.flash_bundle) add('bundle', 'Off-site boot flash check', 'every month', testState(s.bundle_check, 31, now));
  if (f.media) {
    const c = s.media && s.media.check; const mode = (s.media && s.media.mode) || f.media_mode;
    add('media', 'Media library check', 'every week', testState(c ? { result: c.result === 'ok' || mode !== 'keep_both' && c.result === 'differences' || c.result === 'differences' && waitingOnly(c) ? 'ok' : (c.result === 'differences' || c.result === 'failed') ? 'failed' : c.result, finished: c.finished, message: (c.message || '').replace(/\.$/, ''), deferred: s.media.deferred } : undefined, 7, now));
  }
  if (f.snapshots) {
    const pools = (s.snapshots && s.snapshots.summary && s.snapshots.summary.pools) || [];
    const sc = pools.map((p) => scrubInfo(p, now));
    const failed = sc.find((x) => x.errors);
    const t = failed ? { state: 'failed', message: failed.text } : sc.length && sc.every((x) => x.last == null) ? { state: 'notyet' } : sc.some((x) => x.overdue) ? { state: 'due' } : sc.length ? { state: 'passed' } : { state: 'notyet' };
    // as old as the pool checked longest ago, so that "tested" can say when
    const lasts = sc.map((x) => x.last).filter((x) => x != null);
    if (lasts.length) t.finished = new Date(Math.min(...lasts)).toISOString();
    add('disks', 'Disk check (scrub)', 'set in MOS', t);
  }
  add('kit', 'Password kept outside the NAS', 'when you choose', testState(s && s.kit, null, now));
  const snoozed = (s && s.ui && s.ui.snoozed) || {};
  out.forEach((t) => { if (t.state === 'failed' && t.finished && snoozed[t.id] === t.finished) t.state = 'snoozed'; });
  return out;
}

// The calm summary of testing: counts only, never a grade or a percentage.
export function confidence(s) {
  const list = tests(s); const c = { total: list.length, passed: 0, notyet: 0, waiting: 0, due: 0, failed: 0, partly: 0, you: 0, snoozed: 0 };
  let newest = null;
  list.forEach((t) => {
    if (t.state === 'passed' || t.state === 'old') c.passed++; else if (c[t.state] != null) c[t.state]++;
    if (t.finished && (!newest || t.finished > newest)) newest = t.finished;
  });
  const notRun = c.notyet + c.you + c.partly;
  const bits = [];
  if (notRun) bits.push(`${notRun} test${notRun === 1 ? '' : 's'} not run yet`);
  if (c.waiting) bits.push(`${c.waiting} waiting`);
  if (c.snoozed) bits.push(`${c.snoozed} snoozed`);
  return { ...c, newest, list, notRun, note: bits.join(' · '), line: `Tested ${c.passed} of ${c.total} ways back${newest ? ` · newest ${ago(newest, s && s.now)}` : ''}${bits.length ? ` · ${bits.join(', ')}` : ''}` };
}

// The overall answer. state: protected | attention | problem | starting | unset | unknown
//   level (for colours): ok | warn | bad | none
//   reasons: [{ level: bad|warn|note, why }], worst first
//   strips: things happening now, shown next to the headline, never instead of it
export function headline(s) {
  if (!s) return { state: 'unknown', level: 'none', title: "Can't read the status right now", reasons: [], strips: [], running: false, testsNote: '', conf: confidence(null) };
  const now = nowOf(s); const f = s.features || {}; const reasons = [];
  const add = (level, why, extra) => reasons.push({ level, why, ...(extra || {}) });
  const running = !!(s.backup && s.backup.running);
  const strips = [];
  if (running) strips.push(`Backing up now (started ${ago(s.backup.running.started, s.now)})${s.backup.running.step ? `: ${s.backup.running.step}` : ''}`);
  const bn = bootTestNote(s); if (bn) strips.push(bn.text);

  const rows = destinationRows(s); const stale = (s.stale_hours || 36) * HOUR;
  const hasPlaces = rows.length > 0;
  const fresh = rows.filter((r) => r.lastOk && ageMs(r.lastOk, now) <= stale);
  const anyRun = rows.some((r) => r.lastOk);

  if (!hasPlaces) return { state: 'unset', level: 'none', title: 'Not set up yet: choose where to keep your backups', reasons, strips, running, testsNote: '', conf: confidence(s) };
  if (!s.enabled) add('warn', `Automatic backups are off.${anyRun ? ` The newest backup is ${ago(rows.map((r) => r.lastOk).filter(Boolean).sort().pop(), s.now)}.` : ''}`);

  // backups themselves
  rows.forEach((r) => {
    if (r.check && r.check.result === 'failed') add('bad', `${r.name} failed its integrity check. Some backups may be damaged.`);
    if (!r.rec || !r.rec.result) return;
    const age = ageMs(r.lastOk, now);
    if (r.lastOk && age > stale) {
      if (fresh.length === 0) add('bad', `Nothing has been backed up for ${Math.max(1, Math.round(age / DAY))} days.`);
      else add('warn', `${r.name} has not updated for ${Math.max(1, Math.round(age / DAY))} days. Your other copy is fine.`);
    } else if (r.rec.result !== 'ok') {
      if (r.role === 'local') add('warn', `Last night's backup failed.${r.lastOk ? ` The last good one is from ${ago(r.lastOk, s.now)}.` : ''} It tries again on the next run.`);
      else add('note', `The last copy to ${r.name} did not finish. It tries again on the next run.`);
    }
  });

  // the NAS itself
  if (s.flash && s.flash.boot && s.flash.boot.running_from_backup) add('bad', 'The NAS started from the spare boot flash. The main one may have failed.');
  const dpools = (s.readiness && s.readiness.disks && s.readiness.disks.pools) || [];
  dpools.forEach((p) => {
    if (p.missing > 0 || p.present < p.devices) add('bad', `${p.mount.split('/').pop()} is missing a disk. Your data is still there, but one more failure would lose it.`);
    else if (/^(single|raid0)$/i.test(p.data_profile || '')) add('bad', `${p.mount.split('/').pop()} keeps one copy of your data (${p.data_profile}), so one failing disk would lose it.`);
  });
  ((s.readiness && s.readiness.disks && s.readiness.disks.smart) || []).filter((d) => !d.ok).forEach((d) => add('warn', `${d.model || d.dev}: ${d.problem}. Plan to replace it.`));
  const sm = s.snapshots && s.snapshots.summary;
  if (sm) (sm.pools || []).forEach((p) => { if (p.device_errors > 0) add('bad', `The disks in ${p.mount.split('/').pop()} report errors (${p.device_errors} counters are not zero).`); });
  tests(s).filter((t) => t.id === 'disks' && t.state === 'failed').forEach((t) => add('bad', t.message || 'The last disk check found problems.'));

  if (f.second_flash && (!s.flash || !s.flash.sync || s.flash.sync.result !== 'ok')) add('warn', 'The spare boot flash is not in sync.');
  else if (f.second_flash && ageMs(s.flash.sync.finished, now) > 48 * HOUR) add('warn', `The spare boot flash has not been updated for ${Math.round(ageMs(s.flash.sync.finished, now) / DAY)} days.`);
  if (f.flash_bundle && s.flash && s.flash.bundle) {
    if (s.flash.bundle.result && s.flash.bundle.result !== 'ok') add('warn', 'The last off-site boot flash copy failed.');
    else if (ageMs(s.flash.bundle.finished, now) > 10 * DAY) add('warn', `The off-site boot flash copy is ${Math.round(ageMs(s.flash.bundle.finished, now) / DAY)} days old.`);
  }
  if (f.snapshots) {
    const h = snapshotHealth(s);
    h.rows.forEach((r) => { if (r.level === 'warn') add('warn', `${r.name}: ${r.text}.`); });
    if (sm) (sm.pools || []).forEach((p) => { if (p.free_percent != null && p.free_percent < 10) add('warn', `${p.mount.split('/').pop()} has only ${p.free_percent}% free, so undo points are paused.`); });
  }

  // tests: only a FAILED one speaks up; a test overdue by far more than its rhythm is a note
  tests(s).forEach((t) => {
    const x = { test: t.id, finished: t.finished };
    if (t.id === 'disks') { if (t.state === 'due') add('note', 'Check due: the last disk check was a long time ago.', x); return; }
    if (t.state === 'failed') add('warn', t.id === 'kit' ? 'The password you keep elsewhere does not open the backups.' : `${t.title} failed${t.message ? `: ${t.message}` : ''}.`, x);
    else if (t.state === 'snoozed') add('note', `${t.title} failed ${ago(t.finished, s.now)}. Snoozed until the next test.`, { ...x, snoozed: true });
    else if (t.state === 'due' && t.waitingLong) add('note', `${t.title} has been waiting ${Math.round(ageMs(t.finished, now) / DAY)} days${t.reason ? ` (${t.reason})` : ''}.`, x);
    else if (t.state === 'due') add('note', `Check due: ${t.title.toLowerCase()} last passed ${ago(t.finished, s.now)}. It normally runs ${t.how}.`, x);
  });

  mediaIssues(s).filter((i) => i.id !== 'check').forEach((i) => add(i.level, i.why));   // a failed weekly check is reported with the other tests

  // alerts the engine raised that no rule above already covers
  const covered = /^(rehearsal|boot_test|flash_compare|bundle_check|kit|backup|flash_sync|flash_bundle|boot_device|check_|restore_verify|snapshots|media_)/;
  Object.entries(s.alerts || {}).forEach(([k, a]) => { if (!covered.test(k)) add('warn', a.message); });

  const rank = { bad: 0, warn: 1, note: 2 };
  reasons.sort((a, b) => rank[a.level] - rank[b.level]);
  const conf = confidence(s); const worst = reasons[0] && reasons[0].level;
  const nextT = nextBackup(s);
  let state; let title; let level;
  if (worst === 'bad') { state = 'problem'; level = 'bad'; title = `Problem: ${reasons[0].why}`; }
  else if (worst === 'warn') { state = 'attention'; level = 'warn'; title = `Needs attention: ${reasons[0].why}`; }
  else if (!anyRun && !running) { state = 'starting'; level = 'none'; title = `Getting started: your first backup ${nextT ? `runs ${nextT.toLocaleString([], { weekday: 'short', hour: '2-digit', minute: '2-digit' })}` : 'has not run yet'}.`; }
  else if (!anyRun) { state = 'starting'; level = 'none'; title = 'Getting started: your first backup is running now.'; }
  else { state = 'protected'; level = 'ok'; title = 'Everything is protected'; }
  return { state, level, title, reasons, strips, running, testsNote: conf.note, conf };
}
