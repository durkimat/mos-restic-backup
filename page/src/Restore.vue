<template>
  <div>
    <p class="text-body-2 mb-4">
      Get files back from a backup. Pick a restore point, choose what you need, and say where it should go.
      <b>The safe way is to restore into a separate folder first</b>, check the files, then copy them where they belong.
    </p>
    <v-alert v-if="loadError" type="error" variant="tonal" class="mb-3">{{ loadError }}</v-alert>

    <!-- 1. restore point -->
    <v-card v-if="!loadError" class="pa-4 mb-4" data-test="step-point">
      <h3 class="mb-2"><span class="step">1</span> Choose a restore point</h3>
      <v-select v-model="dest" :items="destItems" label="Restore from" density="compact" hide-details class="mb-2" style="max-width: 460px" @update:model-value="loadSnapshots" />
      <div class="text-caption mb-2">The local copy is the fastest. Use an off-site copy if the local one is damaged or gone.</div>
      <v-progress-linear v-if="loadingSnaps" indeterminate class="mb-2" />
      <v-alert v-if="snapError" type="warning" variant="tonal" density="compact" class="mb-2">{{ snapError }}</v-alert>
      <v-list v-if="snapshots.length" density="compact" border max-height="260" style="overflow-y: auto">
        <v-list-item v-for="sn in snapshots" :key="sn.id" :active="picked && picked.id === sn.id" color="primary" data-test="snap" @click="pick(sn)">
          <v-list-item-title>{{ when(sn.time) }} <span class="text-caption">({{ ago(sn.time) }})</span></v-list-item-title>
          <v-list-item-subtitle>{{ sn.bytes != null ? bytes(sn.bytes) : '' }}{{ sn.files != null ? `, ${sn.files.toLocaleString()} files` : '' }} on {{ sn.hostname }}<span v-if="sn.tags.length"> · {{ sn.tags.join(', ') }}</span></v-list-item-subtitle>
        </v-list-item>
      </v-list>
      <div v-else-if="!loadingSnaps && !snapError" class="text-body-2">{{ destItems.length ? 'No restore points here yet. They appear after the first backup.' : 'No backup location is set up yet. Add one in Settings, Where backups are kept.' }}</div>
    </v-card>

    <!-- 2. what -->
    <v-card v-if="picked" class="pa-4 mb-4" data-test="step-what">
      <h3 class="mb-2"><span class="step">2</span> Choose what to restore</h3>
      <div class="text-caption mb-2">Tick the folders or files you need. If you tick nothing, <b>everything in this restore point</b> is restored.</div>
      <v-breadcrumbs :items="crumbs" density="compact" class="pa-0 mb-1">
        <template #item="{ item }"><a href="#" class="text-primary" @click.prevent="browse(item.path)">{{ item.title }}</a></template>
      </v-breadcrumbs>
      <v-progress-linear v-if="loadingDir" indeterminate class="mb-1" />
      <v-alert v-if="dirError" type="warning" variant="tonal" density="compact" class="mb-2">{{ dirError }}</v-alert>
      <v-list density="compact" border max-height="320" style="overflow-y: auto">
        <v-list-item v-for="it in items" :key="it.path" data-test="entry">
          <template #prepend>
            <v-checkbox-btn :model-value="selected.includes(it.path)" density="compact" @update:model-value="toggle(it.path, $event)" />
          </template>
          <v-list-item-title>
            <a v-if="it.type === 'dir'" href="#" @click.prevent="browse(it.path)"><v-icon size="small" class="mr-1">mdi-folder-outline</v-icon>{{ it.name }}</a>
            <span v-else><v-icon size="small" class="mr-1">mdi-file-outline</v-icon>{{ it.name }}</span>
          </v-list-item-title>
          <template #append><span class="text-caption">{{ it.type === 'dir' ? '' : bytes(it.size) }}</span></template>
        </v-list-item>
        <v-list-item v-if="!items.length && !loadingDir" title="Nothing here" />
      </v-list>
      <div class="mt-2">
        <v-chip v-for="p in selected" :key="p" size="small" closable class="mr-1 mb-1" @click:close="toggle(p, false)">{{ p }}</v-chip>
        <span v-if="!selected.length" class="text-body-2">Nothing ticked: the whole restore point will be restored.</span>
      </div>
    </v-card>

    <!-- 3. where -->
    <v-card v-if="picked" class="pa-4 mb-4" data-test="step-where">
      <h3 class="mb-2"><span class="step">3</span> Where should the files go?</h3>
      <!-- only the two radios live inside the group: a checkbox or field inside it would write into the group's value -->
      <v-radio-group v-model="mode" hide-details>
        <v-radio value="custom" label="Into a separate folder (recommended)" />
        <v-radio value="original" label="Back where they were (replaces the live files)" />
      </v-radio-group>
      <div v-if="mode === 'custom'" class="ml-8 mb-3">
        <div class="d-flex flex-wrap align-center" style="gap: 8px; max-width: 640px">
          <v-textarea v-model="target" rows="1" auto-grow density="compact" hide-details label="Restore into this folder" style="flex: 1 1 100%" data-test="target" @keydown.enter.prevent />
          <v-btn size="small" variant="outlined" @click="pickerOpen = true">Choose...</v-btn>
        </div>
        <div class="text-caption mt-1">Each item is rebuilt inside this folder under its original path, for example <code>{{ target || '/mnt/pool/restore' }}{{ selected[0] || (picked.paths && picked.paths[0]) || '/mnt/pool/appdata/jellyfin' }}</code>. Nothing existing is touched.</div>
      </div>
      <div v-if="mode === 'original'" class="ml-8 mb-2">
        <v-alert type="warning" variant="tonal" density="compact" class="mb-2">
          This writes over the live files. {{ stopApps ? 'Apps that use these files are stopped while it runs and started again afterwards.' : 'Apps that use these files stay running, so they may overwrite or damage what is restored.' }} If you are not sure, restore into a separate folder first.
        </v-alert>
        <v-select v-model="overwrite" :items="overwriteItems" density="compact" hide-details label="If a file already exists" style="max-width: 460px" class="mb-2" />
        <v-checkbox v-model="stopApps" density="compact" hide-details label="Stop the apps that use these files while restoring (recommended)" data-test="stop-apps" />
        <v-text-field v-model="confirm" density="compact" hide-details label="Type RESTORE to confirm" style="max-width: 260px" class="mt-2" data-test="confirm" />
      </div>
      <v-select v-if="mode === 'custom'" v-model="overwrite" :items="overwriteItems" density="compact" hide-details label="If a file already exists in that folder" style="max-width: 460px" class="mt-2" />
    </v-card>

    <!-- 4. go -->
    <v-card v-if="picked" class="pa-4 mb-4" data-test="step-go">
      <h3 class="mb-2"><span class="step">4</span> Check and restore</h3>
      <ul class="text-body-2 mb-3" style="list-style: none; padding: 0">
        <li v-for="c in checks" :key="c.text"><v-icon size="small" :color="c.ok ? 'success' : 'warning'" class="mr-1">{{ c.ok ? 'mdi-check-circle-outline' : 'mdi-alert-outline' }}</v-icon>{{ c.text }}</li>
      </ul>
      <p class="text-body-2 mb-3" data-test="summary">{{ summary }}</p>
      <div class="d-flex flex-wrap" style="gap: 8px">
        <v-btn variant="outlined" :disabled="!ready || !!running" :loading="running === 'dry'" @click="go(true)">Preview (changes nothing)</v-btn>
        <v-btn color="primary" :disabled="!ready || !!running || !confirmOk" :loading="running === 'real'" @click="go(false)">Restore</v-btn>
      </div>
      <v-alert v-if="result" :type="result.state === 'ok' ? 'success' : 'error'" variant="tonal" class="mt-3" data-test="result">{{ result.message }}</v-alert>
    </v-card>

    <FolderPicker v-model="pickerOpen" :start="startFolder" title="Choose the folder to restore into" @select="(p) => (target = p)" />
  </div>
