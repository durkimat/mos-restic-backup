import { tests as healthTests } from '../src/lib/health.js';
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import SystemMap from '../src/panels/SystemMap.vue';
import Status from '../src/Status.vue';
import { buildStrip } from '../src/lib/strip.js';

// localStorage stand-in (the test environment may not provide one)
const mem = {}; Object.defineProperty(window, 'localStorage', { configurable: true, value: { getItem: (k) => (k in mem ? mem[k] : null), setItem: (k, v) => { mem[k] = String(v); }, removeItem: (k) => { delete mem[k]; }, clear: () => { Object.keys(mem).forEach((k) => delete mem[k]); } } });
const hrs = (h) => new Date(Date.now() - h * 3.6e6).toISOString();
let status; let posts;
const makeStatus = () => ({
  now: new Date().toISOString(), enabled: true, stale_hours: 36, schedule: { backup: '30 3 * * *' },
  features: { local: true, cloud: true, second_flash: true, flash_bundle: true, snapshots: true, rehearsal: true, boot_test: false, cpu: true, media: true, media_mode: 'keep_both' },
  media: { mode: 'keep_both', health: { mount: { ok: true }, cloud: { ok: true }, pool: { ok: true }, staging: { ok: true, free_percent: 60 } }, sync: { result: 'ok', finished: hrs(5), files: 0 }, check: { result: 'ok', finished: hrs(20), dirs: { movies: { local_bytes: 1e12, cloud_bytes: 1e12 } } } },
  destinations: [{ id: 'l', name: 'Local copy', role: 'local', type: 'folder', path: '/mnt/HDD_raid1/backups/restic-local' }, { id: 'c', name: 'OneDrive', role: 'offsite', type: 'rclone' }],
  backup: { last_run: hrs(6), destinations: { l: { result: 'ok', finished: hrs(6), last_ok: hrs(6), stats: { size_bytes: 17e9, snapshots: 5 } }, c: { result: 'ok', finished: hrs(5), last_ok: hrs(5) } } },
  flash: { boot: { label: 'MOS' }, sync: { result: 'ok', finished: hrs(4) }, bundle: { result: 'ok', finished: hrs(72) }, compare: { result: 'ok', finished: hrs(2) } },
  readiness: { disks: { smart: [], pools: [{ mount: '/mnt/NVME_raid1', data_profile: 'RAID1', devices: 2, present: 2, missing: 0 }, { mount: '/mnt/HDD_raid1', data_profile: 'RAID1', devices: 2, present: 2, missing: 0 }] } },
  snapshots: { summary: { policies: [{ id: 'p', path: '/mnt/NVME_raid1/appdata/jellyfin', enabled: true }], pools: [] } },
});
const apps = [{ name: 'holyarrs', update: { available: false }, attention: false }, { name: 'gluetun', update: { available: true }, attention: false }, { name: 'oldapp', update: { available: false }, attention: true }];
beforeEach(() => {
  status = makeStatus(); posts = [];
  global.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
  const vv = { width: 1024, height: 768, offsetLeft: 0, offsetTop: 0, scale: 1, addEventListener() {}, removeEventListener() {} }; global.visualViewport = vv; window.visualViewport = vv;
  global.fetch = vi.fn(async (url, opts = {}) => { const body = opts.body ? JSON.parse(opts.body) : null;
    if (url.endsWith('/plugins/query')) { const a = body.args; let out; if (a[0] === '--status') out = { ...status, actions: {} }; else if (a[0] === '--settings') out = { destinations: [], updates: { enabled: true } }; else if (a[0] === '--updates') out = { containers: [], history: [] }; else return { ok: true, json: async () => ({ success: false, output: 'x' }) }; return { ok: true, json: async () => ({ success: true, output: out }) }; }
    posts.push({ url, body }); return { ok: true, json: async () => ({ status: 'started' }) }; });
});
afterEach(() => { document.body.innerHTML = ''; try { window.localStorage.clear(); } catch (e) { /* ignore */ } });
const vuetify = createVuetify({ components, directives });
const mountIt = (C, props) => mount(C, { props, global: { plugins: [vuetify] }, attachTo: document.body });
const q = (s) => document.querySelector(s); const qa = (s) => [...document.querySelectorAll(s)];
const click = async (el) => { el.dispatchEvent(new MouseEvent('click', { bubbles: true })); await flushPromises(); };
const map = (props = {}) => mountIt(SystemMap, { tiles: buildStrip(status), status, apps, ...props });

