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
