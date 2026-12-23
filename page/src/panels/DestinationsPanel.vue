<template>
  <div>

    <v-card v-for="(d, i) in s.destinations" :key="d.id" variant="outlined" class="pa-4 mb-4">
      <div class="d-flex align-center flex-wrap mb-2" style="gap: 4px 8px">
        <v-chip color="primary" size="small" style="flex: 0 0 auto">{{ d.role === 'local' ? 'Local copy' : 'Off-site copy' }}</v-chip>
        <h4 class="flex-grow-1" style="min-width: 8rem; overflow-wrap: anywhere">{{ d.name || 'Unnamed' }}</h4>
        <v-switch v-model="d.enabled" color="primary" hide-details density="compact" label="In use" class="nowrap-label" style="flex: 0 0 auto" />
      </div>
      <div class="d-flex align-center" style="gap: 8px">
        <div class="flex-grow-1 text-body-2" style="min-width: 0; overflow-wrap: anywhere" :data-test="'summary-' + d.id">{{ where(d) }}<span class="d-block text-caption">Keeps {{ d.retention.daily }} daily, {{ d.retention.weekly }} weekly and {{ d.retention.monthly }} monthly copies</span></div>
        <v-btn size="small" variant="tonal" style="flex: 0 0 auto" :append-icon="isOpen(d) ? 'mdi-chevron-up' : 'mdi-chevron-down'" :aria-expanded="isOpen(d)" :data-test="'edit-' + d.id" @click="open[d.id] = !isOpen(d)">{{ isOpen(d) ? 'Close' : 'Edit' }}</v-btn>
      </div>
      <div v-show="isOpen(d)" class="mt-4" :data-test="'form-' + d.id">
      <v-row dense>
        <v-col cols="12" md="6"><v-text-field v-model="d.name" density="compact" label="Name *" hint="Any name that helps you recognise it" /></v-col>
        <v-col cols="12" md="6">
          <v-select v-model="d.role" density="compact" label="What is this copy for? *" :items="roles" item-title="t" item-value="v" hint="The first local copy is where the backup is made; the others are copies of it." />
        </v-col>
        <v-col cols="12">
          <v-select v-model="d.type" density="compact" label="Where is it stored? *" :items="types" item-title="t" item-value="v" />
        </v-col>
      </v-row>

      <template v-if="d.type === 'folder'">
        <v-row dense>
          <v-col cols="12" md="5">
            <v-select :model-value="poolOf(d.path)" density="compact" label="Disk or pool" :items="poolItems" item-title="t" item-value="v" clearable
                      hint="Pick where the folder is, then type a folder name; or use Browse for any folder." @update:model-value="setPool(d, $event)" />
          </v-col>
          <v-col cols="12" md="4"><v-text-field :model-value="subOf(d.path)" density="compact" label="Folder name *" @update:model-value="setSub(d, $event)" /></v-col>
          <v-col cols="12" md="3" class="d-flex align-center"><v-btn size="small" variant="outlined" @click="browse(d)">Browse…</v-btn></v-col>
        </v-row>
        <div class="text-body-2 mb-1">Folder used: <code>{{ d.path || '(not chosen)' }}</code></div>
        <v-alert v-if="d.role === 'local' && sameAsApps(d.path)" type="warning" variant="tonal" density="compact" class="mb-2">
          This is on the same disk as your apps. If that disk fails you would lose the apps <b>and</b> their backup. Choose a different disk.
        </v-alert>
      </template>

      <template v-else>
        <v-row dense>
          <v-col cols="12" md="6">
            <v-select v-model="d.remote" density="compact" label="Cloud or remote connection *" :items="ctx.remotes" :no-data-text="'No connections found. Add one in the MOS rclone plugin first.'"
                      hint="These come from the MOS rclone plugin (OneDrive, Google Drive, Dropbox, S3, WebDAV, SFTP and many more)." />
          </v-col>
          <v-col cols="12" md="6"><v-text-field v-model="d.dir" density="compact" label="Folder name on it *" hint="Created automatically. Backups go in a sub-folder named repo." /></v-col>
          <v-col cols="12" md="6">
            <v-select v-model="d.bandwidth_limit" density="compact" label="Upload speed limit" :items="rates" item-title="t" item-value="v" hint="Keeps your internet usable while it uploads." />
          </v-col>
        </v-row>
      </template>

      <div class="my-2">
        <v-btn size="small" variant="tonal" :loading="tests[d.id] && tests[d.id].busy" @click="test(d)">Test this location</v-btn>
        <span v-if="tests[d.id] && tests[d.id].result" class="ml-3 text-body-2">
          <v-icon :color="tests[d.id].result.ok ? 'success' : 'error'" size="small">{{ tests[d.id].result.ok ? 'mdi-check-circle' : 'mdi-alert-circle' }}</v-icon>
          {{ tests[d.id].result.ok ? `Works. ${tests[d.id].result.free_bytes != null ? fmtBytes(tests[d.id].result.free_bytes) + ' free.' : ''}` : tests[d.id].result.error }}
        </span>
      </div>

      <div class="d-flex align-center mt-3 mb-1" style="gap: 4px"><h5>How long to keep old backups</h5><InfoButton label="About keeping old backups">Example: 14 daily, 8 weekly, 6 monthly keeps the last 14 days, then one per week for 8 weeks, then one per month for 6 months. Older copies are removed to save space.</InfoButton></div>
      <v-select :model-value="isCustom(d) ? 'custom' : presetOf(d.retention)" density="compact" label="Keep" :items="presetItems" item-title="t" item-value="id" @update:model-value="applyPreset(d, $event)" />
      <v-row v-if="isCustom(d)" dense>
        <v-col cols="4"><v-text-field v-model.number="d.retention.daily" type="number" min="0" density="compact" label="Daily" /></v-col>
        <v-col cols="4"><v-text-field v-model.number="d.retention.weekly" type="number" min="0" density="compact" label="Weekly" /></v-col>
        <v-col cols="4"><v-text-field v-model.number="d.retention.monthly" type="number" min="0" density="compact" label="Monthly" /></v-col>
      </v-row>
      <div v-else class="text-caption">{{ d.retention.daily }} daily, {{ d.retention.weekly }} weekly and {{ d.retention.monthly }} monthly copies.</div>
      <div class="d-flex justify-end mt-3"><v-btn size="small" variant="text" color="error" :data-test="'remove-' + d.id" @click="remove(i)">Remove this copy</v-btn></div>
      </div>
    </v-card>

    <v-btn size="small" class="mr-2" @click="add('local')">Add a local copy</v-btn>
    <v-btn size="small" variant="outlined" @click="add('offsite')">Add an off-site copy</v-btn>

    <div class="d-flex align-center mt-6 mb-1" style="gap: 4px"><h4>Working space</h4><InfoButton label="About working space">Where this plugin keeps its logs, status and temporary files (about 2 GB free is needed). Use a data pool, <b>not</b> the boot flash, which wears out.</InfoButton></div>
    <v-row dense>
      <v-col cols="12" md="5"><v-select :model-value="poolOf(s.log_dir)" density="compact" label="Disk or pool *" :items="poolItems" item-title="t" item-value="v" clearable @update:model-value="setWork($event, subOf(s.log_dir) || 'restic-backup-logs')" /></v-col>
      <v-col cols="12" md="5"><v-text-field :model-value="subOf(s.log_dir)" density="compact" label="Folder name *" @update:model-value="setWork(poolOf(s.log_dir), $event)" /></v-col>
    </v-row>
    <div class="text-body-2">Logs and status: <code>{{ s.log_dir || '(not chosen)' }}</code> &middot; working files: <code>{{ s.cache_dir || '(not chosen)' }}</code></div>

    <FolderPicker v-model="pickerOpen" :start="pickerStart" title="Choose the backup folder" @select="picked" />
  </div>
