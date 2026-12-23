import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import ObjectPage from '../src/ObjectPage.vue';
import Plugin from '../src/Plugin.vue';
import RiskSheet from '../src/panels/RiskSheet.vue';
import { RISKS } from '../src/lib/risks.js';
import { buildStrip } from '../src/lib/strip.js';

const hrs = (h) => new Date(Date.now() - h * 3.6e6).toISOString();
let posts; let status;
const makeStatus = () => ({
  now: new Date().toISOString(), enabled: true, stale_hours: 36, schedule: { backup: '30 3 * * *' },
  features: { local: true, cloud: true, second_flash: true, flash_bundle: true, snapshots: true, rehearsal: true, boot_test: false },
  destinations: [{ id: 'l', name: 'Local copy', role: 'local', type: 'folder' }, { id: 'c', name: 'OneDrive', role: 'offsite', type: 'rclone' }],
  backup: { last_run: hrs(6), destinations: { l: { result: 'ok', finished: hrs(6), last_ok: hrs(6), stats: { snapshots: 14, size_bytes: 13e9 }, check: { result: 'ok', finished: hrs(30), read_percent: 5 } }, c: { result: 'failed', finished: hrs(1), last_ok: hrs(20) } } },
  flash: { boot: { label: 'MOS' }, sync: { result: 'ok', finished: hrs(4) }, compare: { result: 'ok', finished: hrs(2), files: 881 }, bundle: { result: 'ok', finished: hrs(72), bytes: 7e8 } },
  readiness: { disks: { smart: [{ dev: '/dev/sda', model: 'WD Blue', ok: true, temp_c: 38, wear_percent: 2 }], pools: [{ mount: '/mnt/NVME_raid1', data_profile: 'RAID1', devices: 2, present: 2, missing: 0 }] } },
  snapshots: { summary: { policies: [], pools: [{ mount: '/mnt/NVME_raid1', free_percent: 60, device_errors: 0, scrub: { started_epoch: Math.floor(Date.now() / 1000) - 86400 * 3, summary: 'no errors found', mos_schedule: { enabled: true, cron: '0 4 * * 3' } } }] } },
  rebuild: { plan: { at: hrs(2), blank_disks: [], steps: ['Every storage pool MOS knows about is present. Nothing is needed from you.'] } },
  rehearsal: { local: { result: 'ok', finished: hrs(6) }, pool: { result: 'ok', finished: hrs(30) } },
});
beforeEach(() => {
  posts = []; status = makeStatus();
  global.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
  const vv = { width: 1024, height: 768, offsetLeft: 0, offsetTop: 0, scale: 1, addEventListener() {}, removeEventListener() {} }; global.visualViewport = vv; window.visualViewport = vv;
  global.fetch = vi.fn(async (url, opts = {}) => {
    const body = opts.body ? JSON.parse(opts.body) : null;
    if (url.endsWith('/plugins/query')) { const a = body.args; let out; const act = { state: 'ok', message: 'checked', finished: new Date(Date.now() + 60000).toISOString() };
      if (a[0] === '--status') out = { ...status, actions: { check: act, unlock: act } }; else if (a[0] === '--settings') out = { destinations: [], updates: {} }; else return { ok: true, json: async () => ({ success: false, output: 'unknown helper' }) };
      return { ok: true, json: async () => ({ success: true, output: out }) }; }
    posts.push({ url, body }); return { ok: true, json: async () => ({ status: 'started' }) };
  });
});
afterEach(() => { document.body.innerHTML = ''; window.location.hash = ''; });
const vuetify = createVuetify({ components, directives });
const mountIt = (C, props) => mount(C, { props, global: { plugins: [vuetify] }, attachTo: document.body });
const q = (s) => document.querySelector(s); const qa = (s) => [...document.querySelectorAll(s)];
const text = () => document.body.textContent.replace(/\s+/g, ' ');
const click = async (el) => { el.click(); await flushPromises(); };

