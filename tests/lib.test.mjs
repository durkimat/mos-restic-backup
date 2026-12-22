import assert from 'node:assert/strict';
import { fromCron, toCron, describe, validCron, nextRuns } from '../page/src/lib/schedule.js';
import { check } from '../page/src/lib/validate.js';
import { presetOf, normaliseExcludes, newDestination } from '../page/src/lib/model.js';
import { fmtBytes } from '../page/src/lib/format.js';
import { exportSettings, parseSettingsFile } from '../page/src/lib/model.js';
import { destinationRows, summarize, nextBackup, ago } from '../page/src/status.js';

// cron round trips
for (const c of ['30 3 * * *', '15 5 * * *', '45 5 * * 0', '0 6 1 * *', '0 */6 * * *', '30 3 * * 1,3,5']) assert.equal(toCron(fromCron(c)), c, c);
assert.equal(fromCron('45 5 * * 7').freq, 'weekdays'); assert.deepEqual(fromCron('45 5 * * 7').days, [0]);
assert.equal(fromCron('*/10 * * * *').freq, 'custom'); assert.equal(fromCron('@reboot').freq, 'custom');
assert.equal(describe(fromCron('30 3 * * *')), 'Every day at 03:30');
assert.equal(describe(fromCron('45 5 * * 0')), 'Every Sunday at 05:45');
assert.equal(describe(fromCron('30 3 * * 1,3,5')), 'Every Monday, Wednesday, Friday at 03:30');
assert.equal(describe(fromCron('0 6 1 * *')), 'On day 1 of every month at 06:00');
// validation
assert.ok(validCron('30 3 * * *')); assert.ok(validCron('*/5 0-6 1,15 * 1-5')); assert.ok(validCron('@reboot'));
assert.ok(!validCron('30 3 * *')); assert.ok(!validCron('61 3 * * *')); assert.ok(!validCron('a b c d e')); assert.ok(!validCron('30 25 * * *'));
// next runs: daily 03:30 from 2026-12-16 10:00 local -> 17th, 18th, 19th
const from = new Date(2026, 11, 16, 10, 0, 0);
const r = nextRuns('30 3 * * *', 3, from);
assert.equal(r.length, 3); assert.equal(r[0].getDate(), 17); assert.equal(r[0].getHours(), 3); assert.equal(r[0].getMinutes(), 30); assert.equal(r[2].getDate(), 19);
const w = nextRuns('45 5 * * 0', 2, from); assert.equal(w[0].getDay(), 0); assert.equal(w[0].getDate(), 20);   // Sunday 20 Dec 2026
const m = nextRuns('0 6 1 * *', 2, from); assert.equal(m[0].getMonth(), 0); assert.equal(m[0].getDate(), 1);
assert.deepEqual(nextRuns('@reboot'), []);
// retention presets
assert.equal(presetOf({ daily: 14, weekly: 8, monthly: 6 }), 'standard'); assert.equal(presetOf({ daily: 3, weekly: 1, monthly: 0 }), 'custom');
assert.deepEqual(normaliseExcludes(['**/x', { pattern: 'y', reason: 'z' }]), [{ pattern: '**/x', reason: '' }, { pattern: 'y', reason: 'z' }]);
assert.equal(newDestination('offsite', [{ id: 'offsite' }]).id, 'offsite-2');
assert.equal(fmtBytes(1.5e9), '1.5 GB'); assert.equal(fmtBytes(null), '-');
// settings checks
const ok = { enabled: true, log_dir: '/mnt/p/logs', cache_dir: '/mnt/p/c', destinations: [
  { id: 'a', name: 'Disk', role: 'local', type: 'folder', enabled: true, path: '/mnt/p/b', retention: { daily: 14, weekly: 8, monthly: 6 } },
  { id: 'b', name: 'Cloud', role: 'offsite', type: 'rclone', enabled: true, remote: 'r', dir: 'x', retention: { daily: 7, weekly: 4, monthly: 6 } }],
  schedule: { backup: '30 3 * * *' }, second_flash: { enabled: false }, flash_bundle: { enabled: true }, restore_verify: { enabled: true }, alerts: { stale_hours: 36 } };
assert.deepEqual(check(ok, { passwordExists: true }).errors, []);
assert.deepEqual(check(ok, { passwordExists: true }).warnings, []);
const bad = structuredClone(ok); bad.destinations[0].path = ''; bad.destinations[1].remote = ''; bad.schedule.backup = 'nonsense'; bad.log_dir = '/boot/logs'; bad.destinations[0].retention = { daily: 0, weekly: 0, monthly: 0 };
const e = check(bad, { passwordExists: false }).errors.join(' | ');
for (const frag of ['choose the folder', 'choose the cloud', 'not valid', 'boot flash', 'keep at least one', 'encryption password']) assert.ok(e.includes(frag), frag + ' <- ' + e);
const w1 = check({ ...ok, destinations: [ok.destinations[0]], flash_bundle: { enabled: false } }, { passwordExists: true });
assert.ok(w1.warnings.join(' ').includes('off-site'));
assert.ok(check({ ...ok, destinations: [ok.destinations[1]] }, { passwordExists: true }).warnings.join(' ').includes('local copy'));

