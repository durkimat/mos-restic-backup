import { describe, it, expect } from 'vitest';
import { readiness, readinessReasons } from '../src/lib/readiness.js';
import { summarize } from '../src/status.js';

const now = new Date('2026-12-20T09:00:00Z'); const hrs = (h) => new Date(now.getTime() - h * 3.6e6).toISOString();
const base = () => ({
  now: now.toISOString(), enabled: true, stale_hours: 36, features: { local: true, cloud: true, second_flash: true, snapshots: true, rehearsal: true },
  destinations: [{ id: 'l', name: 'Disk', role: 'local', type: 'folder' }],
  backup: { last_run: hrs(5), destinations: { l: { result: 'ok', finished: hrs(5), last_ok: hrs(5), stats: { snapshots: 3 } } } },
  flash: { sync: { result: 'ok', finished: hrs(4) } },
  snapshots: { summary: { policies: [{ id: 'a', path: '/mnt/p/a', enabled: true, is_subvolume: true, count: 4, newest_epoch: Math.floor(now.getTime() / 1000) - 1800, every_hours: 1 }], pools: [{ mount: '/mnt/p', free_percent: 50, device_errors: 0, scrub: { status: 'finished', started_epoch: Math.floor(now.getTime() / 1000) - 86400 * 2, summary: 'no errors found', mos_schedule: { enabled: true, cron: '0 4 * * 3' } } }] } },
  readiness: { disks: { checked: hrs(5), smart: [{ dev: '/dev/sda', model: 'X', ok: true }], pools: [{ mount: '/mnt/p', data_profile: 'RAID1', devices: 2, present: 2, missing: 0 }] } },
  rehearsal: { local: { result: 'ok', finished: hrs(6), identical: 900, left_out: 0 }, cloud: { result: 'ok', finished: hrs(48), identical: 900 } },
});
const by = (s) => Object.fromEntries(readiness(s).map((i) => [i.id, i]));

