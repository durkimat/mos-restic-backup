import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import { readFileSync } from 'node:fs';
import MediaPage from '../src/MediaPage.vue';
import Plugin from '../src/Plugin.vue';
import Setup from '../src/Setup.vue';

const sample = (n) => JSON.parse(readFileSync(`tests/fixtures-sample/${n}.json`, 'utf8'));
const hrs = (h) => new Date(Date.now() - h * 3.6e6).toISOString();
let posts; let status; let settingsOut; let wrapper;
const makeStatus = () => ({
  now: new Date().toISOString(), enabled: true, stale_hours: 36, schedule: { backup: '30 3 * * *', media_sync: '0 2 * * *' },
  features: { local: true, media: true, media_mode: 'keep_both', rehearsal: false }, destinations: [], backup: {},
  media: { mode: 'keep_both',
    health: { checked: hrs(0.1), mount: { ok: true, path: '/mnt/remotes/onedrive', fstype: 'fuse.rclone' }, rc: { ok: true }, cloud: { ok: true, remote: 'onedrive-union:' }, pool: { ok: true, path: '/mnt/media-virtual-pool', branches: ['/mnt/HDD_raid1/media-staging', '/mnt/remotes/onedrive'], create: 'epff', search: 'ff' }, staging: { ok: true, path: '/mnt/HDD_raid1/media-staging', total_bytes: 8e12, free_bytes: 5e12, free_percent: 64 } },
    sync: { result: 'ok', finished: hrs(7), files: 3 },
    check: { result: 'ok', finished: hrs(30), message: 'Both sides match.', dirs: { movies: { matching: 1549, only_cloud: 0, only_local: 0, local_bytes: 1.1e12, local_files: 1549, cloud_bytes: 1.1e12, cloud_files: 1549 }, TV: { matching: 3816, only_cloud: 0, only_local: 0, local_bytes: 1.3e12, local_files: 3816, cloud_bytes: 1.3e12, cloud_files: 3816 } } },
    extras: [{ name: 'downloads', bytes: 65e9 }],
    setup: { ready: false, steps: [{ id: 'staging', title: 'A local staging folder exists', state: 'todo', detail: '/x is missing: TV.', how: 'Press "Create the folders".' }, { id: 'mover', title: 'One job moves the files', state: 'todo', detail: 'An older media-mover script is still scheduled.', how: 'Press "Switch off the old mover".' }, { id: 'pool', title: 'One combined library (mergerfs)', state: 'ok', detail: 'fine', how: '' }] } },
});
beforeEach(() => {
  posts = []; status = makeStatus(); settingsOut = { ...sample('settings'), media: { enabled: true, mode: 'keep_both', dirs: ['movies', 'TV'] } };
  global.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
  const vv = { width: 1024, height: 768, offsetLeft: 0, offsetTop: 0, scale: 1, addEventListener() {}, removeEventListener() {} }; global.visualViewport = vv; window.visualViewport = vv;
  global.fetch = vi.fn(async (url, opts = {}) => {
    const body = opts.body ? JSON.parse(opts.body) : null;
    if (url.endsWith('/plugins/query')) { const a = body.args; let out; const act = { state: 'ok', message: 'done', finished: new Date(Date.now() + 60000).toISOString() };
      if (a[0] === '--status') out = { ...status, actions: { media_mkdirs: act, media_retire_legacy: act } }; else if (a[0] === '--settings') out = JSON.parse(JSON.stringify(settingsOut)); else if (a[0] === '--updates') out = { containers: [], history: [] };
      else return { ok: true, json: async () => ({ success: false, output: 'x' }) };
      return { ok: true, json: async () => ({ success: true, output: out }) }; }
    posts.push({ url, body }); return { ok: true, json: async () => ({ status: 'started' }) };
  });
});
afterEach(() => { document.body.innerHTML = ''; window.location.hash = ''; });
const vuetify = createVuetify({ components, directives });
const mountIt = (C, props) => { wrapper = mount(C, { props, global: { plugins: [vuetify] }, attachTo: document.body }); return wrapper; };
const q = (s) => document.querySelector(s); const qa = (s) => [...document.querySelectorAll(s)];
const text = () => document.body.textContent.replace(/\s+/g, ' ');
const click = async (el) => { el.dispatchEvent(new MouseEvent('click', { bubbles: true })); await flushPromises(); };
const choose = async (sel, value) => { wrapper.findAllComponents({ name: 'VSelect' }).find((c) => c.attributes('data-test') === sel).vm.$emit('update:modelValue', value); await flushPromises(); await flushPromises(); };
const fn = (name) => posts.filter((p) => p.body && p.body.function === name).length;

