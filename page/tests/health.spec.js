import { describe, it, expect } from 'vitest';
import { headline, confidence, testState } from '../src/lib/health.js';

// One test per row of the headline decision table in docs/redesign/SPEC.md (section d), plus the edge cases.
const now = new Date('2026-12-20T09:00:00Z'); const hrs = (h) => new Date(now.getTime() - h * 3.6e6).toISOString();
const base = () => ({
  now: now.toISOString(), enabled: true, stale_hours: 36, schedule: { backup: '30 3 * * *' },
  features: { local: true, cloud: true, second_flash: true, snapshots: true, rehearsal: true, flash_bundle: true },
  destinations: [{ id: 'l', name: 'Local copy', role: 'local', type: 'folder' }, { id: 'c', name: 'OneDrive', role: 'offsite', type: 'rclone' }],
  backup: { last_run: hrs(6), destinations: { l: { result: 'ok', finished: hrs(6), last_ok: hrs(6) }, c: { result: 'ok', finished: hrs(5), last_ok: hrs(5) } } },
  flash: { sync: { result: 'ok', finished: hrs(4) }, bundle: { result: 'ok', finished: hrs(24 * 3) }, compare: { result: 'ok', finished: hrs(30) } },
  snapshots: { summary: { policies: [{ id: 'a', path: '/mnt/p/a', enabled: true, is_subvolume: true, count: 4, newest_epoch: Math.floor(now.getTime() / 1000) - 1800, every_hours: 1 }], pools: [{ mount: '/mnt/p', free_percent: 50, device_errors: 0, scrub: { started_epoch: Math.floor(now.getTime() / 1000) - 3 * 86400, summary: 'no errors found' } }] } },
  readiness: { disks: { smart: [{ dev: '/dev/sda', model: 'X', ok: true }], pools: [{ mount: '/mnt/p', data_profile: 'RAID1', devices: 2, present: 2, missing: 0 }] } },
  rehearsal: { local: { result: 'ok', finished: hrs(6) }, cloud: { result: 'ok', finished: hrs(48) }, pool: { result: 'ok', finished: hrs(24 * 5) }, apps: { result: 'ok', finished: hrs(8), total: 4, proven: 3, skipped: 1, failed: 0 } },
  bundle_check: { result: 'ok', finished: hrs(24 * 5) }, kit: { result: 'ok', finished: hrs(24 * 30) },
});
const H = (s) => headline(s);
const texts = (h, lvl) => h.reasons.filter((r) => r.level === lvl).map((r) => r.why).join(' | ');

describe('headline: the normal states', () => {
  it('G: everything fine is "Everything is protected"', () => { const h = H(base()); expect(h.state).toBe('protected'); expect(h.level).toBe('ok'); expect(h.title).toBe('Everything is protected'); expect(h.reasons).toEqual([]); });
  it('no status at all is grey "can\'t read", not red', () => { const h = H(null); expect(h.state).toBe('unknown'); expect(h.level).toBe('none'); });
  it('S0: no backup place set up', () => { const s = base(); s.destinations = []; const h = H(s); expect(h.state).toBe('unset'); expect(h.title).toContain('Not set up yet'); });
  it('S1: first day, backups on, nothing run yet: getting started, nothing amber', () => {
    const s = base(); s.backup = { destinations: {} }; s.rehearsal = {}; s.kit = undefined; s.bundle_check = undefined; s.flash = {};
    s.features.second_flash = false; s.features.flash_bundle = false; s.snapshots = undefined; s.features.snapshots = false;
    const h = H(s); expect(h.state).toBe('starting'); expect(h.level).toBe('none'); expect(h.title).toContain('Getting started');
  });
  it('a backup running adds a strip beside the headline and never replaces it', () => { const s = base(); s.backup.running = { started: hrs(0.05) }; const h = H(s); expect(h.state).toBe('protected'); expect(h.strips.join(' ')).toContain('Backing up now'); });
  it('a boot test in progress adds a strip', () => { const s = base(); s.boot_test_run = { phase: 'armed' }; expect(H(s).strips.join(' ')).toContain('restarting into the spare flash'); });
});

