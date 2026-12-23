<template>
  <div>
    <v-alert v-if="error" type="error" variant="tonal" class="mb-4">{{ error }}</v-alert>
    <v-alert v-if="list && !list.pools.length" type="info" variant="tonal" class="mb-4" data-test="no-btrfs">
      None of your storage pools can take snapshots (they need the btrfs filesystem). Nothing here is needed on those pools.
    </v-alert>

    <v-alert v-for="p in fullPools" :key="p.mount" type="warning" variant="tonal" density="compact" class="mb-3">{{ p.mount }} has only {{ p.free_percent }}% free, so new undo points are paused.</v-alert>

    <div v-if="!list && !error" class="text-body-2">Reading the undo points…</div>
    <template v-if="list">
    <!-- folders with undo points -->
    <h3 class="text-subtitle-1 mb-2">Folders with undo points</h3>
    <v-expansion-panels v-if="policies.length" variant="accordion" multiple>
      <v-expansion-panel v-for="p in shownPolicies" :key="p.id" eager data-test="policy">
        <v-expansion-panel-title>
          <v-icon :color="levelColor[p.level]" size="small" class="mr-3" :aria-label="p.level">mdi-circle</v-icon>
          <span class="flex-grow-1" style="min-width: 0"><strong class="path">{{ p.name }}</strong><span class="d-block text-caption">{{ p.text }}{{ p.enabled === false ? ' (paused)' : '' }}</span></span>
        </v-expansion-panel-title>
        <v-expansion-panel-text>
          <div class="text-caption path mb-1">{{ p.path }}</div>
          <div class="text-caption mb-2">Every {{ p.every_hours }} h · keeps {{ keepText(p.keep) }}</div>
          <div class="d-flex flex-wrap" style="gap: 8px">
            <template v-if="p.is_subvolume">
              <v-btn color="primary" variant="tonal" prepend-icon="mdi-backup-restore" data-test="open-restore" @click="rd = { policy: p }">Get files back</v-btn>
              <v-btn variant="outlined" :loading="busy === 'now' + p.id" @click="snapNow(p)">Take one now</v-btn>
              <v-btn variant="text" prepend-icon="mdi-cog-outline" data-test="open-policy" @click="openPolicy(p)">Schedule</v-btn>
            </template>
            <v-btn v-else color="warning" variant="tonal" @click="openConvert(p.path, false)">Convert it first</v-btn>
          </div>
          <div v-if="notes[p.id]" class="text-caption mt-2" :class="notes[p.id].ok ? 'text-success' : 'text-error'">{{ notes[p.id].text }}</div>
        </v-expansion-panel-text>
      </v-expansion-panel>
    </v-expansion-panels>
    <v-btn v-if="quiet.length > 4" variant="text" size="small" class="mt-1" :append-icon="allFolders ? 'mdi-chevron-up' : 'mdi-chevron-down'" :aria-expanded="allFolders" data-test="all-folders" @click="allFolders = !allFolders">{{ allFolders ? 'Show fewer' : `Show the ${quiet.length} folders that are up to date` }}</v-btn>
    <v-alert v-if="!policies.length" type="info" variant="tonal">No folder has scheduled undo points yet. Convert an app folder below, or add a folder.</v-alert>

    <!-- not yet protected -->
    <h3 class="text-subtitle-1 mt-4 mb-2">App folders without undo points</h3>
    <v-card class="pa-2 mb-2">
      <div v-if="list && list.unconverted.length && auto" class="pa-3 pb-0 text-body-2" data-test="auto-note">Automatic protection is on: these are converted by the hourly job within the hour (waiting for the next run).</div>
      <div v-if="list && list.unconverted.length">
        <div v-for="u in list.unconverted" :key="u" class="row-item" data-test="unconverted">
          <div class="row-text"><strong>{{ u.split('/').pop() }}</strong><div class="text-caption path">{{ u }}</div></div>
          <v-btn size="small" variant="outlined" data-test="convert" @click="openConvert(u, true)">Protect it...</v-btn>
        </div>
      </div>
      <div v-else class="pa-3 text-body-2">Every folder in your app data folder already has undo points.</div>
    </v-card>
    <v-btn size="small" variant="outlined" prepend-icon="mdi-folder-plus-outline" @click="addPicker = true">Add another folder...</v-btn>
    </template>

    <!-- leftovers -->
    <template v-if="list && list.old_folders.length">
      <h3 class="text-subtitle-1 mt-6 mb-2">Left over from a conversion or rollback</h3>
      <v-alert type="info" variant="tonal" density="compact" class="mb-2">These are the folders as they were before. Keep them until you have checked that your apps work, then remove them to free the space.</v-alert>
      <v-btn v-if="list.old_folders.length > 3" variant="outlined" size="small" class="mb-2" :append-icon="allOld ? 'mdi-chevron-up' : 'mdi-chevron-down'" :aria-expanded="allOld" data-test="all-old" @click="allOld = !allOld">{{ allOld ? 'Hide them' : `Show the ${list.old_folders.length} old folders` }}</v-btn>
      <v-card v-if="allOld || list.old_folders.length <= 3" class="pa-2">
        <div v-for="o in list.old_folders" :key="o" class="row-item" data-test="old-folder">
          <div class="row-text text-body-2 path" :title="o"><strong>{{ oldName(o).name }}</strong><span v-if="oldName(o).when" class="d-block text-caption">kept {{ oldName(o).when }}</span><span class="d-block text-caption">{{ o }}</span></div>
          <v-btn size="small" color="error" variant="text" @click="oldDlg = { path: o, ok: false, result: null }">Remove...</v-btn>
        </div>
      </v-card>
    </template>
    <template v-if="list && list.unmanaged.length">
      <h3 class="text-subtitle-1 mt-6 mb-2">Undo points no schedule looks after</h3>
      <v-card class="pa-3 text-body-2"><div v-for="u in list.unmanaged" :key="u.id">{{ u.id }}: {{ u.count }} undo point(s) in {{ u.mount }}/.snapshots/rollback/{{ u.id }}</div></v-card>
    </template>

    <v-btn variant="text" size="small" class="mt-3" prepend-icon="mdi-harddisk" data-test="to-disks" @click="$emit('go', 'home/disks')">Disk checks are on the Disks page</v-btn>

    <FolderPicker v-model="addPicker" start="/mnt" title="Choose a folder to protect with undo points" @select="addFolder" />

    <!-- convert dialog -->
    <v-dialog v-model="conv.open" max-width="640" persistent :fullscreen="xs">
      <v-card class="pa-4" data-test="convert-dialog">
        <h3 class="mb-2">Protect {{ conv.path.split('/').pop() }} with undo points</h3>
        <v-progress-linear v-if="conv.loading" indeterminate class="mb-2" />
        <template v-if="conv.plan">
          <p class="text-body-2 mb-2">To take undo points, this folder has to become a <b>subvolume</b>. It looks and works exactly the same. It takes a few seconds: the data is not copied, only shared.</p>
          <ul class="text-body-2 mb-2 pl-4">
            <li>Size: <b>{{ bytes(conv.plan.size_bytes) }}</b>, {{ conv.plan.items.toLocaleString() }} items</li>
            <li v-if="conv.plan.apps.length">These apps are stopped for the swap and started again: <b>{{ conv.plan.apps.join(', ') }}</b></li>
            <li v-else>No running app uses this folder.</li>
            <li>The original is kept (hidden) until you remove it, so you can undo this.</li>
          </ul>
          <v-alert v-for="b in conv.plan.blockers" :key="b" type="error" variant="tonal" density="compact" class="mb-1">{{ b }}</v-alert>
          <v-alert v-for="w in conv.plan.warnings" :key="w" type="warning" variant="tonal" density="compact" class="mb-1">{{ w }}</v-alert>
          <v-checkbox v-if="conv.plan.ok" v-model="conv.policy" density="compact" hide-details label="Also take undo points automatically (every 6 hours, keeping a week or two)" />
        </template>
        <v-alert v-if="conv.result" :type="conv.result.state === 'ok' ? 'success' : 'error'" variant="tonal" class="mt-2" data-test="convert-result">{{ conv.result.message }}</v-alert>
        <div class="d-flex mt-3"><v-spacer />
          <v-btn variant="text" :disabled="conv.running" @click="conv.open = false">{{ conv.result ? 'Close' : 'Cancel' }}</v-btn>
          <v-btn v-if="!conv.result" color="primary" :disabled="!conv.plan || !conv.plan.ok" :loading="conv.running" data-test="convert-go" @click="convertGo">Convert</v-btn>
        </div>
      </v-card>
    </v-dialog>

    <!-- remove old folder -->
    <v-dialog :model-value="!!oldDlg" max-width="520" persistent :fullscreen="xs">
      <v-card v-if="oldDlg" class="pa-4">
        <h3 class="mb-2">Remove the old folder</h3>
        <p class="text-body-2 mb-2" style="word-break: break-all">{{ oldDlg.path }}</p>
        <v-checkbox v-model="oldDlg.ok" density="compact" hide-details label="I have checked that my apps work, the old folder is not needed" />
        <v-alert v-if="oldDlg.result" :type="oldDlg.result.state === 'ok' ? 'success' : 'error'" variant="tonal" class="mt-2">{{ oldDlg.result.message }}</v-alert>
        <div class="d-flex mt-3"><v-spacer />
          <v-btn variant="text" @click="oldDlg = null; load()">Close</v-btn>
          <v-btn v-if="!oldDlg.result" color="error" :disabled="!oldDlg.ok" :loading="oldDlg.running" @click="removeOld">Remove it</v-btn>
        </div>
      </v-card>
    </v-dialog>

    <!-- policy dialog -->
    <v-dialog :model-value="!!pd" max-width="560" persistent :fullscreen="xs">
      <v-card v-if="pd" class="pa-4" data-test="policy-dialog">
        <h3 class="mb-2">Undo points of {{ pd.name }}</h3>
        <v-switch v-model="pd.enabled" color="primary" density="compact" hide-details label="Take undo points on a schedule" />
        <v-select v-model="pd.every_hours" :items="everyItems" density="compact" hide-details label="Take one every" class="mt-2" />
        <div class="text-caption mt-3 mb-1">Keep (the newest one of each period is kept):</div>
        <div class="d-flex flex-wrap" style="gap: 12px">
          <v-text-field v-for="k in keepKeys" :key="k.key" v-model.number="pd.keep[k.key]" type="number" min="0" density="compact" hide-details :label="k.label" style="max-width: 130px" />
        </div>
        <div class="text-caption mt-2">Undo points you take by hand are never removed automatically.</div>
        <v-expansion-panels variant="accordion" class="mt-3"><v-expansion-panel title="Stop undo points and delete them">
          <v-expansion-panel-text>
            <p class="text-body-2 mb-2">Removes all {{ pd.count }} undo points of this folder and stops the schedule. The folder itself is not touched.</p>
            <v-text-field v-model="pd.confirm" density="compact" hide-details label="Type DELETE to confirm" style="max-width: 240px" />
            <v-btn class="mt-2" size="small" color="error" variant="tonal" :disabled="pd.confirm !== 'DELETE'" :loading="pd.busy" @click="dropPolicy">Delete undo points</v-btn>
          </v-expansion-panel-text>
        </v-expansion-panel></v-expansion-panels>
        <v-alert v-if="pd.note" type="error" variant="tonal" density="compact" class="mt-2">{{ pd.note }}</v-alert>
        <div class="d-flex mt-3"><v-spacer /><v-btn variant="text" @click="pd = null">Cancel</v-btn><v-btn color="primary" :loading="pd.saving" data-test="policy-save" @click="savePolicy">Save</v-btn></div>
      </v-card>
    </v-dialog>

    <!-- restore / rollback dialog -->
    <v-dialog :model-value="!!rd" max-width="860" persistent :fullscreen="xs">
      <UndoRestore v-if="rd" :policy="rd.policy" @close="rd = null; load()" />
    </v-dialog>
  </div>