const watch = (over = {}) => ({ checked: hrs(0.1), pools: [{ name: 'NVME_raid1', ok: true }, { name: 'HDD_raid1', ok: true }], apps: [{ name: 'jellyfin', running: true, sees: true }, { name: 'holyarrs', running: true, sees: true }], deletes: { count: 0, bytes: 0, limit: 25, examples: [] }, ...over });
const row = (id) => q(`[data-test=watch-${id}]`).textContent.replace(/\s+/g, ' ');

describe('media watch', () => {
  it('shows one row per thing media depends on, all OK when all is well', async () => {
    status.media.watch = watch();
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    ['disks', 'apps', 'cloud', 'deletes'].forEach((id) => expect(row(id), id).toContain('OK'));
    expect(row('disks')).toContain('64% free'); expect(row('apps')).toContain('2 running');
    expect(q('[data-test=watch-copy]')).toBeNull(); expect(q('[data-test=watch-onlycloud]')).toBeNull();   // shown only when there is something to say expect(q('[data-test=delete-warning]')).toBeNull();
  });
  it('calls an unmounted disk or a blind app a problem', async () => {
    status.media.watch = watch({ pools: [{ name: 'HDD_raid1', ok: false }], apps: [{ name: 'jellyfin', running: true, sees: false }, { name: 'holyarrs', running: false, sees: null }] });
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(row('disks')).toContain('Problem'); expect(row('disks')).toContain('HDD_raid1'); expect(row('apps')).toContain('Problem'); expect(row('apps')).toContain('jellyfin');
  });
  it('opens what happened from a tile with a note, and how often', async () => {
    status.media.watch = watch();
    status.media.rescue = { state: 'ok', mode: 'auto', last: { at: hrs(2), seconds: 14 }, history: [{ at: hrs(30), seconds: 29 }, { at: hrs(12), seconds: 13 }, { at: hrs(2), seconds: 14 }] };
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(q('[data-test=watch-apps]').tagName).toBe('DIV');
    expect(q('[data-test=watch-cloud]').tagName).toBe('BUTTON');
    await click(q('[data-test=watch-cloud]'));
    const why = q('[data-test=watch-why]').textContent;
    expect(why).toContain('was back after 14 seconds'); expect(why).toContain('restarts the cloud connection');
    expect(why).toContain('2 times in the last 24 hours and 3 in the last 7 days'); expect(why).toContain('29 seconds');
  });
  it('warns about a big delete and lets the user say it was them', async () => {
    status.media.watch = watch({ deletes: { count: 40, bytes: 9e10, limit: 25, examples: ['movies/A/a.mkv'] } }); status.actions = { media_ack_deletes: { state: 'ok', message: 'the warning is cleared', finished: new Date(Date.now() + 60000).toISOString() } };
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(q('[data-test=delete-warning]').textContent).toContain('40 media files'); expect(q('[data-test=delete-warning]').textContent).toContain('movies/A/a.mkv'); expect(row('deletes')).toContain('Needs attention');
    await click(q('[data-test=delete-ack]'));
    expect(posts.some((p) => p.body && p.body._action && p.body._action.type === 'media_ack_deletes')).toBe(true);
  });
});

