import { describe, it, expect } from 'vitest';
import { classify, findExclude, excludesBelow, globToRegex } from '../src/lib/tree.js';

const ctx = (o = {}) => ({ boot: true, dockerState: true, appdata: '/mnt/fast/appdata', appSkip: [], extras: [], excludes: [], known: [], ...o });

describe('exclusion patterns follow restic', () => {
  it('absolute patterns match the folder and everything below it', () => {
    const e = [{ pattern: '/mnt/fast/media', reason: 'big' }];
    expect(findExclude('/mnt/fast/media', e)).toBeTruthy();
    expect(findExclude('/mnt/fast/media/movies/a', e)).toBeTruthy();
    expect(findExclude('/mnt/fast/media2', e)).toBeNull();
    expect(findExclude('/mnt/fast', e)).toBeNull();
  });
  it('relative patterns match any folder with that name, and ** crosses folders', () => {
    const e = [{ pattern: '**/node_modules' }, { pattern: 'cache' }, { pattern: '*.tmp' }];
    expect(findExclude('/mnt/fast/a/b/node_modules', e)).toBeTruthy();
    expect(findExclude('/mnt/fast/a/node_modules/x/y', e)).toBeTruthy();
    expect(findExclude('/mnt/fast/a/cache', e)).toBeTruthy();
    expect(findExclude('/mnt/fast/a/foo.tmp', e)).toBeTruthy();
    expect(findExclude('/mnt/fast/a/mycache', e)).toBeNull();
    expect(findExclude('/mnt/fast/a/b', e)).toBeNull();
  });
  it('a star does not cross folders', () => { expect(new RegExp(`^${globToRegex('/a/*/c')}$`).test('/a/b/x/c')).toBe(false); expect(new RegExp(`^${globToRegex('/a/*/c')}$`).test('/a/b/c')).toBe(true); });
  it('special characters in names are literal', () => { expect(findExclude('/mnt/x/a+b (1)', [{ pattern: '/mnt/x/a+b (1)' }])).toBeTruthy(); expect(findExclude('/mnt/x/aab (1)', [{ pattern: '/mnt/x/a+b (1)' }])).toBeNull(); });
  it('finds what is left out inside a folder', () => {
    const e = [{ pattern: '/mnt/fast/data/tmp' }, { pattern: '**/cache' }];
    expect(excludesBelow('/mnt/fast/data', e).map((x) => x.pattern)).toEqual(['/mnt/fast/data/tmp']);
    expect(excludesBelow('/mnt/fast/data', e, ['/mnt/fast/data/x/cache']).map((x) => x.pattern)).toEqual(['/mnt/fast/data/tmp', '**/cache']);
    expect(excludesBelow('/mnt/fast/other', e, ['/mnt/fast/data/x/cache'])).toEqual([]);
  });
});

describe('classify', () => {
  it('app folders, boot and docker state are managed elsewhere', () => {
    expect(classify('/boot', ctx())).toMatchObject({ state: 'managed', link: 'boot' });
    expect(classify('/var/lib/docker/mos', ctx())).toMatchObject({ state: 'managed', link: 'docker' });
    expect(classify('/mnt/fast/appdata/jellyfin', ctx())).toMatchObject({ state: 'managed', link: 'apps' });
    expect(classify('/mnt/fast/appdata/jellyfin/config', ctx())).toMatchObject({ state: 'managed' });
  });
  it('a switched-off app, boot or docker state shows as managed-off', () => {
    expect(classify('/mnt/fast/appdata/jellyfin', ctx({ appSkip: ['jellyfin'] }))).toMatchObject({ state: 'managed-off', link: 'apps' });
    expect(classify('/boot', ctx({ boot: false })).state).toBe('managed-off');
    expect(classify('/var/lib/docker/mos', ctx({ dockerState: false })).state).toBe('managed-off');
  });
  it('the app data folder and the pool above it contain backed-up folders; other pools are not covered', () => {
    expect(classify('/mnt/fast/appdata', ctx()).state).toBe('contains');
    expect(classify('/mnt/fast', ctx()).state).toBe('contains');
    expect(classify('/mnt/bulk', ctx()).state).toBe('none');
    expect(classify('/mnt/fast/other', ctx()).state).toBe('none');
  });
  it('an extra folder and what is inside it are included', () => {
    const c = ctx({ extras: ['/mnt/fast/home'] });
    expect(classify('/mnt/fast/home', c).state).toBe('included');
    expect(classify('/mnt/fast/home/docs/a', c).state).toBe('included');
    expect(classify('/mnt/fast/homework', c).state).toBe('none');
  });
  it('a folder nested in another extra folder is included once, an exclusion lower down makes the parent partly included', () => {
    const c = ctx({ extras: ['/mnt/fast/home', '/mnt/fast/home/Projects'], excludes: [{ pattern: '/mnt/fast/home/Projects/big', reason: 'rebuilt' }] });
    expect(classify('/mnt/fast/home/Projects', c).state).toBe('partly');
    expect(classify('/mnt/fast/home', c).state).toBe('partly');
    expect(classify('/mnt/fast/home/Projects/big', c)).toMatchObject({ state: 'left-out', reason: 'rebuilt' });
    expect(classify('/mnt/fast/home/Projects/big/sub', c).state).toBe('left-out');
    expect(classify('/mnt/fast/home/Projects/small', c).state).toBe('included');
  });
  it('a left-out folder inside an app folder is left out, and the app folder is partly there', () => {
    const c = ctx({ excludes: [{ pattern: '**/cache', reason: 'rebuilt' }], known: ['/mnt/fast/appdata/jellyfin/cache'] });
    expect(classify('/mnt/fast/appdata/jellyfin/cache', c)).toMatchObject({ state: 'left-out', reason: 'rebuilt' });
    expect(classify('/mnt/fast/appdata/jellyfin', c)).toMatchObject({ state: 'managed', partly: true });
    expect(classify('/mnt/fast/appdata/prowlarr', c)).toMatchObject({ state: 'managed', partly: false });
  });
  it('the first matching exclusion gives the reason', () => {
    const c = ctx({ excludes: [{ pattern: '/mnt/fast/x', reason: 'one' }, { pattern: 'x', reason: 'two' }] });
    expect(classify('/mnt/fast/x', c).reason).toBe('one');
  });
  it('a pool nothing covers is not covered', () => { expect(classify('/mnt/media-virtual-pool', ctx()).state).toBe('none'); });
});
