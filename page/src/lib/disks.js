// disks.js - the pools and disks of this NAS for the Home picture, from status.readiness.disks. Every disk is listed
// with its own state, so the picture keeps up with however many are fitted.
import { fmtMediaBytes } from './media.js';
import { scrubInfo, ago } from '../status.js';

// a pool's name as people say it: NVME_raid1 -> NVMe (how it is protected is written next to it)
export const nice = (n) => String(n || '').replace(/_raid\d+$/i, '').replace(/^nvme/i, 'NVMe');
export const LEVEL = { ok: 'Healthy', warn: 'Worth a look', bad: 'Problem', unknown: 'No health information' };
const RANK = { bad: 3, warn: 2, unknown: 1, ok: 0 };

export const diskFacts = (d) => [d.model, d.size_bytes ? fmtMediaBytes(d.size_bytes) : '', d.temp_c != null ? `${d.temp_c} °C` : '', d.wear_percent != null ? `${d.wear_percent}% worn` : ''].filter(Boolean).join(' · ');

function protection(g, fitted) {
  const prof = String(g.profile || '').toLowerCase();
  const parity = g.disks.some((d) => d.role === 'parity');
  if (parity) return { word: 'parity protected' };
  if (/^raid(1|10|1c3|1c4)$/.test(prof)) return { word: 'mirrored' };
  if (/^(raid5|raid6|raidz\d?|mirror)$/.test(prof)) return { word: 'protected' };
  // a btrfs pool with no second copy has always been reported as a problem; other kinds are only described
  if (g.type === 'btrfs' && /^(single|raid0)$/.test(prof)) return { word: 'not protected', bad: true };
  return { word: fitted > 1 ? 'no redundancy' : 'one disk' };
}

export function diskGroups(status) {
  const r = (status && status.readiness && status.readiness.disks) || {};
  const snap = (status && status.snapshots && status.snapshots.summary && status.snapshots.summary.pools) || [];
  const old = r.pools || [];
  // before the first disk check of this version there are only counts per pool
  const groups = r.groups || old.map((p) => ({ name: p.mount.split('/').pop(), type: 'btrfs', profile: p.data_profile, missing: p.missing, free_percent: null }));
  const all = r.all || old.flatMap((p) => Array.from({ length: p.present || 0 }, (_, i) => ({ dev: `/dev/${p.mount.split('/').pop()}-${i + 1}`, pool: p.mount.split('/').pop(), role: 'data', level: 'unknown', model: '', problem: '' })));
  const list = [...groups.map((g) => ({ ...g })), ...(all.some((d) => !d.pool) ? [{ name: '', type: 'none', missing: 0 }] : [])];
  return list.map((g) => {
    const x = snap.find((p) => p.mount === `/mnt/${g.name}`) || {}; const o = old.find((p) => p.mount === `/mnt/${g.name}`);
    g.disks = all.filter((d) => (d.pool || '') === g.name);
    const missing = Math.max(g.missing || 0, o ? Math.max(o.missing || 0, o.devices - o.present) : 0);
    const free = g.free_percent ?? x.free_percent ?? null;
    const pr = g.name ? protection(g, g.disks.length + missing) : { word: '' };
    const worst = g.disks.reduce((a, d) => (RANK[d.level] > RANK[a] ? d.level : a), 'ok');
    const errors = x.device_errors > 0;
    // how full it is, against the two levels set for this pool in MOS
    const used = free == null ? null : 100 - free;
    const full = used == null ? 'ok' : used >= (g.alert_percent || 90) ? 'bad' : used >= (g.warn_percent || 70) ? 'warn' : 'ok';
    // the MOS scrub: reading every block back to catch quiet damage
    const sc = g.name && x.scrub && (x.scrub.mos_schedule || x.scrub.started_epoch || x.scrub.status) ? scrubInfo(x, status && status.now ? new Date(status.now).getTime() : Date.now()) : null;
    const scrub = !sc ? null : sc.errors ? { level: 'bad', text: 'scrub found errors' } : sc.running ? { level: 'ok', text: 'scrub running' }
      : sc.level === 'warn' ? { level: 'warn', text: sc.last ? 'scrub overdue' : 'never scrubbed' } : { level: 'ok', text: sc.last ? `scrubbed ${ago(new Date(sc.last).toISOString(), status.now)}` : 'scrub scheduled' };
    const disk = missing || pr.bad || errors || worst === 'bad' ? 'bad' : worst === 'warn' ? 'warn' : 'ok';
    const level = [disk, full, scrub ? scrub.level : 'ok'].reduce((a, b) => (RANK[b] > RANK[a] ? b : a), 'ok');
    const word = missing ? 'disk missing' : pr.bad ? pr.word : disk === 'bad' ? 'disk problem' : disk === 'warn' ? 'check a disk'
      : full === 'bad' ? `nearly full, ${free}% free` : scrub && scrub.level === 'bad' ? scrub.text : full === 'warn' ? `filling up, ${free}% free` : scrub && scrub.level === 'warn' ? scrub.text : pr.word;
    return { ...g, key: g.name || 'none', label: g.name ? nice(g.name) : 'Not in a pool', missing, free, level, word, scrub, showFree: level === 'ok', fitted: g.disks.length, total: g.disks.length + missing, path: g.name ? `/mnt/${g.name}` : '' };
  });
}

// how to draw them: a full tray each, then small slots, then only the disks that need looking at
export const scale = (groups) => { const n = groups.reduce((a, g) => a + g.total, 0); return n <= 8 ? 'full' : n <= 24 ? 'mini' : 'summary'; };