</template>

<script setup>
import { ref, computed, watch, onMounted } from 'vue';
import FolderPicker from './panels/FolderPicker.vue';
import { fetchStatus, fetchSettings, fetchSnapshots, snapshotLs, testFolder, doAction, ago as agoFn, fmtBytes, fmtTime } from './status.js';

const props = defineProps({ initialDest: { type: String, default: '' } });
const settings = ref(null); const loadError = ref(''); const dest = ref(''); const destItems = ref([]);
const snapshots = ref([]); const loadingSnaps = ref(false); const snapError = ref(''); const picked = ref(null);
const path = ref('/'); const items = ref([]); const loadingDir = ref(false); const dirError = ref(''); const selected = ref([]);
const mode = ref('custom'); const target = ref(''); const overwrite = ref('always'); const stopApps = ref(true); const confirm = ref('');
const pickerOpen = ref(false); const running = ref(''); const result = ref(null); const targetCheck = ref(null);
const overwriteItems = [
  { value: 'always', title: 'Replace it with the backup version' },
  { value: 'if-changed', title: 'Replace it if the content differs' },
  { value: 'if-newer', title: 'Replace it if the backup is newer' },
  { value: 'never', title: 'Keep it, only restore what is missing' },
];
const bytes = fmtBytes; const ago = (iso) => agoFn(iso); const when = (iso) => fmtTime(iso);
const startFolder = computed(() => (target.value && target.value.startsWith('/') ? target.value.replace(/\/[^/]*$/, '') || '/mnt' : '/mnt'));
const crumbs = computed(() => {
  const parts = path.value.split('/').filter(Boolean); const out = [{ title: 'Top', path: '/' }];
  parts.forEach((p, i) => out.push({ title: p, path: `/${parts.slice(0, i + 1).join('/')}` }));
  return out;
});
const confirmOk = computed(() => mode.value !== 'original' || confirm.value === 'RESTORE');
const ready = computed(() => picked.value && (mode.value === 'original' || (target.value.startsWith('/') && !(targetCheck.value && targetCheck.value.ok === false))));
const checks = computed(() => {
  const c = [{ ok: !!picked.value, text: `Restore point: ${picked.value ? when(picked.value.time) : 'none chosen'}` }];
  if (mode.value === 'custom') {
    c.push({ ok: target.value.startsWith('/'), text: target.value.startsWith('/') ? `Target folder: ${target.value}` : 'Choose a target folder' });
    if (targetCheck.value) c.push({ ok: targetCheck.value.ok !== false, text: targetCheck.value.ok === false ? `Cannot write there: ${targetCheck.value.error}` : `The folder can be written to, ${bytes(targetCheck.value.free_bytes)} free${picked.value && picked.value.bytes && targetCheck.value.free_bytes < picked.value.bytes && !selected.value.length ? ' (less than this restore point, choose what you need or a bigger disk)' : ''}` });
  } else c.push({ ok: confirmOk.value, text: confirmOk.value ? 'Confirmed: the live files will be replaced' : 'Type RESTORE to confirm replacing the live files' });
  return c;
});
const summary = computed(() => {
  if (!picked.value) return '';
  const what = selected.value.length ? `${selected.value.length} chosen item${selected.value.length > 1 ? 's' : ''}` : 'everything in the restore point';
  return mode.value === 'original'
    ? `This will restore ${what} from ${when(picked.value.time)} over the live files${stopApps.value ? ', stopping the apps that use them while it runs' : ''}.`
    : `This will restore ${what} from ${when(picked.value.time)} into ${target.value || '(choose a folder)'}.`;
});

