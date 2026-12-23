<template>
  <div class="shell mrb-shell" :class="{ phone: xs }">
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
    <ObjectPage v-else-if="tab === 'home' && objectKind" :kind="objectKind" @back="go('home')" @go="onGo" />
    <Status v-show="tab === 'home' && !objectKind" @go="onGo" />
    <Apps v-if="tab === 'apps'" :selected="appName" @open="openApp" @go="onGo" />
    <RestoreHub v-if="tab === 'restore'" :section="restoreSection" :initial-dest="restoreDest" :focus="undoFocus" @section="go($event ? 'restore/' + $event : 'restore')" @go="onGo" />
    <div v-if="tab === 'settings'" data-test="settings-page">
      <Setup :section="settingsSection" @section="go($event ? 'settings/' + $event : 'settings')" @go="go" />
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
const LEGACY = { status: 'home', updates: 'apps', snapshots: 'restore/undo', setup: 'settings' };
const here = ref('home');
function read() {
  let h = ''; try { h = (window.location.hash || '').replace(/^#\/?/, ''); } catch (e) { h = ''; }
  if (/^home\/media/.test(h)) h = 'media';   // Media used to live under Home
  h = h.replace(/^settings\/undo\//, 'restore/undo/');   // one folder's schedule now lives with the folders
  const first = h.split('/')[0];
  here.value = LEGACY[first] || (TABS.some((t) => t.id === first) ? h : 'home');
}
const tab = computed(() => here.value.split('/')[0]);
const settingsSection = computed(() => (tab.value === 'settings' ? here.value.split('/')[1] || '' : ''));
function go(path) {
  here.value = path;
  try { window.location.hash = `#/${path}`; } catch (e) { /* keep the in-memory route */ }
}
const appName = computed(() => (tab.value === 'apps' ? decodeURIComponent(here.value.split('/')[1] || '') : ''));
function openApp(name) { go(name ? `apps/${encodeURIComponent(name)}` : 'apps'); }
// a tile or card on Home asks to open another place
function onGo(l) { if (!l) return; if (l.dest) restoreDest.value = l.dest; go(l.path || l.tab || 'home'); }
const restoreSection = computed(() => (tab.value === 'restore' && ['files', 'app', 'last', 'worst', 'undo', 'recovery'].includes(here.value.split('/')[1]) ? here.value.split('/')[1] : ''));
const objectKind = computed(() => (tab.value === 'home' && ['places', 'disks', 'flash'].includes(here.value.split('/')[1]) ? here.value.split('/')[1] : ''));
const undoFocus = computed(() => (tab.value === 'restore' && here.value.split('/')[1] === 'undo' ? decodeURIComponent(here.value.split('/')[2] || '') : ''));
const restoreDest = ref('');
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

<style>
/* One look for the whole plugin: sizes, readable colours in dark mode, and the tile grid the pages share. */
.mrb-shell { max-width: 1280px; margin: 0 auto; font-size: 15px; }
.mrb-shell .text-caption { font-size: 13px !important; line-height: 1.45 !important; letter-spacing: 0 !important; }
.mrb-shell .text-body-2 { font-size: 14px !important; line-height: 1.5 !important; }
.mrb-shell h4 { font-size: 17px; font-weight: 600; line-height: 1.3; }
.mrb-shell .v-chip.v-chip--size-x-small { --v-chip-height: 26px; font-size: 13px; }
.mrb-shell .v-chip.v-chip--size-small { --v-chip-height: 28px; font-size: 13.5px; }
.mrb-shell .v-btn.v-btn--size-small, .mrb-shell .v-btn.v-btn--size-x-small { font-size: 13px; }
/* small text buttons and links still need to be easy to tap */
.mrb-shell .v-btn.v-btn--size-x-small:not(.v-btn--icon) { min-height: 32px; }
.mrb-shell .tree-link { display: inline-block; padding: 6px 4px; }
/* tonal colours are the theme's own; on a dark page a dark green or blue text is lost, so lift it towards white */
.v-theme--dark .mrb-shell .text-success, .mrb-shell .text-success.v-theme--dark { color: color-mix(in srgb, rgb(var(--v-theme-success)) 45%, #fff) !important; }
.v-theme--dark .mrb-shell .text-warning, .mrb-shell .text-warning.v-theme--dark { color: color-mix(in srgb, rgb(var(--v-theme-warning)) 45%, #fff) !important; }
.v-theme--dark .mrb-shell .text-error, .mrb-shell .text-error.v-theme--dark { color: color-mix(in srgb, rgb(var(--v-theme-error)) 45%, #fff) !important; }
.v-theme--dark .mrb-shell .text-info, .mrb-shell .text-info.v-theme--dark { color: color-mix(in srgb, rgb(var(--v-theme-info)) 45%, #fff) !important; }
.v-theme--dark .mrb-shell .v-btn--variant-tonal.text-primary, .v-theme--dark .mrb-shell .v-btn--variant-text.text-primary, .mrb-shell .v-btn--variant-tonal.text-primary.v-theme--dark, .mrb-shell .v-btn--variant-text.text-primary.v-theme--dark { color: color-mix(in srgb, rgb(var(--v-theme-primary)) 55%, #fff) !important; }

/* tonal buttons and chips: the fill is the same colour at low strength, so lift the text further towards white */
.v-theme--dark .mrb-shell .v-btn--variant-tonal.text-success, .v-theme--dark .mrb-shell .v-chip--variant-tonal.text-success, .mrb-shell .v-btn--variant-tonal.text-success.v-theme--dark, .mrb-shell .v-chip--variant-tonal.text-success.v-theme--dark { color: color-mix(in srgb, rgb(var(--v-theme-success)) 28%, #fff) !important; }
.v-theme--dark .mrb-shell .v-btn--variant-tonal.text-warning, .v-theme--dark .mrb-shell .v-chip--variant-tonal.text-warning, .mrb-shell .v-btn--variant-tonal.text-warning.v-theme--dark, .mrb-shell .v-chip--variant-tonal.text-warning.v-theme--dark { color: color-mix(in srgb, rgb(var(--v-theme-warning)) 28%, #fff) !important; }
.v-theme--dark .mrb-shell .v-btn--variant-tonal.text-error, .v-theme--dark .mrb-shell .v-chip--variant-tonal.text-error, .mrb-shell .v-btn--variant-tonal.text-error.v-theme--dark, .mrb-shell .v-chip--variant-tonal.text-error.v-theme--dark { color: color-mix(in srgb, rgb(var(--v-theme-error)) 28%, #fff) !important; }
.v-theme--dark .mrb-shell .v-btn--variant-tonal.text-info, .v-theme--dark .mrb-shell .v-chip--variant-tonal.text-info, .mrb-shell .v-btn--variant-tonal.text-info.v-theme--dark, .mrb-shell .v-chip--variant-tonal.text-info.v-theme--dark { color: color-mix(in srgb, rgb(var(--v-theme-info)) 28%, #fff) !important; }
.v-theme--dark .mrb-shell .v-btn--variant-tonal.text-primary, .v-theme--dark .mrb-shell .v-chip--variant-tonal.text-primary, .mrb-shell .v-btn--variant-tonal.text-primary.v-theme--dark, .mrb-shell .v-chip--variant-tonal.text-primary.v-theme--dark { color: color-mix(in srgb, rgb(var(--v-theme-primary)) 30%, #fff) !important; }

/* and on a light page the same colours are a little too pale for small text */
.mrb-shell .v-chip.text-success.v-theme--light { color: color-mix(in srgb, rgb(var(--v-theme-success)) 60%, #000) !important; }
.mrb-shell .v-chip.text-warning.v-theme--light { color: color-mix(in srgb, rgb(var(--v-theme-warning)) 55%, #000) !important; }
.mrb-shell .v-chip.text-info.v-theme--light { color: color-mix(in srgb, rgb(var(--v-theme-info)) 60%, #000) !important; }

/* warning text outside chips too: plain orange on white cannot be read */
.v-theme--light .mrb-shell .text-warning:not(.v-chip), .mrb-shell .text-warning.v-theme--light:not(.v-chip), .v-overlay-container .v-btn--variant-text.text-warning.v-theme--light { color: color-mix(in srgb, rgb(var(--v-theme-warning)) 55%, #000) !important; }
/* notices on a light page: the theme's blue and green are too pale to read on their own tint */
.v-theme--light .mrb-shell .v-alert.text-info, .mrb-shell .v-alert.text-info.v-theme--light { color: color-mix(in srgb, rgb(var(--v-theme-info)) 55%, #000) !important; }
.v-theme--light .mrb-shell .v-alert.text-success, .mrb-shell .v-alert.text-success.v-theme--light { color: color-mix(in srgb, rgb(var(--v-theme-success)) 55%, #000) !important; }
/* a full-screen pop-up is a column: without this one field takes all the spare height */
.v-dialog--fullscreen > .v-overlay__content > .v-card > .v-input, .v-dialog--fullscreen > .v-overlay__content > .v-card > .v-alert { flex: 0 0 auto; }

.mrb-sr { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap; }
.mrb-tiles { display: grid; grid-template-columns: repeat(auto-fill, minmax(210px, 1fr)); gap: 12px; }
.mrb-tile { display: flex; flex-direction: column; gap: 6px; padding: 12px 14px; border-radius: 12px; border: 1px solid rgba(var(--v-border-color), 0.2); background: rgba(var(--v-theme-on-surface), 0.04); min-width: 0; }
.mrb-tile .tile-head { display: flex; align-items: center; justify-content: space-between; gap: 8px; }
.mrb-tile .tile-label { font-size: 13px; color: rgba(var(--v-theme-on-surface), 0.72); }
.mrb-tile .tile-main { font-size: 15px; font-weight: 500; line-height: 1.35; overflow-wrap: anywhere; }
.mrb-tile .tile-chip { align-self: flex-start; margin-top: auto; }
.mrb-tiles.compact .tile-main { font-size: 14.5px; }
@media (max-width: 600px) { .mrb-tiles.compact { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; } .mrb-tiles.compact .mrb-tile { padding: 10px 12px; } }
.mrb-tile.lv-warn { border-color: rgba(var(--v-theme-warning), 0.7); }
.mrb-tile.lv-bad, .mrb-tile.lv-error { border-color: rgba(var(--v-theme-error), 0.7); }
</style>
