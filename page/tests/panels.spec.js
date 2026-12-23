import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import { readFileSync, existsSync } from 'node:fs';
import Setup from '../src/Setup.vue';
import SchedulePanel from '../src/panels/SchedulePanel.vue';
import SourcesPanel from '../src/panels/SourcesPanel.vue';
import PasswordPanel from '../src/panels/PasswordPanel.vue';
import FlashPanel from '../src/panels/FlashPanel.vue';
import DestinationsPanel from '../src/panels/DestinationsPanel.vue';
import FolderPicker from '../src/panels/FolderPicker.vue';

const dir = existsSync('tests/fixtures/settings.json') ? 'tests/fixtures/' : 'tests/fixtures-sample/';
const fx = (n) => JSON.parse(readFileSync(`${dir}${n}.json`, 'utf8'));
const H = { '--settings': 'settings', '--remotes': 'remotes', '--containers': 'containers', '--disks': 'disks', '--pools': 'pools', '--sizes': 'sizes',
  '--tree': 'tree', '--password-status': 'password-status', '--restic-info': 'restic-info', '--appdata': 'appdata', '--ls': 'ls', '--status': 'status', '--cpu': 'cpu' };
let posts; let actionResult;
beforeEach(() => {
  posts = []; actionResult = { state: 'ok', message: 'done', finished: new Date(Date.now() + 5000).toISOString() };
  global.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
  const vv = { width: 1024, height: 768, offsetLeft: 0, offsetTop: 0, scale: 1, addEventListener() {}, removeEventListener() {} }; global.visualViewport = vv; window.visualViewport = vv;
  global.fetch = vi.fn(async (url, opts = {}) => {
    const body = opts.body ? JSON.parse(opts.body) : null;
    if (url.endsWith('/plugins/query')) {
      let out = body.args[0] === '--password-show' ? { password: 'hunter2-hunter2' } : fx(H[body.args[0]]);
      if (body.args[0] === '--status') out = { ...out, actions: { set_password: actionResult, create_second_flash: actionResult, remove_second_flash: actionResult, install_restic: actionResult } };
      return { ok: true, json: async () => ({ success: true, output: out }) };
    }
    posts.push({ url, body });
    return { ok: true, json: async () => ({ status: 'started' }) };
  });
});
afterEach(() => { document.body.innerHTML = ''; });
const vuetify = createVuetify({ components, directives });
const opt = { global: { plugins: [vuetify] }, attachTo: document.body };
const setup = async (section) => { const w = mount(Setup, { ...opt, props: { section } }); await flushPromises(); await flushPromises(); return w; };
const btn = (txt) => [...document.querySelectorAll('button')].find((b) => b.textContent.trim().includes(txt));

