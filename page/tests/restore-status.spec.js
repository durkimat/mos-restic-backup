import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import { readFileSync } from 'node:fs';
import Plugin from '../src/Plugin.vue';
import Status from '../src/Status.vue';
import Restore from '../src/Restore.vue';
import RecoveryProof from '../src/panels/RecoveryProof.vue';
import ObjectPage from '../src/ObjectPage.vue';
import Widget from '../src/Widget.vue';
import AdvancedPanel from '../src/panels/AdvancedPanel.vue';
import { exportSettings } from '../src/lib/model.js';

// localStorage stand-in (the test environment may not provide one)
const mem = {}; Object.defineProperty(window, 'localStorage', { configurable: true, value: { getItem: (k) => (k in mem ? mem[k] : null), setItem: (k, v) => { mem[k] = String(v); }, removeItem: (k) => { delete mem[k]; }, clear: () => { Object.keys(mem).forEach((k) => delete mem[k]); } } });
const sample = (n) => JSON.parse(readFileSync(`tests/fixtures-sample/${n}.json`, 'utf8'));
const hrs = (h) => new Date(Date.now() - h * 3.6e6).toISOString();
let posts; let status; let actionResult;
const makeStatus = () => ({
  now: new Date().toISOString(), enabled: true, stale_hours: 36, schedule: { backup: '30 3 * * *' },
  features: { local: true, cloud: true, second_flash: true, flash_bundle: true, restore_verify: true },
  destinations: [{ id: 'local-1', name: 'Disk', role: 'local', type: 'folder' }, { id: 'cloud-1', name: 'OneDrive', role: 'offsite', type: 'rclone' }],
  backup: { last_run: hrs(8), destinations: {
    'local-1': { result: 'ok', finished: hrs(8), last_ok: hrs(8), bytes_added: 1.5e8, stats: { snapshots: 14, size_bytes: 13e9 }, check: { result: 'ok', read_percent: 5, finished: hrs(30) } },
    'cloud-1': { result: 'ok', finished: hrs(7), last_ok: hrs(7), stats: { snapshots: 14, size_bytes: 13e9 } } } },
  flash: { boot: { label: 'MOS', running_from_backup: false }, sync: { result: 'ok', finished: hrs(6) }, bundle: { result: 'ok', finished: hrs(30) } },
  restore_verify: { result: 'ok', finished: hrs(100), identical: 20 },
});
beforeEach(() => {
  posts = []; status = makeStatus(); actionResult = { state: 'ok', message: 'all good', finished: new Date(Date.now() + 60000).toISOString() };
  global.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
  const vv = { width: 1024, height: 768, offsetLeft: 0, offsetTop: 0, scale: 1, addEventListener() {}, removeEventListener() {} }; global.visualViewport = vv; window.visualViewport = vv;
  global.fetch = vi.fn(async (url, opts = {}) => {
    const body = opts.body ? JSON.parse(opts.body) : null;
    if (url.endsWith('/plugins/query')) {
      const a = body.args; let out;
      if (a[0] === '--status') out = { ...status, actions: { restore: actionResult, check: actionResult, unlock: actionResult, refresh_stats: actionResult, verify_kit: actionResult } };
      else if (a[0] === '--settings') out = sample('settings');
      else if (a[0] === '--snapshots') out = sample('snapshots');
      else if (a[0] === '--snapshot-ls') out = sample(a[3] === '/' ? 'snapshot-ls-top' : 'snapshot-ls-mnt');
      else if (a[0] === '--test-folder') out = { ok: true, writable: true, free_bytes: 5e12 };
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
const actionPosts = () => posts.filter((p) => p.body && p.body._action).map((p) => p.body._action);

describe('Status page', () => {
  it('offers to set up instead of backing up when nothing is set up', async () => {
    status.destinations = []; status.backup = {};
    mountIt(Status); await flushPromises(); await flushPromises();
    expect(document.querySelector('[data-test=set-up]')).toBeTruthy(); expect(document.querySelector('[data-test=hero]').textContent).not.toContain('Back up now');
  });
  it('shows a healthy hero, one row per place with when it was last backed up, and the next run', async () => {
    mountIt(Status); await flushPromises(); await flushPromises();
    const t = text();
    expect(t).toContain('Everything is protected');
    expect(document.querySelector('[data-test=row-local]').textContent).toContain('Backed up');
    expect(document.querySelector('[data-test=row-offsite]').textContent).toContain('Backed up');
    expect(t).toMatch(/Next backup (today|tomorrow|\w+day) at/);
    expect(document.querySelector('[data-test=could-recover]').textContent).toMatch(/\d+ of \d+ ways back proven/);
  });
  it('one missed off-site copy is a note, a failed local backup is amber, and nothing fresh anywhere is a problem', async () => {
    status.backup.destinations['cloud-1'] = { result: 'failed', finished: hrs(1), last_ok: hrs(20) };
    let w = mountIt(Status); await flushPromises(); await flushPromises();
    expect(text()).toContain('Everything is protected'); expect(document.querySelector('[data-test=hero-note]').textContent).toContain('did not finish');
    w.unmount(); document.body.innerHTML = '';
    status.backup.destinations['local-1'] = { result: 'failed', finished: hrs(1), last_ok: hrs(30) };
    w = mountIt(Status); await flushPromises(); await flushPromises();
    expect(document.querySelector('[data-test=hero-title]').textContent).toContain("Needs attention: Last night's backup failed");
    w.unmount(); document.body.innerHTML = '';
    status.backup.destinations['local-1'] = { result: 'ok', finished: hrs(80), last_ok: hrs(80) }; status.backup.destinations['cloud-1'] = { result: 'ok', finished: hrs(90), last_ok: hrs(90) };
    w = mountIt(Status); await flushPromises(); await flushPromises();
    expect(document.querySelector('[data-test=hero-title]').textContent).toContain('Problem: Nothing has been backed up');
  });
  it('shows a running backup and disables the buttons', async () => {
    status.backup.running = { started: hrs(0.05), mode: 'full' };
    mountIt(Status); await flushPromises(); await flushPromises();
    expect(text()).toContain('Backing up now');
    expect(byText('button', 'Back up now').disabled).toBe(true);
  });
  it('runs a quick check on one destination through the action mailbox', async () => {
    mountIt(ObjectPage, { kind: 'places' }); await flushPromises(); await flushPromises();
    await click(document.querySelector('[data-test=quick-local-1]'));
    await new Promise((r) => setTimeout(r, 1800)); await flushPromises();
    expect(actionPosts()).toContainEqual({ type: 'check', read_percent: 0, dest: 'local-1' });
  });
  it('lists how each kind of failure has been proven under Could you recover', async () => {
    status.rehearsal = { local: { result: 'ok', finished: hrs(5), identical: 800, left_out: 0 } };
    mountIt(RecoveryProof); await flushPromises(); await flushPromises();
    expect(document.querySelector('[data-test=ready-config]').textContent).toContain('800 files');
    expect(document.querySelector('[data-test=ready-pool]').textContent).toContain('Not fully proven yet');
  });
  it('runs each test from the way of failing it proves', async () => {
    mountIt(RecoveryProof); await flushPromises(); await flushPromises();
    const btns = (id) => [...document.querySelectorAll(`[data-test=ready-${id}] [data-test=rehearse-buttons] button`)].map((b) => b.textContent.trim());
    expect(btns('config')).toEqual(['Check settings restore now', 'Run restore test', 'What happens']);
    expect(btns('pool')).toEqual(['Rehearse the next app now', 'Rebuild a test pool now', 'What happens']);
    expect(btns('flash')).toEqual(['Check the spare flash now', 'Boot-test the spare flash now', 'What happens']);
  });
  it('shows what a rebuild would need and checks the password kept outside the NAS', async () => {
    status.rebuild = { plan: { at: new Date().toISOString(), blank_disks: [{ dev: '/dev/sdz' }], steps: ['Create the pool "NVME_raid1" in the MOS web page.', 'Then do nothing.'] } };
    mountIt(RecoveryProof); await flushPromises(); await flushPromises();
    expect(document.querySelector('[data-test=rebuild-steps]').textContent).toContain('Create the pool "NVME_raid1"');
    const input = document.querySelector('[data-test=kit-input] input'); input.value = 'my-typed-password'; input.dispatchEvent(new Event('input')); await flushPromises();
    document.querySelector('[data-test=kit-btn]').click(); await flushPromises(); await new Promise((r) => setTimeout(r, 1800)); await flushPromises();
    const sent = posts.filter((p) => p.body && p.body._action && p.body._action.type === 'verify_kit');
    expect(sent.length).toBe(1); expect(sent[0].body._action.password).toBe('my-typed-password');
    expect(document.querySelector('[data-test=kit-note]').textContent).toContain('all good');
  });
  it('a failed test offers to run again, snooze until the next test, or switch the test off', async () => {
    status.features.rehearsal = true; status.rehearsal = { local: { result: 'failed', finished: hrs(2), message: '2 files differ' } };
    mountIt(Status); await flushPromises(); await flushPromises();
    expect(document.querySelector('[data-test=hero-title]').textContent).toContain('Needs attention');
    document.querySelector('[data-test=retest]').click(); await flushPromises();
    expect(posts.filter((p) => p.body && p.body.function === 'run_rehearsal').length).toBe(1);
    document.querySelector('[data-test=snooze]').click(); await flushPromises(); await flushPromises();
    const saved = posts.filter((p) => p.body && p.body.ui && p.body.ui.snoozed && p.body.ui.snoozed.config === status.rehearsal.local.finished);
    expect(saved.length).toBe(1);
    document.querySelector('[data-test=turn-off]').click(); await flushPromises();
    expect(document.body.textContent).toContain('Stop running this test?');
    document.querySelector('[data-test=turn-off-yes]').click(); await flushPromises(); await flushPromises();
    expect(posts.filter((p) => p.body && p.body.rehearsal && p.body.rehearsal.enabled === false).length).toBe(1);
  });
  it('the tiles view has twelve tiles, the unused one greyed out, and a tap explains it', async () => {
    status.features.cpu = true; status.rehearsal = { local: { result: 'ok', finished: hrs(2) } }; window.localStorage.setItem('mrb.homeView', 'tiles');
    mountIt(Status); await flushPromises(); await flushPromises();
    const tiles = document.querySelectorAll('[data-test=strip] .tile'); expect(tiles.length).toBe(12);
    expect(document.querySelector('[data-test=tile-boot]').className).toContain('off'); expect(document.querySelector('[data-test=tile-boot] .badge')).toBeNull();
    expect(document.querySelector('[data-test=strip-summary]').textContent).toMatch(/of 12 in use/);
    document.querySelector('[data-test=tile-offsite]').click(); await flushPromises();
    expect(document.querySelector('[data-test=tile-sheet]').textContent).toContain('OneDrive'.slice(0, 0) + 'Off-site copy');
    document.querySelector('[data-test=legend-btn]').click(); await flushPromises();
    expect(document.querySelector('[data-test=legend]').textContent).toContain('Greyed out');
  });
  it('"Don\'t show this" on a feature that is not in use hides it, and Settings can show it again', async () => {
    window.localStorage.setItem('mrb.homeView', 'tiles');
    mountIt(Status); await flushPromises(); await flushPromises();
    document.querySelector('[data-test=tile-boot]').click(); await flushPromises();
    document.querySelector('[data-test=tile-hide]').click(); await flushPromises(); await flushPromises();
    const saved = posts.filter((p) => p.body && p.body.ui && p.body.ui.hidden_safeguards && p.body.ui.hidden_safeguards.includes('boot'));
    expect(saved.length).toBe(1);
  });
  it('says what happens for each way of failing, without a second copy of the list', async () => {
    mountIt(RecoveryProof); await flushPromises(); await flushPromises();
    expect(document.querySelector('[data-test=path]')).toBeNull();
    for (const id of ['app', 'disk', 'pool', 'boot', 'config', 'all']) expect(document.querySelector(`[data-test=risk-${id}]`)).toBeTruthy();
  });
  it('asks before booting the spare flash, then runs the test', async () => {
    mountIt(RecoveryProof); await flushPromises(); await flushPromises();
    document.querySelector('[data-test=boot-test-btn]').click(); await flushPromises();
    expect(document.body.textContent).toContain('Boot the spare flash now?');
    expect(posts.filter((p) => p.body && p.body.function === 'run_boot_test').length).toBe(0);
    document.querySelector('[data-test=boot-go]').click(); await flushPromises();
    expect(posts.filter((p) => p.body && p.body.function === 'run_boot_test').length).toBe(1);
  });
  it('the widget shows the same health with one line per destination', async () => {
    mountIt(Widget); await flushPromises(); await flushPromises();
    expect(text()).toContain('Protected'); expect(text()).toContain('Disk'); expect(text()).toContain('OneDrive'); expect(text()).toContain('Next backup');
  });
  it('clicking the widget goes to the plugin page without reloading, and is a real link for a new tab', async () => {
    mountIt(Widget); await flushPromises(); await flushPromises();
    const card = document.querySelector('[data-test=widget]');
    expect(card.getAttribute('href')).toBe('/plugins/mos-restic-backup');
    const pops = []; window.addEventListener('popstate', () => pops.push(location.pathname), { once: true });
    card.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, button: 0 }));
    expect(location.pathname).toBe('/plugins/mos-restic-backup'); expect(pops).toEqual(['/plugins/mos-restic-backup']);
    window.history.pushState({}, '', '/');
    const modified = new MouseEvent('click', { bubbles: true, cancelable: true, button: 0, ctrlKey: true });
    card.dispatchEvent(modified); expect(location.pathname).toBe('/');
  });
});

describe('Restore page', () => {
  const open = async () => { mountIt(Restore); await flushPromises(); await flushPromises(); };
  it('lists restore points, then browses a snapshot and shows the preview target', async () => {
    await open();
    expect(document.querySelectorAll('[data-test="snap"]').length).toBe(2);
    expect(document.querySelector('[data-test="step-what"]')).toBeNull();
    await click(document.querySelectorAll('[data-test="snap"]')[0]); await flushPromises();
    expect(text()).toContain('Choose what to restore'); expect(text()).toContain('boot'); expect(text()).toContain('mnt');
    await click(byText('a', 'mnt')); await flushPromises();
    expect(text()).toContain('notes.txt'); expect(text()).toContain('2 kB');
  });
  it('restores selected items into a staging folder; the preview changes nothing and is sent as a dry run', async () => {
    await open();
    await click(document.querySelectorAll('[data-test="snap"]')[0]); await flushPromises();
    await click(document.querySelectorAll('[data-test="entry"] input[type="checkbox"]')[0]); await flushPromises();
    expect(text()).toContain('1 chosen item');
    await click(byText('button', 'Preview'));
    await new Promise((r) => setTimeout(r, 1800)); await flushPromises();
    const a = actionPosts().find((x) => x.type === 'restore');
    expect(a).toMatchObject({ dest: 'local-1', snapshot: 'aaaa1111', includes: ['/boot'], mode: 'custom', dry_run: true, overwrite: 'never' });
    expect(a.target).toMatch(/^\/mnt\/.+\/restore-\d{8}-\d{4}$/);
    expect(document.querySelector('[data-test="result"]').textContent).toContain('all good');
  });
  it('restoring over the live files needs RESTORE typed, and offers to stop the apps', async () => {
    await open();
    await click(document.querySelectorAll('[data-test="snap"]')[1]); await flushPromises();
    await click(document.querySelector('input[type="radio"][value="original"]')); await flushPromises();
    const go = byText('button', 'Restore');
    expect(text()).toContain('replaces the live files'); expect(text()).toContain('Stop the apps');
    expect(go.disabled).toBe(true);
    const box = document.querySelector('[data-test="confirm"] input'); box.value = 'RESTORE'; box.dispatchEvent(new Event('input')); await flushPromises();
    expect(byText('button', 'Restore').disabled).toBe(false);
    await click(byText('button', 'Restore'));
    await new Promise((r) => setTimeout(r, 1800)); await flushPromises();
    const a = actionPosts().find((x) => x.type === 'restore');
    expect(a).toMatchObject({ mode: 'original', snapshot: 'bbbb2222', confirm: 'RESTORE', stop_apps: true, dry_run: false, includes: [], overwrite: 'always' });
  });
});

describe('Restore page: ticking the stop-apps box', () => {
  it('does not change where the files go (a checkbox inside the radio group used to overwrite the choice)', async () => {
    mountIt(Restore); await flushPromises(); await flushPromises();
    await click(document.querySelectorAll('[data-test="snap"]')[1]); await flushPromises();
    await click(document.querySelector('input[type="radio"][value="original"]')); await flushPromises();
    await click(document.querySelector('[data-test="stop-apps"] input')); await flushPromises();
    const box = document.querySelector('[data-test="confirm"] input'); box.value = 'RESTORE'; box.dispatchEvent(new Event('input')); await flushPromises();
    await click(byText('button', 'Restore')); await new Promise((r) => setTimeout(r, 1800)); await flushPromises();
    expect(actionPosts().find((x) => x.type === 'restore')).toMatchObject({ mode: 'original', stop_apps: false });
  });
});

describe('plugin shell and settings file', () => {
  it('has Home, Apps, Media, Restore and Settings; old restore links still work', async () => {
    mountIt(Plugin); await flushPromises(); await flushPromises();
    const tabs = [...document.querySelectorAll('.v-tab')].map((x) => x.textContent.trim());
    expect(tabs).toEqual(['Home', 'Apps', 'Media', 'Restore', 'Settings']);
    window.location.hash = '#/restore/files'; window.dispatchEvent(new Event('hashchange')); await flushPromises(); await flushPromises();
    expect(text()).toContain('Choose a restore point');
  });
  it('a running job shows as a chip on every page and opens the Running jobs sheet with its step', async () => {
    window.location.hash = '#/restore';
    status.jobs = { 'restore-verify': { name: 'Restore test', started: new Date(Date.now() - 90000).toISOString(), step: 'verifying 5 random files' } };
    mountIt(Plugin); await flushPromises(); await flushPromises();
    const chip = document.querySelector('[data-test=jobs-chip]'); expect(chip.textContent).toContain('1 running');
    await click(chip); await flushPromises();
    const sheet = document.querySelector('[data-test=jobs-sheet]'); expect(sheet.textContent).toContain('Restore test'); expect(sheet.textContent).toContain('verifying 5 random files');
  });
  it('shows a quiet button, not a chip, when nothing is running', async () => {
    window.location.hash = '#/home'; mountIt(Plugin); await flushPromises(); await flushPromises();
    expect(document.querySelector('[data-test=jobs-chip]')).toBeNull(); expect(document.querySelector('[data-test=jobs-btn]')).toBeTruthy();
  });
  it('old tab names still work as links, and undo points moved to Restore', async () => {
    window.location.hash = '#/updates';
    let w = mountIt(Plugin); await flushPromises(); await flushPromises();
    expect(document.querySelector('[data-test=check]')).toBeTruthy();   // the Updates page is now inside Apps
    w.unmount(); document.body.innerHTML = '';
    window.location.hash = '#/snapshots';
    w = mountIt(Plugin); await flushPromises(); await flushPromises();
    expect(text()).toContain('Could not read the undo points');
    w.unmount(); document.body.innerHTML = '';
    window.location.hash = '#/settings';
    w = mountIt(Plugin); await flushPromises(); await flushPromises();
    expect(document.querySelector('[data-test=settings-page]')).toBeTruthy(); expect(text()).toContain('Where backups are kept');
    w.unmount(); document.body.innerHTML = ''; window.location.hash = '';
  });
  it('on a phone the five places are a bar at the bottom, not tabs', async () => {
    const was = window.innerWidth; window.innerWidth = 360; window.dispatchEvent(new Event('resize'));
    const w = mountIt(Plugin); await flushPromises(); await flushPromises();
    const items = [...document.querySelectorAll('[data-test=bottomnav] .bn-item')].map((b) => b.textContent.trim());
    expect(items).toEqual(['Home', 'Apps', 'Media', 'Restore', 'Settings']); expect(document.querySelectorAll('.v-tab').length).toBe(0);
    document.querySelectorAll('[data-test=bottomnav] .bn-item')[3].click(); await flushPromises(); await flushPromises();
    expect(text()).toContain('Some files');
    w.unmount(); document.body.innerHTML = ''; window.innerWidth = was; window.dispatchEvent(new Event('resize')); window.location.hash = '';
  });
  it('exports settings without secrets and loads them back into the form', async () => {
    const s = JSON.parse(JSON.stringify(sample('settings')));
    s.second_flash = { enabled: true, serial: 'SECRETSERIAL' };
    const w = mount(AdvancedPanel, { props: { settings: Object.assign(s, { rclone: { binary: '', config: '' }, alerts: { notify: true, stale_hours: 36 }, sources: { ...s.sources }, wait_for_lock: { file: '', seconds: 0 } }) }, global: { plugins: [vuetify], provide: { ctx: { restic: null, appdata: '' } } }, attachTo: document.body });
    await flushPromises();
    expect(JSON.stringify(exportSettings(s))).not.toContain('SECRETSERIAL');
    const input = w.find('[data-test="file"]').element;
    const file = new File([JSON.stringify(exportSettings(s))], 's.json', { type: 'application/json' });
    Object.defineProperty(input, 'files', { value: [file], configurable: true });
    input.dispatchEvent(new Event('change')); await flushPromises(); await flushPromises();
    expect(w.emitted('import-settings')).toBeTruthy(); expect(w.emitted('import-settings')[0][0].second_flash.serial).toBe('');
    expect(text()).toContain('Loaded.');
  });
});
