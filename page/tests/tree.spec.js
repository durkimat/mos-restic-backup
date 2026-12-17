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

import { editFor, applyEdit } from '../src/lib/tree.js';
describe('editing', () => {
  const S = () => ({ sources: { extra_paths: ['/mnt/fast/home'], excludes: [{ pattern: '/mnt/fast/home/big', reason: 'x' }, { pattern: '**/cache', reason: 'rebuilt' }], ignore_uncovered: [] } });
  const C = (s, o = {}) => ({ boot: true, dockerState: true, appdata: '/mnt/fast/appdata', appSkip: ['prowlarr'], extras: s.sources.extra_paths, excludes: s.sources.excludes, known: [], ...o });
  it('unticking an extra folder removes it', () => { const s = S(); const e = editFor('/mnt/fast/home', C(s)); expect(e.kind).toBe('untick-root'); applyEdit(s, '/mnt/fast/home', e); expect(s.sources.extra_paths).toEqual([]); });
  it('unticking a folder inside an included one leaves it out, with the reason', () => {
    const s = S(); const e = editFor('/mnt/fast/home/docs', C(s)); expect(e.kind).toBe('untick-inside'); applyEdit(s, '/mnt/fast/home/docs', e, ' not needed ');
    expect(s.sources.excludes.at(-1)).toEqual({ pattern: '/mnt/fast/home/docs', reason: 'not needed' });
    expect(classify('/mnt/fast/home/docs/a', C(s)).state).toBe('left-out');
  });
  it('unticking inside an app folder works, the app folder itself is managed elsewhere', () => {
    const s = S(); expect(editFor('/mnt/fast/appdata/jellyfin/log', C(s)).kind).toBe('untick-inside');
    expect(editFor('/mnt/fast/appdata/jellyfin', C(s))).toMatchObject({ kind: 'blocked', link: 'apps' });
    expect(editFor('/boot', C(s)).kind).toBe('blocked');
    expect(editFor('/mnt/fast/appdata/prowlarr/x', C(s)).kind).toBe('blocked');
  });
  it('ticking an uncovered folder adds it; nested extra folders it now covers are dropped', () => {
    const s = S(); s.sources.extra_paths.push('/mnt/bulk/a/b'); s.sources.ignore_uncovered.push('/mnt/bulk/a');
    const e = editFor('/mnt/bulk/a', C(s)); expect(e.kind).toBe('tick-add'); const r = applyEdit(s, '/mnt/bulk/a', e);
    expect(s.sources.extra_paths).toEqual(['/mnt/fast/home', '/mnt/bulk/a']); expect(r.nested).toBe(1); expect(s.sources.ignore_uncovered).toEqual([]);
  });
  it('ticking a folder that holds app data is refused', () => { const s = S(); expect(editFor('/mnt/fast', C(s)).kind).toBe('blocked'); expect(editFor('/mnt/fast/appdata', C(s)).kind).toBe('blocked'); });
  it('ticking a folder left out by its own exclusion brings it back', () => {
    const s = S(); const e = editFor('/mnt/fast/home/big', C(s)); expect(e.kind).toBe('tick-reinclude'); applyEdit(s, '/mnt/fast/home/big', e);
    expect(classify('/mnt/fast/home/big', C(s)).state).toBe('included');
  });
  it('ticking inside a left-out folder or one left out by a pattern is refused, naming the rule', () => {
    const s = S(); const a = editFor('/mnt/fast/home/big/sub', C(s)); expect(a.kind).toBe('blocked'); expect(a.message).toContain('/mnt/fast/home/big');
    const b = editFor('/mnt/fast/home/x/cache', C(s)); expect(b.kind).toBe('blocked'); expect(b.message).toContain('**/cache'); expect(b.message).toContain('rebuilt');
  });
  it('cloud storage cannot be ticked', () => { expect(editFor('/mnt/pool', C(S()), { net: true }).kind).toBe('blocked'); });
  it('a plain unticked-then-ticked folder round trips', () => {
    const s = S(); applyEdit(s, '/mnt/fast/home/docs', editFor('/mnt/fast/home/docs', C(s)), 'why');
    const e = editFor('/mnt/fast/home/docs', C(s)); expect(e.kind).toBe('tick-reinclude'); applyEdit(s, '/mnt/fast/home/docs', e); expect(s.sources.excludes.length).toBe(2);
  });
});
