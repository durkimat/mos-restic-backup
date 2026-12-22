import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import { readFileSync } from 'node:fs';
import Apps from '../src/Apps.vue';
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
      const acts = {}; ['update_check', 'update_run', 'update_rollback', 'rehearse_app'].forEach((k) => { acts[k] = actionResult; });
      if (a[0] === '--status') out = { now: new Date().toISOString(), actions: acts, updates: { run: { container: 'gluetun', step: stepText, pct: 55 }, ...(statusExtra.updates || {}) }, alerts: statusExtra.alerts || {}, features: {}, destinations: [], backup: {}, snapshots: { summary: { policies: [{ id: 'p1', path: '/mnt/fast/appdata/holyarrs', enabled: true, is_subvolume: true, count: 7, newest_epoch: Math.floor(Date.now() / 1000) - 1800, every_hours: 6 }, { id: 'p2', path: '/mnt/fast/media-staging', enabled: true, is_subvolume: true, count: 2, newest_epoch: Math.floor(Date.now() / 1000) - 3600, every_hours: 6 }], pools: [] } }, rehearsal: { apps: { map: { holyarrs: { result: 'ok', finished: hrs(30), message: '6 files restored, copy started and ran steady' }, gluetun: { result: 'skipped', finished: hrs(30), message: 'cannot be rehearsed: it needs VPN rights' } } } } };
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

