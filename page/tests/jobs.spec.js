import { describe, it, expect } from 'vitest';
import { listJobs, quiet, quietText, elapsed } from '../src/lib/jobs.js';

const now = '2026-12-21T12:00:00Z';
describe('running jobs list', () => {
  it('is empty when nothing runs', () => { expect(listJobs({})).toEqual([]); expect(listJobs(null)).toEqual([]); });
  it('shows the backup with its step and real progress', () => {
    const [b] = listJobs({ backup: { running: { started: '2026-12-21T11:00:00Z', mode: 'full', step: 'Backing up to Local', step_n: 2, step_of: 4, progress: { percent: 41, files_done: 1200, total_files: 3000, bytes_done: 2e9, total_bytes: 5e9, eta: 600 } } } });
    expect(b.name).toBe('Backup'); expect(b.step).toBe('Backing up to Local'); expect(b.n).toBe(2); expect(b.of).toBe(4); expect(b.pct).toBe(41);
    expect(b.counters).toEqual(['1,200 of 3,000 files', '2.0 GB of 5.0 GB', 'about 10 min left']);
  });
  it('has no percentage until restic has one', () => {
    const [b] = listJobs({ backup: { running: { started: now, mode: 'local', step: 'Getting ready' } } });
    expect(b.pct).toBe(null); expect(b.name).toBe('Local backup'); expect(b.counters).toEqual([]);
  });
  it('shows a cloud listing with its running count, not a bar', () => {
    const [m] = listJobs({ media: { running: { kind: 'check', dir: 'TV', started: now, step: 'Listing TV in the cloud', step_n: 2, step_of: 3, found: 1234 } } });
    expect(m.name).toBe('Media check'); expect(m.pct).toBe(null); expect(m.counters).toEqual(['1,234 names listed so far']);
  });
  it('shows a sync comparing the cloud as files compared', () => {
    const [m] = listJobs({ media: { running: { kind: 'sync', dir: 'TV', started: now, checks: 500, total_checks: 3816, step: 'Comparing TV' } } });
    expect(m.counters).toContain('500 of 3,816 files compared');
  });
  it('shows copying with bytes, speed and the files in flight', () => {
    const [m] = listJobs({ media: { running: { kind: 'sync', dir: 'movies', started: now, bytes: 5e9, total_bytes: 10e9, speed: 12e6, files: 2, total_transfers: 5, transferring: [{ name: 'A.mkv', percentage: 40 }] } } });
    expect(m.pct).toBe(50); expect(m.counters).toContain('12.0 MB/s'); expect(m.counters).toContain('2 of 5 files sent'); expect(m.files).toEqual(['A.mkv · 40%']);
  });
  it('lists the small jobs from jobs.<id>', () => {
    const rows = listJobs({ jobs: { 'restore-verify': { name: 'Restore test', started: now, step: 'verifying 5 random files' }, 'rehearse-local': { name: 'Restore rehearsal (local)', started: now } } });
    expect(rows.map((r) => r.name)).toEqual(['Restore test', 'Restore rehearsal (local)']); expect(rows[1].step).toBe('Starting');
  });
});
describe('quiet detection', () => {
  it('counts how long the numbers have not changed', () => {
    const seen = {}; const r = (sig) => [{ id: 'media', sig }];
    expect(quiet(seen, r('a'), 0).media).toBe(0); expect(quiet(seen, r('a'), 400000).media).toBe(400); expect(quiet(seen, r('b'), 410000).media).toBe(0);
    expect(quiet(seen, [], 420000)).toEqual({}); expect(seen).toEqual({});
  });
  it('only speaks up after two minutes', () => { expect(quietText(60)).toBe(''); expect(quietText(300)).toBe('no change for 5 min'); });
  it('writes elapsed time plainly', () => { expect(elapsed('2026-12-21T11:59:30Z', now)).toBe('30 s'); expect(elapsed('2026-12-21T11:00:00Z', now)).toBe('60 min'); expect(elapsed('2026-12-21T09:30:00Z', now)).toBe('2 h 30 min'); });
});
