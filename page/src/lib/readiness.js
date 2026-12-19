// Recovery readiness: for each way the NAS can fail, has the way back been proven recently?
// states: ok (proven recently) | stale (was proven, now overdue) | untested (never proven, or not built yet) | problem (a check failed)
import { snapshotHealth, scrubInfo, ago } from '../status.js';

const HOUR = 36e5; const DAY = 24 * HOUR;
const t = (iso) => (iso ? new Date(iso).getTime() : null);

// a proof that should repeat every `every` ms: ok within 1.5x, stale after
function proof(rec, every, now, label) {
  if (!rec || !rec.finished) return { state: 'untested', detail: `${label} has not run yet.`, proven: null };
  if (rec.result !== 'ok') return { state: 'problem', detail: rec.message || (rec.problems && rec.problems[0]) || `${label} failed.`, proven: null };
  const at = t(rec.finished);
  if (now - at > every * 1.5) return { state: 'stale', detail: `${label} last passed ${ago(rec.finished, new Date(now).toISOString())}; it is overdue.`, proven: rec.finished };
  return { state: 'ok', detail: '', proven: rec.finished };
}

export function readiness(s) {
  const now = s && s.now ? new Date(s.now).getTime() : Date.now();
  const f = (s && s.features) || {}; const items = [];
  const rh = (s && s.readiness && s.readiness.disks) || null;
  const reh = (s && s.rehearsal) || {};

  // 1. an app or its data goes wrong
  {
    const h = snapshotHealth(s); let st = 'untested'; let detail = h.text; let proven = null;
    if (h.level === 'ok') { st = 'ok'; proven = h.newest || null; detail = `${h.text} An app or folder can be put back from a snapshot in seconds.`; }
    else if (h.level === 'warn') st = 'stale'; else if (h.level === 'bad') st = 'problem';
    items.push({ id: 'apps', title: 'An app or its data goes wrong', state: st, detail, proven, how: 'Snapshots and update rollback' });
  }
  // 2. one disk fails
  {
    const reasons = []; let st = 'ok'; const bump = (l, why) => { reasons.push(why); if (l === 'problem' || (l === 'stale' && st === 'ok') || (l === 'untested' && st === 'ok')) st = l; };
    let proven = null;
    if (!rh) bump('untested', 'The disks have not been checked yet.');
    else {
      (rh.smart || []).filter((d) => !d.ok).forEach((d) => bump('problem', `${d.model || d.dev}: ${d.problem}`));
      (rh.pools || []).forEach((p) => {
        if (p.missing > 0 || p.present < p.devices) bump('problem', `${p.mount} is missing a disk`);
        else if (!/raid1|raid10|raid5|raid6|dup/i.test(p.data_profile || '')) bump('problem', `${p.mount} is not redundant (${p.data_profile || 'unknown'})`);
      });
      proven = rh.checked;
    }
    ((s && s.snapshots && s.snapshots.summary && s.snapshots.summary.pools) || []).forEach((p) => {
      if (p.device_errors > 0) bump('problem', `${p.mount}: the disks report errors`);
      const sc = scrubInfo(p, now);
      if (sc.level === 'bad') bump('problem', `${p.mount}: ${sc.text}`); else if (sc.level === 'warn') bump('stale', `${p.mount}: ${sc.text}`); else if (sc.level === 'none') bump('untested', `${p.mount}: ${sc.text}`);
    });
    items.push({ id: 'disk', title: 'One disk fails', state: st, detail: reasons.length ? reasons.join(' ') : 'Both disks of each pool are present, healthy and mirrored, and the last scrub was clean.', proven, how: 'Mirrored pools (raid1)', hardware: true });
  }
  // 3. a whole pool is lost
  items.push({ id: 'pool', title: 'A whole pool is lost', state: reh.apps ? proof(reh.apps, 8 * DAY, now, 'The app restore rehearsal').state : 'untested',
    detail: reh.apps ? proof(reh.apps, 8 * DAY, now, 'The app restore rehearsal').detail : 'Not rehearsed yet: restoring app data into a scratch volume and starting a copy of the app is the next thing to be built.', proven: reh.apps ? reh.apps.finished : null, how: 'Restore from the backups' });
  // 4. the boot flash dies
  {
    const sy = s && s.flash && s.flash.sync; const bt = s && s.boot_test;
    let st = 'untested'; let detail = 'The spare flash has never been booted as a test.'; let proven = null;
    if (!f.second_flash) detail = 'No spare boot flash is set up.';
    else if (!sy || sy.result !== 'ok') { st = 'problem'; detail = 'The spare boot flash is not in sync.'; }
    else if (now - t(sy.finished) > 48 * HOUR) { st = 'stale'; detail = `The spare flash was last synced ${ago(sy.finished, new Date(now).toISOString())}.`; }
    else detail = `The spare flash is in sync (${ago(sy.finished, new Date(now).toISOString())}). It has never been booted as a test.`;
    if (bt) { const p = proof(bt, 8 * DAY, now, 'The spare boot test'); if (p.state === 'ok') { st = 'ok'; detail = 'The spare flash is in sync and booted fine in the last test.'; proven = bt.finished; } else if (p.state !== 'untested') { st = p.state; detail = p.detail; } }
    items.push({ id: 'flash', title: 'The boot flash dies', state: st, detail, proven, how: 'Boot the spare flash' });
  }
  // 5. configuration restores exactly (nightly, local copy)
  {
    const r = reh.local; let p = proof(r, DAY, now, 'The nightly restore rehearsal');
    if (r && r.result === 'ok') p = { ...p, detail: p.state === 'ok' ? `All ${r.identical} files that could be compared came back identical${r.left_out ? `; ${r.left_out} file${r.left_out === 1 ? ' was' : 's were'} not in the backup` : ''}.` : p.detail };
    if (!r && s && s.features && s.features.rehearsal === false) p = { state: 'untested', detail: 'The nightly restore rehearsal is switched off.', proven: null };
    items.push({ id: 'config', title: 'Settings and the boot flash restore exactly', ...p, how: 'Nightly restore from the local backup' });
  }
  // 6. everything is lost (off-site)
  {
    const r = reh.cloud; let p = proof(r, 7 * DAY, now, 'The off-site restore rehearsal');
    if (r && r.result === 'ok' && p.state === 'ok') p = { ...p, detail: `Restored from the off-site copy and compared: ${r.identical} files identical.` };
    items.push({ id: 'offsite', title: 'Everything is lost', ...p, how: 'Restore from the off-site copy' });
  }
  return items;
}

// reasons the widget and the page header should show (only the new checks; snapshots and the spare flash already raise their own)
export function readinessReasons(s) {
  const out = [];
  readiness(s).forEach((i) => {
    if (!['config', 'offsite', 'disk'].includes(i.id)) return;
    if (i.state === 'problem') out.push({ level: 'bad', why: `${i.title}: ${i.detail}` });
    else if (i.state === 'stale') out.push({ level: 'warn', why: `${i.title}: ${i.detail}` });
  });
  return out;
}