describe('Apps tab', () => {
  it('lists apps with updates first, one row per app, and says what each state means', async () => {
    mountIt(Apps); await flushPromises();
    const names = qa('[data-test=container] strong').map((e) => e.textContent);
    expect(names.slice(0, 3)).toEqual(['gluetun', 'oldapp', 'solo']); expect(names.at(-1)).toBe('tool');
    expect(new Set(names).size).toBe(names.length);                                  // each app appears once
    expect(q('[data-test=chip-gluetun]').textContent).toContain('Update available');
    expect(q('[data-test=chip-holyarrs]').textContent).toContain('Up to date');
    expect(q('[data-test=chip-tool]').textContent).toContain('Built here');
    expect(q('[data-test=checked]').textContent).toContain('Checked'); expect(q('[data-test=filter-updates]').textContent).toContain('Updates 3');
  });
  it('only apps that can be updated get an Update button on their row', async () => {
    mountIt(Apps); await flushPromises();
    expect(card('gluetun').querySelector('[data-test=update]')).toBeTruthy(); expect(card('solo').querySelector('[data-test=update]')).toBeTruthy();
    expect(card('oldapp').querySelector('[data-test=update]')).toBeNull();      // blocked
    expect(card('holyarrs').querySelector('[data-test=update]')).toBeNull();    // nothing to update
    expect(card('tool').querySelector('[data-test=update]')).toBeNull();        // a local build has nothing to compare with
  });
  it('filters the list to the updates, or to the apps that need a look', async () => {
    mountIt(Apps); await flushPromises();
    await click(q('[data-test=filter-updates]'));
    expect(qa('[data-test=container] strong').map((e) => e.textContent)).toEqual(['gluetun', 'oldapp', 'solo']);
    await click(q('[data-test=filter-look]'));
    expect(qa('[data-test=container] strong').map((e) => e.textContent)).toEqual(['oldapp']);   // an update it cannot do
  });
  it('shows the undo points, backup and practice restore of an app on its one page, and folders with no app', async () => {
    mountIt(Apps, { selected: 'holyarrs' }); await flushPromises();
    expect(page().textContent).toContain('7 undo points kept');
    expect(q('[data-test=app-backup]').textContent).toContain('/mnt/fast/appdata/holyarrs');
    expect(q('[data-test=test-text]').textContent).toContain('Restored into a sandbox');
    expect(q('[data-test=other]').textContent).toContain('1 other folder has undo points');
  });
  it('says plainly when an app cannot be practised or has not been yet', async () => {
    let w = mountIt(Apps, { selected: 'gluetun' }); await flushPromises();
    expect(q('[data-test=test-text]').textContent).toContain('Cannot be practised here'); expect(q('[data-test=test-now]')).toBeNull();
    w.unmount(); document.body.innerHTML = '';
    w = mountIt(Apps, { selected: 'solo' }); await flushPromises();
    expect(q('[data-test=test-text]').textContent).toContain('Not tried yet'); expect(page().textContent).toContain('Not protected by undo points yet');
  });
  it('an app\'s undo points card links to the schedule of its folder, and that opens the folder\'s dialog', async () => {
    const w = mountIt(Apps, { selected: 'holyarrs' }); await flushPromises();
    await click(q('[data-test=change-schedule]'));
    expect(w.emitted('go')[0][0]).toEqual({ tab: 'restore', path: 'restore/undo/p1' });
  });
  it('"Test it now" sends the practice restore for that app', async () => {
    mountIt(Apps, { selected: 'holyarrs' }); await flushPromises();
    await click(q('[data-test=test-now]'));
    await vi.waitFor(() => expect(actions()).toEqual([{ type: 'rehearse_app', container: 'holyarrs' }]), { timeout: 8000 });
  }, 15000);
  it('shows what an update will touch, and why one is blocked', async () => {
    mountIt(Apps, { selected: 'gluetun' }); await flushPromises();
    expect(page().textContent).toContain('Also stopped for a moment: qbittorrent, prowlarr');
    expect(page().querySelector('a').getAttribute('href')).toBe('https://github.com/qdm12/gluetun/releases');
    document.body.innerHTML = '';
    mountIt(Apps, { selected: 'oldapp' }); await flushPromises();
    expect(q('[data-test=blocked]').textContent).toContain('not a snapshot subvolume');
  });
  it('one tap starts an update at once when nothing else has to stop', async () => {
    mountIt(Apps); await flushPromises();
    await click(card('solo').querySelector('[data-test=update]'));
    expect(text()).not.toContain('Update solo?');
    await vi.waitFor(() => expect(q('[data-test=update-result]')).toBeTruthy(), { timeout: 8000 });
    expect(actions()).toEqual([{ type: 'update_run', container: 'solo' }]);
  }, 15000);
  it('asks first only when other apps stop with it, then sends the update and shows the result', async () => {
    mountIt(Apps); await flushPromises();
    await click(card('gluetun').querySelector('[data-test=update]'));
    expect(text()).toContain('Update gluetun?'); expect(text()).toContain('qbittorrent, prowlarr');
    expect(actions()).toEqual([]);
    await click(q('[data-test=update-go]'));
    await vi.waitFor(() => expect(q('[data-test=update-result]')).toBeTruthy(), { timeout: 8000 });
    expect(actions()).toEqual([{ type: 'update_run', container: 'gluetun' }]);
    expect(q('[data-test=update-result]').textContent).toContain('updated to 9.9');
  }, 15000);
  it('Update all asks once, then updates one app at a time and says how it went', async () => {
    mountIt(Apps); await flushPromises();
    expect(q('[data-test=update-all]').textContent).toContain('Update all (2)');
    await click(q('[data-test=update-all]'));
    expect(text()).toContain('Update 2 apps?'); expect(text()).toContain('gluetun, solo'); expect(text()).toContain('also stops qbittorrent, prowlarr'.replace('also stops', 'This also stops'));
    expect(actions()).toEqual([]);
    await click(q('[data-test=update-all-go]'));
    await vi.waitFor(() => expect(q('[data-test=queue-summary]')).toBeTruthy(), { timeout: 12000 });
    expect(actions()).toEqual([{ type: 'update_run', container: 'gluetun' }, { type: 'update_run', container: 'solo' }]);
    expect(q('[data-test=queue-summary]').textContent).toContain('All 2 apps were updated');
  }, 20000);
  it('Update all stops at the first problem and leaves the rest alone', async () => {
    actionResult = { state: 'failed', message: 'the new version did not become healthy.', finished: new Date(Date.now() + 60000).toISOString() };
    mountIt(Apps); await flushPromises();
    await click(q('[data-test=update-all]')); await click(q('[data-test=update-all-go]'));
    await vi.waitFor(() => expect(q('[data-test=queue-summary]')).toBeTruthy(), { timeout: 12000 });
    expect(actions()).toEqual([{ type: 'update_run', container: 'gluetun' }]);
    expect(q('[data-test=queue-summary]').textContent).toContain('Updated 0 of 2. Stopped at gluetun'); expect(q('[data-test=queue-summary]').textContent).toContain('The rest were not touched');
  }, 20000);
  it('there is no Update all when only one app has an update', async () => {
    upd.containers.find((c) => c.name === 'solo').status = 'current'; mountIt(Apps); await flushPromises();
    expect(q('[data-test=update-all]')).toBeNull();
  });
  it('shows the four steps and the step text while an update runs', async () => {
    stepText = 'taking a snapshot of 1 data folder(s)';
    let release; const slow = new Promise((r) => { release = r; });
    const orig = global.fetch;
    global.fetch = vi.fn(async (url, opts = {}) => { const b = opts.body ? JSON.parse(opts.body) : null; if (!url.endsWith('/plugins/query') && b && b._action && b._action.type === 'update_run') { await slow; } return orig(url, opts); });
    mountIt(Apps); await flushPromises();
    await click(card('gluetun').querySelector('[data-test=update]')); await click(q('[data-test=update-go]'));
    await vi.waitFor(() => expect(q('[data-test=stages]')).toBeTruthy());
    expect(q('[data-test=stages]').textContent).toContain('Undo point'); expect(q('[data-test=update-run]').textContent).toContain('Updating gluetun');
    release(); global.fetch = orig;
  }, 15000);
  it('shows the failure reason when an update fails', async () => {
    actionResult = { state: 'failed', message: 'the new version did not become healthy within 180s. The previous version and a snapshot of its data are kept: use Undo the update.', finished: new Date(Date.now() + 60000).toISOString() };
    mountIt(Apps); await flushPromises();
    await click(card('solo').querySelector('[data-test=update]'));
    await vi.waitFor(() => expect(q('[data-test=update-result]')).toBeTruthy(), { timeout: 8000 });
    expect(q('[data-test=update-result]').textContent).toContain('Undo the update');
  }, 15000);
  it('offers "Undo the last update" only where there is one, and needs no typed word', async () => {
    upd.history.unshift({ id: 'gluetun-1', container: 'gluetun', image: 'qmcgaw/gluetun:latest', version_from: '3.39', version_to: '3.40', state: 'ok', finished: hrs(2), snapshots: [{ root: '/x', snapshot: '/y' }] });
    mountIt(Apps, { selected: 'gluetun' }); await flushPromises();
    expect(q('[data-test=last-update]').textContent).toContain('3.39 → 3.40');
    await click(q('[data-test=rollback]'));
    expect(text()).toContain('Undo the last update of gluetun?'); expect(text()).toContain('kept in a hidden folder');
    expect(q('[data-test=rb-confirm]')).toBeNull();
    await click(q('[data-test=rollback-go]'));
    await vi.waitFor(() => expect(q('[data-test=update-result]')).toBeTruthy(), { timeout: 8000 });
    expect(actions()).toEqual([{ type: 'update_rollback', container: 'gluetun', mode: 'both', confirm: 'ROLLBACK' }]);
    document.body.innerHTML = '';
    mountIt(Apps, { selected: 'holyarrs' }); await flushPromises();
    expect(q('[data-test=rollback]')).toBeNull();
  }, 15000);
  it('undoing only the version keeps the data and sends no confirmation word', async () => {
    upd.history.unshift({ id: 'gluetun-1', container: 'gluetun', image: 'x', version_from: '3.39', version_to: '3.40', state: 'ok', finished: hrs(2), snapshots: [] });
    mountIt(Apps, { selected: 'gluetun' }); await flushPromises();
    await click(q('[data-test=rollback]')); await click(q('[data-test=rb-image] input')); await click(q('[data-test=rollback-go]'));
    await vi.waitFor(() => expect(q('[data-test=update-result]')).toBeTruthy(), { timeout: 8000 });
    expect(actions()).toEqual([{ type: 'update_rollback', container: 'gluetun', mode: 'image', confirm: '' }]);
  }, 15000);
  it('the Check button runs the check and reloads the list', async () => {
    mountIt(Apps); await flushPromises();
    await click(q('[data-test=check]'));
    await vi.waitFor(() => expect(actions()).toEqual([{ type: 'update_check' }]), { timeout: 8000 });
  }, 15000);
  it('each finished update can show its log of steps, in plain words', async () => {
    mountIt(Apps, { selected: 'jellyfin' }); await flushPromises();
    expect(q('[data-test=history-log]')).toBeNull();
    q('[data-test=history-log-toggle]').click(); await flushPromises();
    expect(q('[data-test=history-log]').textContent).toContain('10:00:01  downloading the new image');
    expect(q('[data-test=history-row]').textContent.replace(/\s+/g, ' ')).toContain('12.3 → 12.4'); expect(q('[data-test=history-row]').textContent).toContain('updated');
  });
  it('says how each app is recreated, and warns when MOS auto-updates stacks without a snapshot', async () => {
    upd.mos_auto_update = true;
    mountIt(Apps, { selected: 'jellyfin' }); await flushPromises();
    expect(q('[data-test=method]').textContent).toContain('MOS template');
    expect(q('[data-test=mos-auto]').textContent).toContain('without taking an undo point');
  });
  it('shows no MOS warning when MOS auto-update is off', async () => { mountIt(Apps); await flushPromises(); expect(q('[data-test=mos-auto]')).toBeNull(); });
  it('says in plain words whether updates are checked, shows the last scheduled run, and points to Settings', async () => {
    statusExtra = { updates: { last_run: { time: hrs(3), updated: ['gluetun'], rolled_back: ['jellyfin'], failed: [], available: ['prowlarr'] } }, alerts: { update_jellyfin: { message: 'jellyfin was updated, did not start properly and was rolled back automatically.' }, backup_x: { message: 'unrelated' } } };
    mountIt(Apps); await flushPromises();
    expect(q('[data-test=auto-note]').textContent).toContain('Daily update checks: on');
    expect(q('[data-test=auto-note]').textContent).toContain('updated gluetun; undone jellyfin; 3 waiting'); // the count now, as the Updates filter shows it, not the morning's
    expect(qa('[data-test=update-alert]').map((a) => a.textContent.trim())).toEqual(['jellyfin was updated, did not start properly and was rolled back automatically.']);
  });
  it('each app has a mode that follows the saved choice (default: tell me only)', async () => {
    mountIt(Apps, { selected: 'gluetun' }); await flushPromises();
    expect(q('[data-test=mode-gluetun]').textContent).toContain('Update automatically');
    document.body.innerHTML = ''; mountIt(Apps, { selected: 'holyarrs' }); await flushPromises();
    expect(q('[data-test=mode-holyarrs]').textContent).toContain('Tell me only');
  });
  it('choosing a mode saves it with the rest of the settings untouched', async () => {
    const w = mountIt(Apps); await flushPromises();
    await w.vm.u.setMode('holyarrs', 'pinned'); await flushPromises();
    const saved = posts.find((p) => p.url.includes('settings/mos-restic-backup'));
    expect(saved.body.updates.containers).toEqual({ gluetun: { mode: 'auto' }, holyarrs: { mode: 'pinned' } });
    expect(saved.body.updates.enabled).toBe(true); expect(saved.body.sources).toBeTruthy();
  });
  it('is the Apps tab of the plugin, and an app opens at its own address', async () => {
    window.location.hash = '#/apps/holyarrs';
    mountIt(Plugin); await flushPromises(); await flushPromises();
    expect(q('[data-test=app-page]').textContent).toContain('holyarrs');
    document.body.innerHTML = ''; window.location.hash = '';
    mountIt(Plugin); await flushPromises();
    const tab = qa('.v-tab').find((t) => t.textContent.includes('Apps')); expect(tab).toBeTruthy();
    expect(q('[data-test=apps-badge]').textContent).toContain('2');   // gluetun and solo can be updated; oldapp is blocked
    await click(tab); await flushPromises();
    expect(q('[data-test=check]')).toBeTruthy();
    window.location.hash = '';
  });
});
