<template>
  <div>
    <v-alert v-if="loadError" type="error" variant="tonal" class="mb-4">{{ loadError }}</v-alert>
    <v-skeleton-loader v-if="!s && !loadError" type="card, card" />
    <template v-else-if="s">
      <p class="text-body-2 mb-4">
        Set up what is backed up, where it goes and when. Fields marked <b>*</b> are required. Nothing changes until you press <b>Save and apply</b> at the bottom.
      </p>

      <v-alert v-if="check.errors.length" type="warning" variant="tonal" class="mb-3" title="To fix before saving">
        <ul class="pl-4"><li v-for="e in check.errors" :key="e">{{ e }}</li></ul>
      </v-alert>
      <v-alert v-if="check.warnings.length" type="info" variant="tonal" class="mb-3" title="Worth knowing">
        <ul class="pl-4"><li v-for="w in check.warnings" :key="w">{{ w }}</li></ul>
      </v-alert>

      <v-switch v-model="s.enabled" color="primary" density="comfortable" hide-details label="Run backups automatically on the schedule below" class="mb-2" />

      <div class="d-flex flex-wrap mb-3" style="gap: 8px" data-test="steps">
        <v-chip v-for="st in steps" :key="st.i" :color="st.done ? 'success' : st.optional || st.unknown ? undefined : 'warning'" :variant="st.done ? 'tonal' : 'outlined'" size="small" :prepend-icon="st.done ? 'mdi-check-circle-outline' : st.optional || st.unknown ? 'mdi-circle-outline' : 'mdi-alert-circle-outline'" @click="openStep(st.panel)">
          {{ st.i + 1 }}. {{ st.t }}<span v-if="st.optional && !st.done">&nbsp;(optional)</span>
        </v-chip>
      </div>

      <v-expansion-panels v-model="open" multiple class="mb-4">
        <v-expansion-panel value="apps" data-test="grp-apps">
          <v-expansion-panel-title><v-icon class="mr-3">mdi-apps</v-icon>Apps and updates</v-expansion-panel-title>
          <v-expansion-panel-text><UpdatesPanel :settings="s" /></v-expansion-panel-text>
        </v-expansion-panel>
        <v-expansion-panel value="places" data-test="grp-places">
          <v-expansion-panel-title><v-icon class="mr-3">mdi-database-outline</v-icon>1. Where backups are kept</v-expansion-panel-title>
          <v-expansion-panel-text><DestinationsPanel :settings="s" /></v-expansion-panel-text>
        </v-expansion-panel>
        <v-expansion-panel value="password" data-test="grp-password">
          <v-expansion-panel-title><v-icon class="mr-3">mdi-key-outline</v-icon>2. Encryption password</v-expansion-panel-title>
          <v-expansion-panel-text><PasswordPanel :settings="s" /></v-expansion-panel-text>
        </v-expansion-panel>
        <v-expansion-panel value="sources" data-test="grp-sources">
          <v-expansion-panel-title><v-icon class="mr-3">mdi-folder-multiple-outline</v-icon>3. What to back up</v-expansion-panel-title>
          <v-expansion-panel-text><SourcesPanel :settings="s" /></v-expansion-panel-text>
        </v-expansion-panel>
        <v-expansion-panel value="media" data-test="grp-media">
          <v-expansion-panel-title><v-icon class="mr-3">mdi-movie-open-outline</v-icon>Media library</v-expansion-panel-title>
          <v-expansion-panel-text><MediaPanel :settings="s" /></v-expansion-panel-text>
        </v-expansion-panel>
        <v-expansion-panel value="schedule" data-test="grp-schedule">
          <v-expansion-panel-title><v-icon class="mr-3">mdi-calendar-clock</v-icon>4. Schedules</v-expansion-panel-title>
          <v-expansion-panel-text><SchedulePanel :settings="s" /></v-expansion-panel-text>
        </v-expansion-panel>
        <v-expansion-panel value="flash" data-test="grp-flash">
          <v-expansion-panel-title><v-icon class="mr-3">mdi-usb-flash-drive-outline</v-icon>5. Boot flash protection</v-expansion-panel-title>
          <v-expansion-panel-text><FlashPanel :settings="s" /></v-expansion-panel-text>
        </v-expansion-panel>
        <v-expansion-panel value="tests" data-test="grp-tests">
          <v-expansion-panel-title><v-icon class="mr-3">mdi-check-decagram-outline</v-icon>Practice restores and the recovery guide</v-expansion-panel-title>
          <v-expansion-panel-text><TestsPanel :settings="s" /></v-expansion-panel-text>
        </v-expansion-panel>
        <v-expansion-panel value="nas" data-test="grp-nas">
          <v-expansion-panel-title><v-icon class="mr-3">mdi-thermometer</v-icon>This NAS: heat and power</v-expansion-panel-title>
          <v-expansion-panel-text><CpuPanel :settings="s" /></v-expansion-panel-text>
        </v-expansion-panel>
        <v-expansion-panel value="advanced" data-test="grp-advanced">
          <v-expansion-panel-title><v-icon class="mr-3">mdi-cog-outline</v-icon>Advanced: notifications, save and load</v-expansion-panel-title>
          <v-expansion-panel-text><AdvancedPanel :settings="s" @import-settings="applyImport" /></v-expansion-panel-text>
        </v-expansion-panel>
      </v-expansion-panels>

      <v-sheet class="pa-3 d-flex align-center flex-wrap" elevation="4" rounded style="position: sticky; bottom: 8px; z-index: 5; gap: 4px 8px">
        <span class="text-body-2 flex-grow-1" style="min-width: 11rem">
          <v-icon :color="dirty ? 'warning' : 'success'" size="small">{{ dirty ? 'mdi-circle-edit-outline' : 'mdi-check-circle-outline' }}</v-icon>
          {{ dirty ? 'You have unsaved changes' : 'All changes saved' }}
        </span>
        <v-btn variant="text" :disabled="!dirty" @click="load">Discard changes</v-btn>
        <v-btn color="primary" :disabled="check.errors.length > 0 || !dirty" :loading="saving" @click="save">Save and apply</v-btn>
      </v-sheet>
      <v-snackbar v-model="snack" timeout="7000">{{ snackText }}</v-snackbar>
    </template>
  </div>
