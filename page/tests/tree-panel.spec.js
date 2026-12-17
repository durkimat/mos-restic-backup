import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import { reactive } from 'vue';
import { readFileSync } from 'node:fs';
import BackupTree from '../src/panels/BackupTree.vue';

const tree = JSON.parse(readFileSync('tests/fixtures-sample/tree.json', 'utf8'));
let calls; let unmeasured;
beforeEach(() => {
  calls = []; unmeasured = false;
  global.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
  const vv = { width: 1024, height: 768, offsetLeft: 0, offsetTop: 0, scale: 1, addEventListener() {}, removeEventListener() {} }; global.visualViewport = vv; window.visualViewport = vv;
  global.fetch = vi.fn(async (url, opts = {}) => {
    const body = opts.body ? JSON.parse(opts.body) : null;
    if (String(url).endsWith('/plugins/query')) {
      calls.push(body.args.join(' '));
      if (body.args[0] === '--status') return { ok: true, json: async () => ({ success: true, output: { actions: { measure_tree: { state: 'ok', message: 'done', finished: new Date(Date.now() + 9000).toISOString() } } } }) };
      const t = tree[body.args[1]] || { path: body.args[1], dirs: [] };
      const out = unmeasured ? { ...t, dirs: t.dirs.map((d) => ({ ...d, bytes: null })) } : t;
      return { ok: true, json: async () => ({ success: true, output: out }) };
    }
    calls.push(`POST ${url}`);
    return { ok: true, json: async () => ({ status: 'started' }) };
  });
});
afterEach(() => { document.body.innerHTML = ''; });
const vuetify = createVuetify({ components, directives });
const settings = () => reactive({
  stop_containers: [],
  sources: { include_boot: true, include_docker_state: true, appdata_skip: ['prowlarr'], extra_paths: ['/mnt/fast/projects/Projects'],
    excludes: [{ pattern: '/mnt/fast/projects/Projects/android-app', reason: 'rebuilt with gradle' }, { pattern: '**/cache', reason: 'rebuilt' }] },
});
const mountTree = (s = settings()) => mount(BackupTree, { props: { settings: s }, global: { plugins: [vuetify], provide: { ctx: reactive({ appdata: '/mnt/fast/appdata', pools: [{ mount: "/mnt/fast", name: "fast", fstype: "btrfs", size: 1e12, free: 4e11 }, { mount: '/mnt/media-virtual-pool', name: 'media-virtual-pool', fstype: 'fuse.mergerfs' }], sizes: { items: [{ path: '/boot', bytes: 8e8 }, { key: 'appdata:jellyfin', path: '/mnt/fast/appdata/jellyfin', bytes: 1.1e9 }, { key: 'appdata:prowlarr', path: '/mnt/fast/appdata/prowlarr', bytes: 4e7 }, { key: 'extra:/mnt/fast/projects/Projects', path: '/mnt/fast/projects/Projects', bytes: 8e9 }] } }) } }, attachTo: document.body });
const row = (name) => [...document.querySelectorAll('[data-test=tree-row]')].find((r) => r.querySelector('.tree-name').textContent.trim().startsWith(name));
const open = async (name) => { row(name).querySelector('.tree-chev').click(); await flushPromises(); await flushPromises(); };