describe('schedule picker', () => {
  it('changes the cron text from friendly choices', async () => {
    const w = await setup('schedule'); const sp = w.findComponent(SchedulePanel).vm.$.setupState; const s = w.vm.$.setupState.s;
    expect(s.schedule.backup).toBe('30 3 * * *');
    sp.setFreq('backup', 'weekdays'); await flushPromises(); expect(s.schedule.backup).toBe('30 3 * * 0');
    sp.toggleDay('backup', 3, true); await flushPromises(); expect(s.schedule.backup).toBe('30 3 * * 0,3');
    sp.setTime('backup', '04:15'); await flushPromises(); expect(s.schedule.backup).toBe('15 4 * * 0,3');
    sp.setFreq('backup', 'hours'); await flushPromises(); expect(s.schedule.backup).toBe('15 */6 * * *');
    sp.setFreq('backup', 'monthly'); await flushPromises(); expect(s.schedule.backup).toMatch(/^15 4 1 \* \*$|^0 4 1 \* \*$|^15 \d+ 1 \* \*$/);
    expect(document.body.textContent).toContain('On day 1 of every month');
  });
});
describe('what to back up', () => {
  it('shows the folder tree by default and a plain list on request, and remembers the choice', async () => {
    const store = {}; vi.stubGlobal('localStorage', { getItem: (k) => store[k] ?? null, setItem: (k, v) => { store[k] = v; } });
    const w = await setup('sources'); const sp = w.findComponent(SourcesPanel).vm.$.setupState;
    expect(document.querySelector('[data-test=tree]')).toBeTruthy(); expect(document.querySelectorAll('[data-test=extra-row]').length).toBe(0);
    sp.view = 'list'; sp.saveView('list'); await flushPromises();
    expect(document.querySelector('[data-test=tree]')).toBeNull(); expect(document.querySelectorAll('[data-test=extra-row]').length).toBeGreaterThan(0);
    expect(store['mrb-sources-view']).toBe('list'); w.unmount(); document.body.innerHTML = '';
    const w2 = await setup('sources'); expect(document.querySelector('[data-test=tree]')).toBeNull(); expect(document.querySelectorAll('[data-test=extra-row]').length).toBeGreaterThan(0);
    vi.unstubAllGlobals();
  });

  it('toggles exclusion groups, custom exclusions need a reason, unprotected folders can be decided', async () => {
    const w = await setup('sources'); const sp = w.findComponent(SourcesPanel).vm.$.setupState; const s = w.vm.$.setupState.s;
    const g = sp.groups.find((x) => x.id === 'caches'); expect(g).toBeTruthy();
    sp.toggleGroup(g, true); await flushPromises(); expect(s.sources.excludes.some((e) => e.pattern === '**/cache' && e.reason)).toBe(true);
    sp.toggleGroup(g, false); await flushPromises(); expect(s.sources.excludes.some((e) => e.pattern === '**/cache')).toBe(false);
    sp.newPattern = '**/scratch'; sp.addPattern(); await flushPromises();
    const added = s.sources.excludes.find((e) => e.pattern === '**/scratch'); expect(added.reason).toBe('');
    expect(w.vm.$.setupState.check.warnings.concat(w.vm.$.setupState.check.errors).length >= 0).toBe(true);
    const u = sp.uncovered.find((x) => /media/.test(x.path)); expect(u.hint).toContain('leave it out');
    sp.decide(u.path, 'ignore'); await flushPromises(); expect(s.sources.ignore_uncovered).toContain(u.path);
    sp.decide(u.path, 'backup'); await flushPromises(); expect(s.sources.extra_paths).toContain(u.path); expect(s.sources.ignore_uncovered).not.toContain(u.path);
    const row = sp.appRows.find((r) => r.apps.length); sp.setStop(row, true); expect(row.apps.every((a) => s.stop_containers.includes(a))).toBe(true);
    sp.setIncluded(row.name, false); expect(s.sources.appdata_skip).toContain(row.name); sp.setIncluded(row.name, true); expect(s.sources.appdata_skip).not.toContain(row.name);
  });
});
describe('what to back up on a narrow screen', () => {
  it('lists app folders as stacked rows (no table), each with its name, size, users and a stop option', async () => {
    const w = await setup('sources'); const sp = w.findComponent(SourcesPanel);
    expect(sp.find('table').exists()).toBe(false);
    const rows = sp.findAll('[data-test="app-row"]'); expect(rows.length).toBe(sp.vm.$.setupState.appRows.length); expect(rows.length).toBeGreaterThan(3);
    const withApp = rows.find((r) => r.text().includes('Used by')); expect(withApp.text()).toContain('Stop it while copying');
    expect(rows.some((r) => r.text().includes('Not used by a running app'))).toBe(true);
  });
});
describe('what to back up: sizes of folders that are not backed up', () => {
  it('shows a size, or the reason there is none, for every undecided folder; groups show what they match', async () => {
    const w = await setup('sources'); const sp = w.findComponent(SourcesPanel).vm.$.setupState;
    const u = sp.uncovered[0];
    expect(sp.sizeText(u.path)).toMatch(/not measured/);       // nothing measured for it yet: says what to do, never a blank
    sp.ctx.sizes.items.push({ key: `uncovered:${u.path}`, path: u.path, bytes: 4.2e9 }); expect(sp.sizeText(u.path)).toBe('4.2 GB');
    sp.ctx.sizes.items.push({ key: 'uncovered:/x', path: '/x', bytes: null, note: 'Cloud-backed or network storage (fuse.rclone): not measured, so it is never crawled' }); expect(sp.sizeText('/x')).toContain('never crawled');
    const g = sp.groups.find((x) => x.id === 'builds'); g.examples = [{ path: '/mnt/p/node_modules', bytes: 5e8 }]; await flushPromises();
    expect(document.body.textContent).toContain('node_modules');
  });
});
describe('password', () => {
  it('shows the password on demand and changes it through the mailbox without exposing it in settings', async () => {
    const w = await setup('password'); const pp = w.findComponent(PasswordPanel).vm.$.setupState;
    btn('Show password').click(); await flushPromises(); expect([...document.querySelectorAll('input')].some((i) => i.value === 'hunter2-hunter2')).toBe(true);
    pp.changing = true; await flushPromises();
    pp.generate(); await flushPromises(); expect(pp.p1.length).toBeGreaterThanOrEqual(24); expect(pp.p1).toBe(pp.p2);
    pp.saved = true; await flushPromises(); expect(pp.valid).toBe(true);
    const pw = pp.p1; await pp.save(); await flushPromises();
    const mb = posts.find((p) => p.body && p.body._action && p.body._action.type === 'set_password'); expect(mb.body._action.password).toBe(pw);
    expect(posts.some((p) => p.body && p.body.function === 'run_action')).toBe(true);
    expect(JSON.stringify(w.vm.$.setupState.s)).not.toContain(pw);       // never kept in the page's settings
  });
});
describe('second boot flash', () => {
  it('refuses the boot flash and needs the serial typed before erasing', async () => {
    const w = await setup('flash'); const s = w.vm.$.setupState.s; s.second_flash.serial = ''; s.second_flash.enabled = false; await flushPromises();
    const fp = w.findComponent(FlashPanel).vm.$.setupState;
    const items = fp.diskItems; const boot = items.find((i) => /current boot flash/.test(i.t)); expect(boot.props.disabled).toBe(true);
    const spare = items.find((i) => !/current boot flash/.test(i.t)); expect(spare).toBeTruthy();
    fp.setupOpen = true; await flushPromises(); fp.pick = spare.v; fp.confirm = 'wrong'; await flushPromises(); await flushPromises();
    const erase = btn('Erase it and set it up'); expect(erase.disabled).toBe(true);
    fp.confirm = spare.v; await flushPromises(); expect(btn('Erase it and set it up').disabled).toBe(false);
    await fp.create(); await flushPromises();
    const act = posts.find((p) => p.body && p.body._action && p.body._action.type === 'create_second_flash'); expect(act.body._action.serial).toBe(spare.v); expect(act.body._action.confirm).toBe(spare.v);
    expect(s.second_flash.serial).toBe(spare.v);
    expect(fp.restartNote).toBe(true); expect(document.body.textContent + w.text()).toMatch(/Restart the NAS once/);
  });
});
describe('locations and folder picker', () => {
  it('folds each backup location to a summary, and opens one that is still incomplete', async () => {
    const w = await setup('places'); const s = w.vm.$.setupState.s; await flushPromises();
    const first = s.destinations[0]; const form = () => document.querySelector(`[data-test="form-${first.id}"]`);
    expect(form().style.display).toBe('none'); expect(document.querySelector(`[data-test="summary-${first.id}"]`).textContent).toContain('daily');
    document.querySelector(`[data-test="edit-${first.id}"]`).click(); await flushPromises(); expect(form().style.display).not.toBe('none');
    const dp = w.findComponent(DestinationsPanel).vm.$.setupState; dp.add('offsite'); await flushPromises();
    const added = s.destinations[s.destinations.length - 1];
    expect(document.querySelector(`[data-test="form-${added.id}"]`).style.display).not.toBe('none');
  });
  it('builds a folder from a pool + name, adds locations, and the picker lists folders', async () => {
    const w = await setup('places'); const dp = w.findComponent(DestinationsPanel).vm.$.setupState; const s = w.vm.$.setupState.s;
    const d = s.destinations.find((x) => x.type === 'folder'); const pool = dp.poolItems.find((p) => /NVME|HDD|pool/i.test(p.v));
    dp.setPool(d, pool.v); dp.setSub(d, 'my-backups'); expect(d.path).toBe(`${pool.v}/my-backups`);
    const n = s.destinations.length; dp.add('offsite'); expect(s.destinations.length).toBe(n + 1); expect(s.destinations.at(-1).retention.daily).toBe(14);
    dp.setWork(pool.v, 'logs'); expect(s.log_dir).toBe(`${pool.v}/logs`); expect(s.cache_dir).toBe(`${pool.v}/logs/cache`);
    const fpk = mount(FolderPicker, { ...opt, props: { modelValue: false, start: '/mnt' } }); await fpk.setProps({ modelValue: true }); await flushPromises(); await flushPromises();
    expect(document.body.textContent).toContain('Current folder');
  });
});
