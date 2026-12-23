<template>
      <v-card class="pa-4" data-test="restore-dialog">
        <h3 class="mb-2">Get files back: {{ rd.policy.name }}</h3>
        <div class="text-caption mb-1">1. Choose an undo point</div>
        <v-list density="compact" border max-height="200" style="overflow-y: auto; flex: 0 0 auto" class="mb-3">
          <v-list-item v-for="sn in rd.policy.snapshots" :key="sn.name" :active="rd.snap && rd.snap.name === sn.name" color="primary" data-test="snapshot" @click="pickSnap(sn)">
            <v-list-item-title>{{ when(sn.epoch) }} <span class="text-caption">({{ agoE(sn.epoch) }})</span> <v-chip v-if="sn.tag === 'manual'" size="x-small" class="ml-1">by hand</v-chip></v-list-item-title>
            <template #append><v-btn size="x-small" variant="text" color="error" title="Delete this undo point" icon="mdi-delete-outline" data-test="snap-delete" @click.stop="doomed = sn" /></template>
          </v-list-item>
          <v-list-item v-if="!rd.policy.snapshots.length" title="No undo points yet" />
        </v-list>
        <template v-if="rd.snap">
          <v-tabs v-model="rd.tab" density="compact" class="mb-2"><v-tab value="files">Some files</v-tab><v-tab value="whole">Whole folder</v-tab></v-tabs>
          <div v-if="rd.tab === 'files'">
            <div class="text-caption mb-1">2. Tick what you need (tick nothing for everything)</div>
            <v-breadcrumbs :items="crumbs" density="compact" class="pa-0 mb-1"><template #item="{ item }"><a href="#" class="text-primary" @click.prevent="browse(item.path)">{{ item.title }}</a></template></v-breadcrumbs>
            <v-progress-linear v-if="rd.loading" indeterminate />
            <v-list density="compact" border max-height="240" style="overflow-y: auto" class="mb-2">
              <v-list-item v-for="it in rd.items" :key="it.name" data-test="entry">
                <template #prepend><v-checkbox-btn :model-value="rd.selected.includes(relOf(it))" density="compact" @update:model-value="tick(it, $event)" /></template>
                <v-list-item-title><a v-if="it.type === 'dir'" href="#" @click.prevent="browse(rd.path.replace(/\/$/, '') + '/' + it.name)"><v-icon size="small" class="mr-1">mdi-folder-outline</v-icon>{{ it.name }}</a><span v-else><v-icon size="small" class="mr-1">mdi-file-outline</v-icon>{{ it.name }}</span></v-list-item-title>
                <template #append><span class="text-caption">{{ it.type === 'dir' ? '' : bytes(it.size) }}</span></template>
              </v-list-item>
              <v-list-item v-if="!rd.items.length && !rd.loading" title="Nothing here" />
            </v-list>
            <div class="text-caption mb-1">3. Where should they go?</div>
            <!-- only the two radios live inside the group: a checkbox or field inside it would write into the group's value -->
            <v-radio-group v-model="rd.mode" hide-details density="compact">
              <v-radio value="custom" label="Into a separate folder (safe)" />
              <v-radio value="original" label="Back where they were (replaces the live files)" />
            </v-radio-group>
            <div v-if="rd.mode === 'custom'" class="ml-8 mb-1" style="max-width: 560px"><v-text-field v-model="rd.target" density="compact" hide-details label="Restore into this folder" /></div>
            <div v-if="rd.mode === 'original'" class="ml-8">
              <v-select v-model="rd.overwrite" :items="[{ value: 'always', title: 'Replace files that exist' }, { value: 'never', title: 'Keep files that exist, restore only what is missing' }]" density="compact" hide-details style="max-width: 460px" class="mb-1" />
              <v-checkbox v-model="rd.stop" density="compact" hide-details label="Stop the apps that use this folder while restoring (recommended)" data-test="stop-apps" />
              <v-text-field v-model="rd.confirm" density="compact" hide-details label="Type RESTORE to confirm" style="max-width: 240px" data-test="restore-confirm" />
            </div>
            <div class="d-flex flex-wrap mt-2" style="gap: 8px">
              <v-btn variant="outlined" :loading="rd.running === 'dry'" :disabled="!!rd.running" @click="runRestore(true)">Preview (changes nothing)</v-btn>
              <v-btn color="primary" :loading="rd.running === 'real'" :disabled="!!rd.running || (rd.mode === 'original' && rd.confirm !== 'RESTORE') || (rd.mode === 'custom' && !rd.target.startsWith('/'))" data-test="restore-go" @click="runRestore(false)">Restore</v-btn>
            </div>
          </div>
          <div v-else>
            <v-alert type="warning" variant="tonal" density="compact" class="mb-2">Everything changed since <b>{{ when(rd.snap.epoch) }}</b> is undone.</v-alert>
            <ul class="text-body-2 pl-4 mb-3">
              <li>Apps that use the folder are restarted.</li>
              <li>An undo point is taken first ("by hand"), so you can roll back to now.</li>
              <li>The folder as it is now is also kept (hidden) until you remove it.</li>
            </ul>
            <v-text-field v-model="rd.confirm" density="compact" hide-details label="Type ROLLBACK to confirm" style="max-width: 260px" data-test="rollback-confirm" />
            <v-btn class="mt-2" color="error" :disabled="rd.confirm !== 'ROLLBACK' || !!rd.running" :loading="rd.running === 'roll'" data-test="rollback-go" @click="runRollback">Roll back</v-btn>
          </div>
        </template>
        <v-dialog :model-value="!!doomed" max-width="420" @update:model-value="doomed = null">
          <v-card v-if="doomed" class="pa-4" data-test="delete-ask">
            <h3 class="text-subtitle-1 mb-2">Delete this undo point?</h3>
            <div class="text-body-2">{{ when(doomed.epoch) }}. It cannot be got back, and you will no longer be able to restore the folder as it was then.</div>
            <v-card-actions><v-spacer /><v-btn @click="doomed = null">Keep it</v-btn><v-btn color="error" variant="flat" data-test="delete-go" @click="delSnap(doomed)">Delete</v-btn></v-card-actions>
          </v-card>
        </v-dialog>
        <v-alert v-if="rd.result" :type="rd.result.state === 'ok' ? 'success' : 'error'" variant="tonal" class="mt-3" data-test="restore-result">{{ rd.result.message }}</v-alert>
        <div class="d-flex mt-3"><v-spacer /><v-btn variant="text" :disabled="!!rd.running" @click="$emit('close')">Close</v-btn></div>
      </v-card>