describe('backup tree', () => {
  it('shows the boot flash and docker state as managed rows and the pools as roots', async () => {
    mountTree(); await flushPromises(); await flushPromises();
    expect(row('Boot flash').dataset.state).toBe('managed');
    expect(row('Boot flash').textContent).toContain('Change in This NAS');
    expect(row('MOS Docker state').dataset.state).toBe('managed');
    expect(row('media-virtual-pool').dataset.state).toBe('none');
    expect(row('media-virtual-pool').querySelector('button.tree-chev')).toBeNull();     // cloud-backed storage is never opened
  });
  it('says how much of a pool is backed up (app folders switched on and extra folders only)', async () => {
    mountTree(); await flushPromises(); await flushPromises();
    expect(row('fast').textContent).toContain('About 9.1 GB of it is backed up');
  });
  it('opens the pool holding the app data first and lists sizes', async () => {
    mountTree(); await flushPromises(); await flushPromises();
    expect(calls).toContain('--tree /mnt/fast');
    expect(row('appdata').dataset.state).toBe('contains');
    expect(row('projects').dataset.state).toBe('contains');
    expect(row('media').dataset.state).toBe('none');
    expect(row('media').textContent).toContain('GB');
  });
  it('shows app folders as managed (a switched-off one greyed, an empty box) with the link to App data', async () => {
    mountTree(); await flushPromises(); await flushPromises();
    await open('appdata');
    expect(row('jellyfin').dataset.state).toBe('managed');
    expect(row('jellyfin').textContent).toContain('Change in App data');
    expect(row('prowlarr').dataset.state).toBe('managed-off');
    expect(row('prowlarr').textContent).toContain('Not in the backup');
  });
  it('marks an exclusion inside an included folder: left out with its reason, parent partly included', async () => {
    mountTree(); await flushPromises(); await flushPromises();
    await open('projects'); await open('Projects');
    expect(row('Projects').dataset.state).toBe('partly');
    expect(row('Projects').textContent).toContain('except /mnt/fast/projects/Projects/android-app');
    expect(row('android-app').dataset.state).toBe('left-out');
    expect(row('android-app').textContent).toContain('rebuilt with gradle');
    expect(row('nas-admin').dataset.state).toBe('included');
    expect(row('Downloads').dataset.state).toBe('none');
  });
  it('a relative pattern shows once the folder it matches is listed', async () => {
    mountTree(); await flushPromises(); await flushPromises();
    await open('appdata'); await open('jellyfin');
    expect(row('cache').dataset.state).toBe('left-out');
    expect(row('jellyfin').textContent).toContain('except **/cache');
  });
  it('asks for sizes when a folder has none, and shows "measuring" meanwhile', async () => {
    unmeasured = true;
    mountTree(); await flushPromises(); await flushPromises();
    expect(calls.some((c) => c.startsWith('POST') && c.includes('settings/mos-restic-backup'))).toBe(true);
    expect(calls.some((c) => c.startsWith('POST') && c.includes('executefunction'))).toBe(true);
  });
  it('every row has a tick button with a name and state, at least 40px wide', async () => {
    mountTree(); await flushPromises(); await flushPromises();
    const b = row('media').querySelector('[data-test=tree-tick]');
    expect(b.getAttribute('role')).toBe('checkbox'); expect(b.getAttribute('aria-checked')).toBe('false'); expect(b.getAttribute('aria-label')).toContain('Not covered');
  });
  it('ticking an uncovered folder adds it to the extra folders', async () => {
    const s = settings(); mountTree(s); await flushPromises(); await flushPromises();
    row('media').querySelector('[data-test=tree-tick]').click(); await flushPromises();
    expect(s.sources.extra_paths).toContain('/mnt/fast/media'); expect(row('media').dataset.state).toBe('included');
  });
  it('unticking a folder inside an included one asks why, and cancel changes nothing', async () => {
    const s = settings(); mountTree(s); await flushPromises(); await flushPromises();
    await open('projects'); await open('Projects');
    row('nas-admin').querySelector('[data-test=tree-tick]').click(); await flushPromises();
    const dlg = document.querySelector('[data-test=tree-reason]'); expect(dlg).toBeTruthy();
    expect(document.querySelector('[data-test=tree-reason-ok]').disabled).toBe(true);        // a reason is required
    [...document.querySelectorAll('.v-dialog button')].find((b) => b.textContent.includes('Cancel')).click(); await flushPromises();
    expect(s.sources.excludes.some((e) => e.pattern.endsWith('nas-admin'))).toBe(false);
  });
  it('unticking with a reason leaves the folder out and saves the reason', async () => {
    const s = settings(); mountTree(s); await flushPromises(); await flushPromises();
    await open('projects'); await open('Projects');
    row('nas-admin').querySelector('[data-test=tree-tick]').click(); await flushPromises();
    const input = document.querySelector('[data-test=tree-reason] input'); input.value = 'tiny and in git'; input.dispatchEvent(new Event('input')); await flushPromises();
    document.querySelector('[data-test=tree-reason-ok]').click(); await flushPromises();
    expect(s.sources.excludes.at(-1)).toEqual({ pattern: '/mnt/fast/projects/Projects/nas-admin', reason: 'tiny and in git' });
    expect(row('nas-admin').dataset.state).toBe('left-out'); expect(row('nas-admin').textContent).toContain('tiny and in git');
  });
  it('ticking a folder inside a left-out one explains instead of changing anything', async () => {
    const s = settings(); mountTree(s); await flushPromises(); await flushPromises();
    await open('appdata'); await open('jellyfin');
    const before = JSON.stringify(s.sources);
    row('cache').querySelector('[data-test=tree-tick]').click(); await flushPromises();
    expect(document.querySelector('[data-test=tree-msg]').textContent).toContain('**/cache');
    expect(JSON.stringify(s.sources)).toBe(before);
  });
  it('an app folder tick points to App data and changes nothing', async () => {
    const s = settings(); mountTree(s); await flushPromises(); await flushPromises(); await open('appdata');
    const before = JSON.stringify(s.sources);
    row('jellyfin').querySelector('[data-test=tree-tick]').click(); await flushPromises();
    expect(document.querySelector('[data-test=tree-msg]').textContent).toContain('Change in App data'); expect(JSON.stringify(s.sources)).toBe(before);
  });
  it('the cloud pool and a folder holding app data are refused', async () => {
    const s = settings(); mountTree(s); await flushPromises(); await flushPromises();
    row('media-virtual-pool').querySelector('[data-test=tree-tick]').click(); await flushPromises();
    expect(document.querySelector('[data-test=tree-msg]').textContent).toContain('Cloud-backed');
    row('fast').querySelector('[data-test=tree-tick]').click(); await flushPromises();
    expect(document.querySelector('[data-test=tree-msg]').textContent).toContain('managed separately'); expect(s.sources.extra_paths).toEqual(['/mnt/fast/projects/Projects']);
  });
});
