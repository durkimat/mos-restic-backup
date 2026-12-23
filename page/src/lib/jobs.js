// The jobs that are running right now, read from status.json, in one shape for the Running jobs sheet and the pages.
// Sources: backup.running (the backup), media.running (sync, pull, check) and jobs.<id> (every other engine job).
const fmt = (b) => { if (b == null) return '?'; const u = ['B', 'KB', 'MB', 'GB', 'TB']; let i = 0; let v = b; while (v >= 1000 && i < u.length - 1) { v /= 1000; i++; } return `${v >= 100 || i === 0 ? Math.round(v) : v.toFixed(1)} ${u[i]}`; };
const num = (n) => Number(n || 0).toLocaleString('en-GB');
export const elapsed = (from, now) => {
  const sec = Math.max(0, Math.round(((now ? new Date(now) : new Date()) - new Date(from)) / 1000));
  if (!from || Number.isNaN(sec)) return '';
  if (sec < 90) return `${sec} s`;
  const m = Math.round(sec / 60); if (m < 90) return `${m} min`;
  const h = Math.floor(m / 60); return `${h} h ${String(m % 60).padStart(2, '0')} min`;
};
const eta = (s) => (s && s > 0 ? (s < 90 ? 'under a minute left' : s < 5400 ? `about ${Math.round(s / 60)} min left` : `about ${Math.round(s / 3600)} h left`) : '');

const MEDIA_NAME = { sync: 'Media sync', pull: 'Bringing media down', check: 'Media check' };

function backupRow(b, mode) {
  const p = b.progress || {}; const counters = [];
  if (p.total_files) counters.push(`${num(p.files_done)} of ${num(p.total_files)} files`);
  if (p.total_bytes) counters.push(`${fmt(p.bytes_done)} of ${fmt(p.total_bytes)}`);
  if (p.eta) counters.push(eta(p.eta));
  return { id: 'backup', name: mode === 'local' ? 'Local backup' : 'Backup', icon: 'mdi-cloud-upload-outline', step: b.step || 'Starting', n: b.step_n || 0, of: b.step_of || 0, pct: p.total_bytes ? Math.min(100, p.percent || 0) : null, counters, started: b.started, page: 'home', sig: JSON.stringify([b.step, p.files_done, p.bytes_done]) };
}
function mediaRow(r) {
  const counters = [];
  if (r.total_bytes) counters.push(`${fmt(r.bytes)} of ${fmt(r.total_bytes)}`); else if (r.bytes) counters.push(fmt(r.bytes));
  if (r.speed) counters.push(`${fmt(r.speed)}/s`);
  if (r.total_transfers) counters.push(`${num(r.files)} of ${num(r.total_transfers)} files sent`); else if (r.files) counters.push(`${num(r.files)} files sent`);
  if (r.total_checks) counters.push(`${num(r.checks)} of ${num(r.total_checks)} files compared`); else if (r.checks) counters.push(`${num(r.checks)} files compared`);
  if (r.found) counters.push(`${num(r.found)} names listed so far`);
  const eta2 = eta(r.eta); if (eta2) counters.push(eta2);
  return { id: 'media', name: MEDIA_NAME[r.kind] || 'Media', icon: 'mdi-movie-open-outline', step: r.step || (r.dir ? `Working on ${r.dir}` : 'Working'), n: r.step_n || 0, of: r.step_of || 0, pct: r.total_bytes ? Math.min(100, Math.round((r.bytes / r.total_bytes) * 100)) : null, counters, started: r.started, files: (r.transferring || []).map((t) => `${t.name}${t.percentage != null ? ` · ${t.percentage}%` : ''}`), page: 'media', sig: JSON.stringify([r.step, r.bytes, r.files, r.checks, r.found, (r.transferring || []).map((t) => t.percentage)]) };
}
const JOB_ICON = { 'flash-sync': 'mdi-usb-flash-drive-outline', 'flash-bundle': 'mdi-usb-flash-drive-outline', 'bundle-check': 'mdi-usb-flash-drive-outline', 'flash-compare': 'mdi-usb-flash-drive-outline', 'restore-verify': 'mdi-file-restore-outline', 'rebuild-plan': 'mdi-hammer-wrench', snapshots: 'mdi-camera-timer', sizes: 'mdi-chart-box-outline' };

export const RESTORES = ['restore', 'snapshot_restore', 'snapshot_rollback', 'recover_app'];
export function listJobs(s) {
  const out = []; if (!s) return out;
  if (s.backup && s.backup.running) out.push(backupRow(s.backup.running, s.backup.running.mode));
  if (s.media && s.media.running) out.push(mediaRow(s.media.running));
  Object.entries(s.jobs || {}).forEach(([id, j]) => out.push({ id, name: j.name || id, icon: JOB_ICON[id] || (/^rehearse/.test(id) ? 'mdi-test-tube' : 'mdi-cog-sync-outline'), step: j.step || 'Starting', n: j.step_n || 0, of: j.step_of || 0, pct: null, counters: [], started: j.started, page: RESTORES.includes(id) ? 'restore' : 'home', sig: JSON.stringify([j.step, j.updated]) }));
  return out;
}

// how long a job has shown exactly the same numbers: a busy job changes every few seconds
export function quiet(seen, rows, nowMs) {
  const out = {};
  rows.forEach((r) => { const was = seen[r.id]; seen[r.id] = was && was.sig === r.sig ? was : { sig: r.sig, at: nowMs }; out[r.id] = Math.round((nowMs - seen[r.id].at) / 1000); });
  Object.keys(seen).forEach((k) => { if (!(k in out)) delete seen[k]; });
  return out;
}
export const quietText = (sec) => (sec < 120 ? '' : `no change for ${Math.round(sec / 60)} min`);
