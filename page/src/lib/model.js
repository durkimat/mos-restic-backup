// Presets and small helpers for the settings model. Retention presets are only a convenience: every number stays editable.
export const RETENTION_PRESETS = [
  { id: 'light', t: 'Light: 7 days, 4 weeks', v: { daily: 7, weekly: 4, monthly: 0 } },
  { id: 'standard', t: 'Standard: 14 days, 8 weeks, 6 months', v: { daily: 14, weekly: 8, monthly: 6 } },
  { id: 'extended', t: 'Extended: 30 days, 12 weeks, 24 months', v: { daily: 30, weekly: 12, monthly: 24 } },
];
export function presetOf(r) {
  if (!r) return 'custom';
  const p = RETENTION_PRESETS.find((x) => x.v.daily === r.daily && x.v.weekly === r.weekly && x.v.monthly === r.monthly);
  return p ? p.id : 'custom';
}
export const RATE_LIMITS = [
  { t: 'No limit', v: '' }, { t: '2 MB/s', v: '2M' }, { t: '5 MB/s', v: '5M' }, { t: '8 MB/s', v: '8M' }, { t: '20 MB/s', v: '20M' },
];
export const slug = (s) => (s || 'dest').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'dest';
export function newDestination(role, existing) {
  const ids = new Set((existing || []).map((d) => d.id));
  let base = role === 'local' ? 'local' : 'offsite'; let id = base; let n = 2;
  while (ids.has(id)) id = `${base}-${n++}`;
  return {
    id, name: role === 'local' ? 'Local copy' : 'Off-site copy', role, type: role === 'local' ? 'folder' : 'rclone', enabled: true,
    path: '', remote: '', dir: 'MOS-Backups', bandwidth_limit: '', transactions_per_second: 5, retention: { daily: 14, weekly: 8, monthly: 6 },
  };
}
// exclusions are stored as {pattern, reason}; plain strings from older settings are upgraded
export function normaliseExcludes(list) {
  return (list || []).map((e) => (typeof e === 'string' ? { pattern: e, reason: '' } : { pattern: e.pattern, reason: e.reason || '' })).filter((e) => e.pattern);
}

// ---- settings file (move a setup to another NAS): no passwords are ever in it ------------------------------------
export const SETTINGS_FILE_KIND = 'mos-restic-backup-settings';
export function exportSettings(s) {
  const o = JSON.parse(JSON.stringify(s)); delete o._action;
  if (o.second_flash) { o.second_flash.serial = ''; o.second_flash.enabled = false; }   // a flash belongs to one NAS
  return { _kind: SETTINGS_FILE_KIND, _note: 'Settings only. The encryption password and cloud logins are NOT included.', settings: o };
}
// text -> { ok, settings, error, notes }
export function parseSettingsFile(text) {
  let j;
  try { j = JSON.parse(text); } catch (e) { return { ok: false, error: 'This is not a settings file (it is not valid JSON).' }; }
  const o = j && j._kind === SETTINGS_FILE_KIND ? j.settings : j;
  if (!o || typeof o !== 'object' || Array.isArray(o) || !(Array.isArray(o.destinations) || o.local_repo || o.cloud_repo || o.schedule)) return { ok: false, error: 'This file does not look like settings from this plugin.' };
  delete o._action;
  const notes = [];
  (o.destinations || []).forEach((d) => { if (d.type === 'rclone') notes.push(`"${d.name || d.id}" uses the cloud connection "${d.remote}": make sure it exists on this NAS.`); if (d.type === 'folder' && d.path) notes.push(`"${d.name || d.id}" keeps backups in ${d.path}: check that this folder exists here.`); });
  if (o.second_flash) { o.second_flash.serial = ''; o.second_flash.enabled = false; notes.push('The second boot flash was switched off: choose the flash again on this NAS.'); }
  return { ok: true, settings: o, notes };
}