describe('headline: tests never alarm unless one FAILED', () => {
  it('nothing tested yet: still green, with a calm count', () => {
    const s = base(); s.rehearsal = {}; s.kit = undefined; s.bundle_check = undefined; s.flash.compare = undefined;
    const h = H(s); expect(h.state).toBe('protected'); expect(h.level).toBe('ok'); expect(h.testsNote).toContain('not run yet'); expect(h.reasons).toEqual([]);
  });
  it('a test waiting for the library copy is calm', () => { const s = base(); s.rehearsal.local = { result: 'ok', finished: hrs(30), deferred: { at: hrs(2), reason: 'media-mover.lock is held' } }; const h = H(s); expect(h.state).toBe('protected'); expect(h.reasons).toEqual([]); expect(h.testsNote).toContain('1 waiting'); });
  it('a boot test waiting for a week is still calm (it only becomes a note after two weeks)', () => { const s = base(); s.features.boot_test = true; s.boot_test = { result: 'ok', finished: hrs(24 * 9), deferred: { at: hrs(2), reason: 'a file copy is running' } }; const h = H(s); expect(h.state).toBe('protected'); expect(h.reasons).toEqual([]); });
  it('N3: a test that has waited more than twice its rhythm is a blue note, not a warning', () => { const s = base(); s.rehearsal.local = { result: 'ok', finished: hrs(24 * 9), deferred: { at: hrs(2), reason: 'media-mover.lock is held' } }; const h = H(s); expect(h.state).toBe('protected'); expect(texts(h, 'note')).toContain('waiting 9 days'); });
  it('N2: check due is a note, not a warning', () => { const s = base(); s.rehearsal.cloud = { result: 'ok', finished: hrs(24 * 25) }; const h = H(s); expect(h.state).toBe('protected'); expect(texts(h, 'note')).toContain('Check due'); expect(h.level).toBe('ok'); });
  it('tested a while ago (between one and two rhythms) says nothing', () => { const s = base(); s.rehearsal.cloud = { result: 'ok', finished: hrs(24 * 10) }; const h = H(s); expect(h.reasons).toEqual([]); });
  it('A2: a test that FAILED is amber, never red', () => { const s = base(); s.rehearsal.local = { result: 'failed', finished: hrs(3), message: '2 files differ' }; const h = H(s); expect(h.state).toBe('attention'); expect(h.level).toBe('warn'); expect(h.title).toContain('Needs attention'); expect(h.title).toContain('2 files differ'); });
  it('A1: the password you keep elsewhere does not open the backups', () => { const s = base(); s.kit = { result: 'failed', finished: hrs(1) }; const h = H(s); expect(h.state).toBe('attention'); expect(h.title).toContain('password you keep elsewhere'); });
  it('the password check is never "due" by itself', () => { const s = base(); s.kit = { result: 'ok', finished: hrs(24 * 900) }; expect(H(s).reasons).toEqual([]); });
  it('the boot test that is switched off has no effect and no segment', () => { const s = base(); const c = confidence(s); expect(c.list.find((t) => t.id === 'boot')).toBeUndefined(); });
});

describe('headline: snooze', () => {
  it('a failed test that is snoozed becomes a note until the next result replaces it', () => {
    const s = base(); s.rehearsal.local = { result: 'failed', finished: hrs(3), message: '2 files differ' };
    expect(H(s).state).toBe('attention');
    s.ui = { snoozed: { config: s.rehearsal.local.finished } };
    let h = H(s); expect(h.state).toBe('protected'); expect(texts(h, 'note')).toContain('Snoozed until the next test'); expect(h.testsNote).toContain('1 snoozed');
    s.rehearsal.local = { result: 'failed', finished: hrs(1), message: 'again' };   // the next run failed too: the snooze no longer applies
    expect(H(s).state).toBe('attention');
    s.rehearsal.local = { result: 'ok', finished: hrs(1) }; expect(H(s).reasons).toEqual([]);
  });
  it('reasons that come from a test say which test, so the page can offer to run it again', () => {
    const s = base(); s.rehearsal.local = { result: 'failed', finished: hrs(3), message: 'x' };
    expect(H(s).reasons[0]).toMatchObject({ test: 'config', level: 'warn' });
  });
});

