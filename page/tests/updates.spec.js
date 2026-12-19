import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import { readFileSync } from 'node:fs';
import Updates from '../src/Updates.vue';
import Plugin from '../src/Plugin.vue';

const sample = (n) => JSON.parse(readFileSync(`tests/fixtures-sample/${n}.json`, 'utf8'));
const hrs = (h) => new Date(Date.now() - h * 3.6e6).toISOString();
let posts; let upd; let actionResult; let stepText; let statusExtra; let settingsOut;
const makeUpd = () => ({
  checked: hrs(1),
  containers: [
    { name: 'holyarrs', image: 'holyarrs/holyarrs:latest', state: 'running', status: 'current', version: '1.4.7', created: hrs(24), source: 'https://github.com/HolyArrs/HolyArrs', folders: ['/mnt/fast/appdata/holyarrs'], can_update: true, blocked_because: '', dependants: [], method: 'compose', reason: '' },
    { name: 'gluetun', image: 'qmcgaw/gluetun:latest', state: 'running', status: 'available', version: 'latest', created: hrs(300), source: 'https://github.com/qdm12/gluetun', folders: ['/mnt/fast/appdata/gluetun'], can_update: true, blocked_because: '', dependants: ['qbittorrent', 'prowlarr'], method: 'compose', reason: '' },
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
      const acts = {}; ['update_check', 'update_run', 'update_rollback'].forEach((k) => { acts[k] = actionResult; });
      if (a[0] === '--status') out = { now: new Date().toISOString(), actions: acts, updates: { run: { step: stepText }, ...(statusExtra.updates || {}) }, alerts: statusExtra.alerts || {}, features: {}, destinations: [], backup: {} };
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
const mountIt = (C) => mount(C, { global: { plugins: [vuetify] }, attachTo: document.body });
const text = () => document.body.textContent.replace(/\s+/g, ' ');
const q = (sel) => document.querySelector(sel);
const qa = (sel) => [...document.querySelectorAll(sel)];
const card = (name) => qa('[data-test=container]').find((c) => c.querySelector('strong').textContent === name);
const click = async (el) => { el.click(); await flushPromises(); };
const actions = () => posts.map((p) => p.body && p.body._action).filter(Boolean);

describe('Updates tab', () => {
  it('lists containers with updates first, and says what each state means', async () => {
    mountIt(Updates); await flushPromises();
    const names = qa('[data-test=container] strong').map((e) => e.textContent);
    expect(names.slice(0, 2)).toEqual(['gluetun', 'oldapp']); expect(names.at(-1)).toBe('tool');
    expect(q('[data-test=chip-gluetun]').textContent).toContain('Update available');
    expect(q('[data-test=chip-holyarrs]').textContent).toContain('Up to date');
    expect(q('[data-test=chip-tool]').textContent).toContain('Built here');
    expect(q('[data-test=checked]').textContent).toContain('2 updates');
  });
  it('shows what an update will touch, and why one is blocked', async () => {
    mountIt(Updates); await flushPromises();
    expect(card('gluetun').textContent).toContain('gluetun is snapshotted first'.replace('gluetun is', 'Its data (gluetun) is'));
    expect(card('gluetun').textContent).toContain('qbittorrent, prowlarr');
    expect(card('gluetun').querySelector('a').getAttribute('href')).toBe('https://github.com/qdm12/gluetun/releases');
    expect(card('oldapp').querySelector('[data-test=blocked]').textContent).toContain('not a snapshot subvolume');
    expect(card('oldapp').querySelector('[data-test=update]')).toBeNull();
    expect(card('holyarrs').querySelector('[data-test=update]')).toBeNull();      // nothing to update
    expect(card('tool').querySelector('[data-test=update]')).toBeNull();          // a local build has nothing to compare with
  });
  it('asks for confirmation, then sends the update action and shows the result', async () => {
    mountIt(Updates); await flushPromises();
    await click(card('gluetun').querySelector('[data-test=update]'));
    expect(text()).toContain('Update gluetun?'); expect(text()).toContain('gluetun and qbittorrent, prowlarr are stopped');
    expect(actions()).toEqual([]);                                                // nothing yet
    await click(q('[data-test=update-go]'));
    await vi.waitFor(() => expect(q('[data-test=update-result]')).toBeTruthy(), { timeout: 8000 });
    expect(actions()).toEqual([{ type: 'update_run', container: 'gluetun' }]);
    expect(q('[data-test=update-result]').textContent).toContain('updated to 9.9');
  }, 15000);
  it('shows the failure reason when an update fails', async () => {
    actionResult = { state: 'failed', message: 'the new version did not become healthy within 180s. The previous version and a snapshot of its data are kept: use Roll back.', finished: new Date(Date.now() + 60000).toISOString() };
    mountIt(Updates); await flushPromises();
    await click(card('gluetun').querySelector('[data-test=update]')); await click(q('[data-test=update-go]'));
    await vi.waitFor(() => expect(q('[data-test=update-result]')).toBeTruthy(), { timeout: 8000 });
    expect(q('[data-test=update-result]').textContent).toContain('Roll back');
  }, 15000);
  it('offers Roll back only where there is an update to undo, and needs ROLLBACK for the data', async () => {
    upd.history.unshift({ id: 'gluetun-1', container: 'gluetun', image: 'qmcgaw/gluetun:latest', version_from: '3.39', version_to: '3.40', state: 'ok', finished: hrs(2), snapshots: [{ root: '/x', snapshot: '/y' }] });
    mountIt(Updates); await flushPromises();
    expect(card('gluetun').querySelector('[data-test=rollback]')).toBeTruthy();
    expect(card('holyarrs').querySelector('[data-test=rollback]')).toBeNull();
    expect(card('gluetun').querySelector('[data-test=last-update]').textContent).toContain('3.39 → 3.40');
    await click(card('gluetun').querySelector('[data-test=rollback]'));
    expect(text()).toContain('Roll gluetun back?'); expect(text()).toContain('Anything the app saved since the update is undone');
    expect(q('[data-test=rollback-go]').disabled).toBe(true);
    const inp = q('[data-test=rb-confirm] input'); inp.value = 'ROLLBACK'; inp.dispatchEvent(new Event('input')); await flushPromises();
    expect(q('[data-test=rollback-go]').disabled).toBe(false);
    await click(q('[data-test=rollback-go]'));
    await vi.waitFor(() => expect(q('[data-test=rollback-result]')).toBeTruthy(), { timeout: 8000 });
    expect(actions()).toEqual([{ type: 'update_rollback', container: 'gluetun', mode: 'both', confirm: 'ROLLBACK' }]);
  }, 15000);
  it('image-only rollback needs no confirmation word', async () => {
    upd.history.unshift({ id: 'gluetun-1', container: 'gluetun', image: 'x', version_from: '3.39', version_to: '3.40', state: 'ok', finished: hrs(2), snapshots: [] });
    mountIt(Updates); await flushPromises();
    await click(card('gluetun').querySelector('[data-test=rollback]'));
    await click(q('[data-test=rb-image] input'));
    expect(q('[data-test=rb-confirm]')).toBeNull(); expect(q('[data-test=rollback-go]').disabled).toBe(false);
  });
  it('the Check button runs the check and reloads the list', async () => {
    mountIt(Updates); await flushPromises();
    await click(q('[data-test=check]'));
    await vi.waitFor(() => expect(actions()).toEqual([{ type: 'update_check' }]), { timeout: 8000 });
  }, 15000);
  it('each finished update can show its log of steps', async () => {
    mountIt(Updates); await flushPromises();
    expect(q('[data-test=history-log]')).toBeNull();
    const btn = q('[data-test=history-log-toggle]');
    expect(btn).toBeTruthy(); btn.click(); await flushPromises();
    expect(q('[data-test=history-log]').textContent).toContain('10:00:01  downloading the new image');
  });
  it('lists the history in plain words', async () => {
    mountIt(Updates); await flushPromises();
    const rows = qa('[data-test=history-row]').map((r) => r.textContent.replace(/\s+/g, ' '));
    expect(rows[0]).toContain('jellyfin 12.3 → 12.4'); expect(rows[0]).toContain('updated'); expect(rows[1]).toContain('rolled back');
  });
  it('says how each container is recreated, and warns when MOS auto-updates stacks without a snapshot', async () => {
    upd.containers[1].method = 'mos'; upd.mos_auto_update = true;
    mountIt(Updates); await flushPromises();
    expect(card('gluetun').querySelector('[data-test=method]').textContent).toContain('MOS template');
    expect(card('holyarrs').querySelector('[data-test=method]').textContent).toContain('compose file');
    expect(q('[data-test=mos-auto]').textContent).toContain('without taking a snapshot');
  });
  it('shows no MOS warning when MOS auto-update is off', async () => { mountIt(Updates); await flushPromises(); expect(q('[data-test=mos-auto]')).toBeNull(); });
  it('shows the automatic-update options as saved, the schedule in words, and the last scheduled run', async () => {
    statusExtra = { updates: { last_run: { time: hrs(3), updated: ['gluetun'], rolled_back: ['jellyfin'], failed: [], available: ['prowlarr'] } }, alerts: { update_jellyfin: { message: 'jellyfin was updated, did not start properly and was rolled back automatically.' }, backup_x: { message: 'unrelated' } } };
    mountIt(Updates); await flushPromises();
    expect(q('[data-test=opt-enabled] input').checked).toBe(true); expect(q('[data-test=opt-rollback] input').checked).toBe(true);
    expect(text()).toMatch(/Runs [a-z ]*at 06:30/);
    expect(q('[data-test=last-run]').textContent).toContain('updated gluetun; rolled back jellyfin; announced prowlarr');
    expect(qa('[data-test=update-alert]').map((a) => a.textContent.trim())).toEqual(['jellyfin was updated, did not start properly and was rolled back automatically.']);
  });
  it('each app has a mode that follows the saved choice (default: tell me only)', async () => {
    mountIt(Updates); await flushPromises();
    const sp = (await import('vue')).nextTick; await sp();
    expect(card('gluetun').querySelector('[data-test=mode-gluetun]').textContent).toContain('Update automatically');
    expect(card('holyarrs').querySelector('[data-test=mode-holyarrs]').textContent).toContain('Tell me only');
  });
  it('choosing a mode saves it with the rest of the settings untouched', async () => {
    const w = mountIt(Updates); await flushPromises();
    await w.vm.$.setupState.setMode('holyarrs', 'pinned'); await flushPromises();
    const saved = posts.find((p) => p.url.includes('settings/mos-restic-backup'));
    expect(saved.body.updates.containers).toEqual({ gluetun: { mode: 'auto' }, holyarrs: { mode: 'pinned' } });
    expect(saved.body.updates.enabled).toBe(true); expect(saved.body.sources).toBeTruthy();
  });
  it('switching the checking on saves it and the page keeps the schedule', async () => {
    settingsOut.updates.enabled = false;
    const w = mountIt(Updates); await flushPromises();
    expect(text()).toContain('Off. Nothing runs by itself');
    w.vm.$.setupState.opt.enabled = true; await w.vm.$.setupState.saveOpts(); await flushPromises();
    const saved = posts.find((p) => p.url.includes('settings/mos-restic-backup'));
    expect(saved.body.updates.enabled).toBe(true); expect(saved.body.updates.auto_rollback).toBe(true);
  });
  it('is a tab of the plugin', async () => {
    mountIt(Plugin); await flushPromises();
    const tab = qa('.v-tab').find((t) => t.textContent.includes('Updates')); expect(tab).toBeTruthy();
    await click(tab); await flushPromises();
    expect(q('[data-test=check]')).toBeTruthy();
  });
});
