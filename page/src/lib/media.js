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
    if (h.mount && h.mount.ok === false) out.push({ level: 'warn', id: 'mount', why: 'The cloud folder for your media is not answering, so cloud-only files cannot be played.' });
    else if (h.cloud && h.cloud.ok === false) out.push({ level: 'note', id: 'cloud', why: `The cloud could not be reached${h.cloud.message ? ` (${h.cloud.message})` : ''}.` });
    if (h.pool && h.pool.ok === false) out.push({ level: 'warn', id: 'pool', why: 'The combined media library is not mounted, so Jellyfin cannot see your media.' });
  }
  if (m.sync && m.sync.result === 'failed') out.push({ level: 'warn', id: 'sync', why: `The last media sync failed: ${m.sync.message}` });
  const c = m.check;
  if (c && c.result === 'differences' && mode === 'keep_both') {
    if (waitingOnly(c)) out.push({ level: 'note', id: 'check', why: `${c.only_local} media file(s) are waiting to be copied to the cloud; the nightly sync does that.` });
    else out.push({ level: 'warn', id: 'check', why: `Media: ${c.message}` });
  }
  return out;
}