describe('headline: backups', () => {
  it('P4: nothing fresh anywhere is a problem', () => { const s = base(); s.backup.destinations.l.last_ok = hrs(80); s.backup.destinations.c.last_ok = hrs(90); const h = H(s); expect(h.state).toBe('problem'); expect(h.title).toContain('Nothing has been backed up'); });
  it('A3: one place late while the other is fine is amber', () => { const s = base(); s.backup.destinations.c = { result: 'failed', finished: hrs(2), last_ok: hrs(60) }; const h = H(s); expect(h.state).toBe('attention'); expect(h.title).toContain('OneDrive has not updated'); expect(h.title).toContain('Your other copy is fine'); });
  it('A4: last night\'s local backup failed but a good one is under 36 hours old', () => { const s = base(); s.backup.destinations.l = { result: 'failed', finished: hrs(2), last_ok: hrs(30) }; const h = H(s); expect(h.state).toBe('attention'); expect(h.title).toContain("Last night's backup failed"); });
  it('N4: one missed off-site night is only a note', () => { const s = base(); s.backup.destinations.c = { result: 'failed', finished: hrs(2), last_ok: hrs(20) }; const h = H(s); expect(h.state).toBe('protected'); expect(texts(h, 'note')).toContain('did not finish'); });
  it('P5: a failed integrity check is a problem', () => { const s = base(); s.backup.destinations.l.check = { result: 'failed' }; const h = H(s); expect(h.state).toBe('problem'); expect(h.title).toContain('integrity check'); });
  it('A9: automatic backups switched off', () => { const s = base(); s.enabled = false; const h = H(s); expect(h.state).toBe('attention'); expect(h.title).toContain('Automatic backups are off'); });
});

describe('headline: the NAS itself', () => {
  it('P1: started from the spare boot flash', () => { const s = base(); s.flash.boot = { running_from_backup: true }; expect(H(s).state).toBe('problem'); });
  it('P2: a missing disk is a problem and says the data is still there', () => { const s = base(); s.readiness.disks.pools[0] = { mount: '/mnt/p', data_profile: 'RAID1', devices: 2, present: 1, missing: 1 }; const h = H(s); expect(h.state).toBe('problem'); expect(h.title).toContain('missing a disk'); expect(h.title).toContain('still there'); });
  it('P2: a pool that keeps one copy is a problem', () => { const s = base(); s.readiness.disks.pools[0].data_profile = 'single'; expect(H(s).state).toBe('problem'); });
  it('P3: disk error counters not zero', () => { const s = base(); s.snapshots.summary.pools[0].device_errors = 3; const h = H(s); expect(h.state).toBe('problem'); expect(h.title).toContain('report errors'); });
  it('A8: a disk wearing out with its mirror complete is amber', () => { const s = base(); s.readiness.disks.smart[0] = { dev: '/dev/sda', model: 'X', ok: false, problem: 'SMART attribute 5 is 2' }; const h = H(s); expect(h.state).toBe('attention'); expect(h.title).toContain('Plan to replace it'); });
  it('A5: spare flash sync failed, or older than 48 hours', () => { let s = base(); s.flash.sync = { result: 'failed', finished: hrs(2) }; expect(H(s).state).toBe('attention'); s = base(); s.flash.sync.finished = hrs(24 * 3); expect(H(s).title).toContain('has not been updated'); });
  it('A6: the off-site boot flash copy is more than ten days old', () => { const s = base(); s.flash.bundle.finished = hrs(24 * 12); const h = H(s); expect(h.state).toBe('attention'); expect(h.title).toContain('12 days old'); });
  it('A7: undo points have stopped', () => { const s = base(); s.snapshots.summary.policies[0].newest_epoch = Math.floor(now.getTime() / 1000) - 40 * 3600; const h = H(s); expect(h.state).toBe('attention'); expect(h.title).toContain('No new undo point'); });
  it('A7: a pool nearly full pauses undo points', () => { const s = base(); s.snapshots.summary.pools[0].free_percent = 4; expect(H(s).title).toContain('only 4% free'); });
  it('the worst reason leads when there are several', () => { const s = base(); s.flash.sync = { result: 'failed', finished: hrs(2) }; s.readiness.disks.pools[0].missing = 1; const h = H(s); expect(h.state).toBe('problem'); expect(h.reasons.length).toBeGreaterThan(1); expect(h.reasons[0].level).toBe('bad'); });
});

