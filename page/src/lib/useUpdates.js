// useUpdates.js - everything the Apps pages need to read and do about app updates (shared by the list and the app page).
import { ref, reactive, computed, onBeforeUnmount } from 'vue';
import { fetchUpdates, fetchStatus, fetchSettings, saveSettings, doAction } from '../status.js';
import { buildApps } from './apps.js';

export function useUpdates() {
  const data = ref(null); const cfg = ref(null); const stat = ref(null); const error = ref('');
  const checking = ref(false); const note = ref(null);
  const run = reactive({ name: '', kind: '', step: '', pct: null, log: [], result: null });   // the update or undo that is running or just finished
  const optNote = ref(null);
  const model = computed(() => buildApps({ updates: data.value, status: stat.value, settings: cfg.value }));
  const confirm = reactive({ open: false, app: null });
  const allConfirm = reactive({ open: false, apps: [], others: [] });
  const queue = reactive({ active: false, names: [], index: 0, done: [], stopped: '' });
  const running = computed(() => (run.kind && !run.result ? run.name : ''));

  async function load() {
    try {
      const [d, c, st] = await Promise.all([fetchUpdates(), fetchSettings(), fetchStatus().catch(() => null)]);
      data.value = d; cfg.value = c; stat.value = st; error.value = '';
    } catch (e) { error.value = `Could not read the app list: ${e.message || e}`; }
  }
  async function mutate(fn) { const cur = await fetchSettings(); cur.updates = cur.updates || {}; cur.updates.containers = cur.updates.containers || {}; fn(cur.updates); await saveSettings(cur); cfg.value = cur; }
  async function setMode(name, mode) {
    try { await mutate((u) => { u.containers[name] = { ...(u.containers[name] || {}), mode }; }); optNote.value = { ok: true, text: 'Saved.' }; }
    catch (e) { optNote.value = { ok: false, text: `Could not save: ${e.message || e}` }; }
  }
  const act = async (action, label, t) => doAction(await fetchSettings(), action, label, t || 900000);
  async function check() {
    checking.value = true; note.value = null;
    try { const r = await act({ type: 'update_check' }, 'Check for updates', 600000); if (r.state !== 'ok') note.value = { ok: false, text: r.message }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; }
    checking.value = false; await load();
  }

  let poll;
  const logOf = (h) => (h && (h.state === 'rolled_back' && h.rollback_log && h.rollback_log.length ? h.rollback_log : h.log)) || [];
  const logText = (l) => l.map((e) => `${(e.t || '').slice(11, 19)}  ${e.m}`).join('\n');
  async function pull(name) { try { const st = await fetchStatus(); const r = st.updates && st.updates.run; if (r && r.container === name) { run.step = r.step || run.step; run.pct = typeof r.pct === 'number' ? r.pct : null; run.log = r.log || run.log; } } catch (e) { /* keep waiting */ } }
  function watch(name) { stopWatch(); poll = setInterval(() => pull(name), 2000); }
  function stopWatch() { if (poll) clearInterval(poll); poll = null; }
  // when the run is over, show its whole log: the finished entry in the history has it
  async function finish(name) { stopWatch(); await pull(name); await load(); const h = ((data.value && data.value.history) || []).filter((r) => r.container === name).pop(); const l = logOf(h); if (l.length > run.log.length) run.log = l; }
  async function go(kind, name, action, label) {
    Object.assign(run, { name, kind, step: '', pct: null, log: [], result: null }); watch(name);
    let res; try { res = await act(action, label, 3600000); } catch (e) { res = { state: 'failed', message: String(e.message || e) }; }
    await finish(name); run.result = res; return res;
  }
  const update = (name) => go('update', name, { type: 'update_run', container: name }, `Update ${name}`);
  // "Undo update" keeps the data as it is now in a hidden folder, so no typing is needed to confirm it
  const rollback = (name, mode) => go('rollback', name, { type: 'update_rollback', container: name, mode, confirm: mode === 'both' ? 'ROLLBACK' : '' }, `Undo the update of ${name}`);
  const dismissRun = () => { Object.assign(run, { name: '', kind: '', result: null, step: '', pct: null, log: [] }); Object.assign(queue, { names: [], done: [], stopped: '' }); };
  const testRestore = (name) => act({ type: 'rehearse_app', container: name }, `Practice restore of ${name}`, 1800000);
  // one tap starts an update; it only asks first when other apps have to stop with it
  function request(a) { if (a.dependants.length) { Object.assign(confirm, { open: true, app: a }); return; } update(a.name); }
  function confirmGo() { const a = confirm.app; confirm.open = false; if (a) update(a.name); }
  // update every app that has one waiting, one at a time, each with its own undo point; stop at the first problem
  function requestAll() {
    const apps = model.value.apps.filter((a) => a.update.available && a.update.can); const names = apps.map((a) => a.name);
    if (apps.length < 2) return;
    Object.assign(allConfirm, { open: true, apps, others: [...new Set(apps.flatMap((a) => a.dependants))].filter((d) => !names.includes(d)) });
  }
  async function allGo() {
    const names = allConfirm.apps.map((a) => a.name); allConfirm.open = false;
    Object.assign(queue, { active: true, names, index: 0, done: [], stopped: '' });
    for (let i = 0; i < names.length; i++) {
      queue.index = i; const r = await update(names[i]);
      if (!r || r.state !== 'ok') { queue.stopped = `${names[i]}: ${(r && r.message) || 'it did not finish'}`; break; }
      queue.done.push(names[i]);
    }
    queue.active = false;
  }
  onBeforeUnmount(stopWatch);
  return { allConfirm, queue, requestAll, allGo, confirm, request, confirmGo, data, cfg, stat, error, checking, note, run, running, optNote, model, load, setMode, check, update, rollback, dismissRun, testRestore, logOf, logText };
}
