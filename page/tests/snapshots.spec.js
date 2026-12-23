import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import { readFileSync } from 'node:fs';
import Snapshots from '../src/Snapshots.vue';
import Status from '../src/Status.vue';
import Widget from '../src/Widget.vue';
import { snapshotHealth, summarize, scrubInfo } from '../src/status.js';

const sample = (n) => JSON.parse(readFileSync(`tests/fixtures-sample/${n}.json`, 'utf8'));
const hrs = (h) => new Date(Date.now() - h * 3.6e6).toISOString();
const ep = (h) => Math.floor(Date.now() / 1000 - h * 3600);
let posts; let status; let snapList; let plan; let actionResult;
const makeList = () => ({
  pools: [{ mount: '/mnt/fast', fstype: 'btrfs', provider: 'btrfs', size: 1e12, free: 6e11, free_percent: 60, scrub: { status: 'finished', started: 'x', started_epoch: ep(40), duration: '0:03:21', summary: 'no errors found', mos_schedule: { enabled: true, cron: '0 4 * * 3' } }, device_errors: 0 }],
  policies: [{ id: 'appdata__jelly', path: '/mnt/fast/appdata/jelly', enabled: true, every_hours: 6, keep: { hourly: 4, daily: 7, weekly: 4, monthly: 0 }, is_subvolume: true, count: 2, newest_epoch: ep(2),
    snapshots: [{ name: '20261216T120000_auto', tag: 'auto', epoch: ep(2) }, { name: '20261215T120000_manual', tag: 'manual', epoch: ep(26) }] }],
  unmanaged: [], unconverted: ['/mnt/fast/appdata/newapp'], old_folders: ['/mnt/fast/appdata/.mrb-old-jelly-20261216T100000'], appdata: '/mnt/fast/appdata', settings: {},
});
const makeStatus = () => ({
  now: new Date().toISOString(), enabled: true, stale_hours: 36, schedule: { backup: '30 3 * * *' },
  features: { local: true, cloud: false, snapshots: true, snapshot_backup: true },
  destinations: [{ id: 'local-1', name: 'Disk', role: 'local', type: 'folder' }],
  backup: { last_run: hrs(8), snapshot_source: { used: true }, destinations: { 'local-1': { result: 'ok', finished: hrs(8), last_ok: hrs(8), stats: { snapshots: 3, size_bytes: 1e9 } } } },
  snapshots: { summary: { pools: [{ mount: '/mnt/fast', free_percent: 60, scrub: { status: 'finished', started_epoch: ep(40), summary: 'no errors found', mos_schedule: { enabled: true, cron: '0 4 * * 3' } }, device_errors: 0 }],
    policies: [{ id: 'appdata__jelly', path: '/mnt/fast/appdata/jelly', enabled: true, is_subvolume: true, count: 2, newest_epoch: ep(2), every_hours: 6 }], unconverted: 1 } },
});
beforeEach(() => {
  posts = []; status = makeStatus(); snapList = makeList();
  plan = { path: '/mnt/fast/appdata/newapp', kind: 'convert', ok: true, size_bytes: 3.2e9, items: 12000, apps: ['newapp'], blockers: [], warnings: [] };
  actionResult = { state: 'ok', message: 'all good', finished: new Date(Date.now() + 60000).toISOString() };
  global.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
  const vv = { width: 1024, height: 768, offsetLeft: 0, offsetTop: 0, scale: 1, addEventListener() {}, removeEventListener() {} }; global.visualViewport = vv; window.visualViewport = vv;
  global.fetch = vi.fn(async (url, opts = {}) => {
    const body = opts.body ? JSON.parse(opts.body) : null;
    if (url.endsWith('/plugins/query')) {
      const a = body.args; let out;
      const acts = {}; ['snapshot_create', 'snapshot_restore', 'snapshot_rollback', 'snapshot_delete', 'subvol_convert', 'subvol_cleanup'].forEach((k) => { acts[k] = actionResult; });
      if (a[0] === '--status') out = { ...status, actions: acts };
      else if (a[0] === '--settings') out = { ...sample('settings'), snapshots: { enabled: true, backup_source: { enabled: false, container_mode: 'pause' }, policies: snapList.policies.map((p) => ({ id: p.id, path: p.path, enabled: true, every_hours: 6, keep: p.keep })), scrub: { enabled: false } } };
      else if (a[0] === '--snap-list') out = snapList;
      else if (a[0] === '--snap-ls') out = { path: a[3], items: a[3] === '/' ? [{ name: 'docs', type: 'dir', size: 0, mtime: 1 }, { name: 'a.txt', type: 'file', size: 1200, mtime: 1 }] : [{ name: 'd.txt', type: 'file', size: 50, mtime: 1 }] };
      else if (a[0] === '--subvol-plan') out = plan;
      else if (a[0] === '--ls') out = sample('ls');
      else return { ok: true, json: async () => ({ success: false, output: 'unknown helper' }) };
      return { ok: true, json: async () => ({ success: true, output: out }) };
    }
    posts.push({ url, body });
    return { ok: true, json: async () => ({ status: 'started' }) };
  });
});
afterEach(() => { document.body.innerHTML = ''; });
const vuetify = createVuetify({ components, directives });
const mountIt = (C, props) => mount(C, { props, global: { plugins: [vuetify] }, attachTo: document.body });
const text = () => document.body.textContent.replace(/\s+/g, ' ');
const click = async (el) => { el.click(); await flushPromises(); };
const byText = (sel, t) => [...document.querySelectorAll(sel)].find((e) => e.textContent.includes(t));
const typeInto = async (el, v) => { el.value = v; el.dispatchEvent(new Event('input')); await flushPromises(); };
const actionPosts = () => posts.filter((p) => p.body && p.body._action).map((p) => p.body._action);
const settingsPosts = () => posts.filter((p) => p.url.includes('/plugins/settings/') && p.body && !p.body._action).map((p) => p.body);
const waitAction = async () => { await new Promise((r) => setTimeout(r, 1800)); await flushPromises(); };
const open = async () => { mountIt(Snapshots); await flushPromises(); await flushPromises(); };
it('opens the schedule dialog of one folder when it is linked to from an app page', async () => {
  mountIt(Snapshots, { focus: 'appdata__jelly' }); await flushPromises(); await flushPromises();
  expect(document.querySelector('[data-test="policy-dialog"]')).toBeTruthy();
  expect(document.querySelector('[data-test="policy-dialog"]').textContent).toContain('jelly');
});