describe('testState and confidence', () => {
  const n = now.getTime();
  it('classifies a test against its own rhythm', () => {
    expect(testState({ result: 'ok', finished: hrs(5) }, 1, n).state).toBe('passed');
    expect(testState({ result: 'ok', finished: hrs(40) }, 1, n).state).toBe('old');
    expect(testState({ result: 'ok', finished: hrs(24 * 8) }, 1, n).state).toBe('due');
    expect(testState({ result: 'failed', finished: hrs(1) }, 1, n).state).toBe('failed');
    expect(testState(undefined, 1, n).state).toBe('notyet');
    expect(testState(undefined, null, n).state).toBe('you');
  });
  it('counts what has passed, with no percentage and no grade', () => {
    const c = confidence(base()); expect(c.total).toBeGreaterThan(5); expect(c.passed).toBeGreaterThan(3); expect(c.line).toMatch(/^Tested \d+ of \d+ ways back/); expect(c.line).not.toContain('%');
  });
});

describe('boot test note', () => {
  const at = (m) => new Date(Date.now() - m * 60000).toISOString();
  it('says each step while the test starts, then the restart', async () => {
    const { bootTestNote } = await import('../src/lib/health.js');
    expect(bootTestNote({ boot_test_run: { phase: 'checking' } }).text).toContain('checking the spare flash');
    expect(bootTestNote({ boot_test_run: { phase: 'syncing' } }).text).toContain('up to date');
    const n = bootTestNote({ boot_test_run: { phase: 'armed' } }); expect(n.text).toContain('restarting into the spare flash'); expect(n.busy).toBe(true);
  });
  it('says why a test asked for by hand did not start, and nothing otherwise', async () => {
    const { bootTestNote } = await import('../src/lib/health.js');
    const n = bootTestNote({ now: at(0), boot_test: { deferred: { at: at(2), mode: 'manual', reason: 'a job is running (x)' } } });
    expect(n.type).toBe('warning'); expect(n.text).toContain('did not start: a job is running (x)'); expect(n.text).toContain('Nothing was restarted');
    expect(bootTestNote({ now: at(0), boot_test: { deferred: { at: at(2), mode: 'scheduled', reason: 'r' } } })).toBeNull();
    expect(bootTestNote({ now: at(0), boot_test: { finished: at(1), deferred: { at: at(2), mode: 'manual', reason: 'r' } } })).toBeNull();
    expect(bootTestNote({ now: at(0), boot_test: { deferred: { at: at(300), reason: 'r' } } })).toBeNull();
    // when a test you started finishes, the spinner gives way to the result
    const done = (o) => bootTestNote({ now: at(0), boot_test: { mode: 'manual', finished: at(1), ...o } });
    expect(done({ result: 'failed', message: 'the spare flash did not report back.' })).toMatchObject({ type: 'error', busy: false, text: expect.stringContaining('FAILED') });
    expect(done({ result: 'ok', message: 'All checks passed.' })).toMatchObject({ type: 'success', busy: false, text: expect.stringContaining('passed') });
    expect(bootTestNote({ now: at(0), boot_test: { mode: 'manual', result: 'failed', finished: at(7 * 60) } })).toBeNull();
    expect(bootTestNote({ now: at(0), boot_test: { mode: 'scheduled', result: 'failed', finished: at(1) } })).toBeNull();
    expect(bootTestNote({})).toBeNull();
  });
});
