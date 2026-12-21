import { describe, it, expect } from 'vitest';
import { moverState, mediaIssues, policyWords } from '../src/lib/media.js';
import { buildStrip } from '../src/lib/strip.js';
import { headline, tests } from '../src/lib/health.js';

const now = new Date('2026-12-20T09:00:00Z'); const hrs = (h) => new Date(now.getTime() - h * 3.6e6).toISOString();
const base = () => ({
  now: now.toISOString(), enabled: true, stale_hours: 36, features: { local: true, media: true, media_mode: 'keep_both', rehearsal: false },
  destinations: [{ id: 'l', name: 'Local copy', role: 'local', type: 'folder' }], backup: { destinations: { l: { result: 'ok', finished: hrs(6), last_ok: hrs(6) } } },
  media: { mode: 'keep_both', health: { checked: hrs(0.2), mount: { ok: true }, cloud: { ok: true }, pool: { ok: true, branches: ['/a', '/b'], create: 'epff', search: 'ff' }, staging: { ok: true, path: '/mnt/HDD_raid1/media-staging', free_percent: 60 } },
    sync: { result: 'ok', finished: hrs(7), files: 3 }, check: { result: 'ok', finished: hrs(30), mode: 'keep_both', dirs: { movies: { local_bytes: 1e12, cloud_bytes: 1e12, matching: 10, only_cloud: 0, only_local: 0 } } } },
});
const by = (s) => Object.fromEntries(buildStrip(s).map((t) => [t.id, t]));
const reasons = (s) => headline(s).reasons.map((r) => r.why).join(' | ');

describe('mover state', () => {
  it('says what the mover is doing right now, with numbers', () => {
    const s = base(); s.media.running = { kind: 'sync', dir: 'movies', files: 2, bytes: 5e9, speed: 12e6, total_bytes: 10e9, transferring: [{ name: 'x.mkv', percentage: 40 }] };
    const m = moverState(s); expect(m.state).toBe('running'); expect(m.title).toBe('Copying new files to the cloud'); expect(m.detail).toContain('in movies'); expect(m.detail).toContain('12.0 MB/s'); expect(m.pct).toBe(50);
  });
  it('idle shows when it last ran and what it sent', () => { const m = moverState(base()); expect(m.state).toBe('idle'); expect(m.title).toContain('last run 7 h ago'); expect(m.detail).toContain('3 new files'); });
  it('a failed run, a waiting run and "not switched on"', () => {
    let s = base(); s.media.sync = { result: 'failed', finished: hrs(1), message: 'the cloud mount is not answering' }; expect(moverState(s)).toMatchObject({ state: 'failed' });
    s = base(); s.media.deferred = { at: hrs(0.1), reason: 'another media job is running' }; expect(moverState(s)).toMatchObject({ state: 'waiting', detail: 'another media job is running' });
    s = base(); s.features.media = false; expect(moverState(s).state).toBe('off');
  });
  it('cloud-only mode says it is moving, local-only says nothing is sent', () => {
    let s = base(); s.media.mode = 'cloud_only'; s.media.running = { kind: 'sync' }; expect(moverState(s).title).toContain('Moving new files');
    s = base(); s.media.mode = 'local_only'; expect(moverState(s).title).toContain('Nothing is sent');
  });
  it('explains the mergerfs policies in plain words', () => { expect(policyWords('epff', 'ff').join(' ')).toContain('first place that has room'); expect(policyWords('mfs', '')[0]).toContain('mfs'); });
});

describe('media tile and headline', () => {
  it('everything fine is a tick, with the cloud and local sizes in its lines', () => {
    const t = by(base()).media; expect(t.use).toBe(true); expect(t.badge).toBe('ok'); expect(t.sum).toBe('Both copies match'); expect(t.lines.join(' ')).toContain('1.0 TB here, 1.0 TB in the cloud');
    expect(headline(base()).state).toBe('protected');
  });
  it('not switched on is greyed out with no badge, and no status', () => { const s = base(); s.features.media = false; const t = by(s).media; expect(t.use).toBe(false); expect(t.badge).toBeNull(); expect(headline(s).reasons).toEqual([]); });
  it('a mount that is not answering is amber and says what it means', () => { const s = base(); s.media.health.mount.ok = false; expect(by(s).media.badge).toBe('warn'); expect(reasons(s)).toContain('cloud folder for your media is not answering'); });
  it('a cloud that cannot be reached is only a note', () => { const s = base(); s.media.health.cloud = { ok: false, message: 'timeout' }; expect(by(s).media.badge).toBe('note'); expect(headline(s).state).toBe('protected'); });
  it('a staging folder that is missing is red, and low space is amber', () => {
    let s = base(); s.media.health.staging = { ok: false, path: '/x' }; expect(by(s).media.badge).toBe('bad'); expect(headline(s).state).toBe('problem');
    s = base(); s.media.health.staging.free_percent = 4; expect(by(s).media.badge).toBe('warn'); expect(reasons(s)).toContain('Only 4% is free');
  });
  it('a pool that is not mounted is amber', () => { const s = base(); s.media.health.pool.ok = false; expect(reasons(s)).toContain('combined media library is not mounted'); });
  it('files on only one side make a keep-both library amber, but not a cloud-only one', () => {
    let s = base(); s.media.check = { result: 'differences', finished: hrs(2), message: '3 file(s) only in the cloud, 0 only here.', dirs: {} };
    expect(by(s).media.badge).toBe('warn'); expect(headline(s).state).toBe('attention'); expect(tests(s).find((t) => t.id === 'media').state).toBe('failed');
    s = base(); s.media.mode = 'cloud_only'; s.features.media_mode = 'cloud_only'; s.media.check = { result: 'differences', finished: hrs(2), message: 'x', dirs: {} }; expect(headline(s).state).toBe('protected'); expect(tests(s).find((t) => t.id === 'media').state).toBe('passed');
  });
  it('files only waiting to be copied up are a quiet note, not an alarm', () => {
    const s = base(); s.media.check = { result: 'differences', finished: hrs(2), message: '0 file(s) only in the cloud, 3 only here.', only_cloud: 0, only_local: 3, dirs: {} };
    expect(headline(s).state).toBe('protected'); expect(tests(s).find((t) => t.id === 'media').state).not.toBe('failed'); expect(reasons(s)).not.toContain('only here'); expect(mediaIssues(s).find((i) => i.id === 'check').level).toBe('note');
  });
  it('a failed sync is amber, a running one is a running badge', () => {
    let s = base(); s.media.sync = { result: 'failed', finished: hrs(1), message: 'no room' }; expect(by(s).media.badge).toBe('warn'); expect(reasons(s)).toContain('The last media sync failed: no room');
    s = base(); s.media.running = { kind: 'sync' }; expect(by(s).media.badge).toBe('run');
  });
  it('never run yet waits quietly', () => { const s = base(); delete s.media.sync; delete s.media.check; expect(by(s).media.badge).toBe('wait'); expect(headline(s).state).toBe('protected'); });
  it('mediaIssues gives nothing when the feature is off', () => { const s = base(); s.features.media = false; expect(mediaIssues(s)).toEqual([]); });
});