</template>

<script setup>
import InfoButton from './InfoButton.vue';
import { ref, reactive, computed, inject } from 'vue';
import FolderPicker from './FolderPicker.vue';
import { testFolder, testRclone } from '../status.js';
import { RETENTION_PRESETS, presetOf, RATE_LIMITS, newDestination } from '../lib/model.js';
import { fmtBytes } from '../lib/format.js';

const props = defineProps({ settings: Object });
const s = props.settings;
const ctx = inject('ctx');
const roles = [{ v: 'local', t: 'Local copy, on my own disk' }, { v: 'offsite', t: 'Off-site copy, somewhere else' }];
const types = [{ v: 'folder', t: 'Folder: disk, USB or network' }, { v: 'rclone', t: 'Cloud or remote (rclone)' }];
const rates = RATE_LIMITS; const presetItems = [...RETENTION_PRESETS, { id: 'custom', t: 'Custom' }];
const ownNumbers = ref({});   // "Custom" was picked, though the numbers may still match a preset
const isCustom = (d) => !!ownNumbers.value[d.id] || presetOf(d.retention) === 'custom';
const tests = ref({}); const pickerOpen = ref(false); const pickerStart = ref('/mnt'); let pickerFor = null;

const poolItems = computed(() => (ctx.pools || []).map((p) => ({ v: p.mount, t: `${p.name} (${fmtBytes(p.free)} free${p.fstype.startsWith('fuse') ? ', virtual pool' : ''})` })));
const poolOf = (path) => { const m = (ctx.pools || []).find((p) => path && (path === p.mount || path.startsWith(`${p.mount}/`))); return m ? m.mount : null; };
const subOf = (path) => { const m = poolOf(path); return m && path ? path.slice(m.length).replace(/^\//, '') : (path || ''); };
const setPool = (d, mount) => { d.path = mount ? `${mount}/${subOf(d.path) || 'restic-backups'}` : ''; };
const setSub = (d, sub) => { const m = poolOf(d.path); d.path = m ? `${m}/${(sub || '').replace(/^\/+/, '')}` : sub; };
const setWork = (mount, sub) => {
  if (!mount) { s.log_dir = ''; s.cache_dir = ''; return; }
  const base = `${mount}/${(sub || '').replace(/^\/+|\/+$/g, '')}`; s.log_dir = base; s.cache_dir = `${base}/cache`;
};
const sameAsApps = (path) => ctx.appdata && poolOf(path) && poolOf(path) === poolOf(ctx.appdata);
function browse(d) { pickerFor = d; pickerStart.value = poolOf(d.path) || '/mnt'; pickerOpen.value = true; }
function picked(p) { if (pickerFor) pickerFor.path = p; }
function applyPreset(d, id) {
  ownNumbers.value[d.id] = id === 'custom'; const p = RETENTION_PRESETS.find((x) => x.id === id); if (p) d.retention = { ...p.v }; }
function add(role) { s.destinations.push(newDestination(role, s.destinations)); }
// folded to a summary unless something still has to be filled in; decided once, so it does not close while being typed in
const open = reactive({}); const first = {};
const incomplete = (d) => !d.name || (d.type === 'folder' ? !d.path : !d.remote || !d.dir);
function isOpen(d) { if (!(d.id in first)) first[d.id] = incomplete(d); return open[d.id] ?? first[d.id]; }
const where = (d) => (d.type === 'folder' ? d.path || 'No folder chosen yet' : d.remote ? `${d.remote}: ${d.dir || '(no folder name)'}` : 'No connection chosen yet');
function remove(i) { if (window.confirm('Remove this backup location from the settings? Backups already stored there are not deleted.')) s.destinations.splice(i, 1); }
async function test(d) {
  tests.value = { ...tests.value, [d.id]: { busy: true } };
  let result;
  try { result = d.type === 'folder' ? await testFolder(d.path || '') : await testRclone(d.remote || '', d.dir || ''); }
  catch (e) { result = { ok: false, error: String(e.message || e) }; }
  tests.value = { ...tests.value, [d.id]: { busy: false, result } };
}
</script>

<style scoped>
.nowrap-label :deep(.v-label) { white-space: nowrap; }
.v-card code { white-space: normal; word-break: break-all; }
</style>