</template>

<script setup>
// Getting files back from an undo point (a snapshot): pick the point in time, tick what you need or take the whole
// folder back. Used in the Restore tab, and from the undo-points page in Settings.
import { ref, reactive, computed, watch } from 'vue';
import { snapLs, fetchSettings, doAction, ago, fmtBytes } from '../status.js';

const props = defineProps({ policy: Object });
defineEmits(['close']);
const bytes = fmtBytes;
const doomed = ref(null);
const when = (e) => new Date(e * 1000).toLocaleString([], { weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
const agoE = (e) => ago(new Date(e * 1000).toISOString());
const act = async (action, label, timeout) => doAction(await fetchSettings(), action, label, timeout || 600000);
const pool = props.policy.path.split('/').slice(0, 3).join('/');
const rd = reactive({ policy: props.policy, snap: null, tab: 'files', path: '/', items: [], loading: false, selected: [], mode: 'custom', target: `${pool}/restore-${stamp()}`, overwrite: 'never', stop: true, confirm: '', running: '', result: null });
const crumbs = computed(() => {
  if (!rd) return [];
  const parts = rd.path.split('/').filter(Boolean); const out = [{ title: 'Top', path: '/' }];
  parts.forEach((p, i) => out.push({ title: p, path: `/${parts.slice(0, i + 1).join('/')}` }));
  return out;
});
const relOf = (it) => `${rd.path.replace(/^\/|\/$/g, '')}${rd.path === '/' ? '' : '/'}${it.name}`;
function tick(it, on) { const r = relOf(it); rd.selected = on ? [...new Set([...rd.selected, r])] : rd.selected.filter((x) => x !== r); }
function stamp() { return new Date().toISOString().slice(0, 16).replace(/[-:T]/g, '').replace(/^(\d{8})/, '$1-'); }
watch(() => [rd.tab, rd.mode, rd.target, rd.overwrite, rd.stop, rd.selected], () => { if (!rd.running) rd.result = null; });
async function pickSnap(sn) { rd.snap = sn; rd.selected = []; rd.result = null; await browse('/'); }
async function browse(path) {
  rd.loading = true;
  try { const r = await snapLs(rd.policy.id, rd.snap.name, path); if (r.error) rd.result = { state: 'failed', message: r.error }; else { rd.path = r.path; rd.items = r.items || []; } }
  catch (e) { rd.result = { state: 'failed', message: `Could not open the undo point: ${e.message || e}` }; }
  rd.loading = false;
}
async function runRestore(dry) {
  const d = rd; d.running = dry ? 'dry' : 'real'; d.result = null;
  try {
    d.result = await act({ type: 'snapshot_restore', policy: d.policy.id, snapshot: d.snap.name, includes: d.selected, mode: d.mode, target: d.mode === 'custom' ? d.target : '', overwrite: d.overwrite, dry_run: dry, confirm: d.mode === 'original' ? (dry ? 'RESTORE' : d.confirm) : '', stop_apps: d.stop }, dry ? 'Snapshot restore preview' : 'Snapshot restore', 6 * 3600000);
  } catch (e) { d.result = { state: 'failed', message: String(e.message || e) }; }
  d.running = '';
}
async function runRollback() {
  const d = rd; d.running = 'roll'; d.result = null;
  try {
    const before = await act({ type: 'snapshot_create', policy: d.policy.id }, 'Undo point before rolling back');
    if (before.state !== 'ok') { d.result = { state: 'failed', message: `Nothing was changed: the undo point of the folder as it is now could not be taken. ${before.message || ''}` }; d.running = ''; return; }
    d.result = await act({ type: 'snapshot_rollback', policy: d.policy.id, snapshot: d.snap.name, confirm: d.confirm }, 'Folder rollback', 6 * 3600000);
  } catch (e) { d.result = { state: 'failed', message: String(e.message || e) }; }
  d.running = '';
}
async function delSnap(sn) {
  const d = rd; doomed.value = null;
  try {
    const r = await act({ type: 'snapshot_delete', policy: d.policy.id, snapshot: sn.name }, 'Delete undo point');
    if (r.state === 'ok') { d.policy.snapshots = d.policy.snapshots.filter((x) => x.name !== sn.name); if (d.snap && d.snap.name === sn.name) { d.snap = null; d.items = []; } } else d.result = r;
  } catch (e) { d.result = { state: 'failed', message: String(e.message || e) }; }
}

</script>
