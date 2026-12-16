// Shared status helpers for the plugin page and the dashboard widget.
// The engine writes status.json; `mos-restic-backup --status` returns it with a few live facts.

const TOKEN = () => { try { return localStorage.getItem('authToken'); } catch (e) { return null; } };

async function post(url, body) {
  const res = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${TOKEN()}` },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return res.json();
}

// The query endpoint's response envelope is not documented; accept the common shapes.
function unwrap(r) {
  let v = r && (r.data ?? r.output ?? r.result ?? r.stdout ?? r);
  if (typeof v === 'string') { try { v = JSON.parse(v); } catch (e) { /* leave as text */ } }
  return v;
}

// POST /mos/plugins/query answers { success, output, exit_code, duration_ms, timed_out }; with parse_json the
// output is already an object. A failed command returns its error text in output.
export async function queryHelper(args, timeout = 20) {
  const r = await post('/api/v1/mos/plugins/query', {
    command: 'mos-restic-backup', args, timeout, parse_json: true,
  });
  if (r && r.success === false) throw new Error(typeof r.output === 'string' ? r.output : 'command failed');
  return unwrap(r);
}

export const fetchStatus = () => queryHelper(['--status']);
export const fetchSettings = () => queryHelper(['--settings']);
export const fetchRemotes = () => queryHelper(['--remotes'], 30);
export const fetchContainers = () => queryHelper(['--containers'], 30);
export const fetchDisks = () => queryHelper(['--disks']);
export const fetchAppdata = () => queryHelper(['--appdata']);
export const fetchPools = () => queryHelper(['--pools']);
export const fetchSizes = () => queryHelper(['--sizes']);
export const listFolder = (path) => queryHelper(['--ls', path]);
export const passwordStatus = () => queryHelper(['--password-status']);
export const passwordShow = () => queryHelper(['--password-show']);
export const resticInfo = () => queryHelper(['--restic-info']);
export const testFolder = (path) => queryHelper(['--test-folder', path], 30);
export const testRclone = (remote, dir) => queryHelper(['--test-rclone', remote, dir || ''], 50);

// POST /mos/plugins/executefunction starts the function and answers { status: 'started' } at once.
// `name` makes MOS show start/finish notifications.
export async function runAction(fn, name) {
  return post('/api/v1/mos/plugins/executefunction', { plugin: 'mos-restic-backup', function: fn, name: name || fn });
}

// Saving = write the plugin's settings mailbox through the MOS settings API, then ask the plugin to validate
// and apply it (copies it to the authoritative file on the boot flash and refreshes the cron jobs).
export async function saveSettings(settings) {
  const payload = JSON.parse(JSON.stringify(settings));
  delete payload._action;
  await post('/api/v1/mos/plugins/settings/mos-restic-backup', payload);
  return runAction('apply_settings', 'Restic backup settings');
}

// Actions that need arguments (passwords, devices) cannot travel on a command line: they go into the settings
// mailbox as "_action", which the plugin removes immediately and performs. Resolves with the action's outcome.
export async function doAction(settings, action, label, timeoutMs = 600000) {
  const started = Date.now();
  const payload = JSON.parse(JSON.stringify(settings));
  payload._action = action;
  await post('/api/v1/mos/plugins/settings/mos-restic-backup', payload);
  await runAction('run_action', label || action.type);
  await new Promise((r) => setTimeout(r, 1500));
  while (Date.now() - started < timeoutMs) {
    const st = await fetchStatus();
    const a = st && st.actions && st.actions[action.type];
    if (a && a.finished && new Date(a.finished).getTime() >= started - 2000 && a.state !== 'running') return a;
    await new Promise((r) => setTimeout(r, 2000));
  }
  return { state: 'failed', message: 'Timed out waiting for the result. Check the log on the NAS.' };
}

const ageHours = (iso, now) => (iso ? (new Date(now || Date.now()) - new Date(iso)) / 3.6e6 : Infinity);

// level: ok | warn | bad, with the reasons shown to the user
export function summarize(s) {
  const reasons = [];
  let level = 'ok';
  const bump = (l, why) => { reasons.push(why); if (l === 'bad' || (l === 'warn' && level === 'ok')) level = l; };
  if (!s) return { level: 'warn', reasons: ['No status yet'] };
  if (!s.enabled) bump('warn', 'Backups are not enabled yet');
  const stale = s.stale_hours || 36;
  const f = s.features || {};
  const b = s.backup || {};
  if (s.enabled) {
    if (f.local && !b.local) bump('warn', 'No local backup yet (the first one runs on schedule)');
    else if (f.local && b.local.result !== 'ok') bump('bad', 'The last local backup failed');
    else if (f.local && ageHours(b.local.finished, s.now) > stale) bump('bad', `Local backup older than ${stale} h`);
    if (f.cloud && !b.cloud) bump('warn', 'No cloud copy yet');
    else if (f.cloud && b.cloud.result !== 'ok') bump('bad', 'The last cloud copy failed');
    else if (f.cloud && ageHours(b.cloud.finished, s.now) > stale) bump('bad', `Cloud copy older than ${stale} h`);
    if (f.second_flash && (!s.flash || !s.flash.sync || s.flash.sync.result !== 'ok')) bump('warn', 'Second boot flash is not in sync');
    if (!s.restore_verify || s.restore_verify.result !== 'ok') bump('warn', 'No successful restore test yet');
  }
  if (s.flash && s.flash.boot && s.flash.boot.running_from_backup) bump('bad', 'Running from the BACKUP boot flash');
  Object.values(s.alerts || {}).forEach((a) => bump('bad', a.message));
  return { level, reasons };
}

export const levelColor = { ok: 'success', warn: 'warning', bad: 'error' };
export const fmtTime = (iso) => (iso ? new Date(iso).toLocaleString() : 'never');
export const fmtBytes = (n) => (n == null ? '-' : n > 1e9 ? `${(n / 1e9).toFixed(1)} GB` : n > 1e6 ? `${(n / 1e6).toFixed(1)} MB` : `${Math.round(n / 1e3)} kB`);
