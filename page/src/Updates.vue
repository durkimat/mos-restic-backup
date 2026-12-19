<template>
  <div>
    <p class="text-body-2 mb-4">
      Keeps your apps up to date safely. Before an app is updated, its data folders are <b>snapshotted</b> and its current version is kept, so a bad update can be undone with one click.
      The app is stopped for the update (and any app that shares its network, such as those behind the VPN), then started from the new version and checked until it is healthy.
    </p>
    <v-alert v-if="error" type="error" variant="tonal" class="mb-4">{{ error }}</v-alert>
    <v-alert v-if="data && data.mos_auto_update" type="warning" variant="tonal" class="mb-4" data-test="mos-auto">
      MOS's own automatic container update is switched on (Docker settings). It updates whole stacks without taking a snapshot first, so it bypasses the safety net here. Turn it off there and update from this tab instead.
    </v-alert>
    <v-alert v-for="(a, k) in updateAlerts" :key="k" type="warning" variant="tonal" class="mb-3" data-test="update-alert">{{ a.message }}</v-alert>
    <v-card class="pa-4 mb-4" data-test="options">
      <h3 class="mb-2">Automatic checking</h3>
      <v-switch v-model="opt.enabled" color="primary" density="compact" hide-details label="Look for updates every day and tell me" data-test="opt-enabled" @update:model-value="saveOpts" />
      <div class="text-caption ml-12 mb-2">{{ opt.enabled ? `Runs ${scheduleText}. Change the time under Setup, When.` : 'Off. Nothing runs by itself; you can still check and update by hand below.' }} Apps set to "update automatically" below are updated in this run, one at a time, each with a snapshot first.</div>
      <v-switch v-model="opt.autoRollback" color="primary" density="compact" hide-details label="Undo an automatic update by itself if the app does not start properly" data-test="opt-rollback" @update:model-value="saveOpts" />
      <div class="text-caption ml-12 mb-2">The app goes back to the old version and its data as it was before the update. That version is not tried again until a newer one appears.</div>
      <v-switch v-model="opt.notify" color="primary" density="compact" hide-details label="Send me a MOS notification" data-test="opt-notify" @update:model-value="saveOpts" />
      <div class="text-caption ml-12">Once for each new version, and for every automatic update or rollback.</div>
      <div v-if="lastRun" class="text-caption mt-2" data-test="last-run">Last scheduled run {{ ago(lastRun.time) }}: {{ lastRunText }}</div>
      <div v-if="optNote" class="text-caption mt-2" :class="optNote.ok ? 'text-success' : 'text-error'">{{ optNote.text }}</div>
    </v-card>
    <div class="d-flex align-center flex-wrap mb-3" style="gap: 8px 12px">
      <v-btn color="primary" variant="flat" :loading="checking" data-test="check" @click="check">Check for updates</v-btn>
      <span class="text-caption" data-test="checked">{{ data && data.checked ? `Last checked ${ago(data.checked)}. ${waiting} waiting.` : 'Not checked yet.' }}</span>
    </div>
    <v-alert v-if="note" :type="note.ok ? 'success' : 'error'" variant="tonal" class="mb-3" closable data-test="note" @click:close="note = null">{{ note.text }}</v-alert>

    <v-row>
      <v-col v-for="c in rows" :key="c.name" cols="12" md="6">
        <v-card class="pa-4 h-100" data-test="container">
          <div class="d-flex align-center flex-wrap mb-1" style="gap: 4px 8px">
            <strong>{{ c.name }}</strong><v-spacer />
            <v-chip size="x-small" :color="chip(c).color" variant="tonal" :data-test="'chip-' + c.name">{{ chip(c).text }}</v-chip>
          </div>
          <div class="text-caption path">{{ c.image }}<span v-if="c.method && c.method !== 'none'" class="ml-1" data-test="method">· {{ { compose: 'from a compose file', mos: 'from a MOS template' }[c.method] }}</span></div>
          <div class="text-body-2 mt-1">
            <span v-if="c.version">Version <b>{{ c.version }}</b>. </span><span v-if="c.created">Image from {{ day(c.created) }}.</span>
            <a v-if="c.source && c.status === 'available'" :href="c.source + '/releases'" target="_blank" rel="noopener" class="ml-1">What changed</a>
          </div>
          <div v-if="c.reason" class="text-caption mt-1">{{ c.reason }}</div>
          <div v-if="c.status === 'available'" class="text-caption mt-1">
            <template v-if="c.can_update">
              {{ c.folders.length ? `Its data (${c.folders.map(base).join(', ')}) is snapshotted first.` : 'It keeps no data of its own to snapshot.' }}
              <span v-if="c.dependants.length"> Also stopped for a moment: {{ c.dependants.join(', ') }}.</span>
            </template>
            <span v-else class="text-warning" data-test="blocked">Cannot be updated here: {{ c.blocked_because }}.</span>
          </div>
          <div v-if="last(c.name)" class="text-caption mt-1" data-test="last-update">
            Last update {{ ago(last(c.name).finished) }}: {{ last(c.name).version_from || 'previous' }} → {{ last(c.name).version_to || 'new' }}
            <b v-if="last(c.name).state === 'failed'" class="text-error"> (it did not start properly)</b>
          </div>
          <v-select :model-value="modeOf(c.name)" :items="modeItems" density="compact" hide-details class="mt-3" label="When an update is available" :data-test="'mode-' + c.name" @update:model-value="setMode(c.name, $event)" />
          <div v-if="modeOf(c.name) === 'auto' && c.mos_no_autoupdate" class="text-caption text-warning mt-1">MOS holds this one back (no_autoupdate), so it is only announced.</div>
          <div class="d-flex flex-wrap mt-3" style="gap: 6px">
            <v-btn v-if="c.status === 'available' && c.can_update" size="small" color="primary" variant="flat" :disabled="!!running" data-test="update" @click="openUpdate(c)">Update…</v-btn>
            <v-btn v-if="last(c.name)" size="small" variant="outlined" :disabled="!!running" data-test="rollback" @click="openRollback(c)">Roll back…</v-btn>
          </div>
        </v-card>
      </v-col>
    </v-row>
    <div v-if="data && !rows.length" class="text-body-2">No containers found.</div>

    <h3 class="text-subtitle-1 mt-6 mb-2">History</h3>
    <div v-if="!(data && data.history && data.history.length)" class="text-body-2">Nothing has been updated from here yet.</div>
    <div v-for="h in (data && data.history) || []" :key="h.id" class="row-item" data-test="history-row">
      <div><b>{{ h.container }}</b> {{ h.version_from || '?' }} → {{ h.version_to || '?' }}<span class="text-caption"> · {{ ago(h.finished) }}</span></div>
      <div class="d-flex align-center ga-2">
        <v-btn v-if="logOf(h).length" size="x-small" variant="text" data-test="history-log-toggle" @click="openLog = openLog === h.id ? '' : h.id">{{ openLog === h.id ? 'Hide log' : 'Show log' }}</v-btn>
        <v-chip size="x-small" variant="tonal" :color="{ ok: 'success', failed: 'error', rolled_back: 'info', expired: undefined }[h.state]">{{ { ok: 'updated', failed: 'did not start', rolled_back: 'rolled back', expired: 'old' }[h.state] || h.state }}</v-chip>
      </div>
      <pre v-if="openLog === h.id" class="runlog w-100" data-test="history-log">{{ logText(logOf(h)) }}</pre>
    </div>

    <!-- update -->
    <v-dialog v-model="ud.open" max-width="560" :fullscreen="xs" persistent>
      <v-card v-if="ud.c">
        <v-card-title class="text-wrap">Update {{ ud.c.name }}?</v-card-title>
        <v-card-text>
          <ol class="text-body-2 pl-4 mb-3">
            <li>The new image is downloaded first. Nothing changes if that fails.</li>
            <li>{{ ud.c.name }}{{ ud.c.dependants.length ? ` and ${ud.c.dependants.join(', ')}` : '' }} {{ ud.c.dependants.length ? 'are' : 'is' }} stopped.</li>
            <li>{{ ud.c.folders.length ? `Its data (${ud.c.folders.map(base).join(', ')}) is snapshotted.` : 'There is no data folder to snapshot.' }}</li>
            <li>It is started from the new version and checked until healthy (up to a few minutes).</li>
          </ol>
          <div class="text-body-2">The previous version and the snapshot are kept so you can roll back. This needs a minute or two of downtime.</div>
          <div v-if="ud.running" class="mt-3"><v-progress-linear :indeterminate="pct === null" :model-value="pct || 0" class="mb-1" data-test="pct" /><div class="text-caption" data-test="step">{{ step || 'Starting…' }}</div></div>
          <pre v-if="ud.running || ud.result" v-show="runlog.length" class="runlog mt-2" data-test="update-log">{{ logText(runlog) }}</pre>
          <v-alert v-if="ud.result" :type="ud.result.state === 'ok' ? 'success' : 'error'" variant="tonal" class="mt-3" data-test="update-result">{{ ud.result.message }}</v-alert>
        </v-card-text>
        <v-card-actions><v-spacer />
          <v-btn :disabled="ud.running" @click="ud.open = false">{{ ud.result ? 'Close' : 'Cancel' }}</v-btn>
          <v-btn v-if="!ud.result" color="primary" variant="flat" :loading="ud.running" data-test="update-go" @click="runUpdate">Update now</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>

    <!-- rollback -->
    <v-dialog v-model="rd.open" max-width="560" :fullscreen="xs" persistent>
      <v-card v-if="rd.c">
        <v-card-title class="text-wrap">Roll {{ rd.c.name }} back?</v-card-title>
        <v-card-text>
          <div class="text-body-2 mb-2">Goes back to <b>{{ rd.rec.version_from || 'the previous version' }}</b>, from the update {{ ago(rd.rec.finished) }}.</div>
          <v-radio-group v-model="rd.mode" density="compact" hide-details>
            <v-radio value="both" label="Everything: the old version and its data as it was before the update" data-test="rb-both" />
            <v-radio value="image" label="The old version only, keep the data as it is now" data-test="rb-image" />
          </v-radio-group>
          <v-alert v-if="rd.mode === 'both'" type="warning" variant="tonal" density="compact" class="mt-2">
            Anything the app saved since the update is undone. The data as it is now is kept in a hidden folder (see the Snapshots tab) until you remove it.
          </v-alert>
          <v-text-field v-if="rd.mode === 'both'" v-model="rd.confirm" density="compact" hide-details class="mt-2" label="Type ROLLBACK to confirm" data-test="rb-confirm" />
          <div v-if="rd.running" class="mt-3"><v-progress-linear indeterminate class="mb-1" /><div class="text-caption">{{ step || 'Working…' }}</div></div>
          <pre v-if="rd.running || rd.result" v-show="runlog.length" class="runlog mt-2" data-test="rollback-log">{{ logText(runlog) }}</pre>
          <v-alert v-if="rd.result" :type="rd.result.state === 'ok' ? 'success' : 'error'" variant="tonal" class="mt-3" data-test="rollback-result">{{ rd.result.message }}</v-alert>
        </v-card-text>
        <v-card-actions><v-spacer />
          <v-btn :disabled="rd.running" @click="rd.open = false">{{ rd.result ? 'Close' : 'Cancel' }}</v-btn>
          <v-btn v-if="!rd.result" color="error" variant="flat" :loading="rd.running" :disabled="rd.mode === 'both' && rd.confirm !== 'ROLLBACK'" data-test="rollback-go" @click="runRollback">Roll back</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>
  </div>
