// Friendly schedule <-> cron. The page shows "Every day at 03:30"; the engine and MOS cron use the cron text.
export const WEEKDAYS = [
  { v: 1, t: 'Mon' }, { v: 2, t: 'Tue' }, { v: 3, t: 'Wed' }, { v: 4, t: 'Thu' }, { v: 5, t: 'Fri' }, { v: 6, t: 'Sat' }, { v: 0, t: 'Sun' },
];
export const FREQUENCIES = [
  { v: 'daily', t: 'Every day' }, { v: 'weekdays', t: 'On chosen days of the week' },
  { v: 'monthly', t: 'Once a month' }, { v: 'hours', t: 'Every few hours' }, { v: 'custom', t: 'Custom (cron)' },
];
const pad = (n) => String(n).padStart(2, '0');
const isInt = (s) => /^\d+$/.test(s);

// cron text -> a spec the form understands (falls back to custom for anything unusual)
export function fromCron(cron) {
  const c = (cron || '').trim();
  if (c === '@reboot') return { freq: 'custom', cron: c };
  const f = c.split(/\s+/);
  if (f.length !== 5) return { freq: 'custom', cron: c };
  const [mi, h, dom, mon, dow] = f;
  if (isInt(mi) && isInt(h) && dom === '*' && mon === '*') {
    if (dow === '*') return { freq: 'daily', hour: +h, minute: +mi };
    if (/^[0-7](,[0-7])*$/.test(dow)) return { freq: 'weekdays', hour: +h, minute: +mi, days: dow.split(',').map((d) => (+d === 7 ? 0 : +d)) };
  }
  if (isInt(mi) && isInt(h) && isInt(dom) && mon === '*' && dow === '*') return { freq: 'monthly', hour: +h, minute: +mi, dom: +dom };
  if (isInt(mi) && /^\*\/\d+$/.test(h) && dom === '*' && mon === '*' && dow === '*') return { freq: 'hours', minute: +mi, every: +h.slice(2) };
  return { freq: 'custom', cron: c };
}

export function toCron(s) {
  switch (s.freq) {
    case 'daily': return `${s.minute} ${s.hour} * * *`;
    case 'weekdays': return `${s.minute} ${s.hour} * * ${(s.days && s.days.length ? [...s.days].sort((a, b) => a - b) : [0]).join(',')}`;
    case 'monthly': return `${s.minute} ${s.hour} ${s.dom || 1} * *`;
    case 'hours': return `${s.minute} */${s.every || 6} * * *`;
    default: return (s.cron || '').trim();
  }
}

export function describe(s) {
  const t = `${pad(s.hour ?? 0)}:${pad(s.minute ?? 0)}`;
  const dn = { 0: 'Sunday', 1: 'Monday', 2: 'Tuesday', 3: 'Wednesday', 4: 'Thursday', 5: 'Friday', 6: 'Saturday' };
  switch (s.freq) {
    case 'daily': return `Every day at ${t}`;
    case 'weekdays': return `Every ${(s.days || []).slice().sort((a, b) => ((a + 6) % 7) - ((b + 6) % 7)).map((d) => dn[d]).join(', ') || '(choose days)'} at ${t}`;
    case 'monthly': return `On day ${s.dom || 1} of every month at ${t}`;
    case 'hours': return `Every ${s.every || 6} hours, at ${pad(s.minute ?? 0)} minutes past`;
    default: {
      if (s.cron === '@reboot') return 'Every time the NAS starts';
      const c = String(s.cron || '');
      let m = c.match(/^\*\/(\d+) \* \* \* \*$/); if (m) return `Every ${m[1]} minutes`;
      if (c === '* * * * *') return 'Every minute';
      m = c.match(/^(\d+) \* \* \* \*$/); if (m) return `Every hour, at ${pad(m[1])} minutes past`;
      return 'Custom schedule';
    }
  }
}

// ---- next run times (5-field cron, numbers, lists, ranges, */n) --------------------------------------------
function field(spec, min, max) {
  const out = new Set();
  for (const part of spec.split(',')) {
    const [rng, stepS] = part.split('/'); const step = stepS ? +stepS : 1;
    let lo = min; let hi = max;
    if (rng !== '*') { const [a, b] = rng.split('-'); lo = +a; hi = b !== undefined ? +b : (stepS ? max : +a); }
    if (Number.isNaN(lo) || Number.isNaN(hi) || Number.isNaN(step) || step < 1 || lo < min || hi > max || lo > hi) return null;
    for (let v = lo; v <= hi; v += step) out.add(v);
  }
  return out;
}
export function validCron(cron) {
  const c = (cron || '').trim();
  if (c === '@reboot') return true;
  const f = c.split(/\s+/);
  if (f.length !== 5) return false;
  return [field(f[0], 0, 59), field(f[1], 0, 23), field(f[2], 1, 31), field(f[3], 1, 12), field(f[4], 0, 7)].every((x) => x && x.size > 0);
}
export function nextRuns(cron, count = 3, from = new Date()) {
  if (!validCron(cron) || cron.trim() === '@reboot') return [];
  const f = cron.trim().split(/\s+/);
  const mi = field(f[0], 0, 59); const h = field(f[1], 0, 23); const dom = field(f[2], 1, 31); const mon = field(f[3], 1, 12); const dowRaw = field(f[4], 0, 7);
  const dow = new Set([...dowRaw].map((d) => d % 7));
  const domStar = f[2] === '*'; const dowStar = f[4] === '*';
  const out = []; const d = new Date(from); d.setSeconds(0, 0); d.setMinutes(d.getMinutes() + 1);
  for (let i = 0; i < 366 * 24 * 60 && out.length < count; i++, d.setMinutes(d.getMinutes() + 1)) {
    if (!mi.has(d.getMinutes()) || !h.has(d.getHours()) || !mon.has(d.getMonth() + 1)) continue;
    const domOk = dom.has(d.getDate()); const dowOk = dow.has(d.getDay());
    const dayOk = domStar && dowStar ? true : domStar ? dowOk : dowStar ? domOk : (domOk || dowOk);   // cron: either, when both are restricted
    if (dayOk) out.push(new Date(d));
  }
  return out;
}
