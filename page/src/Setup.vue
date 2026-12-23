<template>
  <div ref="root">
    <v-alert v-if="loadError" type="error" variant="tonal" class="mb-4">{{ loadError }}
      <div class="mt-2"><v-btn size="small" variant="outlined" data-test="retry" @click="load">Try again</v-btn></div></v-alert>
    <v-skeleton-loader v-if="!s && !loadError" type="card, card" />
    <template v-else-if="s">
      <div class="d-flex align-center mb-3" style="gap: 8px">
        <v-btn v-if="!mdAndUp && current" icon="mdi-arrow-left" variant="text" size="small" aria-label="Back to Settings" data-test="set-back" @click="open('')" />
        <h3 class="text-h6">{{ !mdAndUp && current ? labelOf(current) : 'Settings' }}</h3>
        <InfoButton v-if="!mdAndUp && ABOUT[current]" :key="current" :label="`About ${labelOf(current)}`">{{ ABOUT[current] }}</InfoButton>
      </div>

      <v-alert v-if="check.errors.length" type="warning" variant="tonal" class="mb-3" title="To fix before saving">
        <ul class="pl-4"><li v-for="e in check.errors" :key="e">{{ e }}</li></ul>
      </v-alert>
      <v-alert v-if="warnings.length" type="info" variant="tonal" class="mb-3" title="Worth knowing">
        <ul class="pl-4"><li v-for="w in warnings" :key="w">{{ w }}</li></ul>
      </v-alert>

      <v-card v-if="todo.length && (mdAndUp || !current)" variant="outlined" color="warning" class="pa-3 mb-3 d-flex align-center" style="gap: 10px" data-test="finish">
        <v-icon color="warning">mdi-alert-outline</v-icon>
        <div class="flex-grow-1"><strong>Finish setting up</strong><div class="text-caption">{{ todo.length }} left: {{ todo[0].t }}</div></div>
        <v-btn color="primary" variant="flat" data-test="finish-go" @click="open(todo[0].panel)">Do it</v-btn>
      </v-card>

      <div :class="{ split: mdAndUp }">
        <nav v-if="mdAndUp || !current" aria-label="Settings sections" data-test="set-nav">
          <template v-for="g in GROUPS" :key="g.title">
            <h4 class="grp">{{ g.title }}</h4>
            <v-card class="px-3">
              <v-switch v-if="g.title === 'Backups'" v-model="s.enabled" color="primary" density="compact" hide-details label="Run backups automatically" data-test="set-enabled" />
              <button v-for="it in g.items" :key="it.id" type="button" class="set-row" :class="{ on: mdAndUp && current === it.id }" :aria-current="mdAndUp && current === it.id ? 'page' : undefined" :data-test="'set-' + it.id" @click="open(it.id)">
                <v-icon size="small">{{ it.icon }}</v-icon>
                <span class="flex-grow-1">{{ it.label }}<span class="text-caption d-block">{{ it.value() }}</span></span>
                <v-icon v-if="!mdAndUp" size="small" aria-hidden="true">mdi-chevron-right</v-icon>
              </button>
            </v-card>
          </template>
        </nav>

        <div v-if="current" :key="current" :data-test="'grp-' + current" style="min-width: 0">
          <div v-if="mdAndUp" class="d-flex align-center mb-3" style="gap: 4px"><h4>{{ labelOf(current) }}</h4><InfoButton v-if="ABOUT[current]" :key="current" :label="`About ${labelOf(current)}`">{{ ABOUT[current] }}</InfoButton></div>
          <UpdatesPanel v-if="current === 'apps'" :settings="s" />
          <template v-else-if="current === 'undo'"><UndoPanel :settings="s" />
            <v-btn variant="outlined" prepend-icon="mdi-folder-clock-outline" data-test="undo-browse" @click="$emit('go', 'restore/undo')">See the folders and get files back</v-btn></template>
          <DestinationsPanel v-else-if="current === 'places'" :settings="s" />
          <PasswordPanel v-else-if="current === 'password'" :settings="s" />
          <SourcesPanel v-else-if="current === 'sources'" :settings="s" />
          <MediaPanel v-else-if="current === 'media'" :settings="s" />
          <FlashPanel v-else-if="current === 'flash'" :settings="s" />
          <TestsPanel v-else-if="current === 'tests'" :settings="s" />
          <CpuPanel v-else-if="current === 'nas'" :settings="s" />
          <AdvancedPanel v-else-if="current === 'advanced'" :settings="s" @import-settings="applyImport" />
          <template v-if="TIMES[current]">
            <h4 v-if="current !== 'schedule'" class="mt-4 mb-2">When</h4>
            <SchedulePanel :settings="s" :keys="TIMES[current]" />
          </template>
        </div>
      </div>

      <v-sheet v-if="dirty || saving" class="pa-3 mt-3 d-flex align-center flex-wrap" elevation="4" rounded style="position: sticky; bottom: 8px; z-index: 5; gap: 4px 8px" data-test="save-bar">
        <span class="text-body-2 flex-grow-1" style="min-width: 10rem"><v-icon color="warning" size="small">mdi-circle-edit-outline</v-icon> You have unsaved changes</span>
        <v-btn variant="text" :disabled="!dirty" @click="load">Discard changes</v-btn>
        <v-btn color="primary" :disabled="check.errors.length > 0 || !dirty" :loading="saving" @click="save">Save and apply</v-btn>
      </v-sheet>
      <v-snackbar v-model="snack" timeout="7000">{{ snackText }}</v-snackbar>
    </template>
  </div>
