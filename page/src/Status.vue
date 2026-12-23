<template>
  <div>
    <v-alert v-if="error" type="error" variant="tonal" class="mb-4">Could not read the backup status: {{ error }}</v-alert>

    <!-- overall health -->
    <v-card :color="heroColor" variant="tonal" class="pa-5 mb-4" data-test="hero">
      <div class="d-flex align-center flex-wrap hero-body" style="gap: 16px">
        <v-icon size="56" :color="heroColor">{{ heroIcon }}</v-icon>
        <div class="flex-grow-1">
          <div class="text-h5" data-test="hero-title">{{ heroTitle }}</div>
          <ReasonActions v-if="sum.items[0] && sum.items[0].level !== 'note'" :reason="sum.items[0]" @changed="load" @confirm-test="bootConfirm = true" />
          <div v-for="t in sum.strips" :key="t" class="text-body-1 mt-1" data-test="hero-strip"><v-icon size="small" class="mr-1">mdi-sync</v-icon>{{ t }}</div>
          <JobRow v-for="j in homeJobs" :key="j.id" :job="j" :quiet="jobsState.quietSec.value[j.id] || 0" :now="(status && status.now) || ''" class="hero-job" />
          <div v-for="r in sum.items.filter((x, i) => i > 0 && x.level !== 'note')" :key="r.why" class="text-body-1 mt-1" data-test="hero-reason"><v-icon size="small" class="mr-1">mdi-circle-small</v-icon>{{ r.why }}<ReasonActions :reason="r" @changed="load" @confirm-test="bootConfirm = true" /></div>
          <div v-for="r in sum.items.filter((x) => x.level === 'note')" :key="r.why" class="text-body-2 mt-1" data-test="hero-note"><v-icon size="x-small" color="info" class="mr-1">mdi-information-slab-box</v-icon>{{ r.why }}<ReasonActions :reason="r" @changed="load" @confirm-test="bootConfirm = true" /></div>
          <div v-if="!sum.reasons.length && !sum.notes.length && !sum.strips.length && sum.level === 'ok'" class="text-body-1">Everything the plugin checks looks healthy.</div>
          <div class="d-flex flex-wrap mt-2" style="gap: 8px" data-test="hero-facts">
            <v-chip v-if="newest" size="small" variant="tonal" prepend-icon="mdi-history">Last backup {{ ago(newest, status && status.now) }}</v-chip>
            <v-chip v-if="next" size="small" variant="tonal" prepend-icon="mdi-clock-outline">Next backup {{ nextText }}</v-chip>
            <v-chip v-else-if="status && !status.enabled" size="small" variant="tonal" prepend-icon="mdi-pause-circle-outline">Automatic backups are off</v-chip>
          </div>
        </div>
        <div v-if="sum.state === 'unset'" class="d-flex flex-column">
          <v-btn color="primary" prepend-icon="mdi-cog-outline" data-test="set-up" @click="$emit('go', { tab: 'settings', path: 'settings/places' })">Set it up</v-btn>
        </div>
        <div v-else class="d-flex flex-column" style="gap: 8px">
          <v-btn color="primary" :loading="busy === 'run_backup'" :disabled="sum.running" prepend-icon="mdi-cloud-upload-outline" @click="act('run_backup', 'Restic backup')">Back up now</v-btn>
          <v-btn variant="text" size="small" :loading="busy === 'run_backup_local'" :disabled="sum.running" @click="act('run_backup_local', 'Restic local backup')">Local copy only</v-btn>
        </div>
      </div>
    </v-card>

    <UpdatesReady :u="u" @go="$emit('go', $event)" />
    <v-card v-if="bootOff" class="px-3 mb-4">
      <button type="button" class="set-row" data-test="need-boot" @click="$emit('go', { tab: 'settings', path: 'settings/flash' })"><v-icon size="small" color="warning">mdi-restart</v-icon><span class="flex-grow-1">Weekly boot test is not scheduled<span class="text-caption d-block">Opens Settings, Boot flash</span></span><v-icon size="small" aria-hidden="true">mdi-chevron-right</v-icon></button>
    </v-card>

    <div class="d-flex align-center flex-wrap mb-2" style="gap: 8px">
      <h3 class="text-subtitle-1 flex-grow-1">What is protected</h3>
      <v-btn-toggle :model-value="view" mandatory density="compact" variant="outlined" divided aria-label="How to show what is protected" data-test="views" @update:model-value="setView">
        <v-btn v-for="v in VIEWS" :key="v.id" :value="v.id" size="small" :prepend-icon="v.icon" :data-test="'view-' + v.id">{{ v.label }}</v-btn>
      </v-btn-toggle>
    </div>
    <v-card v-if="view === 'list'" class="px-3 mb-2" data-test="protected">
      <button v-for="p in protectedRows" :key="p.id" type="button" class="set-row" :data-test="'row-' + p.id" @click="openRow(p)">
        <v-icon size="small">{{ p.icon }}</v-icon><span class="flex-grow-1">{{ p.label }}</span><span class="text-caption text-right">{{ p.value }}</span><v-icon size="small" :color="p.color" :aria-label="p.state">{{ p.mark }}</v-icon>
      </button>
    </v-card>
    <SystemMap v-else-if="view === 'map'" :tiles="tiles" :status="status" :apps="u.model.value.apps" :compact="xs" class="mb-4" @go="$emit('go', $event)" @app="$emit('go', { tab: 'apps', path: 'apps/' + encodeURIComponent($event) })" @hide="hideTile" />
    <StatusStrip v-else :tiles="tiles" :summary="stripLine" class="mb-3" @go="$emit('go', $event)" @hide="hideTile" />

    <v-card class="pa-3 mb-2 d-flex align-center" style="gap: 10px; cursor: pointer" tabindex="0" role="button" data-test="could-recover" @click="$emit('go', { tab: 'restore', path: 'restore/recovery' })" @keydown.enter="$emit('go', { tab: 'restore', path: 'restore/recovery' })" @keydown.space.prevent="$emit('go', { tab: 'restore', path: 'restore/recovery' })">
      <v-icon>mdi-check-decagram-outline</v-icon>
      <div class="flex-grow-1"><strong>Could you recover?</strong><div class="text-caption">{{ proof }}</div></div>
      <v-icon size="small">mdi-chevron-right</v-icon>
    </v-card>

    <TileSheet :tile="rowSheet" @close="rowSheet = null" @go="(l) => { rowSheet = null; $emit('go', l); }" @hide="(id) => { rowSheet = null; hideTile(id); }" />

    <v-dialog v-model="bootConfirm" max-width="480">
      <v-card class="pa-4" data-test="boot-confirm">
        <h3 class="text-subtitle-1 mb-2">Boot the spare flash now?</h3>
        <div class="text-body-2">The NAS restarts from the spare flash, checks itself, and restarts again onto the main flash. It is unavailable for about 10 minutes and your apps stop and start twice. Stay near the NAS for the first test, in case it needs a power cycle.</div>
        <v-card-actions><v-spacer /><v-btn @click="bootConfirm = false">Cancel</v-btn><v-btn color="warning" data-test="boot-go" @click="bootConfirm = false; act('run_boot_test', 'Spare flash boot test')">Start the test</v-btn></v-card-actions>
      </v-card>
    </v-dialog>
    <p v-if="status && status.now" class="text-caption mt-4">Status as of {{ time(status && status.now) }}.</p>
  </div>