describe('snapshot health (status model)', () => {
  it('is off without the feature, ok when fresh, amber when stale or a pool is nearly full, red on disk errors', () => {
    expect(snapshotHealth(null).level).toBe('none');
    expect(snapshotHealth({ features: {} }).level).toBe('none');
    const fresh = makeStatus(); expect(snapshotHealth(fresh).level).toBe('ok'); expect(snapshotHealth(fresh).rows[0].name).toBe('jelly');
    const stale = makeStatus(); stale.snapshots.summary.policies[0].newest_epoch = ep(40); expect(snapshotHealth(stale).level).toBe('warn');
    const full = makeStatus(); full.snapshots.summary.pools[0].free_percent = 4; expect(snapshotHealth(full).level).toBe('warn');
    const bad = makeStatus(); bad.snapshots.summary.pools[0].device_errors = 2; expect(snapshotHealth(bad).level).toBe('bad');
    const scrub = makeStatus(); scrub.snapshots.summary.pools[0].scrub.summary = 'Corrected: 3, uncorrectable: 1 errors'; expect(snapshotHealth(scrub).level).toBe('bad');
    const conv = makeStatus(); conv.snapshots.summary.policies[0].is_subvolume = false; expect(snapshotHealth(conv).level).toBe('warn');
  });
  it('scrubInfo: shows the last scrub, says when one is due, and warns when none is scheduled', () => {
    const DAY = 864e5; const now = Date.now();
    const p = (daysAgo, sch, extra = {}) => ({ scrub: { status: 'finished', started_epoch: daysAgo == null ? null : Math.floor((now - daysAgo * DAY) / 1000), summary: 'no errors found', mos_schedule: sch, ...extra } });
    const weekly = { enabled: true, cron: '0 4 * * 3' };
    expect(scrubInfo(p(2, weekly), now)).toMatchObject({ level: 'ok', overdue: false, scheduled: true });
    expect(scrubInfo(p(2, weekly), now).next).toBeInstanceOf(Date);
    expect(scrubInfo(p(2, weekly), now).scheduleText).toBe('Every Wednesday at 04:00');
    expect(scrubInfo(p(12, weekly), now)).toMatchObject({ level: 'warn', overdue: true }); expect(scrubInfo(p(12, weekly), now).text).toContain('due');
    expect(scrubInfo(p(12, { enabled: false }), now)).toMatchObject({ level: 'ok', overdue: false });
    expect(scrubInfo(p(40, { enabled: false }), now)).toMatchObject({ level: 'warn', overdue: true });
    expect(scrubInfo(p(null, weekly), now).level).toBe('none');
    expect(scrubInfo(p(null, { enabled: false }), now).level).toBe('warn');
    expect(scrubInfo(p(2, weekly, { status: 'running' }), now).level).toBe('run');
    expect(scrubInfo(p(2, weekly, { summary: 'Corrected: 3, uncorrectable: 1 errors' }), now).level).toBe('bad');
  });
  it('an overdue scrub makes the snapshot health amber', () => {
    const st = makeStatus(); st.snapshots.summary.pools[0].scrub.started_epoch = ep(24 * 14);
    expect(snapshotHealth(st).level).toBe('warn'); expect(snapshotHealth(st).reasons.join(' ')).toContain('scrub is due');
  });
  it('feeds the overall summary', () => {
    expect(summarize(makeStatus()).level).toBe('ok');
    const bad = makeStatus(); bad.snapshots.summary.pools[0].device_errors = 1;
    expect(summarize(bad).level).toBe('bad'); expect(summarize(bad).reasons.join(' ')).toContain('report errors');
  });
});