</template>

<script setup>
import { ref, reactive, computed, onMounted, onUnmounted } from 'vue';
import { useDisplay } from 'vuetify';
import FolderPicker from './panels/FolderPicker.vue';
import UndoRestore from './panels/UndoRestore.vue';
import { fetchSnapList, snapLs, subvolPlan, fetchSettings, saveSettings, doAction, ago, fmtBytes, levelColor } from './status.js';

const list = ref(null); const settings = ref(null); const error = ref(''); const busy = ref(''); const notes = ref({}); 
const auto = computed(() => !!(settings.value && settings.value.snapshots && settings.value.snapshots.auto_convert_new_apps));
const addPicker = ref(false); const oldDlg = ref(null); const pd = ref(null); const rd = ref(null);
const conv = reactive({ open: false, path: '', loading: false, plan: null, policy: true, running: false, result: null });
const { xs } = useDisplay();
const bytes = fmtBytes;
const everyItems = [1, 2, 3, 6, 12, 24].map((h) => ({ value: h, title: h === 1 ? 'hour' : h === 24 ? 'day' : `${h} hours` }));
const keepKeys = [{ key: 'hourly', label: 'Latest hours' }, { key: 'daily', label: 'Days' }, { key: 'weekly', label: 'Weeks' }, { key: 'monthly', label: 'Months' }];
const when = (e) => new Date(e * 1000).toLocaleString([], { weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
const agoE = (e) => ago(new Date(e * 1000).toISOString());
const keepText = (k) => [['hourly', 'hourly'], ['daily', 'daily'], ['weekly', 'weekly'], ['monthly', 'monthly']].filter(([key]) => k && k[key] > 0).map(([key, w]) => `${k[key]} ${w}`).join(', ') || 'nothing automatically';
const fullPools = computed(() => ((list.value && list.value.pools) || []).filter((p) => p.free_percent != null && p.free_percent < 10));

const allFolders = ref(false); const allOld = ref(false);
// with many folders, only those that need a look are listed until asked
const quiet = computed(() => policies.value.filter((p) => p.level === 'ok'));
const shownPolicies = computed(() => (allFolders.value || quiet.value.length <= 4 ? policies.value : policies.value.filter((p) => p.level !== 'ok')));
const oldName = (p) => { const m = String(p).split('/').pop().match(/^\.mrb-old-(.+)-(\d{4})(\d\d)(\d\d)T/); return m ? { name: m[1], when: new Date(+m[2], +m[3] - 1, +m[4]).toLocaleDateString([], { day: 'numeric', month: 'short' }) } : { name: String(p).split('/').pop(), when: '' }; };
const policies = computed(() => ((list.value && list.value.policies) || []).map((p) => {
  const age = p.newest_epoch ? (Date.now() / 1000 - p.newest_epoch) / 3600 : null; let level = 'ok'; let text;
  if (!p.is_subvolume) { level = 'warn'; text = 'This folder is not a subvolume yet, so it cannot be snapshotted.'; }
  else if (age == null) { level = 'none'; text = 'No undo point yet. The first one is taken within the hour.'; }
  else if (p.enabled !== false && age > Math.max(3, (p.every_hours || 6) * 2.5)) { level = 'warn'; text = `No new undo point for ${Math.round(age)} hours. Latest: ${agoE(p.newest_epoch)}.`; }
  else text = `Newest ${agoE(p.newest_epoch)}. ${p.count} kept.`;
  return { ...p, name: p.path.split('/').filter(Boolean).pop(), level, text };
}));

const props = defineProps({ focus: { type: String, default: '' } });
defineEmits(['go']);
let timer; let focused = false;
async function load() {
  try {
    const [l, s] = await Promise.all([fetchSnapList(), fetchSettings()]);
    list.value = l; settings.value = s; error.value = '';
    // arriving from an app's page: open that folder's schedule straight away
    if (props.focus && !focused && !pd.value) { const p = policies.value.find((x) => x.id === props.focus); if (p) { focused = true; openPolicy(p); } }
  } catch (e) { error.value = `Could not read the undo points: ${e.message || e}`; }
}
async function mutate(fn) {
  const cur = await fetchSettings(); cur.snapshots = cur.snapshots || {}; fn(cur.snapshots);
  await saveSettings(cur); settings.value = cur;
}
async function act(action, label, timeout) { return doAction(await fetchSettings(), action, label, timeout || 600000); }
async function snapNow(p) {
  busy.value = `now${p.id}`;
  try { const r = await act({ type: 'snapshot_create', policy: p.id }, 'Undo point'); notes.value = { ...notes.value, [p.id]: { ok: r.state === 'ok', text: r.message } }; } catch (e) { notes.value = { ...notes.value, [p.id]: { ok: false, text: String(e.message || e) } }; }
  busy.value = ''; load();
}
// ---- convert ----
async function openConvert(path, policy) {
  Object.assign(conv, { open: true, path, loading: true, plan: null, policy, running: false, result: null });
  try { conv.plan = await subvolPlan(path); } catch (e) { conv.result = { state: 'failed', message: `Could not check the folder: ${e.message || e}` }; }
  conv.loading = false;
}
async function convertGo() {
  conv.running = true;
  try { conv.result = await act({ type: 'subvol_convert', path: conv.path, policy: conv.policy }, 'Convert folder', 3600000); } catch (e) { conv.result = { state: 'failed', message: String(e.message || e) }; }
  conv.running = false; load();
}
async function addFolder(path) {
  try {
    const plan = await subvolPlan(path);
    if (plan.blockers && plan.blockers.some((b) => /already is a subvolume/.test(b))) {
      await mutate((sn) => {
        sn.enabled = true; sn.policies = sn.policies || [];
        if (!sn.policies.some((p) => p.path === path)) sn.policies.push({ id: path.replace(/^\/mnt\//, '').replace(/\//g, '__'), path, enabled: true, every_hours: 6, keep: { hourly: 4, daily: 7, weekly: 4, monthly: 0 } });
      });
      load();
    } else openConvert(path, true);
  } catch (e) { error.value = `Could not check that folder: ${e.message || e}`; }
}
async function removeOld() {
  oldDlg.value.running = true;
  try { oldDlg.value.result = await act({ type: 'subvol_cleanup', path: oldDlg.value.path }, 'Remove old folder', 3600000); } catch (e) { oldDlg.value.result = { state: 'failed', message: String(e.message || e) }; }
  oldDlg.value.running = false;
}

// ---- policy ----
function openPolicy(p) { pd.value = reactive({ id: p.id, name: p.name, count: p.count, enabled: p.enabled !== false, every_hours: p.every_hours || 6, keep: { hourly: 0, daily: 0, weekly: 0, monthly: 0, ...(p.keep || {}) }, confirm: '', note: '', saving: false, busy: false }); }
async function savePolicy() {
  const d = pd.value; d.saving = true; d.note = '';
  try {
    await mutate((sn) => { const t = (sn.policies || []).find((x) => x.id === d.id); if (t) { t.enabled = d.enabled; t.every_hours = d.every_hours; t.keep = { ...d.keep }; } });
    pd.value = null; load();
  } catch (e) { d.note = `Could not save: ${e.message || e}`; d.saving = false; }
}
async function dropPolicy() {
  const d = pd.value; d.busy = true; d.note = '';
  try {
    const p = list.value.policies.find((x) => x.id === d.id);
    for (const sn of p.snapshots) { const r = await act({ type: 'snapshot_delete', policy: d.id, snapshot: sn.name }, 'Delete undo point'); if (r.state !== 'ok') throw new Error(r.message); }
    await mutate((sn) => { sn.policies = (sn.policies || []).filter((x) => x.id !== d.id); });
    pd.value = null; load();
  } catch (e) { d.note = String(e.message || e); d.busy = false; }
}

// ---- restore / rollback ----
onMounted(() => { load(); timer = setInterval(() => { if (!rd.value && !pd.value && !conv.open && !oldDlg.value) load(); }, 30000); });
onUnmounted(() => clearInterval(timer));
</script>

<style scoped>
.path { white-space: normal; word-break: break-all; }
.row-item { display: flex; align-items: center; flex-wrap: wrap; gap: 4px 12px; padding: 8px 12px; border-top: 1px solid rgba(var(--v-border-color), 0.12); }
.row-item:first-child { border-top: 0; }
.row-text { flex: 1 1 14rem; min-width: 0; }
</style>
