<template>
  <div data-test="app-page">
    <div class="d-flex align-center mb-3" style="gap: 8px">
      <v-btn v-if="back" icon="mdi-arrow-left" variant="text" size="small" aria-label="Back to the apps" data-test="app-back" @click="$emit('back')" />
      <div class="flex-grow-1"><div class="text-h6">{{ app.name }}</div><div class="text-caption path">{{ app.image }}</div></div>
      <v-chip size="small" :color="chip.color" variant="tonal">{{ chip.text }}</v-chip>
    </div>
    <UpdateRun :u="u" />

    <v-card class="pa-4 mb-3" data-test="app-update">
      <h3 class="text-subtitle-1 mb-1"><v-icon size="small" class="mr-1">mdi-update</v-icon>Update</h3>
      <div class="text-body-2"><span v-if="app.version">Version <b>{{ app.version }}</b>. </span><span v-if="app.created">Image from {{ day(app.created) }}.</span>
        <a v-if="app.source && app.update.available" :href="app.source + '/releases'" target="_blank" rel="noopener" class="ml-1 d-inline-block py-1 text-primary">What changed</a></div>
      <div v-if="app.reason" class="text-caption mt-1">{{ app.reason }}</div>
      <div v-if="app.update.available && app.update.can" class="text-caption mt-1">An undo point of its data is taken first and the old version is kept, so a bad update undoes itself.<span v-if="app.dependants.length"> Also stopped for a moment: {{ app.dependants.join(', ') }}.</span></div>
      <div v-if="app.update.available && !app.update.can" class="text-caption text-warning mt-1" data-test="blocked">Cannot be updated here: {{ app.update.blocked }}.</div>
      <div class="d-flex flex-wrap mt-3" style="gap: 6px">
        <v-btn v-if="app.update.available && app.update.can" size="small" color="primary" variant="flat" :disabled="!!u.running.value" prepend-icon="mdi-arrow-up-bold-circle-outline" data-test="update" @click="$emit('update', app)">Update now</v-btn>
        <v-btn v-if="app.lastDone" size="small" variant="outlined" :disabled="!!u.running.value" prepend-icon="mdi-undo-variant" data-test="rollback" @click="openRollback">Undo the last update</v-btn>
      </div>
      <div v-if="app.lastDone" class="text-caption mt-2" data-test="last-update">Last update {{ ago(app.lastDone.finished) }}: {{ app.lastDone.version_from && app.lastDone.version_from === app.lastDone.version_to ? `newer build of ${app.lastDone.version_to}` : `${app.lastDone.version_from || 'previous'} → ${app.lastDone.version_to || 'new'}` }}<b v-if="app.lastDone.state === 'failed'" class="text-error"> (it did not start properly)</b></div>
      <v-select :model-value="app.mode" :items="modeItems" density="compact" hide-details class="mt-3" label="When an update is available" :data-test="'mode-' + app.name" @update:model-value="u.setMode(app.name, $event)" />
      <div v-if="app.mode === 'auto' && app.mosNoAutoupdate" class="text-caption text-warning mt-1">MOS holds this one back (no_autoupdate), so it is only announced.</div>
    </v-card>

    <v-card class="pa-4 mb-3" data-test="app-undo">
      <h3 class="text-subtitle-1 mb-1"><v-icon size="small" class="mr-1">mdi-camera-timer</v-icon>Undo points</h3>
      <div class="text-body-2">{{ app.undo.text }}<span v-if="app.undo.newest"> Newest {{ ago(app.undo.newest) }}.</span></div>
      <v-btn v-for="p in app.undo.policies" :key="p.id" size="x-small" variant="text" class="mt-1" prepend-icon="mdi-calendar-edit" data-test="change-schedule" @click="$emit('go', { tab: 'restore', path: 'restore/undo/' + encodeURIComponent(p.id) })">Change the schedule{{ app.undo.policies.length > 1 ? ` of ${p.path.split('/').pop()}` : '' }}</v-btn>
    </v-card>

    <v-card class="pa-4 mb-3" data-test="app-backup">
      <h3 class="text-subtitle-1 mb-1"><v-icon size="small" class="mr-1">mdi-cloud-upload-outline</v-icon>Backups</h3>
      <div v-if="app.folders.length" class="text-body-2">Its data is in the nightly backup, to the local copy and off-site: <span v-for="(f, i) in app.folders" :key="f"><code>{{ f }}</code>{{ i < app.folders.length - 1 ? ', ' : '' }}</span>.</div>
      <div v-else class="text-body-2">It keeps no data of its own, so there is nothing to back up.</div>
    </v-card>

    <v-card class="pa-4 mb-3" data-test="app-test">
      <h3 class="text-subtitle-1 mb-1"><v-icon size="small" class="mr-1">mdi-decagram-outline</v-icon>Practice restore</h3>
      <div class="text-body-2" data-test="test-text">{{ testText }}</div>
      <v-btn v-if="app.folders.length && app.test.state !== 'cannot'" size="small" variant="outlined" class="mt-2" :loading="testing" prepend-icon="mdi-refresh" data-test="test-now" @click="testNow">Test it now</v-btn>
      <v-alert v-if="testNote" :type="testNote.ok ? 'success' : 'error'" variant="tonal" density="compact" class="mt-2">{{ testNote.text }}</v-alert>
    </v-card>

    <v-card class="pa-4 mb-3" data-test="app-history">
      <h3 class="text-subtitle-1 mb-1"><v-icon size="small" class="mr-1">mdi-history</v-icon>History</h3>
      <div v-if="!app.history.length" class="text-body-2">Nothing has been updated from here yet.</div>
      <div v-for="h in app.history" :key="h.id" class="row-item" data-test="history-row">
        <div>{{ h.version_from && h.version_from === h.version_to ? `Newer build of ${h.version_to}` : `${h.version_from || 'previous'} → ${h.version_to || 'new'}` }}<span class="text-caption"> · {{ ago(h.finished) }}</span></div>
        <div class="d-flex align-center ga-2">
          <v-btn v-if="u.logOf(h).length" size="x-small" variant="text" data-test="history-log-toggle" @click="openLog = openLog === h.id ? '' : h.id">{{ openLog === h.id ? 'Hide log' : 'Show log' }}</v-btn>
          <v-chip size="x-small" variant="tonal" :color="{ ok: 'success', failed: 'error', rolled_back: 'info' }[h.state]">{{ { ok: 'updated', failed: 'did not start', rolled_back: 'rolled back', expired: 'old' }[h.state] || h.state }}</v-chip>
        </div>
        <pre v-if="openLog === h.id" class="runlog w-100" data-test="history-log">{{ u.logText(u.logOf(h)) }}</pre>
      </div>
    </v-card>

    <v-expansion-panels class="mb-3"><v-expansion-panel eager><v-expansion-panel-title>Advanced</v-expansion-panel-title><v-expansion-panel-text>
      <div class="text-body-2">Image: <code>{{ app.image }}</code></div>
      <div v-if="app.method && app.method !== 'none'" class="text-body-2" data-test="method">Recreated {{ { compose: 'from a compose file', mos: 'from a MOS template' }[app.method] }} when updated.</div>
      <div v-if="app.folders.length" class="text-body-2">Data folders: {{ app.folders.join(', ') }}</div>
    </v-expansion-panel-text></v-expansion-panel></v-expansion-panels>

    <v-dialog v-model="rd.open" max-width="560" :fullscreen="xs" persistent>
      <v-card v-if="rd.open">
        <v-card-title class="text-wrap">Undo the last update of {{ app.name }}?</v-card-title>
        <v-card-text>
          <div class="text-body-2 mb-2">Goes back to <b>{{ app.lastDone.version_from || 'the previous version' }}</b>, from the update {{ ago(app.lastDone.finished) }}.</div>
          <v-radio-group v-model="rd.mode" density="compact" hide-details>
            <v-radio value="both" label="Everything: the old version and its data as it was before the update" data-test="rb-both" />
            <v-radio value="image" label="The old version only, keep the data as it is now" data-test="rb-image" />
          </v-radio-group>
          <v-alert v-if="rd.mode === 'both'" type="info" variant="tonal" density="compact" class="mt-2">Anything the app saved since the update is undone. The data as it is now is kept in a hidden folder until you remove it, so nothing is lost for good.</v-alert>
        </v-card-text>
        <v-card-actions><v-spacer /><v-btn @click="rd.open = false">Cancel</v-btn><v-btn color="primary" variant="flat" data-test="rollback-go" @click="doRollback">Undo the update</v-btn></v-card-actions>
      </v-card>
    </v-dialog>
  </div>