</template>

<script setup>
import { ref, computed, onMounted, onUnmounted } from 'vue';
import ReasonActions from './panels/ReasonActions.vue';
import StatusStrip from './panels/StatusStrip.vue';
import TileSheet from './panels/TileSheet.vue';
import JobRow from './panels/JobRow.vue';
import { listJobs } from './lib/jobs.js';
import { useJobs } from './lib/useJobs.js';
import SystemMap from './panels/SystemMap.vue';
import { useDisplay } from 'vuetify';
import UpdatesReady from './panels/UpdatesReady.vue';
import { useUpdates } from './lib/useUpdates.js';
import { buildStrip, stripSummary } from './lib/strip.js';
import { watchBootTest } from './lib/health.js';
import { readiness } from './lib/readiness.js';
import { fetchStatus, fetchSettings, saveSettings, runAction, summarize, destinationRows, nextBackup, ago, fmtTime } from './status.js';

const emit = defineEmits(['go']);
const { xs } = useDisplay();
// the list is the default; the picture is one tap away and the choice is remembered on this device
const stored = (() => { try { return window.localStorage.getItem('mrb.homeView'); } catch (e) { return null; } })();
const VIEWS = [{ id: 'map', label: 'Picture', icon: 'mdi-map-outline' }, { id: 'tiles', label: 'Tiles', icon: 'mdi-view-grid-outline' }, { id: 'list', label: 'List', icon: 'mdi-format-list-bulleted' }];
const choice = ref(VIEWS.some((v) => v.id === stored) ? stored : '');
const view = computed(() => choice.value || 'list');
function setView(v) { choice.value = v; try { window.localStorage.setItem('mrb.homeView', v); } catch (e) { /* not remembered */ } }
const u = useUpdates();
const tiles = computed(() => buildStrip(status.value, { ready: u.model.value.ready, updatesOn: u.cfg.value ? !!(u.cfg.value.updates && u.cfg.value.updates.enabled) : true }));
async function hideTile(id) {
  try { const s = await fetchSettings(); s.ui = s.ui || {}; s.ui.hidden_safeguards = [...new Set([...(s.ui.hidden_safeguards || []), id])]; await saveSettings(s); } catch (e) { error.value = String(e.message || e); }
  load();
}
const ROWS = { local: 'Local copy', offsite: 'Off-site copy', disks: 'Disks and pools', spare: 'Boot flash spare', media: 'Media library', flashcopy: 'Boot flash copy off-site', boot: 'Weekly boot test', testrestores: 'Test restores', kit: 'Password check', undo: 'Undo points', cloud: 'Cloud space', heat: 'Heat and power', network: 'Network', ups: 'UPS' };
const SETUP = { local: 'places', offsite: 'places', spare: 'flash', flashcopy: 'flash', boot: 'flash', media: 'media' };
const MARK = { you: ['mdi-account-check-outline', undefined, 'yours to check'], ok: ['mdi-check-circle', 'success', 'healthy'], run: ['mdi-sync', 'info', 'running'], note: ['mdi-information', 'info', 'note'], wait: ['mdi-clock-outline', 'grey', 'waiting'], warn: ['mdi-alert', 'warning', 'needs attention'], bad: ['mdi-alert-circle', 'error', 'problem'], off: ['mdi-minus-circle-outline', 'grey', 'not set up'] };
const troubledPool = (t) => { const g = (t.groups || []).find((x) => x.level !== 'ok'); return g ? `${g.label}: ${g.word}` : 'Check the disks'; };
const protectedRows = computed(() => Object.keys(ROWS).map((id) => tiles.value.find((t) => t.id === id)).filter(Boolean).map((t) => {
  const [mark, color, state] = MARK[t.use ? t.badge || 'ok' : 'off'] || MARK.ok;
  const n = (t.groups || []).reduce((a, g) => a + g.total, 0);
  const value = !t.use ? (t.offText || (t.id === 'disks' ? 'Not reported' : t.id === 'boot' ? 'Not scheduled' : 'Not set up')) : t.id === 'disks' ? (t.badge === 'ok' ? (n ? `${n} healthy` : 'Healthy') : t.count && n ? `${t.count} of ${n} need${t.count === 1 ? 's' : ''} a look` : troubledPool(t)) : t.sum || (t.badge === 'ok' ? 'Healthy' : 'Waiting');
  return { id: t.id, icon: t.icon, label: ROWS[t.id], value, mark, color, state, use: t.use, link: t.link };
}));
const rowSheet = ref(null);
// a row opens its page; one with no page of its own (network, UPS) explains itself instead
const openRow = (p) => {
  if (!p.use && SETUP[p.id]) emit('go', { tab: 'settings', path: 'settings/' + SETUP[p.id] });
  else if (p.link) emit('go', p.link);
  else rowSheet.value = tiles.value.find((t) => t.id === p.id);
};
const bootOff = computed(() => { const t = tiles.value.find((x) => x.id === 'boot'); return !!(status.value && status.value.features && status.value.features.second_flash && t && !t.use); });
const stripLine = computed(() => {
  const items = status.value ? readiness(status.value) : null;
  return stripSummary(tiles.value, items && { passed: items.filter((i) => i.state === 'ok').length, total: items.length }, status.value);
});
const bootConfirm = ref(false); const status = ref(null); const error = ref(''); const busy = ref('');
const sum = computed(() => summarize(status.value));
const proof = computed(() => {
  if (!status.value) return '';
  const items = readiness(status.value);
  return `${items.filter((i) => i.state === 'ok').length} of ${items.length} ways back proven`;
});
const jobsState = useJobs();
const homeJobs = computed(() => listJobs(status.value).filter((j) => j.page !== 'media'));   // media has its own page; a restore belongs here too
const rows = computed(() => destinationRows(status.value));
const next = computed(() => nextBackup(status.value));
const newest = computed(() => rows.value.map((r) => r.lastOk).filter(Boolean).sort().pop());
const heroColor = computed(() => ({ ok: 'success', warn: 'warning', bad: 'error', none: status.value && sum.value.state === 'starting' ? 'info' : 'grey' }[sum.value.level]));
const heroIcon = computed(() => ({ protected: 'mdi-shield-check', attention: 'mdi-shield-alert', problem: 'mdi-shield-off', starting: 'mdi-shield-outline', unset: 'mdi-shield-plus-outline', unknown: 'mdi-shield-sync-outline' }[sum.value.state]));
const heroTitle = computed(() => sum.value.title);
const nextText = computed(() => {
  const d = next.value; if (!d) return '';
  const t = d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  const days = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(new Date().getFullYear(), new Date().getMonth(), new Date().getDate())) / 864e5);
  return days === 0 ? `today at ${t}` : days === 1 ? `tomorrow at ${t}` : `${d.toLocaleDateString([], { weekday: 'long' })} at ${t}`;
});
const time = (iso) => fmtTime(iso);
let timer;
async function load() { try { status.value = await fetchStatus(); error.value = ''; } catch (e) { error.value = String(e.message || e); } }
async function act(fn, label) {
  busy.value = fn; try { await runAction(fn, label); } catch (e) { error.value = String(e.message || e); } setTimeout(() => { busy.value = ''; load(); }, 3000);
  if (fn === 'run_boot_test') watchBootTest(load);   // the first minute matters: show each step as it happens
}
onMounted(() => { load(); u.load(); timer = setInterval(load, 15000); });
onUnmounted(() => { clearInterval(timer); jobsState.stop(); });
</script>

<style scoped>
.hero-body { color: rgb(var(--v-theme-on-surface)); }
.set-row { display: flex; align-items: center; gap: 10px; width: 100%; min-height: 48px; padding: 6px 0; text-align: left; background: none; border: 0; border-top: 1px solid rgba(var(--v-border-color), 0.2); color: inherit; font: inherit; cursor: pointer; }
.set-row:first-child { border-top: 0; }
.set-row:focus-visible { outline: 2px solid rgb(var(--v-theme-primary)); }
</style>