</template>

<script setup>
import { ref, reactive, computed, provide, onMounted } from 'vue';
import DestinationsPanel from './panels/DestinationsPanel.vue';
import PasswordPanel from './panels/PasswordPanel.vue';
import SourcesPanel from './panels/SourcesPanel.vue';
import SchedulePanel from './panels/SchedulePanel.vue';
import FlashPanel from './panels/FlashPanel.vue';
import AdvancedPanel from './panels/AdvancedPanel.vue';
import CpuPanel from './panels/CpuPanel.vue';
import TestsPanel from './panels/TestsPanel.vue';
import MediaPanel from './panels/MediaPanel.vue';
import UpdatesPanel from './panels/UpdatesPanel.vue';
import { fetchSettings, fetchRemotes, fetchContainers, fetchDisks, fetchAppdata, fetchPools, fetchSizes, listFolder, passwordStatus, resticInfo, fetchStatus, saveSettings } from './status.js';
import { check as runCheck } from './lib/validate.js';
import { normaliseExcludes } from './lib/model.js';

const s = ref(null); const original = ref(''); const loadError = ref(''); const saving = ref(false); const snack = ref(false); const snackText = ref('');
const ctx = reactive({
  pools: [], remotes: [], containers: [], disks: [], bootUsed: 0, appdata: '', appdataDirs: [], sizes: { measured: null, items: [], groups: [] },
  password: null, passwordError: '', loadPassword: () => loadPassword(), restic: null, status: null,
  notify: (m) => { snackText.value = m; snack.value = true; },
});
provide('ctx', ctx);

