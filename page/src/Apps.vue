<template>
  <div data-test="apps">
    <v-alert v-if="u.error.value" type="error" variant="tonal" class="mb-4">{{ u.error.value }}</v-alert>
    <v-alert v-if="u.data.value && u.data.value.mos_auto_update" type="warning" variant="tonal" class="mb-4" data-test="mos-auto">
      MOS's own automatic container update is switched on (Docker settings). It updates whole stacks without taking an undo point first, so it bypasses the safety net here. Turn it off there and update from here instead.
    </v-alert>
    <v-alert v-for="(a, k) in updateAlerts" :key="k" type="warning" variant="tonal" class="mb-3" data-test="update-alert">{{ a.message }}</v-alert>

    <v-row>
      <v-col cols="12" :md="selectedApp && wide ? 5 : 12" v-show="!selectedApp || wide">
        <div class="d-flex align-center flex-wrap mb-2" style="gap: 4px 8px">
          <h3 class="text-h6">Apps</h3>
          <InfoButton label="What the icons mean" data-test="legend">
            <div v-for="l in LEGEND" :key="l.text" class="d-flex align-center py-1" style="gap: 10px"><v-icon size="small" :color="l.color">{{ l.icon }}</v-icon>{{ l.text }}</div>
          </InfoButton>
          <span v-if="u.data.value" class="text-caption ml-auto" data-test="checked">{{ u.data.value && u.data.value.checked ? `Checked ${ago(u.data.value.checked)}` : 'Not checked yet' }}</span>
          <v-btn icon="mdi-refresh" variant="outlined" size="small" :loading="u.checking.value" aria-label="Check for updates" data-test="check" @click="u.check()" />
          <v-btn v-if="updatable > 1" variant="flat" color="primary" :disabled="!!u.running.value || u.queue.active" data-test="update-all" @click="u.requestAll()">Update all ({{ updatable }})</v-btn>
        </div>
        <v-alert v-if="u.note.value" :type="u.note.value.ok ? 'success' : 'error'" variant="tonal" class="mb-3" closable data-test="note" @click:close="u.note.value = null">{{ u.note.value.text }}</v-alert>
        <div v-if="u.data.value" class="mb-3" data-test="filters">
          <v-chip-group :model-value="filter" mandatory selected-class="text-primary" @update:model-value="filter = $event">
            <v-chip value="all" filter>All {{ model.apps.length }}</v-chip>
            <v-chip value="updates" filter data-test="filter-updates">Updates {{ model.ready }}</v-chip>
            <v-chip value="look" filter data-test="filter-look">Problems {{ model.attention }}</v-chip>
          </v-chip-group>
        </div>
        <UpdateRun v-if="!selectedApp || wide" :u="u" />

        <div class="apps-grid">
          <div v-for="a in shown" :key="a.name" class="mrb-tile app-tile" :class="{ sel: selectedApp && selectedApp.name === a.name, 'lv-warn': a.attention }" data-test="container" tabindex="0" role="button" @click="$emit('open', a.name)" @keydown.enter="$emit('open', a.name)" @keydown.space.prevent="$emit('open', a.name)">
            <div class="d-flex align-center" style="gap: 6px">
              <strong class="app-name flex-grow-1" :title="a.name">{{ a.name }}</strong>
              <span :data-test="'chip-' + a.name" :title="chip(a).text"><v-icon size="small" :color="chip(a).color" aria-hidden="true">{{ chip(a).icon }}</v-icon><span class="mrb-sr">{{ chip(a).text }}</span></span>
            </div>
            <div class="text-caption version" :title="a.image">{{ a.version || a.image }}</div>
            <div class="d-flex align-center flex-wrap mt-auto" style="gap: 4px 8px; min-height: 32px">
              <div class="icons flex-grow-1" :aria-label="`${a.name}: undo points ${a.undo.state}, practice restore ${a.test.state}`">
                <v-icon size="x-small" :color="undoColor[a.undo.state]" :title="'Undo points: ' + a.undo.text">{{ a.undo.state === 'none' ? 'mdi-camera-off-outline' : 'mdi-camera-timer' }}</v-icon>
                <v-icon size="x-small" :color="a.folders.length ? 'success' : 'grey'" :title="a.folders.length ? 'Its data is in the nightly backup' : 'No data to back up'">{{ a.folders.length ? 'mdi-cloud-check-outline' : 'mdi-cloud-off-outline' }}</v-icon>
                <v-icon size="x-small" :color="testColor[a.test.state]" :title="'Practice restore: ' + (a.test.text || a.test.state)">{{ ['passed', 'old'].includes(a.test.state) ? 'mdi-check-decagram' : a.test.state === 'failed' ? 'mdi-alert' : 'mdi-decagram-outline' }}</v-icon>
              </div>
              <v-btn v-if="a.update.available && a.update.can" size="small" color="primary" variant="flat" :aria-label="`Update ${a.name}`" :disabled="!!u.running.value || u.queue.active" data-test="update" @click.stop="u.request(a)">Update</v-btn>
              <span v-else-if="problem(a)" class="text-caption text-warning">{{ problem(a) }}</span>
            </div>
          </div>
        </div>
        <div v-if="u.data.value && !shown.length" class="text-body-2" data-test="none">{{ filter === 'all' ? 'No apps found.' : 'Nothing to show here.' }}</div>

        <button v-if="model.other.length && filter === 'all'" type="button" class="auto-row mt-3" data-test="other" @click="$emit('go', { tab: 'restore', path: 'restore/undo' })">
          <span class="flex-grow-1">{{ model.other.length }} other folder{{ model.other.length === 1 ? ' has' : 's have' }} undo points</span><v-icon size="small" aria-hidden="true">mdi-chevron-right</v-icon>
        </button>

        <button v-if="u.cfg.value" type="button" class="auto-row mt-3" data-test="auto-settings" @click="$emit('go', { tab: 'settings', path: 'settings/apps' })">
          <span class="flex-grow-1" data-test="auto-note">{{ autoText }}</span><v-icon size="small" aria-hidden="true">mdi-chevron-right</v-icon>
        </button>
        <div v-if="u.data.value && u.data.value.history && u.data.value.history.length" class="text-caption mt-2" data-test="last-run">Recent: {{ u.data.value.history.slice(0, 3).map(change).join(', ') }}</div>
      </v-col>

      <v-col v-if="selectedApp" cols="12" :md="wide ? 7 : 12">
        <AppPage :app="selectedApp" :u="u" :back="!wide" @back="$emit('open', '')" @update="u.request" @go="$emit('go', $event)" />
      </v-col>
    </v-row>

    <UpdateConfirm :u="u" /><UpdateAllConfirm :u="u" />
  </div>