function toggle(p, on) { selected.value = on ? [...new Set([...selected.value, p])] : selected.value.filter((x) => x !== p); }
function defaultTarget() {
  const base = (settings.value && settings.value.log_dir) || '/mnt';
  const stamp = new Date().toISOString().slice(0, 16).replace(/[-:T]/g, '').replace(/^(\d{8})/, '$1-');
  return `${base.replace(/\/[^/]*$/, '') || '/mnt'}/restore-${stamp}`;
}
async function loadSnapshots() {
  snapshots.value = []; picked.value = null; snapError.value = ''; result.value = null; loadingSnaps.value = true;
  try { const r = await fetchSnapshots(dest.value); if (r.error) snapError.value = r.error; else snapshots.value = r.snapshots || []; }
  catch (e) { snapError.value = `Could not read this backup location: ${e.message || e}`; }
  loadingSnaps.value = false;
}
async function pick(sn) { picked.value = sn; selected.value = []; result.value = null; await browse('/'); }
async function browse(p) {
  loadingDir.value = true; dirError.value = '';
  try { const r = await snapshotLs(dest.value, picked.value.short_id || picked.value.id, p); if (r.error) dirError.value = r.error; else { path.value = r.path; items.value = r.items || []; } }
  catch (e) { dirError.value = `Could not open this folder: ${e.message || e}`; }
  loadingDir.value = false;
}
async function go(dry) {
  running.value = dry ? 'dry' : 'real'; result.value = null;
  try {
    result.value = await doAction(settings.value, {
      type: 'restore', dest: dest.value, snapshot: picked.value.short_id || picked.value.id, includes: selected.value, mode: mode.value,
      target: mode.value === 'custom' ? target.value : '', overwrite: overwrite.value, dry_run: dry, confirm: mode.value === 'original' ? (dry ? 'RESTORE' : confirm.value) : '', stop_apps: stopApps.value,
    }, dry ? 'Restore preview' : 'Restore', 6 * 3600000);
  } catch (e) { result.value = { state: 'failed', message: String(e.message || e) }; }
  running.value = '';
}
let t;
watch(target, (v) => { clearTimeout(t); targetCheck.value = null; if (!v.startsWith('/')) return; t = setTimeout(async () => { try { targetCheck.value = await testFolder(v.replace(/\/+$/, '')); } catch (e) { targetCheck.value = null; } }, 600); });
watch([selected, mode, target, overwrite, stopApps], () => { if (!running.value) result.value = null; });
watch(mode, (m) => { overwrite.value = m === 'original' ? 'always' : 'never'; });
onMounted(async () => {
  try {
    settings.value = await fetchSettings();
    const st = await fetchStatus().catch(() => null);
    destItems.value = (st && st.destinations ? st.destinations : (settings.value.destinations || []).filter((d) => d.enabled !== false)).map((d) => ({ value: d.id, title: `${d.name} (${d.role === 'local' ? 'in this NAS' : 'off-site'})` }));
    dest.value = props.initialDest || (destItems.value[0] && destItems.value[0].value) || '';
    target.value = defaultTarget(); overwrite.value = 'never';
    if (dest.value) await loadSnapshots();
  } catch (e) { loadError.value = `Could not load the settings: ${e.message || e}`; }
});
watch(() => props.initialDest, (v) => { if (v && v !== dest.value) { dest.value = v; loadSnapshots(); } });
</script>

<style scoped>
.step { display: inline-flex; width: 1.5em; height: 1.5em; border-radius: 50%; background: rgb(var(--v-theme-primary)); color: rgb(var(--v-theme-on-primary)); align-items: center; justify-content: center; font-size: 0.8em; margin-right: 6px; }
a { color: rgb(var(--v-theme-primary)); }
</style>