describe('system map', () => {
  it('draws the NAS, both flashes, the pools as mirrored pairs, the cloud and the apps', async () => {
    map(); await flushPromises();
    expect(q('[data-test=map-svg]')).toBeTruthy(); expect(q('[data-test=map-flash-main]')).toBeTruthy(); expect(q('[data-test=map-flash-spare]')).toBeTruthy();
    expect(q('[data-test=map-pool-NVME_raid1]').textContent).toContain('2/2 disks'); expect(q('[data-test=map-pool-HDD_raid1]')).toBeTruthy();
    expect(q('[data-test=map-offsite]')).toBeTruthy(); expect(q('[data-test=map-flashcopy]')).toBeTruthy(); expect(q('[data-test=map-local]')).toBeTruthy();
    expect(qa('[data-test^=map-app-]').length).toBe(3);
  });
  it('shows where the apps keep their data and where the backup copy lives, with its size', async () => {
    map(); await flushPromises();
    const box = q('[data-test=map-local]'); expect(box.textContent).toContain('Backup copy'); expect(box.textContent).not.toContain('17.0 GB');   // the detail is not written on the drawing
    expect(box.getAttribute('title')).toContain('17.0 GB'); await click(q('[data-test=map-local-info]')); expect(q('[data-test=tile-sheet]').textContent).toContain('5 points');
    expect(q('[data-test=map-svg]').textContent).toContain('Apps\' data');
  });
  it('shows the media library with its state, and the media line carries it', async () => {
    map(); await flushPromises(); expect(q('[data-test=map-media]').textContent).toContain('Media library'); expect(q('[data-test=line-media]').getAttribute('class')).toContain('ok');
    document.body.innerHTML = ''; status.media.sync = { result: 'failed', finished: hrs(1), message: 'no' }; map(); await flushPromises(); expect(q('[data-test=line-media]').getAttribute('class')).toContain('warn');
  });
  it('a media library that is not managed here is greyed out', async () => { status.features.media = false; map(); await flushPromises(); expect(q('[data-test=map-media]')).toBeNull(); expect(q('[data-test=map-media-off]')).toBeTruthy(); });
  it('lines carry the state of what they copy', async () => {
    map(); await flushPromises();
    expect(q('[data-test=line-offsite]').getAttribute('class')).toContain('ok'); expect(q('[data-test=line-flash]').getAttribute('class')).toContain('ok');
  });
  it('a running backup makes the lines move, and a failed copy is a broken red line', async () => {
    status.backup.running = { started: hrs(0.1) }; let w = map(); await flushPromises();
    expect(q('[data-test=line-offsite]').getAttribute('class')).toContain('run'); w.unmount(); document.body.innerHTML = '';
    status = makeStatus(); status.backup.destinations.c = { result: 'ok', finished: hrs(90), last_ok: hrs(90) }; status.backup.destinations.l = { result: 'ok', finished: hrs(90), last_ok: hrs(90) };
    w = map(); await flushPromises(); expect(q('[data-test=line-offsite]').getAttribute('class')).toContain('bad');
  });
  it('no spare flash is drawn as an empty, greyed port; a feature not in use is greyed with no badge', async () => {
    status.features.second_flash = false; map(); await flushPromises();
    expect(q('[data-test=map-flash-spare]')).toBeNull(); expect(q('[data-test=map-flash-spare-off]')).toBeTruthy(); expect(q('[data-test=map-boot-off]').textContent).toContain('not scheduled');
  });
  it('a missing disk is drawn missing, and the pool is red', async () => {
    status.readiness.disks.pools[0].present = 1; status.readiness.disks.pools[0].missing = 1; map(); await flushPromises();
    expect(q('[data-test=map-pool-NVME_raid1]').textContent).toContain('missing'); expect(q('[data-test=map-pool-NVME_raid1] rect.pbad')).toBeTruthy();
  });
  it('a part opens the page where it is set up, its (i) button explains it, and apps open their page', async () => {
    const w = map(); await flushPromises();
    for (const [id, path] of [['map-live', 'settings/sources'], ['map-local', 'settings/places'], ['map-offsite', 'settings/places'], ['map-media', 'media'], ['map-flash-main', 'home/flash'], ['map-flash-spare', 'settings/flash'], ['map-flashcopy', 'settings/flash'], ['line-offsite', 'settings/schedule'], ['map-poolname-HDD_raid1', 'home/disks']]) {
      await click(q(`[data-test=${id}]`)); expect(w.emitted('go').at(-1)[0].path, id).toBe(path);
    }
    expect(q('[data-test=tile-sheet]')).toBeNull();
    await click(q('[data-test=map-flash-spare-info]')); expect(q('[data-test=tile-sheet]').textContent).toContain('Spare boot flash');
    await click(q('[data-test=map-app-gluetun]')); expect(w.emitted('app')[0]).toEqual(['gluetun']);
  });
  // n healthy disks in one pool, plus any given extras
  const fit = (n, extra = [], groups) => { status.readiness.disks.groups = groups || [{ name: 'tank', type: 'btrfs', profile: 'RAID1', missing: 0, free_percent: 40 }];
    status.readiness.disks.pools = []; status.readiness.disks.all = [...Array.from({ length: n }, (_, i) => ({ dev: `/dev/sd${i}`, model: 'Disk', size_bytes: 8e12, pool: 'tank', role: 'data', level: 'ok', temp_c: 35 })), ...extra]; };
  it('draws one tray for every disk, coloured by how that disk is, and a tap explains it', async () => {
    fit(5, [{ dev: '/dev/hot', model: 'Hot', pool: 'tank', level: 'warn', problem: 'running hot (55 °C)' }, { dev: '/dev/dud', model: 'Dud', pool: '', level: 'bad', problem: 'the disk reports itself as FAILED!' }]);
    map(); await flushPromises(); expect(qa('[data-test^=disk-]').length).toBe(7);
    expect(q('[data-test=disk-hot]').classList.contains('warn')).toBe(true); expect(q('[data-test=map-pool-tank]').classList.contains('warn')).toBe(true);
    expect(q('[data-test=map-pool-none]').textContent).toContain('Not in a pool'); expect(q('[data-test=map-pool-none]').classList.contains('bad')).toBe(true);
    await click(q('[data-test=disk-hot]')); expect(q('[data-test=tile-sheet]').textContent).toContain('running hot');
  });
  it('many disks get small slots, and very many are counted with only the troubled ones drawn', async () => {
    fit(14); let w = map(); await flushPromises(); expect(qa('[data-test^=disk-].mini').length).toBe(14); w.unmount(); document.body.innerHTML = '';
    status = makeStatus(); fit(59, [{ dev: '/dev/dud', pool: 'tank', level: 'bad', problem: 'x' }]); map(); await flushPromises();
    expect(qa('[data-test^=disk-]').length).toBe(1); expect(q('[data-test=map-all-tank]').textContent).toContain('59 healthy, 1 failing');
    await click(q('[data-test=map-all-tank]')); expect(qa('[data-test^=disk-]').length).toBe(60);
  });
  const withHealth = (extra = {}) => { status.health = { checked: hrs(0.2), cpu_c: 53, net: { iface: 'eth0', up: true, speed_mbps: 1000, errors: 0 }, ups: { present: false }, cloud: [{ remote: 'od', state: 'ok', total: 1e12, free: 4e11, used_percent: 60 }, { remote: 'union', state: 'ok', total: 1e12, free: 2e10, used_percent: 98 }], ...extra };
    status.destinations = [...(status.destinations || []).filter((d) => d.role !== 'offsite'), { id: 'c', role: 'offsite', type: 'rclone', remote: 'od', name: 'Off-site copy' }]; status.features.media_remote = 'union:'; };
  it('says whether each copy has been read back, and how many apps a test restore has proved', async () => {
    status.rehearsal = { apps: { result: 'ok', finished: hrs(3), total: 11, proven: Array(10).fill('a'), failed: [] } }; map(); await flushPromises();
    expect(q('[data-test=map-local-proof]').textContent).toMatch(/restore test/i); expect(q('[data-test=map-testrestores]').textContent).toContain('10 of 11 apps'); expect(q('[data-test=map-undo]').textContent).toContain('Undo points');
  });
  it('shows the cloud space left under each cloud box, red when nearly full, and the rest of the machine', async () => {
    withHealth(); const w = map(); await flushPromises();
    expect(q('[data-test=map-space]').textContent).toContain('60% used'); expect(q('[data-test=map-media-space]').classList.contains('x-bad')).toBe(true);
    expect(q('[data-test=map-vital-heat]').textContent).toContain('53 °C'); expect(q('[data-test=map-vital-network]').textContent).toContain('1 Gb/s'); expect(q('[data-test=map-vital-ups]').textContent).toContain('No UPS');
    await click(q('[data-test=map-vital-network]')); expect(q('[data-test=tile-sheet]').textContent).toContain('eth0'); expect(w.emitted('go')).toBeUndefined();
  });
  it('a UPS on battery and a slow link stand out', async () => {
    withHealth({ ups: { present: true, name: 'u', status: 'OB', charge: 60, runtime_s: 600 }, net: { iface: 'eth0', up: true, speed_mbps: 100, errors: 0 } }); map(); await flushPromises();
    expect(q('[data-test=map-vital-ups]').classList.contains('v-warn')).toBe(true); expect(q('[data-test=map-vital-ups]').textContent).toContain('On battery'); expect(q('[data-test=map-vital-network]').classList.contains('v-warn')).toBe(true);
  });
  it('a pool past the levels set in MOS is amber, then red, and an overdue or failed scrub shows', async () => {
    fit(2, [], [{ name: 'tank', type: 'btrfs', profile: 'RAID1', missing: 0, free_percent: 25, warn_percent: 70, alert_percent: 90 }]); let w = map(); await flushPromises();
    expect(q('[data-test=map-pool-tank]').classList.contains('warn')).toBe(true); expect(q('[data-test=map-pool-tank]').textContent).toContain('filling up, 25% free'); w.unmount(); document.body.innerHTML = '';
    status.readiness.disks.groups[0].free_percent = 5; status.snapshots.summary.pools = [{ mount: '/mnt/tank', device_errors: 0, scrub: { started_epoch: Math.floor(Date.parse(status.now) / 1000) - 3600, summary: 'found errors: 2' } }];
    map(); await flushPromises(); expect(q('[data-test=map-pool-tank]').classList.contains('bad')).toBe(true); expect(q('[data-test=map-pool-tank]').textContent).toContain('nearly full'); expect(q('[data-test=map-pool-tank]').textContent).toContain('scrub found errors');
  });
  it('shows update and attention marks on apps', async () => {
    map(); await flushPromises();
    expect(q('[data-test=map-app-gluetun]').textContent).toContain('↑'); expect(q('[data-test=map-app-oldapp]').textContent).toContain('!');
  });
  it('has a text list of everything for screen readers and small screens', async () => {
    map(); await flushPromises(); await click(q('[data-test=map-list-btn]'));
    expect(q('[data-test=map-list]').textContent).toContain('Off-site copy: Working'); expect(q('[data-test=map-list]').textContent).toContain('Weekly boot test: not scheduled');
  });
  it('on a phone the same picture is drawn tall, with the same parts, and nothing needs the wide drawing', async () => {
    map({ compact: true }); await flushPromises();
    expect(q('[data-test=map-svg]')).toBeNull(); expect(q('[data-test=map-svg-phone]')).toBeTruthy();
    ['map-flash-main', 'map-flash-spare', 'map-local', 'map-media', 'map-media-cloud', 'map-flashcopy', 'map-offsite', 'map-pool-NVME_raid1', 'map-pool-HDD_raid1', 'line-offsite', 'line-flash', 'line-local', 'line-media'].forEach((id) => expect(q(`[data-test=${id}]`), id).toBeTruthy());
    await click(q('[data-test=map-offsite-info]')); expect(q('[data-test=tile-sheet]').textContent).toContain('Off-site copy');
  });
});

