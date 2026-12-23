<template>
  <div data-test="restore-hub">
    <div v-if="section" class="d-flex align-center mb-3" style="gap: 8px">
      <v-btn icon="mdi-arrow-left" variant="text" size="small" aria-label="Back to Restore" data-test="sec-back" @click="$emit('section', '')" />
      <h3 class="text-h6">{{ TITLES[section] }}</h3>
    </div>
    <v-alert v-if="statusError" type="error" variant="tonal" class="mb-3" data-test="hub-error">Could not read the backup status: {{ statusError }}</v-alert>
    <v-alert v-if="latest && (!section || section === 'files') && seen !== latest.at" :type="latest.type" variant="tonal" density="compact" closable class="mb-3" data-test="latest-restore" @click:close="dismiss(latest.at)"><b>{{ latest.title }}</b> {{ latest.text }}</v-alert>
    <template v-if="!section">
      <h3 class="text-h6 mb-2">What do you need back?</h3>
      <template v-for="g in GROUPS" :key="g.title">
        <h4 v-if="g.title" class="mt-3 mb-2">{{ g.title }}</h4>
        <v-card class="px-3">
          <button v-for="s in g.items" :key="s.id" type="button" class="set-row" :data-test="s.proof ? 'proof-' + s.proof : 'sec-' + s.id" @click="$emit('section', s.id)">
            <v-icon size="small">{{ s.icon }}</v-icon><span class="flex-grow-1">{{ s.label }}<span class="text-caption d-block">{{ s.text }}</span></span><v-icon size="small" aria-hidden="true">mdi-chevron-right</v-icon>
          </button>
          <button v-if="g.title === 'Could you recover?'" type="button" class="set-row" data-test="sec-recovery" @click="$emit('section', 'recovery')">
            <v-icon size="small">mdi-play-circle-outline</v-icon><span class="flex-grow-1">Run a test or see the details</span><v-icon size="small" aria-hidden="true">mdi-chevron-right</v-icon>
          </button>
        </v-card>
      </template>
      <v-card class="px-3 mt-3">
        <button type="button" class="set-row" :aria-expanded="checklist ? 'true' : 'false'" data-test="emergency-open" @click="checklist = !checklist">
          <v-icon size="small">mdi-lifebuoy</v-icon><span class="flex-grow-1">Emergency checklist<span class="text-caption d-block">Read or download it before you need it</span></span><v-icon size="small" aria-hidden="true">{{ checklist ? 'mdi-chevron-up' : 'mdi-chevron-down' }}</v-icon>
        </button>
        <div v-if="checklist" class="pb-3" data-test="emergency">
          <ol class="pl-4 text-body-2"><li v-for="e in list" :key="e[0]" class="mb-1"><b>{{ e[0] }}</b> {{ e[1] }}</li></ol>
          <v-btn size="small" variant="outlined" prepend-icon="mdi-download" data-test="emergency-download" @click="download">Download this list</v-btn>
          <div class="text-caption mt-1">If the NAS is down this page does not load, so keep a copy somewhere else.</div>
        </div>
      </v-card>
    </template>
    <template v-if="section === 'files'">
      <v-btn-toggle v-model="source" mandatory density="compact" divided class="mb-3" data-test="files-source">
        <v-btn value="backup" prepend-icon="mdi-cloud-upload-outline" data-test="src-backup">Backup</v-btn>
        <v-btn value="undo" prepend-icon="mdi-history" data-test="src-undo">Undo point<span class="d-none d-sm-inline">&nbsp;(instant)</span></v-btn>
      </v-btn-toggle>
      <Restore v-if="source === 'backup'" :initial-dest="initialDest" />
      <UndoPick v-else />
    </template>
    <PutAppBack v-else-if="section === 'app'" />
    <Snapshots v-else-if="section === 'undo'" :focus="focus" @go="$emit('go', { path: $event })" />
    <RecoveryProof v-else-if="section === 'recovery'" @go="$emit('go', $event)" />
    <WorstGuide v-else-if="section === 'worst'" :status="status" @section="$emit('section', $event)" />
    <div v-else-if="section === 'last' && status" data-test="last-restore">
      <v-card class="pa-4 mb-3">
        <h3 class="text-subtitle-1 mb-1">Last files restored</h3>
        <div v-if="status && status.last_restore" class="text-body-2">{{ status.last_restore.files }} items restored into <code>{{ status.last_restore.target }}</code>, {{ ago(status.last_restore.finished, status.now) }}.</div>
        <div v-else class="text-body-2">Nothing has been restored from here yet.</div>
      </v-card>
      <v-card class="pa-4">
        <h3 class="text-subtitle-1 mb-1">Last app put back</h3>
        <div v-if="status && status.recover && status.recover.last" class="text-body-2">{{ status.recover.last.app }} was put back from undo point {{ status.recover.last.snapshot }} ({{ status.recover.last.repo }}) {{ ago(status.recover.last.finished, status.now) }}{{ status.recover.last.healthy === false ? ', but it did not become healthy' : '' }}.</div>
        <div v-else class="text-body-2">No app has been put back from here yet.</div>
      </v-card>
    </div>
  </div>
</template>

<script setup>
import { ref, computed, watch, onMounted } from 'vue';
import Snapshots from './Snapshots.vue';
import RecoveryProof from './panels/RecoveryProof.vue';
import Restore from './Restore.vue';
import PutAppBack from './panels/PutAppBack.vue';
import UndoPick from './panels/UndoPick.vue';
import WorstGuide from './panels/WorstGuide.vue';
import { emergency, emergencyText } from './lib/emergency.js';
import { readiness } from './lib/readiness.js';
import { fetchStatus, fetchSettings, ago } from './status.js';
import { RESTORES } from './lib/jobs.js';

