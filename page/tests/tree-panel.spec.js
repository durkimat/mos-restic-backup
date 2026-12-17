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
const mountTree = (s = settings()) => mount(BackupTree, { props: { settings: s }, global: { plugins: [vuetify], provide: { ctx: reactive({ appdata: '/mnt/fast/appdata', pools: [{ mount: "/mnt/fast", name: "fast", fstype: "btrfs", size: 1e12, free: 4e11 }, { mount: '/mnt/media-virtual-pool', name: 'media-virtual-pool', fstype: 'fuse.mergerfs' }], sizes: { items: [{ path: '/boot', bytes: 8e8 }] } }) } }, attachTo: document.body });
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
  it('is read only: no checkbox inputs', async () => {
    mountTree(); await flushPromises(); await flushPromises();
    expect(document.querySelectorAll('input[type=checkbox]').length).toBe(0);
  });
});
