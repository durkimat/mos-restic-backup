import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import { readFileSync } from 'node:fs';
import RestoreHub from '../src/RestoreHub.vue';
import Plugin from '../src/Plugin.vue';

const sample = (n) => JSON.parse(readFileSync(`tests/fixtures-sample/${n}.json`, 'utf8'));
const hrs = (h) => new Date(Date.now() - h * 3.6e6).toISOString();
let posts; let upd; let actionResult; let stepText; let statusExtra; let settingsOut;
const makeUpd = () => ({
  checked: hrs(1),
  containers: [
    { name: 'holyarrs', image: 'holyarrs/holyarrs:latest', state: 'running', status: 'current', version: '1.4.7', created: hrs(24), source: 'https://github.com/HolyArrs/HolyArrs', folders: ['/mnt/fast/appdata/holyarrs'], can_update: true, blocked_because: '', dependants: [], method: 'compose', reason: '' },
    { name: 'gluetun', image: 'qmcgaw/gluetun:latest', state: 'running', status: 'available', version: 'latest', created: hrs(300), source: 'https://github.com/qdm12/gluetun', folders: ['/mnt/fast/appdata/gluetun'], can_update: true, blocked_because: '', dependants: ['qbittorrent', 'prowlarr'], method: 'compose', reason: '' },
    { name: 'solo', image: 'ex/solo:latest', state: 'running', status: 'available', version: '2.0', created: hrs(100), source: '', folders: ['/mnt/fast/appdata/solo'], can_update: true, blocked_because: '', dependants: [], method: 'compose', reason: '' },
    { name: 'jellyfin', image: 'x/jelly:latest', state: 'running', status: 'current', version: '12.4', created: hrs(40), source: '', folders: ['/mnt/fast/appdata/jellyfin'], can_update: true, blocked_because: '', dependants: [], method: 'mos', reason: '' },
    { name: 'oldapp', image: 'ex/old:latest', state: 'running', status: 'available', version: '1.0', created: hrs(900), source: '', folders: [], can_update: false, blocked_because: 'its data folder /mnt/fast/appdata/old is not a snapshot subvolume (convert it on the Snapshots tab first)', dependants: [], method: 'compose', reason: '' },
    { name: 'tool', image: 'tool:local', state: 'running', status: 'local', version: '', created: hrs(50), source: '', folders: [], can_update: true, blocked_because: '', dependants: [], method: 'compose', reason: 'built on this NAS' },
  ],
  history: [
    { id: 'jellyfin-1', container: 'jellyfin', image: 'x/jelly:latest', version_from: '12.3', version_to: '12.4', state: 'ok', finished: hrs(5), snapshots: [], log: [{ t: '2026-12-19T10:00:01+00:00', m: 'downloading the new image of x/jelly:latest' }, { t: '2026-12-19T10:01:10+00:00', m: 'jellyfin is healthy' }] },
    { id: 'prowlarr-1', container: 'prowlarr', image: 'x/prow:latest', version_from: '3.0', version_to: '3.1', state: 'rolled_back', finished: hrs(80), snapshots: [] },
  ],
});
beforeEach(() => {
  posts = []; upd = makeUpd(); stepText = ''; statusExtra = {}; settingsOut = { ...sample('settings'), schedule: { ...(sample('settings').schedule || {}), updates: '30 6 * * *' }, updates: { enabled: true, default_mode: 'notify', auto_rollback: true, notify: true, containers: { gluetun: { mode: 'auto' } } } };
  actionResult = { state: 'ok', message: 'gluetun updated to 9.9. The previous version and a snapshot of its data are kept so you can roll back.', finished: new Date(Date.now() + 60000).toISOString() };
  global.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
  const vv = { width: 1024, height: 768, offsetLeft: 0, offsetTop: 0, scale: 1, addEventListener() {}, removeEventListener() {} }; global.visualViewport = vv; window.visualViewport = vv;
  global.fetch = vi.fn(async (url, opts = {}) => {
    const body = opts.body ? JSON.parse(opts.body) : null;
    if (url.endsWith('/plugins/query')) {
      const a = body.args; let out;
      const acts = {}; ['update_check', 'update_run', 'update_rollback', 'rehearse_app', 'recover_plan', 'recover_app'].forEach((k) => { acts[k] = actionResult; });
      if (a[0] === '--status') { out = { now: new Date().toISOString(), actions: acts, updates: { run: { container: 'gluetun', step: stepText, pct: 55 }, ...(statusExtra.updates || {}) }, alerts: statusExtra.alerts || {}, features: {}, destinations: [], backup: {}, snapshots: { summary: { policies: [{ id: 'p1', path: '/mnt/fast/appdata/holyarrs', enabled: true, is_subvolume: true, count: 7, newest_epoch: Math.floor(Date.now() / 1000) - 1800, every_hours: 6 }, { id: 'p2', path: '/mnt/fast/media-staging', enabled: true, is_subvolume: true, count: 2, newest_epoch: Math.floor(Date.now() / 1000) - 3600, every_hours: 6 }], pools: [] } }, rehearsal: { ...((statusExtra.top || {}).rehearsal || {}), apps: { map: { holyarrs: { result: 'ok', finished: hrs(30), message: '6 files restored, copy started and ran steady' }, gluetun: { result: 'skipped', finished: hrs(30), message: 'cannot be rehearsed: it needs VPN rights' } } } } };
out = { ...out, ...(statusExtra.top || {}), features: { ...out.features, ...((statusExtra.top || {}).features || {}) }, rehearsal: out.rehearsal }; }
      else if (a[0] === '--settings') out = JSON.parse(JSON.stringify(settingsOut));
      else if (a[0] === '--updates') out = upd;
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
const q = (sel) => document.querySelector(sel);
const qa = (sel) => [...document.querySelectorAll(sel)];
const card = (name) => qa('[data-test=container]').find((c) => c.querySelector('strong').textContent === name);
const page = () => q('[data-test=app-page]');
const click = async (el) => { el.click(); await flushPromises(); };
const actions = () => posts.map((p) => p.body && p.body._action).filter(Boolean);


describe('Restore hub', () => {
  it('opens on a list of ways of getting things back, and what has been proven', async () => {
    mountIt(RestoreHub, {}); await flushPromises(); await flushPromises();
    expect(qa('[data-test^=sec-]').map((b) => b.getAttribute('data-test'))).toEqual(['sec-files', 'sec-app', 'sec-worst', 'sec-undo', 'sec-recovery', 'sec-last']);
    expect(qa('[data-test^=proof-]').map((b) => b.getAttribute('data-test'))).toEqual(['proof-app', 'proof-pool', 'proof-boot', 'proof-all']);
  });
  it('reports a finished restore, but not a preview', async () => {
    const done = (message) => ({ top: { actions: { restore: { state: 'ok', message, finished: new Date().toISOString() } } } });
    statusExtra = done('Restored 3 items (12 kB) into /mnt/fast/restore'); mountIt(RestoreHub, {}); await flushPromises(); await flushPromises(); expect(text()).toContain('Restore finished');
    document.body.innerHTML = '';
    statusExtra = done('Preview: would restore 3 items (12 kB). Nothing was written.'); mountIt(RestoreHub, {}); await flushPromises(); await flushPromises(); expect(text()).not.toContain('Restore finished');
  });
  it('a restore result can be closed, stays closed, and is not repeated on other pages', async () => {
    const kept = {}; vi.stubGlobal('localStorage', { getItem: (k) => kept[k] ?? null, setItem: (k, v) => { kept[k] = v; } });
    statusExtra = { top: { actions: { restore: { state: 'ok', message: 'Restored 1 item', finished: new Date().toISOString() } } } };
    const open = async (props) => { document.body.innerHTML = ''; mountIt(RestoreHub, props); await flushPromises(); await flushPromises(); return q('[data-test=latest-restore]'); };
    expect(await open({ section: 'worst' })).toBeNull();
    const a = await open({}); expect(a).toBeTruthy();
    await click(a.querySelector('.v-alert__close button')); expect(await open({})).toBeNull();
    vi.unstubAllGlobals();
  });
  it('opens one of them at a time, with a way back', async () => {
    mountIt(RestoreHub, { section: 'files' }); await flushPromises(); await flushPromises();
    expect(text()).toContain('Choose a restore point'); expect(q('[data-test=sec-back]')).toBeTruthy(); expect(q('[data-test=sec-app]')).toBeNull();
  });
  it('gets files back from an undo point too, in the same place', async () => {
    const orig = global.fetch;
    global.fetch = vi.fn(async (url, opts = {}) => { const b = opts.body ? JSON.parse(opts.body) : null; if (url.endsWith('/plugins/query') && b.args[0] === '--snap-list') return { ok: true, json: async () => ({ success: true, output: { pools: [], policies: [{ id: 'appdata__jelly', path: '/mnt/fast/appdata/jelly', enabled: true, is_subvolume: true, count: 2, newest_epoch: Math.floor(Date.now() / 1000) - 7200, snapshots: [{ name: '20261216T120000_auto', tag: 'auto', epoch: Math.floor(Date.now() / 1000) - 7200 }] }], unmanaged: [], unconverted: [], old_folders: [] } }) }; return orig(url, opts); });
    mountIt(RestoreHub, { section: 'files' }); await flushPromises();
    await click(q('[data-test=src-undo]')); await flushPromises(); await flushPromises();
    expect(q('[data-test=undo-folders]').textContent).toContain('jelly');
    await click(q('[data-test=undo-jelly]'));
    expect(q('[data-test=restore-dialog]').textContent).toContain('Get files back: jelly'); expect(q('[data-test=snapshot]')).toBeTruthy();
    global.fetch = orig;
  });
  it('lists the apps that keep data, shows the plan, and asks before putting one back', async () => {
    mountIt(RestoreHub, { section: 'app' }); await flushPromises(); await flushPromises();
    expect(q('[data-test=put-holyarrs]')).toBeTruthy(); expect(q('[data-test=put-tool]')).toBeNull();     // an app with no data is not offered
    await click(q('[data-test=put-holyarrs]'));
    expect(q('[data-test=put-when]').textContent).toMatch(/Backup from|No finished backup/);
    await click(q('[data-test=put-plan]'));
    await vi.waitFor(() => expect(actions().length).toBe(1), { timeout: 8000 });
    expect(actions()[0]).toMatchObject({ type: 'recover_plan', container: 'holyarrs', source: 'auto' });
    await click(q('[data-test=put-go]'));
    expect(text()).toContain('Put holyarrs back as it was?'); expect(text()).toContain('kept in a hidden folder');
    expect(actions().length).toBe(1);                                    // nothing sent until the person confirms
    await click(q('[data-test=put-confirm]'));
    await vi.waitFor(() => expect(actions().length).toBe(2), { timeout: 8000 });
    expect(actions()[1]).toMatchObject({ type: 'recover_app', container: 'holyarrs', source: 'auto', confirm: 'RECOVER' });
  }, 20000);
  it('the emergency checklist is one row, opened when wanted, and can be downloaded', async () => {
    let blob = null; const orig = URL.createObjectURL; URL.createObjectURL = (b) => { blob = b; return 'blob:x'; }; URL.revokeObjectURL = () => {};
    mountIt(RestoreHub, {}); await flushPromises(); await flushPromises();
    expect(q('[data-test=emergency]')).toBeNull();
    await click(q('[data-test=emergency-open]'));
    expect(q('[data-test=emergency]').textContent).toContain('Do not wipe or reformat anything');
    await click(q('[data-test=emergency-download]')); expect(blob).toBeTruthy(); expect(await blob.text()).toContain('MOS_BACKUP');
    URL.createObjectURL = orig;
  });
  it('the guided recovery builds its steps from the rebuild plan and shows what has been proven', async () => {
    statusExtra = { top: { features: { rehearsal: true }, rehearsal: { pool: { result: 'ok', finished: hrs(30) } }, rebuild: { plan: { at: new Date().toISOString(), blank_disks: [], missing: ['NVME_raid1'], pools: [{ name: 'NVME_raid1', type: 'btrfs', raid_level: 'raid1', devices: 2, min_disk_bytes: 1e12, present: false }], steps: ['Create the pool "NVME_raid1" in the MOS web page.'] } } } };
    mountIt(RestoreHub, { section: 'worst' }); await flushPromises(); await flushPromises();
    expect(q('[data-test=steps-all]')).toBeNull();                        // nothing until a choice is made
    await click(q('[data-test=what-all]'));
    const t = q('[data-test=steps-all]').textContent.replace(/\s+/g, ' ');
    expect(t).toContain('Create the pool "NVME_raid1"'); expect(t).toContain('NVME_raid1 (raid1, 2 disks of at least 1000 GB)');
    expect(t).toContain('Tested: new pool test'); expect(t).toContain('Not tested yet');
    await click(q('[data-test=what-app]')); expect(q('[data-test=to-put-back]')).toBeTruthy();
  });
  it('describes the disks needed even while every pool is still there', async () => {
    statusExtra = { top: { rebuild: { plan: { at: new Date().toISOString(), blank_disks: [], missing: [], pools: [{ name: 'NVME_raid1', type: 'btrfs', raid_level: 'raid1', devices: 2, present: true, min_disk_bytes: 1e12 }], steps: ['Every storage pool MOS knows about is present. Nothing is needed from you.'] } } } };
    mountIt(RestoreHub, { section: 'worst' }); await flushPromises(); await flushPromises();
    await click(q('[data-test=what-pool]'));
    const t = q('[data-test=steps-pool]').textContent;
    expect(t).not.toContain('Nothing is needed'); expect(t).toContain('Empty disks to replace');
  });
  it('shows what was last restored', async () => {
    statusExtra = { top: { last_restore: { files: 12, target: '/mnt/x/restore', finished: hrs(3) }, recover: { last: { app: 'holyarrs', snapshot: 'abc12345', repo: 'Local copy', finished: hrs(1), healthy: true } } } };
    mountIt(RestoreHub, { section: 'last' }); await flushPromises(); await flushPromises();
    expect(text()).toContain('12 items restored into /mnt/x/restore'); expect(text()).toContain('holyarrs was put back from undo point abc12345');
  });
  it('the Restore tab of the plugin opens a section and goes back to the list', async () => {
    window.location.hash = '#/restore/app';
    mountIt(Plugin); await flushPromises(); await flushPromises();
    expect(q('[data-test=put-back]')).toBeTruthy();
    await click(q('[data-test=sec-back]')); await flushPromises();
    expect(window.location.hash).toBe('#/restore');
    await click(q('[data-test=sec-last]')); await flushPromises();
    expect(window.location.hash).toBe('#/restore/last'); window.location.hash = '';
  });
});
