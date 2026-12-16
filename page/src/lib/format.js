export function fmtBytes(n) {
  if (n == null || Number.isNaN(+n)) return '-';
  n = +n;
  if (n >= 1e12) return `${(n / 1e12).toFixed(1)} TB`;
  if (n >= 1e9) return `${(n / 1e9).toFixed(1)} GB`;
  if (n >= 1e6) return `${(n / 1e6).toFixed(0)} MB`;
  if (n >= 1e3) return `${Math.round(n / 1e3)} kB`;
  return `${n} B`;
}
export const fmtTime = (iso) => (iso ? new Date(iso).toLocaleString() : 'never');
