// Rule engine for the "What is in the backup" tree. It answers, for any folder: is it in the backup, left out (and why), or not covered?
// It follows restic's own rules so what the tree shows is what the backup does:
//   a pattern starting with "/" is matched from the top, any other pattern matches the end of a path ("**/node_modules", "*.tmp", "cache");
//   "*" stays inside one folder name, "**" crosses folders; everything below a matched folder is left out and cannot be brought back.
const esc = (c) => c.replace(/[.+^${}()|[\]\\]/g, '\\$&');
export function globToRegex(glob) {
  let r = '';
  for (let i = 0; i < glob.length; i++) {
    const c = glob[i];
    if (c === '*') {
      if (glob[i + 1] === '*') { if (glob[i + 2] === '/') { r += '(?:.*/)?'; i += 2; } else { r += '.*'; i += 1; } } else r += '[^/]*';
    } else if (c === '?') r += '[^/]';
    else r += esc(c);
  }
  return r;
}
const compiled = new Map();
function rx(pattern) {
  let x = compiled.get(pattern);
  if (!x) { const abs = pattern.startsWith('/'); x = new RegExp((abs ? '^' : '(?:^|/)') + globToRegex(pattern.replace(/\/+$/, '')) + '$'); compiled.set(pattern, x); }
  return x;
}
// the path itself and every parent: a match on any of them leaves the path out
const chain = (path) => { const parts = path.split('/').filter(Boolean); const out = []; let p = ''; for (const part of parts) { p += `/${part}`; out.push(p); } return out; };
export const under = (p, root) => p === root || p.startsWith(`${root}/`);

// the first exclusion that leaves <path> out, or null
export function findExclude(path, excludes) {
  const ch = chain(path);
  for (const e of excludes || []) { const r = rx(e.pattern); if (ch.some((c) => r.test(c))) return e; }
  return null;
}
// exclusions that leave something out *inside* <path>: absolute ones below it, and relative ones matching a folder already listed below it
export function excludesBelow(path, excludes, known = []) {
  const out = [];
  for (const e of excludes || []) {
    if (e.pattern.startsWith('/')) { if (e.pattern.length > path.length && e.pattern.startsWith(`${path}/`)) out.push(e); continue; }
    const r = rx(e.pattern);
    if (known.some((k) => k.startsWith(`${path}/`) && r.test(k))) out.push(e);
  }
  return out;
}

// ctx: { boot, dockerState, appdata, appSkip[], extras[], excludes[{pattern,reason}], known[] }
// -> { state: included | partly | left-out | none | managed | managed-off | contains, reason?, below?: [exclusions], link?: 'boot'|'docker'|'apps' }
export function classify(path, ctx) {
  const ex = ctx.excludes || []; const app = ctx.appdata || '';
  const left = findExclude(path, ex);
  const managedRoot = () => {
    if (path === '/boot') return { on: !!ctx.boot, link: 'boot' };
    if (path === '/var/lib/docker/mos') return { on: !!ctx.dockerState, link: 'docker' };
    if (app && path.startsWith(`${app}/`)) { const name = path.slice(app.length + 1).split('/')[0]; return { on: !(ctx.appSkip || []).includes(name), link: 'apps' }; }
    return null;
  };
  const m = managedRoot();
  if (m && !m.on) return { state: 'managed-off', link: m.link };
  if (left) return { state: 'left-out', reason: left.reason || '', pattern: left.pattern };
  if (m) { const below = excludesBelow(path, ex, ctx.known); return { state: 'managed', link: m.link, below, partly: below.length > 0 }; }
  if ((ctx.extras || []).some((x) => under(path, x))) { const below = excludesBelow(path, ex, ctx.known); return { state: below.length ? 'partly' : 'included', below }; }
  const roots = [...(ctx.extras || []), ...(app ? [app] : [])];
  if (roots.some((x) => x === path || x.startsWith(`${path}/`))) return { state: 'contains' };
  return { state: 'none' };
}

// ---- editing (phase 2) ---------------------------------------------------------------------------------------------
// What clicking the tick of a row does. Returns { kind, message? }:
//   untick-root     the folder is one of the extra folders: remove it from the list
//   untick-inside   the folder is inside an included one: leave it out (a reason is asked for)
//   tick-add        add the folder to the extra folders
//   tick-reinclude  remove the exclusion that names exactly this folder
//   blocked         nothing changes; message says why and where to go instead
export function editFor(path, ctx, opts = {}) {
  const c = classify(path, ctx); const app = ctx.appdata || '';
  if (opts.net) return { kind: 'blocked', message: 'Cloud-backed and network storage is not backed up from here.' };
  if (c.state === 'managed-off') return { kind: 'blocked', message: 'Switched off in another section.', link: c.link };
  if (c.state === 'managed') {
    const isRoot = path === '/boot' || path === '/var/lib/docker/mos' || (app && path.startsWith(`${app}/`) && !path.slice(app.length + 1).includes('/'));
    if (isRoot) return { kind: 'blocked', message: 'This one is switched on and off in another section.', link: c.link };
    return { kind: 'untick-inside' };
  }
  if (c.state === 'included' || c.state === 'partly') return (ctx.extras || []).includes(path) ? { kind: 'untick-root' } : { kind: 'untick-inside' };
  if (c.state === 'left-out') {
    const e = findExclude(path, ctx.excludes);
    if (e && e.pattern === path) return { kind: 'tick-reinclude', pattern: e.pattern };
    const inherited = e && e.pattern.startsWith('/') && path !== e.pattern ? `a folder above it (${e.pattern})` : `the rule "${e ? e.pattern : '?'}"`;
    return { kind: 'blocked', message: `Left out by ${inherited}${e && e.reason ? `: ${e.reason}` : ''}. Remove that rule first (under "Left out on purpose"); a folder cannot be brought back inside one that is left out.` };
  }
  if (c.state === 'contains' && (!app || under(app, path))) return { kind: 'blocked', message: 'App data or other backed-up folders are managed separately inside this folder. Tick the folders inside it instead.' };
  return { kind: 'tick-add' };
}
// apply it to the settings object; `reason` is needed for untick-inside
export function applyEdit(settings, path, edit, reason) {
  const src = settings.sources;
  if (edit.kind === 'untick-root') src.extra_paths = (src.extra_paths || []).filter((x) => x !== path);
  else if (edit.kind === 'untick-inside') { if (!(src.excludes || []).some((e) => e.pattern === path)) (src.excludes = src.excludes || []).push({ pattern: path, reason: (reason || '').trim() }); }
  else if (edit.kind === 'tick-add') {
    const kept = (src.extra_paths || []).filter((x) => !x.startsWith(`${path}/`));
    const nested = (src.extra_paths || []).length - kept.length;
    src.extra_paths = kept.includes(path) ? kept : [...kept, path];
    src.ignore_uncovered = (src.ignore_uncovered || []).filter((x) => x !== path);
    return { nested };
  } else if (edit.kind === 'tick-reinclude') src.excludes = (src.excludes || []).filter((e) => e.pattern !== edit.pattern);
  return {};
}