// ---- status model: destination health, warning vs problem, running, next run ----------------------------------------
const NOW = '2026-12-16T12:00:00+00:00'; const hrs = (h) => new Date(Date.parse(NOW) - h * 3.6e6).toISOString();
const base = (over = {}) => ({ now: NOW, enabled: true, stale_hours: 36, schedule: { backup: '30 3 * * *' }, features: { local: true, cloud: true },
  destinations: [{ id: 'loc', name: 'Disk', role: 'local' }, { id: 'cld', name: 'OneDrive', role: 'offsite' }],
  backup: { destinations: { loc: { result: 'ok', finished: hrs(8), last_ok: hrs(8), stats: { snapshots: 12, size_bytes: 5e9 } }, cld: { result: 'ok', finished: hrs(7), last_ok: hrs(7) } } }, ...over });
let sm = summarize(base()); assert.equal(sm.level, 'ok'); assert.deepEqual(sm.reasons, []); assert.equal(sm.running, false);
assert.equal(destinationRows(base())[0].stats.snapshots, 12);
// one failed cloud copy (local fine) is a calm note; once it is older than the threshold it is a warning
let b = base(); b.backup.destinations.cld = { result: 'failed', finished: hrs(1), last_ok: hrs(20) };
sm = summarize(b); assert.equal(sm.level, 'ok'); assert.ok(sm.notes[0].includes('did not finish'));
b.backup.destinations.cld.last_ok = hrs(50); sm = summarize(b); assert.equal(sm.level, 'warn'); assert.ok(sm.reasons[0].includes('Your other copy is fine'));
// last night's local backup failing is a warning while the last good one is recent
b = base(); b.backup.destinations.loc = { result: 'failed', finished: hrs(1), last_ok: hrs(30) }; assert.equal(summarize(b).level, 'warn');
// one place late is a warning; nothing recent anywhere is a problem
b = base(); b.backup.destinations.loc.last_ok = hrs(40); assert.equal(summarize(b).level, 'warn');
b.backup.destinations.cld.last_ok = hrs(40); assert.equal(summarize(b).level, 'bad');
// never run: getting started, not a fault
b = base({ backup: {} }); assert.equal(summarize(b).level, 'none'); assert.equal(destinationRows(b)[0].level, 'none');
b = base({ backup: { running: { started: hrs(0.1) } } }); sm = summarize(b); assert.equal(sm.running, true); assert.equal(sm.level, 'none');
// failed integrity check, backup flash, alerts
b = base(); b.backup.destinations.loc.check = { result: 'failed', finished: hrs(2) }; assert.equal(summarize(b).level, 'bad');
b = base({ flash: { boot: { running_from_backup: true } } }); assert.equal(summarize(b).level, 'bad');
b = base({ alerts: { x: { message: 'boom' } } }); assert.ok(summarize(b).reasons.includes('boom'));
// disabled is a warning; a test that has not run yet never colours the answer
assert.equal(summarize(base({ enabled: false })).level, 'warn');
assert.equal(summarize(base({ features: { local: true, cloud: true, restore_verify: true } })).level, 'ok');
// older helper without a destinations list still gives two rows
b = base(); delete b.destinations; b.backup.local = b.backup.destinations.loc; b.backup.cloud = b.backup.destinations.cld; b.backup.destinations = {}; assert.equal(destinationRows(b).length, 2);
// next run and wording
const nx = nextBackup(base(), new Date(2026, 11, 16, 10, 0, 0)); assert.equal(nx.getDate(), 17); assert.equal(nx.getHours(), 3);
assert.equal(nextBackup(base({ enabled: false })), null);
assert.equal(ago(hrs(0.5), NOW), '30 min ago'); assert.equal(ago(hrs(5), NOW), '5 h ago'); assert.equal(ago(hrs(72), NOW), '3 days ago'); assert.equal(ago(null), 'never');
// settings file: no secrets, flash serial dropped, notes for things that must exist on the new NAS
const full = { enabled: true, password_file: '/boot/x/restic.pass', second_flash: { enabled: true, serial: 'ABC' }, destinations: [{ id: 'a', name: 'D', type: 'rclone', remote: 'od', dir: 'x' }, { id: 'b', name: 'F', type: 'folder', path: '/mnt/p/b' }], schedule: { backup: '30 3 * * *' } };
const ex = exportSettings(full); assert.equal(ex.settings.second_flash.serial, ''); assert.equal(full.second_flash.serial, 'ABC'); assert.ok(!JSON.stringify(ex).includes('ABC'));
const im = parseSettingsFile(JSON.stringify(ex)); assert.ok(im.ok); assert.equal(im.settings.destinations.length, 2); assert.ok(im.notes.join(' ').includes('"od"')); assert.ok(im.notes.join(' ').includes('/mnt/p/b'));
assert.ok(parseSettingsFile(JSON.stringify(full)).ok);   // a bare settings object works too
assert.ok(!parseSettingsFile('not json').ok); assert.ok(!parseSettingsFile('{"hello":1}').ok); assert.ok(!parseSettingsFile('[1]').ok);
console.log('all library tests passed');
