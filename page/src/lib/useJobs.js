// One shared poller for the running jobs (the chip on every page, the sheet and the Media page read the same state).
import { ref, computed } from 'vue';
import { fetchStatus } from '../status.js';
import { listJobs, quiet } from './jobs.js';

const rows = ref([]); const quietSec = ref({}); const nowIso = ref(''); const seen = {};
let timer = null; let users = 0; let fast = false; let inflight = null; let lastAt = 0;

function poll() {   // one request at a time,
  if (inflight) return inflight;
  inflight = pollNow().finally(() => { inflight = null; lastAt = Date.now(); });
  return inflight;
}
async function pollNow() {
  try {
    const s = await fetchStatus(); if (!s) return;
    rows.value = listJobs(s); nowIso.value = s.now || ''; quietSec.value = quiet(seen, rows.value, Date.now());
    const want = rows.value.length > 0; if (want !== fast) { fast = want; schedule(); }
  } catch (e) { /* keep the last list */ }
}
function schedule() { clearInterval(timer); timer = setInterval(poll, fast ? 5000 : 30000); }
export function useJobs() {
  users++; poll(); if (users === 1) schedule();
  const stop = () => { users--; if (users === 0) { clearInterval(timer); timer = null; } };
  return { rows, quietSec, nowIso, count: computed(() => rows.value.length), refresh: poll, stop };
}