</template>

<script setup>
import { ref, reactive, computed } from 'vue';
import { useDisplay } from 'vuetify';
import UpdateRun from './panels/UpdateRun.vue';
import { ago } from './status.js';

const props = defineProps({ app: Object, u: Object, back: { type: Boolean, default: false } });
defineEmits(['back', 'update', 'go']);
const { xs } = useDisplay();
const openLog = ref(''); const testing = ref(false); const testNote = ref(null);
const rd = reactive({ open: false, mode: 'both' });
const modeItems = [{ value: 'notify', title: 'Tell me only' }, { value: 'auto', title: 'Update automatically' }, { value: 'pinned', title: 'Never (stay on this version)' }];
const day = (iso) => new Date(iso).toLocaleDateString([], { day: 'numeric', month: 'short', year: 'numeric' });
const chip = computed(() => ({ available: { text: 'Update available', color: 'warning' }, current: { text: 'Up to date', color: 'success' }, local: { text: 'Built here', color: undefined }, unknown: { text: 'Could not check', color: 'error' } }[props.app.update.status] || { text: props.app.update.status }));
const testText = computed(() => {
  const t = props.app.test;
  if (t.state === 'notyet') return t.text;
  if (t.state === 'cannot') return `Cannot be practised here: ${t.text}`;
  if (t.state === 'failed') return `The last practice restore failed ${ago(t.finished)}: ${t.text}`;
  return `Restored into a sandbox with no network and started ${ago(t.finished)}. ${t.text}`;
});
function openRollback() { Object.assign(rd, { open: true, mode: 'both' }); }
async function doRollback() { rd.open = false; await props.u.rollback(props.app.name, rd.mode); }
async function testNow() {
  testing.value = true; testNote.value = null;
  try { const r = await props.u.testRestore(props.app.name); testNote.value = { ok: r.state === 'ok', text: r.message }; } catch (e) { testNote.value = { ok: false, text: String(e.message || e) }; }
  testing.value = false; await props.u.load();
}
</script>

<style scoped>
.path { word-break: break-all; }
.row-item { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 4px 12px; padding: 6px 0; border-top: 1px solid rgba(var(--v-border-color), 0.12); }
.runlog { font-size: 12px; line-height: 1.4; max-height: 220px; overflow: auto; white-space: pre-wrap; word-break: break-word; padding: 8px; border-radius: 4px; background: rgba(var(--v-theme-on-surface), 0.06); }
</style>
