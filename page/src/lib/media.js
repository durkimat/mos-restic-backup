// media.js - what the media library is doing, in plain words, from status.json .media (written by mrb-media.sh).
// Pure functions, shared by the Home tile, the headline rules, the map and the Media page.
export const MODES = {
  keep_both: { title: 'Keep a copy in both places', short: 'Local and cloud', text: 'New files are copied up to the cloud and the local copy stays. You always have two copies.' },
  cloud_only: { title: 'Keep it in the cloud only', short: 'Cloud only', text: 'New files are moved to the cloud and the local copy is removed once the upload has been verified. Saves disk space, but there is only one copy.' },
  local_only: { title: 'Keep it on this NAS only', short: 'Local only', text: 'Nothing is sent to the cloud. There is only one copy, on your disks.' },
};

const POLICY = {
  epff: 'New files go to the first place that has room (the local staging folder).',
  ff: 'A file is read from the first place that has it, so local copies are used before the cloud.',
};
const POLICY_SHORT = { epff: 'New files go to the local copy first', ff: 'Files are read from the local copy first' };
export const policyShort = (create, search) => [create && (POLICY_SHORT[create] || `New files: ${create}`), search && (POLICY_SHORT[search] || `Reading: ${search}`)].filter(Boolean);
export const policyWords = (create, search) => [create && (POLICY[create] || `New files follow the "${create}" rule.`), search && (POLICY[search] || `Files are found by the "${search}" rule.`)].filter(Boolean);

const when = (iso, now) => { if (!iso) return ''; const h = (new Date(now || Date.now()) - new Date(iso)) / 3.6e6; return h < 1 ? `${Math.max(1, Math.round(h * 60))} min ago` : h < 48 ? `${Math.round(h)} h ago` : `${Math.round(h / 24)} days ago`; };
const fmt = (b) => { if (b == null) return '?'; const u = ['B', 'KB', 'MB', 'GB', 'TB']; let i = 0; let v = b; while (v >= 1000 && i < u.length - 1) { v /= 1000; i++; } return `${v >= 100 || i === 0 ? Math.round(v) : v.toFixed(1)} ${u[i]}`; };
export { fmt as fmtMediaBytes };

// what the mover is doing right now: running | failed | waiting | idle | off
export function moverState(s) {
  const m = (s && s.media) || {}; const mode = m.mode || (s && s.features && s.features.media_mode) || 'keep_both';
  if (!(s && s.features && s.features.media)) return { state: 'off', title: 'Not switched on', detail: 'The media library is not managed by this plugin yet.' };
  const r = m.running;
  if (r) {
    const what = { sync: mode === 'cloud_only' ? 'Moving new files to the cloud' : 'Copying new files to the cloud', pull: 'Bringing cloud-only files down', check: 'Comparing both sides' }[r.kind] || 'Working';
    const bits = [r.dir && `in ${r.dir}`, r.files ? `${r.files} file${r.files === 1 ? '' : 's'} done` : '', r.bytes ? fmt(r.bytes) : '', r.speed ? `${fmt(r.speed)}/s` : ''].filter(Boolean);
    return { state: 'running', title: what, detail: bits.join(' · '), transferring: r.transferring || [], pct: r.total_bytes ? Math.min(100, Math.round((r.bytes / r.total_bytes) * 100)) : null };
  }
  const sy = m.sync; const d = m.deferred;
  if (sy && sy.result === 'failed') return { state: 'failed', title: 'The last run failed', detail: sy.message || '' };
  if (mode === 'local_only') return { state: 'idle', title: 'Nothing is sent to the cloud', detail: 'The library is kept on this NAS only.' };
  if (d && (!sy || new Date(d.at) > new Date(sy.finished))) return { state: 'waiting', title: 'Waiting', detail: d.reason };
  if (sy && sy.finished) return { state: 'idle', title: `Idle · last run ${when(sy.finished, s.now)}`, detail: sy.files ? `${sy.files} new file${sy.files === 1 ? '' : 's'} sent that time.` : 'There was nothing new to send.' };
  return { state: 'waiting', title: 'Has not run yet', detail: 'The first run is at the scheduled time, or press Sync now.' };
}