</template>

<script setup>
import { ref, reactive, computed, onMounted, onBeforeUnmount } from 'vue';
import { useDisplay } from 'vuetify';
import { fetchUpdates, fetchStatus, fetchSettings, saveSettings, doAction, ago } from './status.js';
import { fromCron, describe } from './lib/schedule.js';

const { xs } = useDisplay();
const data = ref(null); const error = ref(''); const checking = ref(false); const note = ref(null); const step = ref(''); const running = ref(''); const runlog = ref([]); const pct = ref(null); const openLog = ref('');
const opt = reactive({ enabled: false, autoRollback: true, notify: true }); const optNote = ref(null); const cfg = ref(null); const stat = ref(null);
const modeItems = [{ value: 'notify', title: 'Tell me only' }, { value: 'auto', title: 'Update automatically' }, { value: 'pinned', title: 'Never (stay on this version)' }];
const modeOf = (name) => ((cfg.value && cfg.value.updates && cfg.value.updates.containers && cfg.value.updates.containers[name] && cfg.value.updates.containers[name].mode) || (cfg.value && cfg.value.updates && cfg.value.updates.default_mode) || 'notify');
const scheduleText = computed(() => { const c = cfg.value && cfg.value.schedule && cfg.value.schedule.updates; return c ? describe(fromCron(c)).toLowerCase() : 'daily'; });
const updateAlerts = computed(() => Object.fromEntries(Object.entries((stat.value && stat.value.alerts) || {}).filter(([k]) => k.startsWith('update_'))));
const lastRun = computed(() => stat.value && stat.value.updates && stat.value.updates.last_run);
const lastRunText = computed(() => { const r = lastRun.value; if (!r) return ''; const p = []; if (r.updated.length) p.push(`updated ${r.updated.join(', ')}`); if (r.rolled_back.length) p.push(`rolled back ${r.rolled_back.join(', ')}`); if (r.failed.length) p.push(`needs attention: ${r.failed.join(', ')}`); if (r.available.length) p.push(`announced ${r.available.join(', ')}`); return p.join('; ') || 'nothing to do'; });
const ud = reactive({ open: false, c: null, running: false, result: null });
const rd = reactive({ open: false, c: null, rec: null, mode: 'both', confirm: '', running: false, result: null });
const base = (p) => p.split('/').filter(Boolean).pop();
const day = (iso) => new Date(iso).toLocaleDateString([], { day: 'numeric', month: 'short', year: 'numeric' });
const order = { available: 0, unknown: 1, current: 2, local: 3 };
const rows = computed(() => [...((data.value && data.value.containers) || [])].sort((a, b) => (order[a.status] - order[b.status]) || a.name.localeCompare(b.name)));
const waiting = computed(() => { const n = rows.value.filter((c) => c.status === 'available').length; return n ? `${n} update${n === 1 ? '' : 's'}` : 'No updates'; });
const chip = (c) => ({ available: { text: 'Update available', color: 'warning' }, current: { text: 'Up to date', color: 'success' }, local: { text: 'Built here', color: undefined }, unknown: { text: 'Could not check', color: 'error' } }[c.status] || { text: c.status });
// the newest update of a container that can still be undone
const last = (name) => { const h = ((data.value && data.value.history) || []).find((r) => r.container === name && (r.state === 'ok' || r.state === 'failed')); return h || null; };

