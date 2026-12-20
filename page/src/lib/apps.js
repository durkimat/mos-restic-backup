// apps.js - joins what is known about each app (its update state, its data folders, its undo points, its backups and its
// practice restore) into ONE record per app, so a page can show an app once instead of on four pages.
import { testState } from './health.js';

const HOUR = 3.6e6;
const nowOf = (s) => (s && s.now ? new Date(s.now).getTime() : Date.now());
const under = (child, parent) => child === parent || child.startsWith(`${parent}/`);

// undo points (btrfs snapshots) of an app's data folders
function undoOf(folders, policies, now) {
  if (!folders.length) return { state: 'none', text: 'Keeps no data of its own, so there is nothing to undo.', count: 0, newest: null, policies: [] };
  const mine = policies.filter((p) => p.enabled !== false && folders.some((f) => under(p.path, f) || under(f, p.path)));
  if (!mine.length) return { state: 'off', text: 'Not protected by undo points yet.', count: 0, newest: null, policies: [] };
  const count = mine.reduce((n, p) => n + (p.count || 0), 0);
  const newestEpoch = Math.max(0, ...mine.map((p) => p.newest_epoch || 0)); const newest = newestEpoch ? new Date(newestEpoch * 1000).toISOString() : null;
  if (mine.some((p) => !p.is_subvolume)) return { state: 'off', text: 'Its folder has to be converted before undo points can protect it.', count, newest, policies: mine };
  const every = Math.min(...mine.map((p) => p.every_hours || 6));
  if (!newest) return { state: 'wait', text: 'The first undo point has not been taken yet.', count, newest, policies: mine };
  if ((now - new Date(newest).getTime()) / HOUR > Math.max(3, every * 2.5)) return { state: 'late', text: 'No new undo point for a while.', count, newest, policies: mine };
  return { state: 'ok', text: `${count} undo point${count === 1 ? '' : 's'} kept.`, count, newest, policies: mine };
}

// the practice restore of one app (one app is tried each night; every app is meant to be tried within a month)
function testOf(name, status, now) {
  const rec = status && status.rehearsal && status.rehearsal.apps && status.rehearsal.apps.map && status.rehearsal.apps.map[name];
  if (!rec) return { state: 'notyet', text: 'Not tried yet. One app is tried each night.' };
  if (rec.result === 'skipped') return { state: 'cannot', text: rec.message || 'Cannot be tried on this NAS.', finished: rec.finished };
  if (rec.result === 'failed') return { state: 'failed', text: rec.message || 'The last practice restore failed.', finished: rec.finished };
  const t = testState({ result: 'ok', finished: rec.finished }, 30, now);
  return { state: t.state, text: rec.message || '', finished: rec.finished, dataOnly: rec.result === 'data_only' };
}

export function buildApps({ updates, status, settings }) {
  const now = nowOf(status); const list = (updates && updates.containers) || [];
  const policies = (status && status.snapshots && status.snapshots.summary && status.snapshots.summary.policies) || [];
  const history = (updates && updates.history) || [];
  const cfgU = (settings && settings.updates) || {};
  const apps = list.map((c) => {
    const mine = history.filter((h) => h.container === c.name);
    const lastDone = mine.find((h) => h.state === 'ok' || h.state === 'failed') || null;
    const undo = undoOf(c.folders || [], policies, now); const test = testOf(c.name, status, now);
    const mode = (cfgU.containers && cfgU.containers[c.name] && cfgU.containers[c.name].mode) || cfgU.default_mode || 'notify';
    const update = { available: c.status === 'available', status: c.status, can: !!c.can_update, blocked: c.blocked_because || '' };
    const attention = (lastDone && lastDone.state === 'failed') || test.state === 'failed' || undo.state === 'late' || (update.available && !update.can);
    return { name: c.name, image: c.image, state: c.state, version: c.version || '', created: c.created, source: c.source, method: c.method, reason: c.reason, mosNoAutoupdate: c.mos_no_autoupdate,
      folders: c.folders || [], dependants: c.dependants || [], update, mode, undo, test, history: mine, lastDone, attention: !!attention };
  });
  const order = { available: 0, unknown: 1, current: 2, local: 3 };
  apps.sort((a, b) => ((order[a.update.status] ?? 4) - (order[b.update.status] ?? 4)) || a.name.localeCompare(b.name));
  // undo-point folders that belong to no app
  const owned = apps.flatMap((a) => a.folders);
  const other = policies.filter((p) => p.enabled !== false && !owned.some((f) => under(p.path, f) || under(f, p.path))).map((p) => ({ id: p.id, name: p.path.split('/').filter(Boolean).pop(), path: p.path, count: p.count || 0 }));
  return { apps, other, ready: apps.filter((a) => a.update.available).length, attention: apps.filter((a) => a.attention).length };
}

// where an update has got to, from the step text and the percentage the engine publishes: 1 download, 2 stop, 3 undo point, 4 start and check
export function updateStage(step, pct) {
  const s = (step || '').toLowerCase();
  if (/healthy|waiting for|starting .* from/.test(s)) return 4;
  if (/snapshot/.test(s)) return 3;
  if (/stopped|stopping/.test(s)) return 2;
  if (/download|keeping the current image/.test(s)) return 1;
  if (typeof pct === 'number') return pct >= 80 ? 4 : pct >= 60 ? 3 : pct >= 40 ? 2 : 1;
  return 1;
}
export const STAGES = ['Download', 'Stop', 'Undo point', 'Start and check'];