const names = (list) => list.map((x) => x.name).join(', ');
const plural = (n, one) => `${n} ${one}${n === 1 ? '' : 's'}`;
export function bigDelete(s) { const d = s && s.media && s.media.watch && s.media.watch.deletes; return d && d.limit > 0 && d.count >= d.limit ? d : null; }

// what the rescue job (mrb-rescue.sh) did about a cloud that stopped answering
const rescueDown = (s) => { const r = s && s.media && s.media.rescue; return r && r.state === 'down' ? r : null; };
export const isPlayer = (name) => /jellyfin|plex|emby/i.test(name);
const lasted = (sec) => sec < 90 ? `${sec} seconds` : `${Math.round(sec / 60)} minutes`;

// what to add when the cloud has dropped out: what the plugin does about it, and how often it has happened
function dropoutWords(s) {
  const r = (s.media && s.media.rescue) || {}; const now = new Date(s.now || Date.now()); const out = [];
  if (r.mode === 'auto') out.push('When this happens the plugin restarts the cloud connection. Local files keep working meanwhile.');
  const within = (days) => (r.history || []).filter((x) => now - new Date(x.at) < days * 86400000);
  const week = within(7); const day = within(1).length;
  if (week.length > 1) out.push(`It has dropped out ${day} time${day === 1 ? '' : 's'} in the last 24 hours and ${week.length} in the last 7 days. The longest took ${lasted(Math.max(...week.map((x) => x.seconds)))} to come back.`);
  return out;
}

// the status table on the Media page: one row per thing media depends on. level: ok | note | warn | bad | wait (not looked at yet)
export function watchRows(s) {
  const m = (s && s.media) || {}; const h = m.health || {}; const w = m.watch || {}; const issues = mediaIssues(s); const rows = [];
  const rank = ['bad', 'warn', 'note'];
  const row = (id, label, ids, seen, detail) => { const hit = issues.filter((i) => ids.includes(i.id)); const level = rank.find((l) => hit.some((i) => i.level === l)) || (seen ? 'ok' : 'wait'); const why = hit.map((i) => i.why); if (hit.some((i) => i.id === 'recovered' || i.id === 'rescue')) why.push(...dropoutWords(s)); rows.push({ id, label, level, why, detail: seen || hit.length ? detail : 'not checked yet' }); };
  const pools = w.pools || []; const down = pools.filter((p) => !p.ok);
  row('disks', 'Disk pools', ['disks', 'staging', 'space'], !!w.pools, down.length ? `not mounted: ${names(down)}` : h.staging && h.staging.ok === false ? 'media folder missing' : `${pools.length} mounted${h.staging && h.staging.free_percent != null ? ` · ${h.staging.free_percent}% free for media` : ''}`);
  row('pool', 'Media pool', ['pool'], !!h.pool, h.pool && h.pool.ok ? 'mounted' : 'not mounted');
  const apps = w.apps; const up = (apps || []).filter((a) => a.running); const blind = up.filter((a) => a.sees === false);
  row('apps', 'Media apps', ['apps', 'stopped'], !!apps, !apps ? 'Docker did not answer' : !apps.length ? 'none use the media pool' : blind.length ? `not seeing the pool: ${names(blind)}` : [`${up.length} running, seeing the pool`, apps.length > up.length ? `stopped: ${names(apps.filter((a) => !a.running))}` : ''].filter(Boolean).join(' · '));
  row('cloud', 'Cloud', ['rescue', 'recovered', 'mount', 'cloud'], !!h.cloud, rescueDown(s) ? (rescueDown(s).dropped ? 'left out of the pool · local files still work' : 'folder not answering') : h.mount && h.mount.ok === false ? 'folder not answering' : h.cloud && h.cloud.ok === false ? 'could not be reached' : issues.some((i) => i.id === 'recovered') ? `answering again after ${lasted(m.rescue.last.seconds)}` : 'answering');
  const sy = m.sync; const mode = m.mode || 'keep_both';
  row('copy', 'Cloud copy', ['sync'], mode === 'local_only' || !!(sy && sy.finished), mode === 'local_only' ? 'not used' : sy && sy.result === 'failed' ? 'last sync failed' : sy && sy.result === 'paused' ? 'paused for the backup' : 'last sync fine');
  const ck = m.check; const only = ck && ck.dirs ? Object.values(ck.dirs).reduce((n, d) => n + (d.only_cloud || 0), 0) : null;
  if (mode !== 'local_only') rows.push({ id: 'onlycloud', label: 'Cloud only', level: only == null ? 'wait' : only && mode === 'keep_both' ? 'note' : 'ok', why: only && mode === 'keep_both' ? [`${plural(only, 'file')} only in the cloud. "Bring missing files down" copies them back.`] : [], detail: only == null ? 'not measured yet' : `${plural(only, 'file')} at the last check` });
  const d = w.deletes;
  row('deletes', 'Deleted files', ['deletes'], !!d, d ? `${d.count} in the last day` : '');
  return rows;
}

