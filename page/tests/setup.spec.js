import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import { readFileSync, existsSync } from 'node:fs';
import Setup from '../src/Setup.vue';
import Plugin from '../src/Plugin.vue';
import Widget from '../src/Widget.vue';

const dir = existsSync('tests/fixtures/settings.json') ? 'tests/fixtures/' : 'tests/fixtures-sample/';
const fx = (n) => JSON.parse(readFileSync(`${dir}${n}.json`, 'utf8'));
const HELPERS = { '--settings': 'settings', '--remotes': 'remotes', '--containers': 'containers', '--disks': 'disks', '--pools': 'pools', '--sizes': 'sizes',
  '--password-status': 'password-status', '--restic-info': 'restic-info', '--appdata': 'appdata', '--ls': 'ls', '--status': 'status' };
let posts;
beforeEach(() => {
  posts = [];
  global.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
  const vv = { width: 1024, height: 768, offsetLeft: 0, offsetTop: 0, scale: 1, addEventListener() {}, removeEventListener() {} };
  global.visualViewport = vv; window.visualViewport = vv;
  global.fetch = vi.fn(async (url, opts = {}) => {
    const body = opts.body ? JSON.parse(opts.body) : null;
    if (url.endsWith('/plugins/query')) {
      const name = HELPERS[body.args[0]];
      return { ok: true, json: async () => ({ success: !!name, output: name ? fx(name) : 'unknown helper' }) };
    }
    posts.push({ url, body });
    return { ok: true, json: async () => ({ status: 'started' }) };
  });
});
afterEach(() => { document.body.innerHTML = ''; });
const go = async (w, id) => { w.vm.$.setupState.open(id); await flushPromises(); await flushPromises(); };
const IDS = ['places', 'password', 'sources', 'schedule', 'apps', 'undo', 'media', 'flash', 'tests', 'advanced', 'nas'];
// every section once, returning what each of them said
const visit = async (w) => { let text = document.body.textContent; for (const id of IDS) { await go(w, id); text += document.body.textContent; } return text; };
const vuetify = createVuetify({ components, directives });
const mountIt = (C, props) => mount(C, { props, global: { plugins: [vuetify] }, attachTo: document.body });
const noWarn = () => { const w = vi.spyOn(console, 'warn').mockImplementation(() => {}); const e = vi.spyOn(console, 'error').mockImplementation(() => {}); return () => { const calls = [...w.mock.calls, ...e.mock.calls].map((c) => String(c[0]).slice(0, 200)); w.mockRestore(); e.mockRestore(); return calls; }; };

