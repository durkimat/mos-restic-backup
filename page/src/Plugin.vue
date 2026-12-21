<template>
  <div class="shell" :class="{ phone: xs }">
    <div class="d-flex align-center mb-4" style="gap: 8px">
      <h2 class="flex-grow-1">Restic Backup</h2>
      <v-chip v-if="jobs.count.value" color="primary" variant="tonal" size="small" data-test="jobs-chip" @click="jobsOpen = true"><v-icon start size="small" class="spin">mdi-sync</v-icon>{{ jobs.count.value }} running</v-chip>
      <v-btn v-else icon="mdi-sync" variant="text" size="small" aria-label="Running jobs" data-test="jobs-btn" @click="jobsOpen = true" />
    </div>
    <JobsSheet v-model="jobsOpen" :rows="jobs.rows.value" :quiet-sec="jobs.quietSec.value" :now-iso="jobs.nowIso.value" @go="go" />
    <!-- computer: top tabs with icon and label (MOS already has its own left menu) -->
    <v-tabs v-if="!xs" :model-value="tab" class="mb-4" density="comfortable" data-test="tabs" @update:model-value="go($event)">
      <v-tab v-for="t in TABS" :key="t.id" :value="t.id" :prepend-icon="t.icon">{{ t.label }}<v-badge v-if="t.id === 'apps' && ready" :content="ready" color="warning" inline class="ml-1" data-test="apps-badge" /><v-icon v-if="t.id === 'media' && mediaDot" size="small" class="ml-1" :class="{ spin: mediaDot === 'run' }" :color="mediaDot === 'run' ? 'primary' : 'warning'" data-test="media-dot">{{ mediaDot === 'run' ? 'mdi-sync' : 'mdi-alert-circle' }}</v-icon></v-tab>
    </v-tabs>

    <MediaPage v-if="tab === 'media'" />
    <ObjectPage v-else-if="tab === 'home' && objectKind" :kind="objectKind" @back="go('home')" />
    <Status v-show="tab === 'home' && !objectKind" @restore="openRestore" @snapshots="go('settings/undo')" @go="onGo" />
    <Apps v-if="tab === 'apps'" :selected="appName" @open="openApp" @go="onGo" />
    <RestoreHub v-if="tab === 'restore'" :section="restoreSection" :initial-dest="restoreDest" @section="go('restore/' + $event)" />
    <div v-if="tab === 'settings'" data-test="settings-page">
      <v-btn-toggle :model-value="sub" mandatory density="comfortable" divided class="mb-4" @update:model-value="go('settings' + ($event === 'undo' ? '/undo' : ''))">
        <v-btn value="setup" prepend-icon="mdi-cog-outline" data-test="sub-setup">Backups and setup</v-btn>
        <v-btn value="undo" prepend-icon="mdi-camera-timer" data-test="sub-undo">Undo points</v-btn>
      </v-btn-toggle>
      <Setup v-if="sub === 'setup'" />
      <Snapshots v-else :focus="undoFocus" />
    </div>

    <!-- phone: a bar at the bottom of the plugin (thumbs reach it; four items never get cut off) -->
    <nav v-if="xs" class="bottomnav" data-test="bottomnav" aria-label="Sections">
      <button v-for="t in TABS" :key="t.id" type="button" class="bn-item" :class="{ on: tab === t.id }" :aria-current="tab === t.id ? 'page' : undefined" @click="go(t.id)">
        <v-badge v-if="t.id === 'apps' && ready" :content="ready" color="warning"><v-icon>{{ tab === t.id ? t.iconOn : t.icon }}</v-icon></v-badge><v-badge v-else-if="t.id === 'media' && mediaDot" dot :color="mediaDot === 'run' ? 'primary' : 'warning'" data-test="media-dot"><v-icon :class="{ spin: mediaDot === 'run' }">{{ tab === t.id ? t.iconOn : t.icon }}</v-icon></v-badge><v-icon v-else>{{ tab === t.id ? t.iconOn : t.icon }}</v-icon><span>{{ t.label }}</span>
      </button>
    </nav>
  </div>
</template>

<script setup>
import { ref, computed, onMounted, onUnmounted } from 'vue';
import { useDisplay } from 'vuetify';
import Status from './Status.vue';
import RestoreHub from './RestoreHub.vue';
import Setup from './Setup.vue';
import Snapshots from './Snapshots.vue';
import Apps from './Apps.vue';
import ObjectPage from './ObjectPage.vue';
import MediaPage from './MediaPage.vue';
import JobsSheet from './panels/JobsSheet.vue';
import { useJobs } from './lib/useJobs.js';
import { fetchUpdates, fetchStatus } from './status.js';
import { moverState, mediaIssues } from './lib/media.js';