describe('media rescue', () => {
  const down = (over = {}) => ({ checked: hrs(0.01), mode: 'auto', state: 'down', dropped: true, held: ['holyarrs'], can_restart: true, last: null, ...over });
  const saved = () => posts.filter((p) => p.url.includes('settings/mos-restic-backup') && p.body && p.body.media).at(-1).body.media;
  it('shows a dropped cloud as needing attention, names the paused apps and can let them run', async () => {
    status.media.watch = watch(); status.media.rescue = down(); status.media.health.mount.ok = false; status.actions = { media_release_apps: { state: 'ok', message: 'the apps are running', finished: new Date(Date.now() + 60000).toISOString() } };
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(row('cloud')).toContain('Needs attention'); expect(row('cloud')).toContain('left out of the pool'); expect(q('[data-test=rescue-held]').textContent).toContain('holyarrs');
    await click(q('[data-test=rescue-release]')); await flushPromises();
    expect(posts.some((p) => p.body && p.body._action && p.body._action.type === 'media_release_apps')).toBe(true);
  });
  it('notes a recovery for a day', async () => {
    status.media.watch = watch(); status.media.rescue = down({ state: 'ok', dropped: false, held: [], last: { at: hrs(3), seconds: 150 } });
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(row('cloud')).toContain('Note'); expect(row('cloud')).toContain('after 3 minutes'); expect(q('[data-test=rescue-held]')).toBeNull();
  });
  it('only tells by default; choosing to fix it offers the apps to pause, players unticked', async () => {
    status.media.watch = watch(); mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(q('[data-test=rescue-mode]').textContent).toContain('Just tell me'); expect(q('[data-test=rescue-apps]')).toBeNull();
    await choose('rescue-mode', 'auto');
    expect(saved().rescue_mode).toBe('auto');
    expect(q('[data-test=hold-jellyfin]').getAttribute('aria-pressed')).toBe('false'); expect(q('[data-test=hold-holyarrs]').getAttribute('aria-pressed')).toBe('true');
    await click(q('[data-test=hold-jellyfin]')); await flushPromises(); await flushPromises();
    expect(saved().rescue_apps).toEqual({ jellyfin: true });   // only what was chosen: apps added later keep the default
    expect(saved().rescue_hold).toBeUndefined();
  });
});

describe('startup', () => {
  const sent = (type) => posts.some((p) => p.body && p.body._action && p.body._action.type === type);
  it('offers to set startup up, showing a script that is already there, which keeps running', async () => {
    status.media.boot = { managed: false, current: 'rclone mount onedrive: /mnt/x' };
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(q('[data-test=boot-who]').textContent).toContain('Not set up yet');
    await click(q('[data-test=boot-install]')); await flushPromises();
    expect(q('[data-test=boot-script]').textContent).toContain('rclone mount onedrive:'); expect(sent('media_boot_install')).toBe(false);
    await click(q('[data-test=boot-go]')); await flushPromises(); await flushPromises();
    expect(sent('media_boot_install')).toBe(true);
  });
  it('with no script there, the dialog shows none', async () => {
    status.media.boot = { managed: false, current: '' };
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    await click(q('[data-test=boot-install]')); await flushPromises();
    expect(q('[data-test=boot-script]')).toBeNull();
  });
  it('once it starts things, shows the last start and a way to remove it', async () => {
    status.media.boot = { managed: true, last: { at: hrs(2), seconds: 9, state: 'ok' } };
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(q('[data-test=boot-last]').textContent).toContain('Ready in 9 seconds');
    expect(q('[data-test=boot-install]')).toBeNull();
    await click(q('[data-test=boot-remove]')); await flushPromises(); await click(q('[data-test=boot-go]')); await flushPromises(); await flushPromises();
    expect(sent('media_boot_remove')).toBe(true);
  });
});

