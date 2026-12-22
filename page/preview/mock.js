// Preview data for the browser harness (not shipped). Same shapes the tests use.
const hrs = (h) => new Date(Date.now() - h * 3.6e6).toISOString();
export const makeStatus = () => ({
  now: new Date().toISOString(), enabled: true, stale_hours: 36, schedule: { backup: '30 3 * * *', media_sync: '0 2 * * *' },
  features: { local: true, media: true, media_mode: 'keep_both', rehearsal: false }, destinations: [], backup: {},
  media: { mode: 'keep_both',
    health: { checked: hrs(0.1), mount: { ok: true, path: '/mnt/remotes/onedrive', fstype: 'fuse.rclone' }, rc: { ok: true }, cloud: { ok: true, remote: 'onedrive-union:' }, pool: { ok: true, path: '/mnt/media-virtual-pool', branches: ['/mnt/HDD_raid1/media-staging', '/mnt/remotes/onedrive'], create: 'epff', search: 'ff' }, staging: { ok: true, path: '/mnt/HDD_raid1/media-staging', total_bytes: 8e12, free_bytes: 5e12, free_percent: 64 } },
    sync: { result: 'ok', finished: hrs(7), files: 3 },
    check: { result: 'ok', finished: hrs(30), message: 'Both sides match.', dirs: { movies: { matching: 1549, only_cloud: 0, only_local: 0, local_bytes: 1.1e12, local_files: 1549, cloud_bytes: 1.1e12, cloud_files: 1549 }, TV: { matching: 3816, only_cloud: 0, only_local: 0, local_bytes: 1.3e12, local_files: 3816, cloud_bytes: 1.3e12, cloud_files: 3816 } } },
    extras: [{ name: 'downloads', bytes: 65e9 }],
    setup: { ready: false, steps: [{ id: 'staging', title: 'A local staging folder exists', state: 'todo', detail: '/x is missing: TV.', how: 'Press "Create the folders".' }, { id: 'mover', title: 'One job moves the files', state: 'todo', detail: 'An older media-mover script is still scheduled.', how: 'Press "Switch off the old mover".' }, { id: 'pool', title: 'One combined library (mergerfs)', state: 'ok', detail: 'fine', how: '' }] } },
});
export const watch = (over = {}) => ({ checked: hrs(0.1), pools: [{ name: 'NVME_raid1', ok: true }, { name: 'HDD_raid1', ok: true }], apps: [{ name: 'jellyfin', running: true, sees: true }, { name: 'holyarrs', running: true, sees: true }], deletes: { count: 0, bytes: 0, limit: 25, examples: [] }, ...over });
export const makeUpd = () => ({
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