describe('Setup page', () => {
  it('renders every section with real data and no Vue warnings', async () => {
    const done = noWarn();
    const w = mountIt(Setup); await flushPromises(); await flushPromises();
    const text = await visit(w);
    for (const frag of ['Where backups are kept', 'Encryption password', 'What to back up', 'Undo points', 'Boot flash', 'Practice restores', 'Notifications and advanced', 'Heat and power']) expect(text).toContain(frag);
    expect(text).toContain('A password is set');
    expect(text).toContain('Local copy'); expect(text).toContain('Off-site copy');
    expect(text).toMatch(/About [\d.]+ (GB|MB)/);
    for (const frag of ['Boot flash and MOS settings', 'App data', 'Left out on purpose', 'Folders your apps use that are not backed up', 'Second boot flash', 'Restore test', 'Backup program (restic)', 'How often']) expect(text, frag).toContain(frag);
    const problems = done(); expect(problems, problems.join('\n')).toEqual([]);
    w.unmount();
  });
  it('each row opens its own section, one at a time, and the times sit with their feature', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises();
    for (const id of IDS) {
      document.querySelector(`[data-test=set-${id}]`).click(); await flushPromises();
      expect([...document.querySelectorAll('[data-test^=grp-]')].map((e) => e.getAttribute('data-test'))).toEqual(['grp-' + id]);
      expect(w.emitted('section').pop()).toEqual([id]);
    }
    await go(w, 'schedule'); expect(document.querySelectorAll('[data-test=grp-schedule] .v-expansion-panel').length).toBeGreaterThan(0);
    w.unmount();
  });
  it('"Finish setting up" leads to what is missing and goes away when nothing is', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises();
    const s = w.vm.$.setupState.s; s.enabled = true; await flushPromises();
    s.enabled = false; await flushPromises();
    expect(document.querySelector('[data-test=finish]').textContent).toContain('switch on the backup schedule');
    document.querySelector('[data-test=finish-go]').click(); await flushPromises();
    expect(document.querySelector('[data-test=grp-schedule]')).toBeTruthy();
    s.enabled = true; await flushPromises();
    expect(document.querySelector('[data-test=finish]')).toBeNull();
    w.unmount();
  });
  it('visiting every section is not a change, even when the settings lack newer keys', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises();
    await visit(w);
    expect(document.querySelector('[data-test=save-bar]')).toBeNull();
    w.unmount();
  });
  it('the undo point switches wait for Save, like the rest of Settings', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises(); await go(w, 'undo');
    const before = posts.length;
    document.querySelector('[data-test=opt-backup] input').click(); await flushPromises();
    expect(posts.length).toBe(before);
    expect(document.querySelector('[data-test=save-bar]')).toBeTruthy();
    expect(w.vm.$.setupState.s.snapshots.backup_source.enabled).toBe(true);
    w.unmount();
  });
  it('a password check that fails is not reported as "no password", and can be retried', async () => {
    const real = global.fetch; let broken = true;
    global.fetch = vi.fn(async (url, opts = {}) => {
      const body = opts.body ? JSON.parse(opts.body) : null;
      if (broken && body && body.args && body.args[0] === '--password-status') throw new Error('timed out');
      return real(url, opts);
    });
    const w = mountIt(Setup); await flushPromises(); await flushPromises(); await go(w, 'password');
    expect(document.body.textContent).not.toContain('No password is set');
    expect(document.querySelector('[data-test=password-unknown]').textContent).toContain('cannot be reached');
    broken = false; document.querySelector('[data-test=password-retry]').click(); await flushPromises(); await flushPromises();
    expect(document.body.textContent).toContain('A password is set');
    w.unmount();
  });
  it('saving sends a version 2 payload with destinations and no old keys, then asks to apply', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises();
    w.vm.$.setupState.s.alerts.stale_hours = 40;            // make a change
    await flushPromises();
    const btn = [...document.querySelectorAll('button')].find((b) => b.textContent.includes('Save and apply'));
    expect(btn.disabled).toBe(false); btn.click(); await flushPromises(); await flushPromises();
    const save = posts.find((p) => p.url.includes('/plugins/settings/mos-restic-backup'));
    expect(save).toBeTruthy(); expect(save.body.version).toBe(2); expect(save.body.destinations.length).toBeGreaterThan(0);
    expect(save.body.local_repo).toBeUndefined(); expect(save.body.cloud_repo).toBeUndefined(); expect(save.body._action).toBeUndefined();
    expect(save.body.alerts.stale_hours).toBe(40);
    expect(posts.some((p) => p.body && p.body.function === 'apply_settings')).toBe(true);
    w.unmount();
  });
  it('the update options live in Settings, under Apps and updates, and save with everything else', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises(); await go(w, 'apps');
    expect(document.querySelector('[data-test=grp-apps]').textContent).toContain('Updates');
    expect(document.querySelector('[data-test=updates-panel]')).toBeTruthy();
    w.vm.$.setupState.s.updates.enabled = true; w.vm.$.setupState.s.updates.default_mode = 'auto'; await flushPromises();
    [...document.querySelectorAll('button')].find((b) => b.textContent.includes('Save and apply')).click(); await flushPromises(); await flushPromises();
    const save = posts.find((p) => p.url.includes('/plugins/settings/mos-restic-backup'));
    expect(save.body.updates.enabled).toBe(true); expect(save.body.updates.default_mode).toBe('auto'); expect(save.body.updates.auto_rollback).toBe(true);
    w.unmount();
  });
  it('hidden safeguards are listed in Settings and can be shown again', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises(); await go(w, 'advanced');
    expect(document.querySelector('[data-test=hidden-panel]').textContent).toContain('Nothing is hidden');
    w.vm.$.setupState.s.ui.hidden_safeguards.push('boot'); await flushPromises();
    expect(document.querySelector('[data-test=hidden-row]').textContent).toContain('Weekly boot test');
    document.querySelector('[data-test=show-boot]').click(); await flushPromises();
    expect(w.vm.$.setupState.s.ui.hidden_safeguards).toEqual([]);
    w.unmount();
  });
  it('practice restores and the recovery guide have their own group, apart from the boot flash', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises(); await go(w, 'tests');
    expect(document.querySelector('[data-test=tests-panel]').textContent).toContain('Nightly practice restore');
    await go(w, 'flash');
    expect(document.querySelector('[data-test=grp-flash]').textContent).not.toContain('Nightly practice restore');
    expect(document.querySelector('[data-test=grp-flash]').textContent).toContain('Weekly boot test');
    w.unmount();
  });
  it('shows an error and disables saving when a required field is empty', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises();
    const s = w.vm.$.setupState.s; s.destinations[0].path = ''; await flushPromises();
    expect(document.body.textContent).toContain('choose the folder');
    const btn = [...document.querySelectorAll('button')].find((b) => b.textContent.includes('Save and apply'));
    expect(btn.disabled).toBe(true);
    w.unmount();
  });
});
describe('Status page and widget', () => {
  it('render without warnings', async () => {
    const done = noWarn();
    const p = mountIt(Plugin); const wd = mountIt(Widget); await flushPromises(); await flushPromises();
    expect(document.body.textContent).toContain('Restic Backup');
    const problems = done(); expect(problems, problems.join('\n')).toEqual([]);
    p.unmount(); wd.unmount();
  });
});