const props = defineProps({ section: { type: String, default: '' }, initialDest: { type: String, default: '' }, focus: { type: String, default: '' } });
defineEmits(['section', 'go']);
// the same readiness list "Could you recover?" shows, so the two can never disagree
const PROOF = [['app', 'An app', 'apps'], ['pool', 'A pool', 'pool'], ['boot', 'The boot flash', 'flash'], ['all', 'The whole NAS', 'offsite']];
const PROVEN = { ok: 'mdi-check-circle', stale: 'mdi-clock-alert-outline', untested: 'mdi-help-circle-outline', problem: 'mdi-alert' };
// with no status, say so: "not proven" and "nothing restored" would be claims
const unread = computed(() => (statusError.value ? 'Could not be read' : 'Reading…'));
const proofRows = computed(() => {
  const items = status.value ? readiness(status.value) : [];
  return PROOF.map(([id, label, from]) => {
    if (!status.value) return { id: 'recovery', proof: id, label, text: unread.value, icon: PROVEN.untested };
    const i = items.find((x) => x.id === from) || { state: 'untested' };
    const text = i.state === 'ok' ? `Proven${i.proven ? ' ' + ago(i.proven, status.value.now) : ''}` : { stale: 'Check due', problem: 'There is a problem', untested: 'Not fully proven yet' }[i.state];
    return { id: 'recovery', proof: id, label, text, icon: PROVEN[i.state] };
  });
});
const undoText = computed(() => {
  if (!status.value) return unread.value;
  const p = (status.value && status.value.snapshots && status.value.snapshots.summary && status.value.snapshots.summary.policies) || [];
  const newest = Math.max(0, ...p.map((x) => x.newest_epoch || 0));
  return p.length ? `Browse ${p.length} folder${p.length === 1 ? '' : 's'}${newest ? ' · newest ' + ago(new Date(newest * 1000).toISOString(), status.value.now) : ''}` : 'Get files back, or change how often they are taken';
});
// once closed, the same result stays closed
const seen = ref(''); try { seen.value = window.localStorage.getItem('mrb.seenRestore') || ''; } catch (e) { /* no storage */ }
function dismiss(at) { seen.value = at; try { window.localStorage.setItem('mrb.seenRestore', at); } catch (e) { /* no storage */ } }
// what became of the last restore, so that closing or reloading the page does not lose it
const latest = computed(() => {
  const s = status.value; if (!s) return null;
  const now = new Date(s.now || Date.now()).getTime();
  const [type, a] = Object.entries(s.actions || {}).filter(([k, v]) => RESTORES.includes(k) && v && !/^(preview|dry run)/i.test(String(v.message)))
    .sort((x, y) => new Date(y[1].finished) - new Date(x[1].finished))[0] || [];
  if (!a) return null;
  if (a.state === 'running') return s.jobs && s.jobs[type] ? { type: 'info', title: 'A restore is running.', text: 'Follow it under Running jobs.' } : null;
  if (now - new Date(a.finished).getTime() > 24 * 3.6e6) return null;
  return { at: a.finished, type: a.state === 'ok' ? 'success' : 'error', title: `${a.state === 'ok' ? 'Restore finished' : 'Restore failed'} ${ago(a.finished, s.now)}.`, text: a.message };
});
const lastText = computed(() => { if (!status.value) return unread.value; const l = status.value && status.value.last_restore; return l ? `${l.files} items, ${ago(l.finished, status.value.now)}` : 'Nothing restored yet'; });
const GROUPS = computed(() => [
  { title: '', items: [
    { id: 'files', label: 'Some files', text: 'From a backup or an undo point', icon: 'mdi-file-restore-outline' },
    { id: 'app', label: 'One app', text: 'Put it back as it was', icon: 'mdi-application-import' },
    { id: 'worst', label: 'Something broke badly', text: 'A disk, a pool, the boot flash or the whole NAS', icon: 'mdi-alert-outline' },
  ] },
  { title: 'Undo points', items: [{ id: 'undo', label: 'Folders with undo points', text: undoText.value, icon: 'mdi-camera-timer' }] },
  { title: 'Could you recover?', items: proofRows.value },
  { title: 'Record', items: [{ id: 'last', label: 'Last restore', text: lastText.value, icon: 'mdi-history' }] },
]);
const TITLES = { files: 'Some files', app: 'Put an app back', worst: 'Something broke badly', undo: 'Undo points', recovery: 'Could you recover?', last: 'Last restore' };
const checklist = ref(false);
const source = ref('backup');
const status = ref(null);
const statusError = ref('');
const destinations = ref([]);
const list = computed(() => emergency(destinations.value));
onMounted(async () => {
  await readStatus();
  try { destinations.value = (await fetchSettings()).destinations || []; } catch (e) { /* the list still works without names */ }
});
async function readStatus() { try { status.value = await fetchStatus(); statusError.value = ''; } catch (e) { statusError.value = String(e.message || e); } }
watch(() => props.section, (v) => { if (!v) readStatus(); });
function download() {
  const url = URL.createObjectURL(new Blob([emergencyText(destinations.value)], { type: 'text/plain' }));
  const a = document.createElement('a'); a.href = url; a.download = 'if-something-goes-wrong.txt'; document.body.appendChild(a); a.click(); a.remove(); URL.revokeObjectURL(url);
}
</script>

<style scoped>
.set-row { display: flex; align-items: center; gap: 10px; width: 100%; min-height: 52px; padding: 6px 0; text-align: left; background: none; border: 0; border-top: 1px solid rgba(var(--v-border-color), 0.2); color: inherit; font: inherit; cursor: pointer; }
.set-row:first-child { border-top: 0; }
.set-row:focus-visible { outline: 2px solid rgb(var(--v-theme-primary)); }
</style>