</template>

<script setup>
import { ref, computed, onMounted } from 'vue';
import { useDisplay } from 'vuetify';
import AppPage from './AppPage.vue';
import InfoButton from './panels/InfoButton.vue';
import UpdateRun from './panels/UpdateRun.vue';
import UpdateConfirm from './panels/UpdateConfirm.vue';
import UpdateAllConfirm from './panels/UpdateAllConfirm.vue';
import { useUpdates } from './lib/useUpdates.js';
import { ago } from './status.js';

const props = defineProps({ selected: { type: String, default: '' } });
defineEmits(['open', 'go']);
const { mdAndUp } = useDisplay();
const wide = computed(() => mdAndUp.value);
const u = useUpdates();
const filter = ref('all');
const model = computed(() => u.model.value);
const selectedApp = computed(() => (props.selected ? model.value.apps.find((a) => a.name === props.selected) || null : null));
const shown = computed(() => model.value.apps.filter((a) => filter.value === 'all' || (filter.value === 'updates' && a.update.available) || (filter.value === 'look' && a.attention)));
const updatable = computed(() => model.value.apps.filter((a) => a.update.available && a.update.can).length);
const waiting = computed(() => (model.value.ready ? `${model.value.ready} update${model.value.ready === 1 ? '' : 's'} waiting` : 'No updates waiting'));
const updateAlerts = computed(() => Object.fromEntries(Object.entries((u.stat.value && u.stat.value.alerts) || {}).filter(([k]) => k.startsWith('update_'))));
// the history is newest first; an image rebuilt under the same tag has nothing to show but its name
const change = (h) => (h.version_from && h.version_to && h.version_from !== h.version_to ? `${h.container} ${h.version_from} → ${h.version_to}` : h.container);
const autoText = computed(() => {
  const c = u.cfg.value; const r = u.stat.value && u.stat.value.updates && u.stat.value.updates.last_run;
  const on = c && c.updates && c.updates.enabled; const p = [];
  if (r) { if (r.updated.length) p.push(`updated ${r.updated.join(', ')}`); if (r.rolled_back.length) p.push(`undone ${r.rolled_back.join(', ')}`); if (r.failed.length) p.push(`needs attention: ${r.failed.join(', ')}`); if (model.value.ready) p.push(`${model.value.ready} waiting`); }
  return `Daily update checks: ${on ? 'on' : 'off'}${r && p.length ? `. Last run ${ago(r.time)}: ${p.join('; ')}` : ''}`;
});
const undoColor = { ok: 'success', late: 'warning', off: 'grey', none: 'grey', wait: 'grey' };
const testColor = { passed: 'success', old: 'success', failed: 'warning', notyet: 'grey', cannot: 'grey', partly: 'grey', due: 'info' };
const chip = (a) => ({ available: { text: 'Update available', color: 'warning', icon: 'mdi-arrow-up-bold-circle' }, current: { text: 'Up to date', color: 'success', icon: 'mdi-check-circle' }, local: { text: 'Built here', color: undefined, icon: 'mdi-hammer-wrench' }, unknown: { text: 'Could not check', color: 'error', icon: 'mdi-help-circle' } }[a.update.status] || { text: a.update.status, icon: 'mdi-help-circle-outline' });
// the few words a tile shows when something needs the person
const problem = (a) => (a.lastDone && a.lastDone.state === 'failed' ? 'Update failed' : a.test.state === 'failed' ? 'Test failed' : a.update.available && !a.update.can ? 'By hand' : a.undo.state === 'late' ? 'Undo late' : '');
const LEGEND = [
  { icon: 'mdi-arrow-up-bold-circle', color: 'warning', text: 'Update available' },
  { icon: 'mdi-check-circle', color: 'success', text: 'Up to date' },
  { icon: 'mdi-hammer-wrench', text: 'Built on this NAS' },
  { icon: 'mdi-camera-timer', text: 'Undo points' },
  { icon: 'mdi-cloud-check-outline', text: 'Data is in the nightly backup' },
  { icon: 'mdi-check-decagram', text: 'Practice restore (green: passed)' },
];

defineExpose({ u });
onMounted(() => u.load());
</script>

<style scoped>
.apps-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(150px, 100%), 1fr)); gap: 8px; }
@media (min-width: 960px) { .apps-grid { grid-template-columns: repeat(auto-fill, minmax(220px, 1fr)); } }
.app-tile { cursor: pointer; gap: 4px; padding: 10px; }
.app-tile:hover, .app-tile:focus-visible, .app-tile.sel { background: rgba(var(--v-theme-primary), 0.1); border-color: rgba(var(--v-theme-primary), 0.5); }
.app-tile:focus-visible, .auto-row:focus-visible { outline: 2px solid rgb(var(--v-theme-primary)); }
.app-name { font-size: 15px; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.version { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.icons { display: flex; gap: 8px; }
.auto-row { display: flex; align-items: center; gap: 8px; width: 100%; min-height: 44px; text-align: left; background: none; border: 0; border-top: 1px solid rgba(var(--v-border-color), 0.2); color: rgba(var(--v-theme-on-surface), 0.75); font: inherit; font-size: 13px; cursor: pointer; }
</style>