describe('disk check date', () => {
  it('says when the pool checked longest ago was checked, never "never" for one that has been', () => {
    const now = Date.parse('2026-12-23T12:00:00Z'); const pool = (h) => ({ scrub: { started_epoch: now / 1000 - h * 3600, summary: 'no errors found' } });
    const t = healthTests({ now: new Date(now).toISOString(), features: { snapshots: true }, snapshots: { summary: { pools: [pool(8), pool(30)] } } }).find((x) => x.id === 'disks');
    expect(t.state).toBe('passed'); expect(t.finished).toBe(new Date(now - 30 * 3.6e6).toISOString());
  });
});
describe('Home view', () => {
  it('shows what is protected as a list, tiles or a picture, and remembers the choice', async () => {
    mountIt(Status); await flushPromises(); await flushPromises();
    expect(q('[data-test=protected]')).toBeTruthy(); expect(q('[data-test=system-map]')).toBeNull(); expect(q('[data-test=strip]')).toBeNull();
    expect(q('[data-test=row-local]').textContent).toContain('Local copy');
    await click(q('[data-test=view-map]')); await flushPromises();
    expect(q('[data-test=system-map]')).toBeTruthy(); expect(q('[data-test=strip]')).toBeNull(); expect(window.localStorage.getItem('mrb.homeView')).toBe('map');
    document.body.innerHTML = ''; mountIt(Status); await flushPromises(); await flushPromises();
    expect(q('[data-test=system-map]')).toBeTruthy();
    await click(q('[data-test=view-tiles]')); expect(q('[data-test=strip]')).toBeTruthy(); expect(q('[data-test=system-map]')).toBeNull(); expect(q('[data-test=protected]')).toBeNull();
    document.body.innerHTML = ''; mountIt(Status); await flushPromises(); await flushPromises(); expect(q('[data-test=strip]')).toBeTruthy();
    await click(q('[data-test=view-list]')); expect(q('[data-test=protected]')).toBeTruthy(); expect(window.localStorage.getItem('mrb.homeView')).toBe('list');
  });
  it('draws the tall picture on a phone', async () => {
    const was = window.innerWidth; window.innerWidth = 360; window.dispatchEvent(new Event('resize')); window.localStorage.setItem('mrb.homeView', 'map');
    mountIt(Status); await flushPromises(); await flushPromises();
    expect(q('[data-test=map-svg-phone]')).toBeTruthy(); window.innerWidth = was; window.dispatchEvent(new Event('resize'));
  });
});