const { xs } = useDisplay();
const jobs = useJobs(); const jobsOpen = ref(false);
const TABS = [
  { id: 'home', label: 'Home', icon: 'mdi-home-outline', iconOn: 'mdi-home' },
  { id: 'apps', label: 'Apps', icon: 'mdi-apps', iconOn: 'mdi-apps' },
  { id: 'media', label: 'Media', icon: 'mdi-movie-open-outline', iconOn: 'mdi-movie-open' },
  { id: 'restore', label: 'Restore', icon: 'mdi-backup-restore', iconOn: 'mdi-backup-restore' },
  { id: 'settings', label: 'Settings', icon: 'mdi-tune-variant', iconOn: 'mdi-tune-variant' },
];
// where the page is, kept in the address after the # so the Back button works and a place can be linked to.
// The old names (status, updates, snapshots, setup) still work.
const LEGACY = { status: 'home', updates: 'apps', snapshots: 'settings/undo', setup: 'settings' };
const here = ref('home');
function read() {
  let h = ''; try { h = (window.location.hash || '').replace(/^#\/?/, ''); } catch (e) { h = ''; }
  if (/^home\/media/.test(h)) h = 'media';   // Media used to live under Home
  const first = h.split('/')[0];
  here.value = LEGACY[first] || (TABS.some((t) => t.id === first) ? h : 'home');
}
const tab = computed(() => here.value.split('/')[0]);
const sub = computed(() => (here.value.split('/')[1] === 'undo' ? 'undo' : 'setup'));
function go(path) {
  here.value = path;
  try { window.location.hash = `#/${path}`; } catch (e) { /* keep the in-memory route */ }
}
const appName = computed(() => (tab.value === 'apps' ? decodeURIComponent(here.value.split('/')[1] || '') : ''));
function openApp(name) { go(name ? `apps/${encodeURIComponent(name)}` : 'apps'); }
// a tile or card on Home asks to open another place
function onGo(l) { if (!l) return; go(l.path || l.tab || 'home'); }
const restoreSection = computed(() => (tab.value === 'restore' && ['files', 'app', 'last', 'worst'].includes(here.value.split('/')[1]) ? here.value.split('/')[1] : 'files'));
const objectKind = computed(() => (tab.value === 'home' && ['places', 'disks', 'flash'].includes(here.value.split('/')[1]) ? here.value.split('/')[1] : ''));
const undoFocus = computed(() => (tab.value === 'settings' ? decodeURIComponent(here.value.split('/')[2] || '') : ''));
const restoreDest = ref('');
function openRestore(id) { restoreDest.value = id; go('restore'); }
// the number of apps with an update waiting, shown on the Apps tab
const ready = ref(0); let timer;
// a spinner on the Media tab while the mover works, an amber mark when something there needs a look
const mediaDot = ref('');
async function mediaState() { try { const st = await fetchStatus(); if (!st || !st.features || !st.features.media) { mediaDot.value = ''; return; } mediaDot.value = moverState(st).state === 'running' ? 'run' : mediaIssues(st).some((i) => i.level !== 'note') ? 'warn' : ''; } catch (e) { /* no mark */ } }
async function countUpdates() { try { const d = await fetchUpdates(); ready.value = ((d && d.containers) || []).filter((c) => c.status === 'available' && c.can_update).length; } catch (e) { /* no badge */ } }
let timer2;
onMounted(() => { read(); window.addEventListener('hashchange', read); countUpdates(); mediaState(); timer = setInterval(countUpdates, 600000); timer2 = setInterval(mediaState, 30000); });
onUnmounted(() => { jobs.stop(); window.removeEventListener('hashchange', read); clearInterval(timer); clearInterval(timer2); });
</script>

<style scoped>
.bottomnav { position: sticky; bottom: 0; z-index: 5; display: flex; background: rgb(var(--v-theme-surface)); border-top: 1px solid rgba(var(--v-border-color), var(--v-border-opacity)); margin: 16px -16px 0; padding-bottom: env(safe-area-inset-bottom); }
.bn-item { flex: 1; min-height: 56px; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px; background: none; border: 0; color: rgba(var(--v-theme-on-surface), 0.7); font-size: 12px; cursor: pointer; }
.bn-item.on { color: rgb(var(--v-theme-primary)); font-weight: 600; }
.shell.phone { padding-bottom: 0; }
.spin { animation: spin 1.2s linear infinite; }
@keyframes spin { to { transform: rotate(360deg); } }
@media (prefers-reduced-motion: reduce) { .spin { animation: none; } }
</style>
