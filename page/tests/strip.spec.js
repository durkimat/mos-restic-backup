import { describe, it, expect } from 'vitest';
import { buildStrip, stripSummary } from '../src/lib/strip.js';
import { confidence } from '../src/lib/health.js';

const now = new Date('2026-12-20T09:00:00Z'); const hrs = (h) => new Date(now.getTime() - h * 3.6e6).toISOString();
const base = () => ({
  now: now.toISOString(), enabled: true, stale_hours: 36,
  features: { local: true, cloud: true, second_flash: true, snapshots: true, rehearsal: true, flash_bundle: true, cpu: true, boot_test: false },
  destinations: [{ id: 'l', name: 'Local copy', role: 'local', type: 'folder' }, { id: 'c', name: 'OneDrive', role: 'offsite', type: 'rclone' }],
  backup: { last_run: hrs(6), destinations: { l: { result: 'ok', finished: hrs(6), last_ok: hrs(6), stats: { snapshots: 14 } }, c: { result: 'ok', finished: hrs(5), last_ok: hrs(5) } } },
  flash: { sync: { result: 'ok', finished: hrs(4) }, bundle: { result: 'ok', finished: hrs(24 * 3) }, compare: { result: 'ok', finished: hrs(2) } },
  snapshots: { summary: { policies: [{ id: 'a', path: '/mnt/p/a', enabled: true, is_subvolume: true, count: 4, newest_epoch: Math.floor(now.getTime() / 1000) - 1800, every_hours: 1 }], pools: [{ mount: '/mnt/p', free_percent: 50, device_errors: 0, scrub: {} }] } },
  readiness: { disks: { smart: [{ dev: '/dev/sda', model: 'X', ok: true }], pools: [{ mount: '/mnt/p', data_profile: 'RAID1', devices: 2, present: 2, missing: 0 }] } },
  rehearsal: { local: { result: 'ok', finished: hrs(6) }, pool: { result: 'ok', finished: hrs(24 * 5) } },
});
const by = (s, x) => Object.fromEntries(buildStrip(s, x).map((t) => [t.id, t]));

describe('status strip', () => {
  it('has twelve tiles in a fixed order', () => {
    expect(buildStrip(base()).map((t) => t.id)).toEqual(['updates', 'undo', 'local', 'offsite', 'media', 'disks', 'spare', 'boot', 'flashcopy', 'testrestores', 'kit', 'heat']);
  });
  it('a feature that is not in use is greyed out with no badge and no tested mark', () => {
    const t = by(base()).boot; expect(t.use).toBe(false); expect(t.badge).toBeNull(); expect(t.tested).toBe('none');
  });
  it('everything working is a tick on every tile in use', () => {
    const t = by(base(), { ready: 2 });
    ['undo', 'local', 'offsite', 'disks', 'spare', 'flashcopy', 'heat', 'updates'].forEach((id) => expect(t[id].badge, id).toBe('ok'));
    expect(t.updates.count).toBe(2);                      // news, not a fault
  });
  it('tests that have not run yet are a grey clock or dashed seal, never amber', () => {
    const s = base(); s.rehearsal = {}; s.flash.compare = undefined;
    const t = by(s); expect(t.testrestores.badge).toBe('wait'); expect(t.testrestores.tested).toBe('dashed'); expect(t.spare.tested).toBe('dashed'); expect(t.spare.badge).toBe('ok');
    expect(Object.values(t).filter((x) => x.badge === 'warn' || x.badge === 'bad')).toEqual([]);
  });
  it('partly tested is a half mark; a passed test is a seal; a failed one turns only that tile amber', () => {
    expect(by(base()).testrestores.tested).toBe('half'); expect(by(base()).spare.tested).toBe('seal');
    const s = base(); s.rehearsal.local = { result: 'failed', finished: hrs(2), message: 'x' };
    const t = by(s); expect(t.testrestores.badge).toBe('warn'); expect(t.testrestores.tested).toBe('fail'); expect(t.local.tested).toBe('fail'); expect(t.local.badge).toBe('ok');
  });
  it('a missing disk is red, a worn disk is amber', () => {
    let s = base(); s.readiness.disks.pools[0].missing = 1; expect(by(s).disks.badge).toBe('bad');
    s = base(); s.readiness.disks.smart[0] = { dev: '/dev/sda', ok: false, problem: 'wear' }; expect(by(s).disks.badge).toBe('warn');
  });
  it('one missed off-site night is a note; a late one is amber; a failed local backup is amber', () => {
    let s = base(); s.backup.destinations.c = { result: 'failed', finished: hrs(1), last_ok: hrs(20) }; expect(by(s).offsite.badge).toBe('note');
    s = base(); s.backup.destinations.c = { result: 'ok', finished: hrs(50), last_ok: hrs(50) }; expect(by(s).offsite.badge).toBe('warn');
    s = base(); s.backup.destinations.l = { result: 'failed', finished: hrs(1), last_ok: hrs(30) }; expect(by(s).local.badge).toBe('warn');
  });
  it('a running backup shows as running on the places', () => { const s = base(); s.backup.running = { started: hrs(0.1) }; expect(by(s).local.badge).toBe('run'); });
  it('the first day: places that have not run yet wait', () => { const s = base(); s.backup = { destinations: {} }; expect(by(s).local.badge).toBe('wait'); });
  it('a spare flash that failed to sync is amber, and running from it is red', () => {
    let s = base(); s.flash.sync = { result: 'failed', finished: hrs(2) }; expect(by(s).spare.badge).toBe('warn');
    s = base(); s.flash.boot = { running_from_backup: true }; expect(by(s).spare.badge).toBe('bad');
  });
  it('the boot test tile follows the test once it is switched on', () => {
    const s = base(); s.features.boot_test = true; expect(by(s).boot.badge).toBe('wait');
    s.boot_test = { result: 'ok', finished: hrs(30) }; expect(by(s).boot.badge).toBe('ok'); expect(by(s).boot.tested).toBe('seal');
    s.boot_test_run = { phase: 'armed' }; expect(by(s).boot.badge).toBe('run');
  });
  it('hidden safeguards are left out of the strip', () => { const s = base(); s.ui = { hidden_safeguards: ['boot', 'heat'] }; expect(buildStrip(s).map((t) => t.id)).not.toContain('boot'); });
  it('the one-line summary counts what is in use and what has been tested', () => {
    const s = base(); const line = stripSummary(buildStrip(s), confidence(s), s);
    expect(line).toMatch(/10 of 12 in use · proven \d+ of \d+/);
  });
  it('turning update checking off greys that tile out', () => { expect(by(base(), { updatesOn: false }).updates.use).toBe(false); });
});
