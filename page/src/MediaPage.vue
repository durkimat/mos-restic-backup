<template>
  <div data-test="object-media">
    <div class="d-flex align-center mb-3" style="gap: 8px">
      <v-btn icon="mdi-arrow-left" variant="text" size="small" aria-label="Back to Home" data-test="object-back" @click="$emit('back')" />
      <h3 class="text-h6 flex-grow-1">Media library</h3>
      <v-chip v-if="enabled" size="small" variant="tonal">{{ MODES[mode].short }}</v-chip>
    </div>
    <v-alert v-if="error" type="error" variant="tonal" class="mb-3">{{ error }}</v-alert>
    <v-alert v-if="note" :type="note.ok ? 'success' : 'error'" variant="tonal" density="compact" class="mb-3" closable @click:close="note = null">{{ note.text }}</v-alert>

    <v-card v-if="!enabled" class="pa-4 mb-3" data-test="media-off">
      <h4 class="mb-1">Let this plugin look after your media library</h4>
      <p class="text-body-2 mb-3">Your media is kept in a local folder on your disks and in the cloud, and joined into one library for Jellyfin. This plugin keeps the two in step, watches that every part is working, and shows you what is where.</p>
      <v-btn color="primary" variant="flat" :loading="busy === 'enable'" data-test="media-enable" @click="enable">Switch it on</v-btn>
      <div class="text-caption mt-2">It only reads at first. Nothing is copied until the nightly run or until you press Sync now.</div>
    </v-card>

    <template v-else>
      <v-card class="pa-4 mb-3" data-test="mover-card">
        <div class="d-flex align-center" style="gap: 8px"><v-icon :class="{ spin: mover.state === 'running' }" :color="MOVER_COLOR[mover.state]">{{ MOVER_ICON[mover.state] }}</v-icon><strong class="flex-grow-1" data-test="mover-title">{{ mover.title }}</strong></div>
        <div v-if="mover.detail" class="text-body-2 mt-1" data-test="mover-detail">{{ mover.detail }}</div>
        <v-progress-linear v-if="mover.state === 'running'" :indeterminate="mover.pct == null" :model-value="mover.pct || 0" class="mt-2" />
        <div v-for="t in mover.transferring || []" :key="t.name" class="text-caption mt-1 path" data-test="mover-file"><v-icon size="x-small">mdi-file-video-outline</v-icon> {{ t.name }} {{ t.percentage != null ? `· ${t.percentage}%` : '' }}</div>
        <div class="text-caption mt-2 text-medium-emphasis">{{ nextText }}</div>
        <div class="d-flex flex-wrap mt-3" style="gap: 6px">
          <v-btn size="small" color="primary" variant="tonal" :loading="busy === 'run_media_sync'" :disabled="mover.state === 'running'" prepend-icon="mdi-cloud-upload-outline" data-test="media-sync" @click="run('run_media_sync', 'Media sync')">{{ mode === 'cloud_only' ? 'Move to the cloud now' : 'Sync now' }}</v-btn>
          <v-btn v-if="mode !== 'cloud_only'" size="small" variant="outlined" :loading="busy === 'run_media_pull'" :disabled="mover.state === 'running'" prepend-icon="mdi-cloud-download-outline" data-test="media-pull" @click="pullAsk = true">Bring missing files down…</v-btn>
          <v-btn size="small" variant="outlined" :loading="busy === 'run_media_check'" :disabled="mover.state === 'running'" prepend-icon="mdi-compare" data-test="media-check" @click="run('run_media_check', 'Media check')">Check both sides now</v-btn>
          <v-btn size="small" variant="text" :loading="busy === 'run_media_verify'" :disabled="mover.state === 'running'" prepend-icon="mdi-shield-check-outline" data-test="media-verify" @click="run('run_media_verify', 'Content check')">Compare contents too (slow)</v-btn>
        </div>
      </v-card>

      <v-card class="pa-4 mb-3">
        <h4 class="mb-2">How it is built</h4>
        <MediaStructure :status="status" />
        <div class="text-caption mt-2">Your apps see one library. Behind it there are two folders: the local copy on your disks, which is looked at first, and the cloud folder. The mover keeps them in step.</div>
      </v-card>

      <v-card class="pa-4 mb-3" data-test="media-folders">
        <h4 class="mb-2">What lives where</h4>
        <div v-if="!dirs.length" class="text-body-2">Not measured yet. The weekly check measures both sides; press "Check both sides now" to do it now.</div>
        <div v-for="d in dirs" :key="d.name" class="frow" data-test="media-folder">
          <strong class="flex-grow-1">{{ d.name }}</strong>
          <span class="text-caption">Here {{ d.local_files }} files, {{ fmt(d.local_bytes) }}</span><span class="text-caption">Cloud {{ d.cloud_files }} files, {{ fmt(d.cloud_bytes) }}</span>
          <v-chip size="x-small" variant="tonal" :color="d.only_cloud + d.only_local ? 'warning' : 'success'">{{ d.only_cloud + d.only_local ? `${d.only_cloud} only in the cloud, ${d.only_local} only here` : 'match' }}</v-chip>
        </div>
        <div v-if="check" class="text-caption mt-1">Compared {{ ago(check.finished, status.now) }}. {{ check.message }}</div>
        <div v-if="extras.length" class="mt-3" data-test="media-extras"><div class="text-caption mb-1">Kept here only, not copied to the cloud:</div>
          <div v-for="x in extras" :key="x.name" class="text-body-2"><v-icon size="x-small" class="mr-1">mdi-folder-outline</v-icon>{{ x.name }} · {{ fmt(x.bytes) }}</div></div>
      </v-card>

      <v-card class="pa-4 mb-3" data-test="media-mode">
        <h4 class="mb-1">What should the mover do?</h4>
        <v-radio-group :model-value="mode" hide-details density="compact" @update:model-value="setMode">
          <div v-for="(md, k) in MODES" :key="k" class="mb-2"><v-radio :value="k" :label="md.title" :data-test="'mode-' + k" /><div class="text-caption ml-8">{{ md.text }}</div></div>
        </v-radio-group>
        <div class="text-caption">Nothing here ever deletes a media file by itself, except "cloud only", which removes a local file only after its upload has been verified.</div>
      </v-card>
    </template>

    <v-card v-if="setup" class="pa-4 mb-3" data-test="media-setup">
      <div class="d-flex align-center mb-1" style="gap: 8px"><h4 class="flex-grow-1">Set-up checklist</h4><v-chip size="x-small" variant="tonal" :color="setup.ready ? 'success' : 'warning'">{{ setup.ready ? 'All in place' : 'Something is missing' }}</v-chip></div>
      <div v-for="st in setup.steps" :key="st.id" class="srow" :data-test="'step-' + st.id">
        <v-icon size="small" :color="st.state === 'ok' ? 'success' : 'warning'">{{ st.state === 'ok' ? 'mdi-check-circle' : 'mdi-alert-circle-outline' }}</v-icon>
        <div class="flex-grow-1"><b>{{ st.title }}</b><div class="text-caption">{{ st.detail }}</div><div v-if="st.state !== 'ok' && st.how" class="text-caption text-primary">{{ st.how }}</div></div>
        <v-btn v-if="st.state !== 'ok' && st.id === 'staging' && /Create the folders/.test(st.how)" size="x-small" variant="tonal" :loading="busy === 'mkdirs'" data-test="do-mkdirs" @click="doSetup('media_mkdirs', 'mkdirs')">Create the folders</v-btn>
        <v-btn v-if="st.state !== 'ok' && st.id === 'mover'" size="x-small" variant="tonal" :loading="busy === 'retire'" data-test="do-retire" @click="doSetup('media_retire_legacy', 'retire')">Switch off the old mover</v-btn>
      </div>
      <v-btn size="small" variant="text" class="mt-2" :loading="busy === 'run_media_plan'" data-test="plan-again" @click="run('run_media_plan', 'Media set-up check')">Check again</v-btn>
    </v-card>

    <v-dialog v-model="pullAsk" max-width="480"><v-card class="pa-4"><h3 class="text-subtitle-1 mb-2">Bring missing files down?</h3>
      <div class="text-body-2">This copies every file that is only in the cloud to your local disks. It can be a lot of data and uses your internet connection, at the speed limit set under Settings. Nothing is deleted. It takes as long as it takes, and you can leave this page.</div>
      <v-card-actions><v-spacer /><v-btn @click="pullAsk = false">Cancel</v-btn><v-btn color="primary" variant="flat" data-test="pull-go" @click="pullAsk = false; run('run_media_pull', 'Bring media down')">Start</v-btn></v-card-actions></v-card></v-dialog>
  </div>
