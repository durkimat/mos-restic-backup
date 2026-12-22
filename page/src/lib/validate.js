import { validCron } from './schedule.js';
// Returns { errors: [...], warnings: [...] } for a settings object. Errors block saving, warnings do not.
export function check(s, ctx = {}) {
  const errors = []; const warnings = [];
  if (!s) return { errors, warnings };
  const dests = (s.destinations || []).filter((d) => d.enabled !== false);
  if (s.enabled && dests.length === 0) errors.push('Add at least one place to keep backups.');
  dests.forEach((d) => {
    const nm = d.name || d.id;
    if (!d.name) errors.push('Give every backup location a name.');
    if (d.type === 'folder' && !d.path) errors.push(`${nm}: choose the folder.`);
    if (d.type === 'rclone' && !d.remote) errors.push(`${nm}: choose the cloud/remote connection.`);
    if (d.type === 'rclone' && !d.dir) errors.push(`${nm}: give the folder name to use on the remote.`);
    ['daily', 'weekly', 'monthly'].forEach((k) => { const v = d.retention && d.retention[k]; if (v == null || v < 0 || !Number.isInteger(+v)) errors.push(`${nm}: the number of ${k} copies to keep must be 0 or more.`); });
    if (d.retention && +d.retention.daily + +d.retention.weekly + +d.retention.monthly === 0) errors.push(`${nm}: keep at least one copy.`);
  });
  const m = s.media || {};
  if (m.enabled && !['remote', 'staging', 'mount', 'pool'].every((k) => m[k])) warnings.push('Media library: fill in all the places, or the nightly sync cannot run.');
  if (!dests.some((d) => d.role === 'local')) warnings.push('There is no local copy. Restores will be slower and depend on the internet.');
  if (!dests.some((d) => d.role === 'offsite')) warnings.push('There is no off-site copy. A second disk in the same NAS does not protect against fire, theft or a power surge.');
  if (s.enabled && !s.log_dir) errors.push('Choose where logs and status files are kept (a data pool, not the boot flash).');
  if (s.enabled && !s.cache_dir) errors.push('Choose a folder for temporary working files.');
  if (s.log_dir && s.log_dir.startsWith('/boot')) errors.push('Do not keep logs on the boot flash: it wears out.');
  Object.entries(s.schedule || {}).forEach(([k, c]) => { if (k !== 'boot_check' && c && !validCron(c)) errors.push(`The schedule for "${k.replace(/_/g, ' ')}" is not valid.`); });
  if (s.second_flash && s.second_flash.enabled && !s.second_flash.serial) errors.push('Choose the second boot flash, or turn that option off.');
  if (s.flash_bundle && s.flash_bundle.enabled && !dests.some((d) => d.role === 'offsite')) errors.push('The boot flash bundle needs an off-site location.');
  if (s.restore_verify && s.restore_verify.enabled && dests.length === 0) errors.push('The restore test needs a backup location.');
  if (ctx.passwordExists === false && s.enabled) errors.push('Set the encryption password first.');
  const alert = s.alerts || {}; if (alert.stale_hours != null && !(+alert.stale_hours >= 1)) errors.push('The "warn when older than" time must be at least 1 hour.');
  return { errors, warnings };
}
