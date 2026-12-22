<template>
  <div data-test="apps">
    <v-alert v-if="u.error.value" type="error" variant="tonal" class="mb-4">{{ u.error.value }}</v-alert>
    <v-alert v-if="u.data.value && u.data.value.mos_auto_update" type="warning" variant="tonal" class="mb-4" data-test="mos-auto">
      MOS's own automatic container update is switched on (Docker settings). It updates whole stacks without taking a snapshot first, so it bypasses the safety net here. Turn it off there and update from here instead.
    </v-alert>
    <v-alert v-for="(a, k) in updateAlerts" :key="k" type="warning" variant="tonal" class="mb-3" data-test="update-alert">{{ a.message }}</v-alert>

    <v-row>
      <v-col cols="12" :md="selectedApp && wide ? 5 : 12" v-show="!selectedApp || wide">
        <div class="d-flex align-center flex-wrap mb-3" style="gap: 8px 12px">
          <v-btn color="primary" variant="flat" :loading="u.checking.value" prepend-icon="mdi-magnify" data-test="check" @click="u.check()">Check for updates</v-btn>
          <v-btn v-if="updatable > 1" variant="tonal" color="primary" :disabled="!!u.running.value || u.queue.active" prepend-icon="mdi-arrow-up-bold-circle-outline" data-test="update-all" @click="u.requestAll()">Update all ({{ updatable }})</v-btn>
          <span class="text-caption" data-test="checked">{{ u.data.value && u.data.value.checked ? `Last checked ${ago(u.data.value.checked)}. ${waiting}.` : 'Not checked yet.' }}</span>
        </div>
        <v-alert v-if="u.note.value" :type="u.note.value.ok ? 'success' : 'error'" variant="tonal" class="mb-3" closable data-test="note" @click:close="u.note.value = null">{{ u.note.value.text }}</v-alert>
        <div class="mb-3" data-test="filters">
          <v-chip-group :model-value="filter" mandatory selected-class="text-primary" @update:model-value="filter = $event">
            <v-chip value="all" filter>All {{ model.apps.length }}</v-chip>
            <v-chip value="updates" filter data-test="filter-updates">Updates {{ model.ready }}</v-chip>
            <v-chip value="look" filter data-test="filter-look">Needs a look {{ model.attention }}</v-chip>
          </v-chip-group>
        </div>
        <UpdateRun v-if="!selectedApp || wide" :u="u" />

        <div class="mrb-tiles apps-grid">
          <div v-for="a in shown" :key="a.name" class="mrb-tile app-tile" :class="{ sel: selectedApp && selectedApp.name === a.name }" data-test="container" tabindex="0" role="button" @click="$emit('open', a.name)" @keydown.enter="$emit('open', a.name)">
            <div class="d-flex align-center" style="gap: 10px">
              <div class="avatar" aria-hidden="true">{{ a.name.slice(0, 1).toUpperCase() }}</div>
              <div class="flex-grow-1" style="min-width: 0"><strong class="app-name">{{ a.name }}</strong><div class="text-caption path">{{ a.version ? `Version ${a.version}` : a.image }}</div></div>
            </div>
            <div><v-chip size="small" :color="chip(a).color" variant="tonal" :data-test="'chip-' + a.name">{{ chip(a).text }}</v-chip></div>
            <div class="d-flex align-center mt-auto" style="gap: 8px; min-height: 32px">
              <div class="icons flex-grow-1" :aria-label="`${a.name}: undo points ${a.undo.state}, practice restore ${a.test.state}`">
                <v-icon size="small" :color="undoColor[a.undo.state]" :title="'Undo points: ' + a.undo.text">{{ a.undo.state === 'none' ? 'mdi-camera-off-outline' : 'mdi-camera-timer' }}</v-icon>
                <v-icon size="small" :color="a.folders.length ? 'success' : 'grey'" :title="a.folders.length ? 'Its data is in the nightly backup' : 'No data to back up'">{{ a.folders.length ? 'mdi-cloud-check-outline' : 'mdi-cloud-off-outline' }}</v-icon>
                <v-icon size="small" :color="testColor[a.test.state]" :title="'Practice restore: ' + (a.test.text || a.test.state)">{{ ['passed', 'old'].includes(a.test.state) ? 'mdi-check-decagram' : a.test.state === 'failed' ? 'mdi-alert' : 'mdi-decagram-outline' }}</v-icon>
              </div>
              <v-btn v-if="a.update.available && a.update.can" size="small" color="primary" variant="flat" :disabled="!!u.running.value || u.queue.active" data-test="update" @click.stop="u.request(a)">Update</v-btn>
              <v-icon v-else size="small" aria-hidden="true">mdi-chevron-right</v-icon>
            </div>
          </div>
        </div>
        <div v-if="u.data.value && !shown.length" class="text-body-2" data-test="none">{{ filter === 'all' ? 'No apps found.' : 'Nothing to show here.' }}</div>

        <div v-if="model.other.length && filter === 'all'" class="mt-4" data-test="other">
          <h3 class="text-subtitle-1 mb-1">Other protected folders</h3>
          <div class="text-caption mb-1">Folders with undo points that do not belong to one app.</div>
          <div v-for="o in model.other" :key="o.id" class="text-body-2"><v-icon size="x-small" class="mr-1">mdi-folder-outline</v-icon>{{ o.name }} · {{ o.count }} undo point{{ o.count === 1 ? '' : 's' }}</div>
        </div>

        <div class="text-caption mt-4" data-test="auto-note">{{ autoText }} <a href="#" data-test="auto-settings" @click.prevent="$emit('go', { tab: 'settings' })">Change automatic update settings</a></div>
        <div v-if="u.data.value && u.data.value.history && u.data.value.history.length" class="text-caption mt-3" data-test="last-run">Recent: {{ u.data.value.history.slice(-3).map((h) => `${h.container} ${h.version_from || '?'} → ${h.version_to || '?'}`).join(', ') }}</div>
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
import UpdateRun from './panels/UpdateRun.vue';
import UpdateConfirm from './panels/UpdateConfirm.vue';
import UpdateAllConfirm from './panels/UpdateAllConfirm.vue';
import { useUpdates } from './lib/useUpdates.js';
import { ago } from './status.js';

