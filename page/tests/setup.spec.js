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
const openAll = async () => { for (const t of document.querySelectorAll('.v-expansion-panel-title')) { if (t.getAttribute('aria-expanded') !== 'true') { t.click(); await flushPromises(); } } await flushPromises(); };
const vuetify = createVuetify({ components, directives });
const mountIt = (C) => mount(C, { global: { plugins: [vuetify] }, attachTo: document.body });
const noWarn = () => { const w = vi.spyOn(console, 'warn').mockImplementation(() => {}); const e = vi.spyOn(console, 'error').mockImplementation(() => {}); return () => { const calls = [...w.mock.calls, ...e.mock.calls].map((c) => String(c[0]).slice(0, 200)); w.mockRestore(); e.mockRestore(); return calls; }; };

describe('Setup page', () => {
  it('renders every section with real data and no Vue warnings', async () => {
    const done = noWarn();
    const w = mountIt(Setup); await flushPromises(); await flushPromises(); await openAll();
    const text = document.body.textContent;
    for (const frag of ['1. Where backups are kept', '2. Encryption password', '3. What to back up', '4. When', '5. Boot flash protection', 'Advanced', 'Save and apply']) expect(text).toContain(frag);
    expect(text).toContain('A password is set');
    expect(text).toContain('Local copy'); expect(text).toContain('Off-site copy');
    expect(text).toMatch(/About [\d.]+ (GB|MB)/);
    for (const frag of ['Boot flash and MOS settings', 'App data', 'Left out on purpose', 'Folders your apps use that are not backed up', 'Second boot flash', 'Restore test', 'Backup program (restic)', 'How often']) expect(text, frag).toContain(frag);
    const problems = done(); expect(problems, problems.join('\n')).toEqual([]);
    w.unmount();
  });
  it('each numbered button opens the section with that number', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises();
    const chips = [...document.querySelectorAll('[data-test=steps] .v-chip')];
    const groups = ['grp-places', 'grp-password', 'grp-sources', 'grp-schedule', 'grp-flash'];
    for (let i = 0; i < chips.length; i += 1) {
      w.vm.$.setupState.open = []; await flushPromises();
      chips[i].click(); await flushPromises();
      const opened = [...document.querySelectorAll('.v-expansion-panel--active')].map((p) => p.getAttribute('data-test'));
      expect(opened).toEqual([groups[i]]);
    }
    w.unmount();
  });
  it('a password check that fails is not reported as "no password", and can be retried', async () => {
    const real = global.fetch; let broken = true;
    global.fetch = vi.fn(async (url, opts = {}) => {
      const body = opts.body ? JSON.parse(opts.body) : null;
      if (broken && body && body.args && body.args[0] === '--password-status') throw new Error('timed out');
      return real(url, opts);
    });
    const w = mountIt(Setup); await flushPromises(); await flushPromises(); await openAll();
    expect(document.body.textContent).not.toContain('No password is set');
    expect(document.querySelector('[data-test=password-unknown]').textContent).toContain('timed out');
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
    const w = mountIt(Setup); await flushPromises(); await flushPromises(); await openAll();
    expect(document.querySelector('[data-test=grp-apps]').textContent).toContain('Apps and updates');
    expect(document.querySelector('[data-test=updates-panel]')).toBeTruthy();
    w.vm.$.setupState.s.updates.enabled = true; w.vm.$.setupState.s.updates.default_mode = 'auto'; await flushPromises();
    [...document.querySelectorAll('button')].find((b) => b.textContent.includes('Save and apply')).click(); await flushPromises(); await flushPromises();
    const save = posts.find((p) => p.url.includes('/plugins/settings/mos-restic-backup'));
    expect(save.body.updates.enabled).toBe(true); expect(save.body.updates.default_mode).toBe('auto'); expect(save.body.updates.auto_rollback).toBe(true);
    w.unmount();
  });
  it('hidden safeguards are listed in Settings and can be shown again', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises(); await openAll();
    expect(document.querySelector('[data-test=hidden-panel]').textContent).toContain('Nothing is hidden');
    w.vm.$.setupState.s.ui.hidden_safeguards.push('boot'); await flushPromises();
    expect(document.querySelector('[data-test=hidden-row]').textContent).toContain('Weekly boot test');
    document.querySelector('[data-test=show-boot]').click(); await flushPromises();
    expect(w.vm.$.setupState.s.ui.hidden_safeguards).toEqual([]);
    w.unmount();
  });
  it('practice restores and the recovery guide have their own group, apart from the boot flash', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises(); await openAll();
    expect(document.querySelector('[data-test=tests-panel]').textContent).toContain('Nightly practice restore');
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
