import assert from 'node:assert/strict';
import { fromCron, toCron, describe, validCron, nextRuns } from '../page/src/lib/schedule.js';
import { check } from '../page/src/lib/validate.js';
import { presetOf, normaliseExcludes, newDestination } from '../page/src/lib/model.js';
import { fmtBytes } from '../page/src/lib/format.js';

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
console.log('all library tests passed');