const props = defineProps({ selected: { type: String, default: '' } });
defineEmits(['open', 'go']);
const { xs, mdAndUp } = useDisplay();
const wide = computed(() => mdAndUp.value);
const u = useUpdates();
const filter = ref('all');
const model = computed(() => u.model.value);
const selectedApp = computed(() => (props.selected ? model.value.apps.find((a) => a.name === props.selected) || null : null));
const shown = computed(() => model.value.apps.filter((a) => filter.value === 'all' || (filter.value === 'updates' && a.update.available) || (filter.value === 'look' && a.attention)));
const updatable = computed(() => model.value.apps.filter((a) => a.update.available && a.update.can).length);
const waiting = computed(() => (model.value.ready ? `${model.value.ready} update${model.value.ready === 1 ? '' : 's'} waiting` : 'No updates waiting'));
const updateAlerts = computed(() => Object.fromEntries(Object.entries((u.stat.value && u.stat.value.alerts) || {}).filter(([k]) => k.startsWith('update_'))));
const autoText = computed(() => {
  const c = u.cfg.value; const r = u.stat.value && u.stat.value.updates && u.stat.value.updates.last_run;
  const on = c && c.updates && c.updates.enabled; const p = [];
  if (r) { if (r.updated.length) p.push(`updated ${r.updated.join(', ')}`); if (r.rolled_back.length) p.push(`undone ${r.rolled_back.join(', ')}`); if (r.failed.length) p.push(`needs attention: ${r.failed.join(', ')}`); if (r.available.length) p.push(`${r.available.length} waiting`); }
  return `${on ? 'Apps are checked for updates every day.' : 'Automatic checking is off.'}${r ? ` Last scheduled run ${ago(r.time)}: ${p.join('; ') || 'nothing to do'}.` : ''}`;
});
const undoColor = { ok: 'success', late: 'warning', off: 'grey', none: 'grey', wait: 'grey' };
const testColor = { passed: 'success', old: 'success', failed: 'warning', notyet: 'grey', cannot: 'grey', partly: 'grey', due: 'info' };
const chip = (a) => ({ available: { text: 'Update available', color: 'warning' }, current: { text: 'Up to date', color: 'success' }, local: { text: 'Built here', color: undefined }, unknown: { text: 'Could not check', color: 'error' } }[a.update.status] || { text: a.update.status });

defineExpose({ u });
onMounted(() => u.load());
</script>

<style scoped>
.apps-grid { grid-template-columns: repeat(auto-fill, minmax(230px, 1fr)); }
.app-tile { cursor: pointer; gap: 10px; }
.app-tile:hover, .app-tile:focus-visible, .app-tile.sel { background: rgba(var(--v-theme-primary), 0.1); border-color: rgba(var(--v-theme-primary), 0.5); outline: none; }
.app-name { font-size: 16px; display: block; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.avatar { width: 40px; height: 40px; border-radius: 10px; background: rgba(var(--v-theme-primary), 0.14); color: rgb(var(--v-theme-primary)); display: flex; align-items: center; justify-content: center; font-weight: 700; font-size: 17px; flex: none; }
.icons { display: flex; gap: 12px; }
.path { word-break: break-all; }
</style>