const open = ref(['places', 'password']);
const steps = computed(() => {
  const v = s.value; if (!v) return [];
  const dests = (v.destinations || []).filter((d) => d.enabled !== false);
  const placed = dests.length > 0 && dests.every((d) => (d.type === 'folder' ? d.path : d.remote));
  return [
    { i: 0, t: 'Where', panel: 'places', done: placed },
    { i: 1, t: 'Password', panel: 'password', done: !!(ctx.password && ctx.password.exists), unknown: !ctx.password },
    { i: 2, t: 'What', panel: 'sources', done: !!(v.sources && (v.sources.include_boot || v.sources.appdata_dir || ctx.appdata || (v.sources.extra_paths || []).length)) },
    { i: 3, t: 'When', panel: 'schedule', done: !!v.enabled && !!(v.schedule && v.schedule.backup) },
    { i: 4, t: 'Boot flash', panel: 'flash', done: !!((v.second_flash && v.second_flash.enabled) || (v.flash_bundle && v.flash_bundle.enabled)), optional: true },
  ];
});
function openStep(panel) { if (!open.value.includes(panel)) open.value = [...open.value, panel]; }
function applyImport(obj) {   // fill the form in place so every panel keeps its reference
  const v = shape(obj); Object.keys(s.value).forEach((k) => delete s.value[k]); Object.assign(s.value, v);
  if (!s.value.version) s.value.version = 2;
}
const check = computed(() => runCheck(s.value, { passwordExists: ctx.password ? ctx.password.exists : undefined }));
const dirty = computed(() => s.value && JSON.stringify(s.value) !== original.value);

function shape(v) {
  v.destinations = (v.destinations || []).map((d) => ({ bandwidth_limit: '', transactions_per_second: 5, dir: '', remote: '', path: '', ...d, retention: { daily: 14, weekly: 8, monthly: 6, ...(d.retention || {}) } }));
  v.sources = { include_boot: true, include_docker_state: true, appdata_dir: '', extra_paths: [], excludes: [], appdata_skip: [], ignore_uncovered: [], ...(v.sources || {}) };
  v.sources.excludes = normaliseExcludes(v.sources.excludes);
  v.stop_containers = v.stop_containers || [];
  v.rclone = { binary: '', config: '', ...(v.rclone || {}) };
  v.alerts = { notify: true, stale_hours: 36, ...(v.alerts || {}) };
  v.schedule = v.schedule || {};
  v.cpu = { enabled: false, boost: 'limited', max_mhz: 0, energy: 'balance_power', ...(v.cpu || {}) };
  v.wait_for_lock = { file: '', seconds: 0, ...(v.wait_for_lock || {}) };
  ['second_flash', 'flash_bundle', 'restore_verify', 'publish'].forEach((k) => { v[k] = v[k] || {}; });
  v.rehearsal = { enabled: true, ...(v.rehearsal || {}) };
  return v;
}

async function load() {
  loadError.value = '';
  try {
    const v = shape(await fetchSettings());
    s.value = v; original.value = JSON.stringify(v);
    const get = async (fn, apply) => { try { apply(await fn()); } catch (e) { /* a missing helper answer must not block the page */ } };
    await Promise.all([
      get(fetchPools, (r) => { ctx.pools = r.pools || []; }),
      get(fetchRemotes, (r) => { ctx.remotes = r.remotes || []; }),
      get(fetchContainers, (r) => { ctx.containers = r.containers || []; }),
      get(fetchDisks, (r) => { ctx.disks = r.disks || []; ctx.bootUsed = r.boot_used_bytes || 0; }),
      get(fetchSizes, (r) => { ctx.sizes = r; }),
      loadPassword(),
      get(resticInfo, (r) => { ctx.restic = r; }),
      get(fetchStatus, (r) => { ctx.status = r; }),
      get(fetchAppdata, async (r) => { ctx.appdata = r.appdata; const l = await listFolder(r.appdata); ctx.appdataDirs = l.dirs || []; }),
    ]);
  } catch (e) { loadError.value = `Could not load the settings: ${e.message || e}`; }
}

// only a real yes or no counts: a missing answer must never read as "no password"
async function loadPassword() {
  ctx.passwordError = '';
  for (let attempt = 0; attempt < 2; attempt += 1) {
    try {
      const r = await passwordStatus();
      if (r && typeof r.exists === 'boolean') { ctx.password = r; return; }
      ctx.passwordError = 'the NAS gave an unexpected answer';
    } catch (e) { ctx.passwordError = String(e.message || e); }
  }
}

async function save() {
  saving.value = true;
  try {
    const payload = JSON.parse(JSON.stringify(s.value));
    payload.version = 2;
    if (payload.destinations.length) { delete payload.local_repo; delete payload.cloud_repo; }
    await saveSettings(payload);
    original.value = JSON.stringify(s.value);
    ctx.notify('Saved. MOS will confirm when the settings and schedules are applied.');
  } catch (e) { ctx.notify(`Could not save: ${e.message || e}`); }
  saving.value = false;
}
onMounted(load);
</script>