describe('object pages', () => {
  it('the backups page shows each place with its facts and runs a check', async () => {
    mountIt(ObjectPage, { kind: 'places' }); await flushPromises(); await flushPromises();
    const places = qa('[data-test=place]'); expect(places.length).toBe(2);
    expect(places[0].textContent).toContain('14 restore points kept'); expect(places[0].textContent).toContain('Integrity check passed');
    expect(places[1].textContent).toContain('Note'); expect(places[1].textContent).toContain('did not finish');
    await click(q('[data-test=quick-l]'));
    await vi.waitFor(() => expect(posts.some((p) => p.body && p.body._action && p.body._action.type === 'check' && p.body._action.dest === 'l')).toBe(true), { timeout: 8000 });
    await click(q('[data-test=backup-now]')); expect(posts.some((p) => p.body && p.body.function === 'run_backup')).toBe(true);
  }, 15000);
  it('the disks page shows each pool, the disk health and a way to the rebuild steps', async () => {
    mountIt(ObjectPage, { kind: 'disks' }); await flushPromises(); await flushPromises();
    expect(q('[data-test=pool]').textContent).toContain('NVME_raid1'); expect(q('[data-test=pool]').textContent).toContain('Mirrored and complete'); expect(q('[data-test=pool]').textContent).toContain('2 of 2 disks present');
    expect(q('[data-test=smart]').textContent).toContain('WD Blue'); expect(q('[data-test=to-recovery]')).toBeTruthy();
  });
  it('the disks page lists every disk under its pool with what is wrong', async () => {
    status.readiness.disks.groups = [{ name: 'tank', type: 'btrfs', profile: 'RAID1', missing: 0 }]; status.readiness.disks.pools = [];
    status.readiness.disks.all = [{ dev: '/dev/sdb', model: 'Toshiba', pool: 'tank', level: 'ok' }, { dev: '/dev/sdc', model: 'Toshiba', pool: 'tank', level: 'warn', problem: 'running hot (55 °C)' }];
    mountIt(ObjectPage, { kind: 'disks' }); await flushPromises(); await flushPromises();
    expect(qa('[data-test=disk-row]').length).toBe(2); expect(q('[data-test=pool]').textContent).toContain('running hot'); expect(q('[data-test=pool]').textContent).toContain('Check a disk'); expect(q('[data-test=smart]')).toBeNull();
  });
  it('a missing disk shows as a problem on the disks page', async () => {
    status.readiness.disks.pools[0].present = 1; status.readiness.disks.pools[0].missing = 1;
    mountIt(ObjectPage, { kind: 'disks' }); await flushPromises(); await flushPromises();
    expect(q('[data-test=pool]').textContent).toContain('Problem');
  });
  it('the boot flash page covers the main flash, the spare, the off-site copy and the boot test', async () => {
    mountIt(ObjectPage, { kind: 'flash' }); await flushPromises(); await flushPromises();
    expect(q('[data-test=flash-main]').textContent).toContain('Started from MOS'); expect(q('[data-test=flash-spare]').textContent).toContain('identical (881 files)');
    expect(q('[data-test=flash-copy]').textContent).toContain('encrypted copy was made'); expect(q('[data-test=flash-boot-test]').textContent).toContain('has not run yet');
    await click(q('[data-test=compare-now]')); expect(posts.some((p) => p.body && p.body.function === 'run_flash_compare')).toBe(true);
    await click(q('[data-test=boot-now]')); expect(text()).toContain('Boot the spare flash now?'); expect(posts.some((p) => p.body && p.body.function === 'run_boot_test')).toBe(false);
    await click(q('[data-test=boot-go]')); expect(posts.some((p) => p.body && p.body.function === 'run_boot_test')).toBe(true);
  });
  it('are reached by their own address, and Back returns to Home', async () => {
    window.location.hash = '#/home/flash';
    mountIt(Plugin); await flushPromises(); await flushPromises();
    expect(q('[data-test=object-flash]')).toBeTruthy();
    await click(q('[data-test=object-back]')); expect(window.location.hash).toBe('#/home');
  });
});

describe('risk sheets', () => {
  it('lists the safeguards and how we know they work, and can run a test', async () => {
    const tiles = buildStrip(status); const risk = RISKS.find((r) => r.id === 'boot');
    mountIt(RiskSheet, { risk, tiles, status }); await flushPromises();
    const t = q('[data-test=risk-sheet]').textContent.replace(/\s+/g, ' ');
    expect(t).toContain('The boot flash dies'); expect(t).toContain('You start from the spare flash');
    expect(q('[data-test=risk-tile-spare]').textContent).toContain('Working'); expect(q('[data-test=risk-tile-boot]').textContent).toContain('Not scheduled');
    expect(q('[data-test=risk-test-compare]').textContent).toContain('Passed');
    await click(q('[data-test=risk-run-compare]')); expect(posts.some((p) => p.body && p.body.function === 'run_flash_compare')).toBe(true);
    expect(q('[data-test=risk-run-boot]')).toBeNull();   // the boot test restarts the NAS, so it is started from its own page
  });
  it('Restore opens a risk from the If it breaks column', async () => {
    window.location.hash = '#/restore/recovery'; mountIt(Plugin); await flushPromises(); await flushPromises();
    await click(q('[data-test=risk-disk]')); expect(q('[data-test=risk-sheet]').textContent).toContain('A disk dies');
    await click(q('[data-test=risk-open]')); expect(window.location.hash).toBe('#/home/disks');
  });
  it('every risk names safeguards that exist as tiles', () => {
    const ids = buildStrip(status).map((t) => t.id); RISKS.forEach((r) => r.tiles.forEach((id) => expect(ids, `${r.id}: ${id}`).toContain(id)));
  });
});