async function load() {
  try {
    const [d, c, st] = await Promise.all([fetchUpdates(), fetchSettings(), fetchStatus().catch(() => null)]);
    data.value = d; cfg.value = c; stat.value = st; error.value = '';
    const u = c.updates || {}; Object.assign(opt, { enabled: !!u.enabled, autoRollback: u.auto_rollback !== false, notify: u.notify !== false });
  } catch (e) { error.value = `Could not read the update list: ${e.message || e}`; }
}
async function mutate(fn) { const cur = await fetchSettings(); cur.updates = cur.updates || {}; cur.updates.containers = cur.updates.containers || {}; fn(cur.updates); await saveSettings(cur); cfg.value = cur; }
async function saveOpts() {
  try { await mutate((u) => { u.enabled = opt.enabled; u.auto_rollback = opt.autoRollback; u.notify = opt.notify; }); optNote.value = { ok: true, text: 'Saved.' }; }
  catch (e) { optNote.value = { ok: false, text: `Could not save: ${e.message || e}` }; }
}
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
async function pullRun(name) { try { const st = await fetchStatus(); const r = st.updates && st.updates.run; if (r && r.container === name) { step.value = r.step || step.value; pct.value = typeof r.pct === 'number' ? r.pct : null; runlog.value = r.log || runlog.value; } } catch (e) { /* keep waiting */ } }
function watch(name) { stopWatch(); runlog.value = []; pct.value = null; poll = setInterval(() => pullRun(name), 2000); }
// when the run is over, show its whole log: the finished entry in the history has it (a run that stopped early leaves it in the status)
async function finishRun(name) { stopWatch(); await pullRun(name); await load(); const h = ((data.value && data.value.history) || []).filter((r) => r.container === name).pop(); const l = logOf(h); if (l.length > runlog.value.length) runlog.value = l; }
function stopWatch() { if (poll) clearInterval(poll); poll = null; }
onBeforeUnmount(stopWatch);