// facts the headline and the tile need: [{ level: 'bad' | 'warn' | 'note', why, id }]
// files that exist here but not yet in the cloud are simply waiting for the next sync: nothing is wrong
export const waitingOnly = (c) => !!c && (c.only_cloud || 0) === 0 && (c.differ || 0) === 0 && (c.only_local || 0) > 0;

export function mediaIssues(s) {
  const m = (s && s.media) || {}; const h = m.health; const out = [];
  if (!(s && s.features && s.features.media)) return out;
  const mode = m.mode || s.features.media_mode || 'keep_both';
  if (h) {
    if (h.staging && h.staging.ok === false) out.push({ level: 'bad', id: 'staging', why: `The media staging folder ${h.staging.path} is missing.` });
    else if (h.staging && h.staging.free_percent != null && h.staging.free_percent < 10) out.push({ level: 'warn', id: 'space', why: `Only ${h.staging.free_percent}% is free where new media is stored.` });
    if (h.mount && h.mount.ok === false && !rescueDown(s)) out.push({ level: 'warn', id: 'mount', why: 'The cloud folder for your media is not answering, so cloud-only files cannot be played.' });
    else if (h.cloud && h.cloud.ok === false && !rescueDown(s)) out.push({ level: 'note', id: 'cloud', why: `The cloud could not be reached${h.cloud.message ? ` (${h.cloud.message})` : ''}.` });
    if (h.pool && h.pool.ok === false) out.push({ level: 'bad', id: 'pool', why: 'The combined media library is not mounted, so your media apps cannot see it.' });
  }
  const r = rescueDown(s);
  if (r) {
    const held = (r.held || []).length ? ` Paused: ${r.held.join(', ')}.` : '';
    out.push({ level: 'warn', id: 'rescue', why: r.dropped ? `The media cloud is not answering, so it is left out of the pool. Local files still work.${held}` : `The media cloud folder is not answering.${held}` });
  } else {
    const last = m.rescue && m.rescue.last;
    if (last && new Date(s.now || Date.now()) - new Date(last.at) < 86400000) out.push({ level: 'note', id: 'recovered', why: `The media cloud stopped answering ${when(last.at, s.now)} and was back after ${lasted(last.seconds)}.` });
  }
  const w = m.watch || {};
  const down = (w.pools || []).filter((p) => !p.ok);
  if (down.length) out.push({ level: 'bad', id: 'disks', why: `Disk pool not mounted: ${names(down)}.` });
  const blind = (w.apps || []).filter((a) => a.sees === false);
  if (blind.length && !(h && h.pool && h.pool.ok === false)) out.push({ level: 'bad', id: 'apps', why: `${names(blind)} cannot see the media library. Restart ${blind.length === 1 ? 'it' : 'them'}.` });
  const stopped = (w.apps || []).filter((a) => !a.running);
  if (stopped.length) out.push({ level: 'note', id: 'stopped', why: `${names(stopped)} ${stopped.length === 1 ? 'is' : 'are'} stopped.` });
  if (bigDelete(s)) out.push({ level: 'warn', id: 'deletes', why: `${w.deletes.count} media files were deleted from this NAS in the last day.` });
  if (m.sync && m.sync.result === 'failed') out.push({ level: 'warn', id: 'sync', why: `The last media sync failed: ${m.sync.message}` });
  const c = m.check;
  if (c && c.result === 'differences' && mode === 'keep_both') {
    if (waitingOnly(c)) out.push({ level: 'note', id: 'check', why: `${c.only_local} media file(s) are waiting to be copied to the cloud; the nightly sync does that.` });
    else out.push({ level: 'warn', id: 'check', why: `Media: ${c.message}` });
  }
  return out;
}