describe('status page and widget', () => {
  it('Home counts undo points on the tiles view', async () => {
    vi.stubGlobal('localStorage', { getItem: () => 'tiles', setItem: () => {} });
    mountIt(Status); await flushPromises(); await flushPromises();
    expect(document.querySelector('[data-test=tile-undo]')).toBeTruthy(); vi.unstubAllGlobals();
  });
  it('the widget gets a snapshots line', async () => {
    mountIt(Widget); await flushPromises(); await flushPromises();
    expect(text()).toContain('Undo points');
  });
});

describe('Snapshots tab', () => {
  it('folds up a long list of healthy folders and old folders', async () => {
    const one = snapList.policies[0]; snapList.policies = Array.from({ length: 7 }, (_, i) => ({ ...one, id: `p${i}`, path: `/mnt/fast/appdata/app${i}` }));
    snapList.old_folders = Array.from({ length: 5 }, (_, i) => `/mnt/fast/appdata/.mrb-old-app${i}-20261216T100000`);
    mountIt(Snapshots); await flushPromises(); await flushPromises();
    const n = () => document.querySelectorAll('[data-test="policy"]').length; const old = () => document.querySelectorAll('[data-test="old-folder"]').length;
    expect(n()).toBeLessThan(7); expect(old()).toBe(0);
    document.querySelector('[data-test=all-folders]').click(); document.querySelector('[data-test=all-old]').click(); await flushPromises();
    expect(n()).toBe(7); expect(old()).toBe(5); expect(text()).toContain('app3');
  });
  it('lists folders with their latest snapshot, unconverted folders and leftovers', async () => {
    await open();
        expect(document.querySelectorAll('[data-test="policy"]').length).toBe(1);
    expect(text()).toContain('jelly'); expect(text()).toContain('2 kept'); expect(text()).toContain('Every 6 h');
    expect(document.querySelectorAll('[data-test="unconverted"]').length).toBe(1); expect(text()).toContain('newapp');
    expect(document.querySelectorAll('[data-test="old-folder"]').length).toBe(1); expect(text()).toContain('Left over');
  });
  it('leaves disk checks to the Disks page, but says when a pool is too full for new undo points', async () => {
    snapList.pools[0].free_percent = 4; const w = mountIt(Snapshots); await flushPromises(); await flushPromises();
    expect(text()).toContain('has only 4% free'); expect(document.querySelector('[data-test="pool"]')).toBeNull();
    await click(document.querySelector('[data-test="to-disks"]')); expect(w.emitted('go')[0]).toEqual(['home/disks']);
  });
  it('explains that pools without btrfs have nothing to offer', async () => {
    snapList.pools = []; await open();
    expect(document.querySelector('[data-test="no-btrfs"]')).not.toBeNull();
  });
  it('convert: shows what will happen, then sends the action with the policy option', async () => {
    await open();
    await click(document.querySelector('[data-test="convert"]')); await flushPromises();
    const d = document.querySelector('[data-test="convert-dialog"]').textContent.replace(/\s+/g, ' ');
    expect(d).toContain('3.2 GB'); expect(d).toContain('newapp'); expect(d).toContain('original is kept');
    await click(document.querySelector('[data-test="convert-go"]')); await waitAction();
    expect(actionPosts().find((a) => a.type === 'subvol_convert')).toMatchObject({ path: '/mnt/fast/appdata/newapp', policy: true });
    expect(document.querySelector('[data-test="convert-result"]').textContent).toContain('all good');
  });
  it('convert is disabled and the reason shown when the plan has blockers', async () => {
    plan = { ...plan, ok: false, blockers: ['3 file(s) are hardlinked to files outside this folder'], apps: [] };
    await open(); await click(document.querySelector('[data-test="convert"]')); await flushPromises();
    expect(text()).toContain('hardlinked to files outside');
    expect(document.querySelector('[data-test="convert-go"]').disabled).toBe(true);
  });
  it('snapshot now sends a create action for that folder', async () => {
    await open(); await click(byText('button', 'Take one now')); await waitAction();
    expect(actionPosts().find((a) => a.type === 'snapshot_create')).toMatchObject({ policy: 'appdata__jelly' });
  });
  it('get files back: pick a snapshot, tick a file, preview is a dry run into a staging folder', async () => {
    await open(); await click(document.querySelector('[data-test="open-restore"]')); await flushPromises();
    expect(document.querySelectorAll('[data-test="snapshot"]').length).toBe(2);
    await click(document.querySelectorAll('[data-test="snapshot"]')[0]); await flushPromises();
    expect(text()).toContain('docs'); expect(text()).toContain('a.txt');
    await click(document.querySelectorAll('[data-test="entry"] input[type="checkbox"]')[1]); await flushPromises();
    await click(byText('button', 'Preview')); await waitAction();
    const a = actionPosts().find((x) => x.type === 'snapshot_restore');
    expect(a).toMatchObject({ policy: 'appdata__jelly', snapshot: '20261216T120000_auto', includes: ['a.txt'], mode: 'custom', dry_run: true, overwrite: 'never' });
    expect(a.target).toMatch(/^\/mnt\/fast\/restore-\d{8}-\d{4}$/);
  });
  it('restoring over the live files needs RESTORE typed', async () => {
    await open(); await click(document.querySelector('[data-test="open-restore"]')); await flushPromises();
    await click(document.querySelectorAll('[data-test="snapshot"]')[0]); await flushPromises();
    await click(document.querySelector('input[type="radio"][value="original"]')); await flushPromises();
    expect(document.querySelector('[data-test="restore-go"]').disabled).toBe(true);
    await typeInto(document.querySelector('[data-test="restore-confirm"] input'), 'RESTORE');
    expect(document.querySelector('[data-test="restore-go"]').disabled).toBe(false);
    await click(document.querySelector('[data-test="restore-go"]')); await waitAction();
    expect(actionPosts().find((x) => x.type === 'snapshot_restore')).toMatchObject({ mode: 'original', confirm: 'RESTORE', stop_apps: true, dry_run: false });
  });
  it('rolling the whole folder back needs ROLLBACK typed', async () => {
    await open(); await click(document.querySelector('[data-test="open-restore"]')); await flushPromises();
    await click(document.querySelectorAll('[data-test="snapshot"]')[1]); await flushPromises();
    await click(byText('.v-tab', 'Whole folder')); await flushPromises();
    expect(text()).toContain('kept (hidden) until you remove it');
    expect(document.querySelector('[data-test="rollback-go"]').disabled).toBe(true);
    await typeInto(document.querySelector('[data-test="rollback-confirm"] input'), 'ROLLBACK');
    await click(document.querySelector('[data-test="rollback-go"]')); await waitAction(); await waitAction();
    // an undo point of the folder as it is now comes first, so the rollback can itself be undone
    expect(actionPosts().map((x) => x.type)).toEqual(['snapshot_create', 'snapshot_rollback']);
    expect(actionPosts().find((x) => x.type === 'snapshot_rollback')).toMatchObject({ policy: 'appdata__jelly', snapshot: '20261215T120000_manual', confirm: 'ROLLBACK' });
  });
  it('deleting an undo point asks first', async () => {
    await open(); await click(document.querySelector('[data-test="open-restore"]')); await flushPromises();
    await click(document.querySelectorAll('[data-test="snap-delete"]')[0]); await flushPromises();
    expect(document.querySelector('[data-test="delete-ask"]').textContent).toContain('cannot be got back');
    expect(actionPosts().length).toBe(0);
    await click(document.querySelector('[data-test="delete-go"]')); await waitAction();
    expect(actionPosts()).toEqual([expect.objectContaining({ type: 'snapshot_delete', snapshot: '20261216T120000_auto' })]);
  });
  it('the schedule dialog saves the new keep counts', async () => {
    await open(); await click(document.querySelector('[data-test="open-policy"]')); await flushPromises();
    const inputs = [...document.querySelectorAll('[data-test="policy-dialog"] input[type="number"]')];
    await typeInto(inputs[1], '30');   // days
    await click(document.querySelector('[data-test="policy-save"]')); await flushPromises(); await flushPromises();
    expect(settingsPosts().pop().snapshots.policies[0].keep.daily).toBe(30);
  });
  it('removing a leftover folder needs the tick, then sends the cleanup action', async () => {
    await open(); await click(byText('button', 'Remove...')); await flushPromises();
    expect(byText('button', 'Remove it').disabled).toBe(true);
    await click(document.querySelector('.v-dialog input[type="checkbox"]')); await flushPromises();
    await click(byText('button', 'Remove it')); await waitAction();
    expect(actionPosts().find((x) => x.type === 'subvol_cleanup')).toMatchObject({ path: '/mnt/fast/appdata/.mrb-old-jelly-20261216T100000' });
  });
});