describe('recovery readiness', () => {
  it('shows proven ways back as ok and the unbuilt ones as not proven', () => {
    const r = by(base());
    expect(r.apps.state).toBe('ok'); expect(r.disk.state).toBe('ok'); expect(r.config.state).toBe('ok'); expect(r.offsite.state).toBe('ok');
    expect(r.pool.state).toBe('untested'); expect(r.flash.state).toBe('untested'); expect(r.flash.detail).toContain('never been booted');
  });
  it('a restore rehearsal that never ran is not proven, and nothing goes amber for it', () => {
    const s = base(); delete s.rehearsal;
    expect(by(s).config.state).toBe('untested'); expect(summarize(s).level).toBe('ok');
  });
  it('an overdue nightly rehearsal is a calm "check due" on the card and a note after a week; a failed one is amber', () => {
    let s = base(); s.rehearsal.local.finished = hrs(60);
    expect(by(s).config.state).toBe('stale'); expect(summarize(s).level).toBe('ok'); expect(summarize(s).notes).toEqual([]);
    s.rehearsal.local.finished = hrs(24 * 10);
    expect(summarize(s).level).toBe('ok'); expect(summarize(s).notes.join(' ')).toContain('Check due');
    s = base(); s.rehearsal.local = { result: 'failed', finished: hrs(2), message: 'the restore itself failed' };
    expect(by(s).config.state).toBe('problem'); expect(summarize(s).level).toBe('warn'); expect(summarize(s).reasons.join(' ')).toContain('the restore itself failed');
  });
  it('the off-site rehearsal is weekly, so two days old is fine and twelve days is overdue', () => {
    const s = base(); expect(by(s).offsite.state).toBe('ok'); s.rehearsal.cloud.finished = hrs(24 * 12); expect(by(s).offsite.state).toBe('stale');
  });
  it('a failing disk, a missing disk or a pool without redundancy is a problem', () => {
    let s = base(); s.readiness.disks.smart[0] = { dev: '/dev/sda', model: 'Toshiba', ok: false, problem: 'SMART attribute 5 is 12' };
    expect(by(s).disk.state).toBe('problem'); expect(summarize(s).reasons.join(' ')).toContain('SMART attribute 5');
    s = base(); s.readiness.disks.pools[0].missing = 1; expect(by(s).disk.state).toBe('problem');
    s = base(); s.readiness.disks.pools[0].data_profile = 'single'; expect(by(s).disk.state).toBe('problem');
  });
  it('a scrub that has never run is not proven but not a warning either', () => {
    const s = base(); s.snapshots.summary.pools[0].scrub = { status: 'never', started_epoch: null, mos_schedule: { enabled: true, cron: '0 4 * * 3' } };
    expect(by(s).disk.state).toBe('untested'); expect(summarize(s).level).toBe('ok');
  });
  it('the old restore test is only ever a note when it is overdue', () => {
    const s = base(); s.features.restore_verify = true; delete s.restore_verify;
    expect(summarize(s).level).toBe('ok');
    s.restore_verify = { result: 'ok', finished: hrs(24 * 90) }; expect(summarize(s).level).toBe('ok'); expect(summarize(s).notes.join(' ')).toContain('Check due');
    s.restore_verify = { result: 'ok', finished: hrs(24 * 10) }; expect(summarize(s).level).toBe('ok');
  });
  it('"a whole pool is lost" needs both the app rehearsals and the new-pool rehearsal to be green', () => {
    const s = base(); s.rehearsal.apps = { result: 'ok', finished: hrs(8), total: 4, proven: ['a', 'b', 'c'], skipped: ['vpn'], failed: [], data_only: [] };
    expect(by(s).pool.state).toBe('untested'); expect(by(s).pool.detail).toContain('new-pool rehearsal has not run yet');
    s.rehearsal.pool = { result: 'ok', finished: hrs(24 * 5), apps: ['a', 'b'], megabytes: 130, one_disk_missing_ok: true };
    expect(by(s).pool.state).toBe('ok'); expect(by(s).pool.detail).toContain('3 apps'); expect(by(s).pool.detail).toContain('vpn');
  });
  it('some apps rehearsed so far is progress, not a warning', () => {
    const s = base(); s.rehearsal.apps = { result: 'ok', finished: hrs(8), total: 11, proven: ['a', 'b'], skipped: ['vpn'], failed: [] };
    s.rehearsal.pool = { result: 'ok', finished: hrs(24), apps: ['a'], megabytes: 10 };
    expect(by(s).pool.state).toBe('untested'); expect(by(s).pool.detail).toContain('2 of 10 apps'); expect(summarize(s).level).toBe('ok');
  });
  it('an app whose restore failed is amber and a problem on the card, and so is a failed new-pool rehearsal', () => {
    let s = base(); s.rehearsal.apps = { result: 'failed', finished: hrs(1), message: 'the copy did not start', total: 4, proven: [], skipped: [], failed: ['holyarrs'] };
    expect(by(s).pool.state).toBe('problem'); expect(summarize(s).level).toBe('warn');
    s = base(); s.rehearsal.apps = { result: 'ok', finished: hrs(1), total: 1, proven: ['a'], skipped: [], failed: [] }; s.rehearsal.pool = { result: 'failed', finished: hrs(1), message: 'the new pool could not be mounted' };
    expect(by(s).pool.state).toBe('problem');
  });
  it('a monthly new-pool rehearsal that is more than 7 weeks old is overdue', () => {
    const s = base(); s.rehearsal.apps = { result: 'ok', finished: hrs(1), total: 1, proven: ['a'], skipped: [], failed: [] }; s.rehearsal.pool = { result: 'ok', finished: hrs(24 * 60), apps: ['a'], megabytes: 10 };
    expect(by(s).pool.state).toBe('stale');
  });
  it('only the new checks add reasons of their own', () => {
    const s = base(); s.rehearsal.local.finished = hrs(60);
    expect(readinessReasons(s).map((r) => r.level)).toEqual(['warn']);
  });
  it('a spare flash that no longer matches the main one is a problem', () => {
    const r = Object.fromEntries(readiness({ ...base(), flash: { sync: { result: 'ok', finished: hrs(4) }, compare: { result: 'failed', problems: ['differs: image'] } } }).map((x) => [x.id, x]));
    expect(r.flash.state).toBe('problem'); expect(r.flash.detail).toContain('differs: image');
  });
  it('a passed boot test makes the flash item green, and a waiting one is mentioned', () => {
    const r = Object.fromEntries(readiness({ ...base(), boot_test: { result: 'ok', finished: hrs(30), deferred: { at: hrs(1), reason: 'a file copy is running' } } }).map((x) => [x.id, x]));
    expect(r.flash.state).toBe('ok'); expect(r.flash.detail).toContain('file copy is running');
  });
});