</template>

<script setup>
import InfoButton from './panels/InfoButton.vue';
import { ref, reactive, computed, provide, onMounted, watch } from 'vue';
import { useDisplay } from 'vuetify';
import UndoPanel from './panels/UndoPanel.vue';
import { fromCron, describe } from './lib/schedule.js';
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

const props = defineProps({ section: { type: String, default: '' } });
const emit = defineEmits(['section', 'go']);
const { mdAndUp } = useDisplay();
const s = ref(null); const original = ref(''); const loadError = ref(''); const saving = ref(false); const snack = ref(false); const snackText = ref('');
const ctx = reactive({
  pools: [], remotes: [], containers: [], disks: [], bootUsed: 0, appdata: '', appdataDirs: [], sizes: { measured: null, items: [], groups: [] },
  password: null, passwordError: '', loadPassword: () => loadPassword(), restic: null, status: null,
  notify: (m) => { snackText.value = m; snack.value = true; },
});
provide('ctx', ctx);

const steps = computed(() => {
  const v = s.value; if (!v) return [];
  const dests = (v.destinations || []).filter((d) => d.enabled !== false);
  const placed = dests.length > 0 && dests.every((d) => (d.type === 'folder' ? d.path : d.remote));
  return [
    { t: 'choose where backups are kept', panel: 'places', done: placed },
    { t: 'set the encryption password', panel: 'password', done: !ctx.password || !!ctx.password.exists },
    { t: 'choose what to back up', panel: 'sources', done: !!(v.sources && (v.sources.include_boot || v.sources.appdata_dir || ctx.appdata || (v.sources.extra_paths || []).length)) },
    { t: 'switch on the backup schedule', panel: 'schedule', done: !!v.enabled && !!(v.schedule && v.schedule.backup) },
  ];
});
const todo = computed(() => steps.value.filter((x) => !x.done));
const when = (c) => (c ? describe(fromCron(c)) : 'Not set');
const GROUPS = [
  { title: 'Backups', items: [
    { id: 'places', label: 'Where backups are kept', icon: 'mdi-database-outline', value: () => (s.value.destinations || []).filter((d) => d.enabled !== false).map((d) => d.name).join(' and ') || 'Nowhere yet' },
    { id: 'password', label: 'Encryption password', icon: 'mdi-key-outline', value: () => (!ctx.password ? 'Checking' : ctx.password.exists ? 'Set' : 'Not set') },
    { id: 'sources', label: 'What to back up', icon: 'mdi-folder-multiple-outline', value: () => [s.value.sources.include_boot && 'boot flash', s.value.sources.include_docker_state && 'Docker settings', 'app data'].filter(Boolean).join(', ') },
    { id: 'schedule', label: 'Backup time', icon: 'mdi-calendar-clock', value: () => (s.value.enabled ? when(s.value.schedule.backup) : 'Automatic backups are off') },
  ] },
  { title: 'Apps', items: [
    { id: 'apps', label: 'Updates', icon: 'mdi-apps', value: () => (s.value.updates.enabled ? 'Checked every day' : 'Not checked automatically') },
    { id: 'undo', label: 'Undo points', icon: 'mdi-camera-timer', value: () => (s.value.snapshots && s.value.snapshots.enabled ? 'On a schedule' : 'Not on a schedule') },
  ] },
  { title: 'Media', items: [
    { id: 'media', label: 'Library folders and schedule', icon: 'mdi-movie-open-outline', value: () => (s.value.media.enabled ? (s.value.media.dirs || []).join(', ') : 'Off') },
  ] },
  { title: 'Recovery', items: [
    { id: 'flash', label: 'Boot flash', icon: 'mdi-usb-flash-drive-outline', value: () => (s.value.second_flash.enabled ? 'Spare flash kept updated' : 'No spare flash') },
    { id: 'tests', label: 'Practice restores', icon: 'mdi-check-decagram-outline', value: () => (s.value.rehearsal.enabled ? 'Every night' : 'Off') },
  ] },
  { title: 'System', items: [
    { id: 'advanced', label: 'Notifications and advanced', icon: 'mdi-cog-outline', value: () => 'Notifications, clean-up, save and load' },
    { id: 'nas', label: 'Heat and power', icon: 'mdi-thermometer', value: () => (s.value.cpu.enabled ? 'Managed by this plugin' : 'Left to the NAS') },
  ] },
];
// the job times shown under each section: a time lives with the thing it runs
const TIMES = {
  schedule: ['backup'], apps: ['updates'], media: ['media_sync', 'media_check', 'media_status'],
  flash: ['flash_sync', 'flash_compare', 'boot_test', 'boot_test_retry', 'flash_bundle'],
  tests: ['rehearsal', 'rehearsal_cloud', 'rehearsal_apps', 'rehearsal_pool', 'restore_verify'],
};
// what a section is for, shown behind the button beside its title
const ABOUT = {
  apps: "Before an app is updated its data is snapshotted and its old version is kept, so a bad update can be undone with one tap. You update apps from the Apps tab; these settings are for the automatic part.",
  places: "A local copy lives on a disk you own, so restoring is fast. An off-site copy lives somewhere else (a cloud service, another NAS, an external disk you keep elsewhere) and protects you from fire, theft or a power surge. Having both is best. Backups are encrypted before they leave this NAS.",
  sources: "Choose what is protected. The settings of this NAS and all your app data are included by default; new apps are added automatically. Sizes are measured in the background.",
  media: "Your media library lives in two places: a local folder on your disks and a cloud folder reached through rclone. MOS joins them into one library for Jellyfin. These settings tell the plugin where those parts are and what to do with new files.",
  flash: "MOS runs from a small boot flash (USB stick) that holds all your settings. If it fails, the NAS will not start. These options protect against that.",
  tests: "Practice restores prove that a backup can really be restored. A backup nobody has restored is only a hope. They run quietly at night and wait while the library copy is running.",
  nas: "The CPU speeds up (\"boosts\") when it has work to do, which makes it hot. In a cupboard a single busy job can push it past 85 °C. Here you can limit the boost. The MOS CPU setting (powersave or performance) is left alone; this adds what it cannot do.",
  password: "Your backups are encrypted with a password before they are stored, so nobody who finds the backup files (including your cloud provider) can read them. If this password is lost the backups cannot be opened. Keep a copy in your password manager.",
};
const ITEMS = GROUPS.flatMap((g) => g.items);
const labelOf = (id) => (ITEMS.find((i) => i.id === id) || {}).label || 'Settings';
const picked = ref(props.section); const root = ref(null);
watch(() => props.section, (v) => { picked.value = v; });
// a computer always shows one section beside the list; a phone shows the list until a row is tapped
const current = computed(() => (ITEMS.some((i) => i.id === picked.value) ? picked.value : mdAndUp.value ? 'places' : ''));
function open(id) {
  picked.value = id; emit('section', id);
  if (!mdAndUp.value) root.value?.scrollIntoView?.({ block: 'start' });   // a phone swaps the list for the section: start at its top
}
function applyImport(obj) {   // fill the form in place so every panel keeps its reference
  const v = shape(obj); Object.keys(s.value).forEach((k) => delete s.value[k]); Object.assign(s.value, v);
  if (!s.value.version) s.value.version = 2;
}
const check = computed(() => runCheck(s.value, { passwordExists: ctx.password ? ctx.password.exists : undefined }));
// a warning shows on the section it is about, and on the list of sections
const WARNING_HOME = [[/^Media library/, 'media'], [/(local|off-site) copy/, 'places']];
const warnings = computed(() => check.value.warnings.filter((w) => { const at = (WARNING_HOME.find(([re]) => re.test(w)) || [])[1]; return !current.value || !at || at === current.value; }));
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
  // every default a section would fill in when first opened belongs here: filled in later, it reads as an unsaved change
  v.updates = { enabled: false, auto_rollback: true, notify: true, ...(v.updates || {}) };
  v.updates.default_mode = v.updates.default_mode || 'notify';
  v.media = { enabled: false, ...(v.media || {}) };
  v.media.mode = v.media.mode || 'keep_both';
  v.media.dirs = v.media.dirs || ['movies', 'TV', 'music'];
  v.snapshots = { enabled: false, auto_convert_new_apps: false, ...(v.snapshots || {}) };
  v.snapshots.backup_source = { enabled: false, container_mode: 'pause', ...(v.snapshots.backup_source || {}) };
  v.boot_test = v.boot_test || { enabled: false };
  v.ui = { hidden_safeguards: [], snoozed: {}, ...(v.ui || {}) };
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

<style scoped>
.split { display: grid; grid-template-columns: 270px minmax(0, 1fr); gap: 16px; align-items: start; }
.grp { font-size: 14px !important; margin: 12px 0 6px; }
.set-row { display: flex; align-items: center; gap: 10px; width: 100%; min-height: 52px; padding: 6px 0; text-align: left; background: none; border: 0; border-top: 1px solid rgba(var(--v-border-color), 0.2); color: inherit; font: inherit; cursor: pointer; }
.set-row:first-child { border-top: 0; }
.set-row.on { color: rgb(var(--v-theme-primary)); font-weight: 600; }
.set-row:focus-visible { outline: 2px solid rgb(var(--v-theme-primary)); }
</style>