describe('Snapshots tab: switching between the two restore tabs', () => {
  it('keeps the destination choice, so a preview after switching back still has a mode', async () => {
    await open(); await click(document.querySelector('[data-test="open-restore"]')); await flushPromises();
    await click(document.querySelectorAll('[data-test="snapshot"]')[0]); await flushPromises();
    await click(byText('.v-tab', 'Whole folder')); await flushPromises();
    await click(byText('.v-tab', 'Some files')); await flushPromises();
    await click(byText('button', 'Preview')); await waitAction();
    expect(actionPosts().find((x) => x.type === 'snapshot_restore')).toMatchObject({ mode: 'custom', dry_run: true });
  });
});

describe('Snapshots tab: the stop-apps box', () => {
  it('ticking it does not change where the files go', async () => {
    await open(); await click(document.querySelector('[data-test="open-restore"]')); await flushPromises();
    await click(document.querySelectorAll('[data-test="snapshot"]')[0]); await flushPromises();
    await click(document.querySelector('input[type="radio"][value="original"]')); await flushPromises();
    await click(document.querySelector('[data-test="stop-apps"] input')); await flushPromises();
    await click(byText('button', 'Preview')); await waitAction();
    expect(actionPosts().find((x) => x.type === 'snapshot_restore')).toMatchObject({ mode: 'original', stop_apps: false, dry_run: true });
  });
});