</template>

<script setup>
import { ref, computed, onMounted, onUnmounted } from 'vue';
import MediaStructure from './panels/MediaStructure.vue';
import { fetchStatus, fetchSettings, saveSettings, runAction, doAction, ago } from './status.js';
import { MODES, moverState, fmtMediaBytes } from './lib/media.js';
import { nextRuns } from './lib/schedule.js';

defineEmits(['back']);
const status = ref({}); const error = ref(''); const note = ref(null); const busy = ref(''); const pullAsk = ref(false);
const fmt = fmtMediaBytes;
const enabled = computed(() => !!(status.value.features && status.value.features.media));
const mode = computed(() => (status.value.media && status.value.media.mode) || (status.value.features && status.value.features.media_mode) || 'keep_both');
const mover = computed(() => moverState(status.value));
const check = computed(() => status.value.media && status.value.media.check);
const dirs = computed(() => Object.entries((check.value && check.value.dirs) || {}).map(([name, d]) => ({ name, ...d })));
const extras = computed(() => (status.value.media && status.value.media.extras) || []);
const setup = computed(() => (status.value.media && status.value.media.setup) || null);
const MOVER_ICON = { running: 'mdi-sync', idle: 'mdi-check-circle', failed: 'mdi-alert-octagon', waiting: 'mdi-pause-circle-outline', off: 'mdi-minus-circle-outline' };
const MOVER_COLOR = { running: 'primary', idle: 'success', failed: 'error', waiting: undefined, off: undefined };
const nextText = computed(() => {
  const c = status.value.schedule && status.value.schedule.media_sync; if (!c || !enabled.value || mode.value === 'local_only') return '';
  const r = nextRuns(c, 1, new Date(status.value.now || Date.now())); return r.length ? `Next run: ${r[0].toLocaleString([], { weekday: 'short', hour: '2-digit', minute: '2-digit' })}.` : '';
});
async function load() { try { status.value = (await fetchStatus()) || {}; error.value = ''; } catch (e) { error.value = String(e.message || e); } }
async function run(fn, label) { busy.value = fn; try { await runAction(fn, label); note.value = { ok: true, text: `${label} started. Progress appears here.` }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } setTimeout(() => { busy.value = ''; load(); }, 3000); }
async function changeSettings(fn) { const s = await fetchSettings(); s.media = s.media || {}; fn(s.media); await saveSettings(s); }
async function enable() { busy.value = 'enable'; try { await changeSettings((m) => { m.enabled = true; }); note.value = { ok: true, text: 'Switched on. The status fills in within a few minutes.' }; await runAction('run_media_plan', 'Media set-up check'); } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } busy.value = ''; setTimeout(load, 3000); }
async function setMode(v) { try { await changeSettings((m) => { m.mode = v; }); note.value = { ok: true, text: `Saved: ${MODES[v].title}.` }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } setTimeout(load, 2500); }
async function doSetup(type, key) { busy.value = key; try { const r = await doAction(await fetchSettings(), { type }, 'Media set-up', 300000); note.value = { ok: r.state === 'ok', text: r.message }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } busy.value = ''; load(); }
let timer; onMounted(() => { load(); timer = setInterval(load, 10000); }); onUnmounted(() => clearInterval(timer));
</script>

<style scoped>
.frow { display: flex; flex-wrap: wrap; align-items: center; gap: 4px 12px; padding: 6px 0; border-top: 1px solid rgba(var(--v-border-color), 0.12); }
.srow { display: flex; align-items: flex-start; gap: 10px; padding: 8px 0; border-top: 1px solid rgba(var(--v-border-color), 0.12); }
.path { word-break: break-all; }
.spin { animation: spin 1.2s linear infinite; }
@keyframes spin { to { transform: rotate(360deg); } }
@media (prefers-reduced-motion: reduce) { .spin { animation: none; } }
</style>