describe('media page', () => {
  it('draws how the library is built: apps, the combined library with its rules, the local copy, the cloud folder and the cloud', async () => {
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(q('[data-test=media-structure]')).toBeNull(); await click(q('[data-test=built-info]'));
    const g = q('[data-test=media-structure]').textContent.replace(/\s+/g, ' ');
    expect(g).toContain('One combined library'); expect(g).toContain('/mnt/media-virtual-pool'); expect(g).toContain('New files go to the local copy first'); expect(g).toContain('Files are read from the local copy first');
    expect(g).toContain('Local copy'); expect(g).toContain('HDD_raid1'); expect(g).toContain('64% free'); expect(g).toContain('2.4 TB'); expect(g).toContain('Cloud folder'); expect(g).toContain('Answering'); expect(g).toContain('onedrive'); expect(g).toContain('Reachable');
    ['struct-pool', 'struct-staging', 'struct-mount', 'struct-cloud', 'struct-mover'].forEach((id) => expect(q(`[data-test=${id}]`), id).toBeTruthy());
  });
  it('says what the mover is doing now, and what it did last', async () => {
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(q('[data-test=mover-title]')).toBeNull(); expect(q('[data-test=fact-files]').textContent).toContain('3'); expect(q('[data-test=fact-sync]').textContent).toContain('7 h ago');
    document.body.innerHTML = '';
    status.media.running = { kind: 'sync', dir: 'movies', step: 'Copying 2 new file(s) in movies to the cloud', step_n: 1, step_of: 3, files: 2, bytes: 5e9, speed: 12e6, total_bytes: 10e9, transferring: [{ name: 'Big Film (2020).mkv', percentage: 40 }] };
    mountIt(MediaPage); await flushPromises(); await flushPromises(); await click(q('[data-test=built-info]'));
    expect(q('[data-test=job-step]').textContent).toContain('movies'); expect(q('[data-test=job-counters]').textContent).toContain('12.0 MB/s'); expect(q('[data-test=job-bar]')).toBeTruthy(); expect(q('[data-test=job-file]').textContent).toContain('Big Film (2020).mkv');
    expect(q('[data-test=struct-mover]').getAttribute('class')).toContain('running'); expect(q('[data-test=media-sync]').disabled).toBe(true);
  });
  it('a failed run shows in red on the picture', async () => {
    status.media.sync = { result: 'failed', finished: hrs(1), message: 'the cloud is not reachable' }; mountIt(MediaPage); await flushPromises(); await flushPromises(); await click(q('[data-test=built-info]'));
    expect(q('[data-test=mover-title]').textContent).toContain('last run failed'); expect(q('[data-test=struct-mover]').getAttribute('class')).toContain('failed');
  });
  it('a cloud mount that is not answering is shown on the picture', async () => {
    status.media.health.mount.ok = false; mountIt(MediaPage); await flushPromises(); await flushPromises(); await click(q('[data-test=built-info]'));
    expect(q('[data-test=struct-mount]').textContent).toContain('Not answering');
  });
  it('lists what lives where, by folder, and what is kept here only', async () => {
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    const rows = qa('[data-test=media-folder]').map((r) => r.textContent.replace(/\s+/g, ' ')); expect(rows[0]).toContain('movies'); expect(rows[0]).toContain('1,549'); expect(q('[data-test=library-size]').textContent).toContain('2.4 TB'); expect(q('[data-test=media-folder] [aria-label=match]')).toBeTruthy();
    expect(q('[data-test=media-extras]').textContent).toContain('downloads'); expect(q('[data-test=media-extras]').textContent).toContain('65.0 GB');
    status.media.check.dirs.movies.only_cloud = 4; document.body.innerHTML = ''; mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(q('[data-test=diff-movies]').textContent).toContain('4 only in the cloud');
  });
  it('the buttons run the sync and the check, and bringing files down asks first', async () => {
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    await click(q('[data-test=media-sync]')); expect(fn('run_media_sync')).toBe(1);
    await click(q('[data-test=media-check]')); expect(fn('run_media_check')).toBe(1);
    await click(q('[data-test=media-more]')); await click(q('[data-test=media-verify]')); expect(fn('run_media_verify')).toBe(1);
    await click(q('[data-test=media-more]')); await click(q('[data-test=media-pull]')); expect(text()).toContain('Bring missing files down?'); expect(fn('run_media_pull')).toBe(0);
    await click(q('[data-test=pull-go]')); expect(fn('run_media_pull')).toBe(1);
  });
  it('in cloud-only mode there is no bring-down button and the sync button says it moves', async () => {
    status.media.mode = 'cloud_only'; status.features.media_mode = 'cloud_only'; mountIt(MediaPage); await flushPromises(); await flushPromises();
    await click(q('[data-test=media-more]')); expect(q('[data-test=media-verify]')).toBeTruthy(); expect(q('[data-test=media-pull]')).toBeNull(); expect(q('[data-test=media-sync]').textContent).toContain('Move to the cloud now');
  });
  it('choosing what the mover does saves it with the other settings untouched', async () => {
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    await choose('mode-select', 'cloud_only');
    const saved = posts.find((p) => p.url.includes('settings/mos-restic-backup') && p.body && p.body.media);
    expect(saved.body.media.mode).toBe('cloud_only'); expect(saved.body.media.enabled).toBe(true); expect(saved.body.media.dirs).toEqual(['movies', 'TV']); expect(saved.body.sources).toBeTruthy();
  });
  it('when it is off, one button switches it on', async () => {
    status.features.media = false; mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(q('[data-test=media-off]')).toBeTruthy(); expect(q('[data-test=mover-card]')).toBeNull();
    await click(q('[data-test=media-enable]')); await flushPromises(); await flushPromises();
    const saved = posts.find((p) => p.url.includes('settings/mos-restic-backup') && p.body && p.body.media); expect(saved.body.media.enabled).toBe(true);
  });
  it('the set-up checklist shows what is missing, with a button where the plugin can fix it safely', async () => {
    mountIt(MediaPage); await flushPromises(); await flushPromises();
    expect(q('[data-test=step-staging]').textContent).toContain('missing'); expect(q('[data-test=step-pool]').classList.contains('done')).toBe(true); expect(q('[data-test=media-setup]').textContent).toContain('Something is missing');
    await click(q('[data-test=do-mkdirs]')); await vi.waitFor(() => expect(posts.some((p) => p.body && p.body._action && p.body._action.type === 'media_mkdirs')).toBe(true), { timeout: 8000 });
    await click(q('[data-test=do-retire]')); await vi.waitFor(() => expect(posts.some((p) => p.body && p.body._action && p.body._action.type === 'media_retire_legacy')).toBe(true), { timeout: 8000 });
  }, 20000);
  it('has its own tab, at its own address, and the old Home address still works', async () => {
    window.location.hash = '#/media'; mountIt(Plugin); await flushPromises(); await flushPromises();
    expect(q('[data-test=object-media]')).toBeTruthy(); expect(q('[data-test=object-back]')).toBeNull();
    expect([...document.querySelectorAll('[data-test=tabs] .v-tab')].map((t) => t.textContent.trim())).toEqual(expect.arrayContaining(['Media']));
  });
  it('the Media tab shows a spinner while the mover works and nothing when all is well', async () => {
    window.location.hash = '#/home'; mountIt(Plugin); await flushPromises(); await flushPromises();
    expect(q('[data-test=media-dot]')).toBeNull(); document.body.innerHTML = '';
    status.media.running = { kind: 'sync', dir: 'movies', step: 'Copying 2 new file(s) in movies to the cloud', step_n: 1, step_of: 3, files: 1, bytes: 1, speed: 1, total_bytes: 10, transferring: [] };
    mountIt(Plugin); await flushPromises(); await flushPromises(); expect(q('[data-test=media-dot]')).toBeTruthy();
  });
  it('the old address under Home opens the Media tab', async () => {
    window.location.hash = '#/home/media'; mountIt(Plugin); await flushPromises(); await flushPromises();
    expect(q('[data-test=object-media]')).toBeTruthy();
  });
});

describe('media settings', () => {
  it('Settings has a Media library group with the mode and the places', async () => {
    const w = mountIt(Setup); await flushPromises(); await flushPromises();
    w.vm.$.setupState.open('media'); await flushPromises();
    const p = q('[data-test=media-panel]'); expect(p).toBeTruthy(); expect(p.textContent).toContain('chosen on the Media tab'); expect(p.textContent).toContain('Local staging folder');
    expect(q('[data-test=set-mode-keep_both]')).toBeNull();               // the choice is made in one place
    w.vm.$.setupState.s.media.mode = 'cloud_only'; await flushPromises();
    [...document.querySelectorAll('button')].find((b) => b.textContent.includes('Save and apply')).click(); await flushPromises(); await flushPromises();
    const save = posts.find((x) => x.url.includes('/plugins/settings/mos-restic-backup')); expect(save.body.media.mode).toBe('cloud_only');
    w.unmount();
  });
});