function openUpdate(c) { Object.assign(ud, { open: true, c, running: false, result: null }); step.value = ''; runlog.value = []; }
async function runUpdate() {
  ud.running = true; running.value = ud.c.name; watch(ud.c.name);
  try { ud.result = await act({ type: 'update_run', container: ud.c.name }, `Update ${ud.c.name}`, 3600000); } catch (e) { ud.result = { state: 'failed', message: String(e.message || e) }; }
  await finishRun(ud.c.name); ud.running = false; running.value = '';
}
function openRollback(c) { Object.assign(rd, { open: true, c, rec: last(c.name), mode: 'both', confirm: '', running: false, result: null }); step.value = ''; runlog.value = []; }
async function runRollback() {
  rd.running = true; running.value = rd.c.name; watch(rd.c.name);
  try { rd.result = await act({ type: 'update_rollback', container: rd.c.name, mode: rd.mode, confirm: rd.confirm }, `Roll back ${rd.c.name}`, 3600000); } catch (e) { rd.result = { state: 'failed', message: String(e.message || e) }; }
  await finishRun(rd.c.name); rd.running = false; running.value = '';
}
onMounted(load);
</script>

<style scoped>
.path { word-break: break-all; }
.runlog { font-size: 12px; line-height: 1.4; max-height: 220px; overflow: auto; white-space: pre-wrap; word-break: break-word; padding: 8px; border-radius: 4px; background: rgba(var(--v-theme-on-surface), 0.06); }
@media (max-width: 600px) { .runlog { max-height: 55vh; } }
.row-item { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 4px 12px; padding: 6px 0; border-top: 1px solid rgba(var(--v-border-color), 0.12); }
</style>
