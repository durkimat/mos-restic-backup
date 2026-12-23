<template>
  <div class="sources">
    <v-alert type="info" variant="tonal" density="compact" class="mb-3">
      <b>About {{ fmt(total) }}</b> will be backed up<span v-if="excludedTotal"> and about {{ fmt(excludedTotal) }} is left out on purpose</span>.
      <span v-if="measuredAt" class="text-caption"> Sizes measured {{ new Date(measuredAt).toLocaleString() }}.</span>
      <v-btn size="x-small" class="ml-2 mt-1" :loading="measuring" @click="measure">{{ measuredAt ? 'Measure again' : 'Measure sizes' }}</v-btn>
    </v-alert>

    <div class="d-flex align-center flex-wrap mb-1" style="gap: 4px 12px">
      <h4 class="flex-grow-1">{{ view === 'tree' ? 'What is in the backup' : 'Other folders' }}</h4>
      <InfoButton label="How to use these folders">{{ view === 'tree' ? '' : 'Extra folders to back up.' }}<span v-if="view === 'tree'">Open a folder to see its sub-folders and sizes. Tick a folder to back it up; untick one inside a backed-up folder to leave it out (you will be asked why).
      Struck-through folders are left out on purpose. Greyed rows with a lock are switched on or off in the sections below.</span></InfoButton>
      <v-btn-toggle v-model="view" mandatory density="compact" variant="outlined" divided data-test="view-toggle" @update:model-value="saveView">
        <v-btn value="tree" size="small">Folder view</v-btn><v-btn value="list" size="small">List</v-btn>
      </v-btn-toggle>
    </div>
    <template v-if="view === 'tree'">
    <BackupTree :settings="s" data-test="backup-tree" @jump="jump" />
    </template>
    <template v-else>
      <div v-for="(p, i) in s.sources.extra_paths" :key="p" class="d-flex align-center flex-wrap mb-1" style="gap: 2px 12px" data-test="extra-row">
        <code class="flex-grow-1 path">{{ p }}</code><span>{{ fmt(extraSize(p)) }}</span>
        <v-btn size="x-small" variant="text" color="error" @click="s.sources.extra_paths.splice(i, 1)">Remove</v-btn>
      </div>
      <div v-if="!s.sources.extra_paths.length" class="text-caption mb-1">No other folders are backed up.</div>
      <v-btn size="small" variant="outlined" class="mt-1" @click="openPicker('extra')">Add a folder…</v-btn>
    </template>

    <v-expansion-panels v-model="openParts" multiple variant="accordion" class="mt-4">
      <v-expansion-panel id="mrb-this-nas" value="nas" eager>
        <v-expansion-panel-title><b>Boot flash and Docker settings</b></v-expansion-panel-title>
        <v-expansion-panel-text>
          <div class="d-flex align-center mb-1" style="gap: 4px"><span class="text-caption">What these two contain</span><InfoButton label="About the NAS settings"><div class="mb-2"><b>Boot flash and MOS settings:</b> Your MOS settings, plugins, scripts and Docker stack definitions. Needed to rebuild.</div><div><b>Docker state:</b> Which containers belong to which stack.</div></InfoButton></div>
    <v-row dense>
      <v-col cols="12" md="6"><v-checkbox v-model="s.sources.include_boot" density="compact" hide-details :label="`Boot flash and MOS settings (${fmt(sz('boot'))})`" /></v-col>
      <v-col cols="12" md="6"><v-checkbox v-model="s.sources.include_docker_state" density="compact" hide-details :label="`MOS Docker state (${fmt(sz('docker_state'))})`" /></v-col>
    </v-row>
        </v-expansion-panel-text>
      </v-expansion-panel>
      <v-expansion-panel id="mrb-appdata" value="appdata" eager>
        <v-expansion-panel-title><b>App data, and which apps to stop</b></v-expansion-panel-title>
        <v-expansion-panel-text>
    <div class="d-flex align-center mb-1" style="gap: 4px"><span class="text-caption path">Folder: {{ appdata || 'not found' }}</span><InfoButton label="About stopping apps">Tick &quot;Stop it while copying&quot; for apps that keep a database (Jellyfin, Prowlarr…) so the copy is consistent. They are stopped for a few minutes while the local copy is taken. With &quot;Back up from an undo point&quot; on (Settings, Undo points) they are only paused for about a second.</InfoButton></div>
    <!-- one row per folder: a grid on wide screens, stacked lines on narrow ones (container query, so it follows the width of this page, not the screen) -->
    <div class="app-list" data-test="app-list">
      <div class="app-row app-head" aria-hidden="true"><span>Folder</span><span>Size</span><span>Used by</span><span>Stop the app while copying?</span></div>
      <div v-for="r in appRows" :key="r.name" class="app-row" data-test="app-row">
        <v-checkbox class="app-name" :model-value="r.included" density="compact" hide-details :label="r.name" @update:model-value="setIncluded(r.name, $event)" />
        <span class="app-size">{{ fmt(r.bytes) }}</span>
        <span class="app-used text-caption">{{ r.apps.length ? `Used by ${r.apps.join(', ')}` : 'Not used by a running app' }}</span>
        <v-checkbox v-if="r.apps.length" class="app-stop" :model-value="r.stop" density="compact" hide-details label="Stop it while copying (databases)" @update:model-value="setStop(r, $event)" />
        <span v-else class="app-stop" />
      </div>
      <div v-if="!appRows.length" class="text-caption pa-2">No app folders found yet.</div>
    </div>
        </v-expansion-panel-text>
      </v-expansion-panel>
      <v-expansion-panel value="left" eager>
        <v-expansion-panel-title><b>Left out on purpose<span v-if="excludedTotal" class="ml-1 text-caption">about {{ fmt(excludedTotal) }}</span></b></v-expansion-panel-title>
        <v-expansion-panel-text>
          <div class="d-flex align-center mb-1" style="gap: 4px"><span class="text-caption">Ticked groups are skipped</span><InfoButton label="About leaving things out">Some things are not worth backing up because the program makes them again. Tick the groups you want to skip.</InfoButton></div>
    <div v-for="g in groups" :key="g.id" class="mb-1">
      <v-checkbox :model-value="groupState(g)" :indeterminate="groupState(g) === null" density="compact" hide-details
                  :label="`${g.title}: ${g.count ? fmt(g.bytes) + ' in ' + g.count + ' folder(s)' : 'none found'}`" @update:model-value="toggleGroup(g, $event)" />
      <div class="text-caption ml-8">{{ g.reason }} Folders named <code>{{ g.patterns.join(', ') }}</code>.
        <a v-if="g.examples && g.examples.length" href="#" data-test="show-matches" @click.prevent="showEx[g.id] = !showEx[g.id]">{{ showEx[g.id] ? 'Hide' : 'Show' }} the biggest matches</a></div>
      <ul v-if="showEx[g.id]" class="text-caption ml-12 mb-1" data-test="matches"><li v-for="e in g.examples" :key="e.path" class="path">{{ e.path }} ({{ fmt(e.bytes) }})</li></ul>
    </div>
    <div v-if="!groups.length" class="text-caption">Measure sizes to see suggestions.</div>

    <h5 class="mt-3 mb-1">Your own exclusions</h5>
    <div v-for="(e, i) in customExcludes" :key="e.pattern + i" class="mb-3">
      <div class="d-flex align-center flex-wrap" style="gap: 2px 12px"><code class="flex-grow-1 path">{{ e.pattern }}</code>
        <v-btn size="x-small" variant="text" color="error" @click="removeExclude(e)">Remove</v-btn></div>
      <v-text-field v-model="e.reason" density="compact" hide-details label="Why is it left out? *" :error="!e.reason" />
    </div>
    <v-text-field v-model="newPattern" density="compact" hide-details label="A folder or file name pattern, e.g. **/downloads" class="mt-2" />
    <div class="d-flex flex-wrap mt-2" style="gap: 8px">
      <v-btn size="small" variant="outlined" :disabled="!newPattern.trim()" @click="addPattern">Add</v-btn>
      <v-btn size="small" variant="outlined" @click="openPicker('exclude')">Pick a folder…</v-btn>
    </div>
    <div class="text-caption mt-1">Anything left out is not protected.</div>
        </v-expansion-panel-text>
      </v-expansion-panel>
      <v-expansion-panel value="unc" eager>
        <v-expansion-panel-title><b>Folders your apps use that are not backed up<span class="ml-1 text-caption">{{ uncovered.length || 'none' }}</span></b></v-expansion-panel-title>
        <v-expansion-panel-text>
          <div v-if="!uncovered.length" class="text-body-2">Nothing: every folder your apps use is backed up or left out on purpose.</div>

          <div v-for="u in uncovered" :key="u.path" class="mb-3">
            <div class="text-body-2"><code class="path">{{ u.path }}</code></div>
            <div class="text-caption mb-1">Used by {{ u.apps.join(', ') }}. Size: <b data-test="unc-size">{{ sizeText(u.path) }}</b></div>
            <v-select :model-value="u.choice" density="compact" hide-details :items="choices" item-title="t" item-value="v" @update:model-value="decide(u.path, $event)" />
            <div v-if="u.hint" class="text-caption">{{ u.hint }}</div>
          </div>
        </v-expansion-panel-text>
      </v-expansion-panel>
    </v-expansion-panels>

    <FolderPicker v-model="pickerOpen" start="/mnt" :title="pickerMode === 'extra' ? 'Choose a folder to back up' : 'Choose a folder to leave out'" @select="picked" />
  </div>
</template>

<script setup>
import InfoButton from './InfoButton.vue';
import { ref, computed, inject } from 'vue';
import FolderPicker from './FolderPicker.vue';
import BackupTree from './BackupTree.vue';
import { runAction, fetchSizes } from '../status.js';
import { fmtBytes } from '../lib/format.js';
import { normaliseExcludes } from '../lib/model.js';

const props = defineProps({ settings: Object });
const s = props.settings; const ctx = inject('ctx');
s.sources.excludes = normaliseExcludes(s.sources.excludes);
s.sources.appdata_skip = s.sources.appdata_skip || [];
s.sources.ignore_uncovered = s.sources.ignore_uncovered || [];
const fmt = fmtBytes;
// Folder view (tree) or the plain list; remembered per browser, never needed for the page to work
const readView = () => { try { return localStorage.getItem('mrb-sources-view') === 'list' ? 'list' : 'tree'; } catch (e) { return 'tree'; } };
const view = ref(readView());
const saveView = (v) => { try { localStorage.setItem('mrb-sources-view', v); } catch (e) { /* private window: fine */ } };
const openParts = ref([]);
const jump = (to) => { const part = to === 'apps' ? 'appdata' : 'nas'; if (!openParts.value.includes(part)) openParts.value.push(part); const el = document.getElementById(to === 'apps' ? 'mrb-appdata' : 'mrb-this-nas'); if (el) el.scrollIntoView({ behavior: 'smooth', block: 'start' }); };
const measuring = ref(false); const pickerOpen = ref(false); const pickerMode = ref('extra'); const newPattern = ref('');
const appdata = computed(() => ctx.appdata);
const measuredAt = computed(() => ctx.sizes && ctx.sizes.measured);
const items = computed(() => (ctx.sizes && ctx.sizes.items) || []);
const sz = (key) => { const i = items.value.find((x) => x.key === key); return i ? i.bytes : null; };
const sizeOfPath = (p) => { const i = items.value.find((x) => x.path === p); return i ? i.bytes : null; };
// text for a folder that is not part of the backup: its size, or why there is none (never silently blank: the size decides the question)
const sizeText = (p) => {
  const i = items.value.find((x) => x.path === p);
  if (!i) return measuredAt.value ? 'not measured: press "Measure again" at the top' : 'not measured yet: press "Measure sizes" at the top';
  return i.bytes != null ? fmt(i.bytes) : (i.note || 'not measured');
};
const showEx = ref({});
const extraSize = (p) => sizeOfPath(p);
const containers = computed(() => ctx.containers || []);

const appRows = computed(() => {
  const names = new Set([...(ctx.appdataDirs || []), ...items.value.filter((i) => i.key.startsWith('appdata:')).map((i) => i.key.slice(8))]);
  return [...names].sort().map((name) => {
    const path = `${appdata.value}/${name}`;
    const apps = containers.value.filter((c) => (c.binds || []).some((b) => b === path || b.startsWith(`${path}/`))).map((c) => c.name);
    return { name, path, bytes: sz(`appdata:${name}`), apps, included: !s.sources.appdata_skip.includes(name), stop: apps.length > 0 && apps.every((a) => s.stop_containers.includes(a)) };
  });
});
const setIncluded = (name, on) => { const l = s.sources.appdata_skip; const i = l.indexOf(name); if (on && i >= 0) l.splice(i, 1); if (!on && i < 0) l.push(name); };
const setStop = (r, on) => { r.apps.forEach((a) => { const i = s.stop_containers.indexOf(a); if (on && i < 0) s.stop_containers.push(a); if (!on && i >= 0) s.stop_containers.splice(i, 1); }); };

const groups = computed(() => (ctx.sizes && ctx.sizes.groups) || []);
const pat = (name) => `**/${name}`;
const hasPat = (name) => s.sources.excludes.some((e) => e.pattern === pat(name) || e.pattern === name);
const groupState = (g) => { const n = g.patterns.filter(hasPat).length; return n === g.patterns.length ? true : n === 0 ? false : null; };
function toggleGroup(g, on) {
  g.patterns.forEach((n) => {
    const i = s.sources.excludes.findIndex((e) => e.pattern === pat(n) || e.pattern === n);
    if (on && i < 0) s.sources.excludes.push({ pattern: pat(n), reason: g.reason });
    if (!on && i >= 0) s.sources.excludes.splice(i, 1);
  });
}
const groupPatterns = computed(() => new Set(groups.value.flatMap((g) => g.patterns.flatMap((n) => [pat(n), n]))));
const customExcludes = computed(() => s.sources.excludes.filter((e) => !groupPatterns.value.has(e.pattern)));
const removeExclude = (e) => { const i = s.sources.excludes.indexOf(e); if (i >= 0) s.sources.excludes.splice(i, 1); };
function addPattern() { const p = newPattern.value.trim(); if (p && !s.sources.excludes.some((e) => e.pattern === p)) s.sources.excludes.push({ pattern: p, reason: '' }); newPattern.value = ''; }
const excludedTotal = computed(() => groups.value.filter((g) => groupState(g) === true).reduce((a, g) => a + (g.bytes || 0), 0));

const total = computed(() => {
  let t = 0;
  if (s.sources.include_boot) t += sz('boot') || 0;
  if (s.sources.include_docker_state) t += sz('docker_state') || 0;
  appRows.value.filter((r) => r.included).forEach((r) => { t += r.bytes || 0; });
  s.sources.extra_paths.forEach((p) => { t += sizeOfPath(p) || 0; });
  return t;
});

const choices = [{ v: 'later', t: 'Decide later' }, { v: 'backup', t: 'Back it up' }, { v: 'ignore', t: 'Leave it out on purpose' }];
const uncovered = computed(() => {
  const out = new Map();
  containers.value.forEach((c) => (c.uncovered || []).forEach((p) => {
    if (s.sources.extra_paths.some((x) => p === x || p.startsWith(`${x}/`))) return;
    const e = out.get(p) || { path: p, apps: [] }; e.apps.push(c.name); out.set(p, e);
  }));
  return [...out.values()].map((u) => ({ ...u, choice: s.sources.ignore_uncovered.includes(u.path) ? 'ignore' : 'later', hint: /media|download|movies|tv|music|torrent/i.test(u.path) ? 'Suggested: leave it out. Media and downloads are large and can be fetched again.' : '' }))
    .filter((u) => u.choice !== 'ignore' || true);
});
function decide(path, v) {
  const ex = s.sources.extra_paths; const ig = s.sources.ignore_uncovered;
  const ie = ex.indexOf(path); if (ie >= 0) ex.splice(ie, 1); const ii = ig.indexOf(path); if (ii >= 0) ig.splice(ii, 1);
  if (v === 'backup') ex.push(path); if (v === 'ignore') ig.push(path);
}

function openPicker(mode) { pickerMode.value = mode; pickerOpen.value = true; }
function picked(p) {
  if (pickerMode.value === 'extra') { if (!s.sources.extra_paths.includes(p)) s.sources.extra_paths.push(p); }
  else if (!s.sources.excludes.some((e) => e.pattern === p)) s.sources.excludes.push({ pattern: p, reason: '' });
}
async function measure() {
  measuring.value = true;
  try { await runAction('measure_sizes', 'Measuring backup sizes'); for (let i = 0; i < 40; i++) { await new Promise((r) => setTimeout(r, 3000)); const z = await fetchSizes(); if (z.measured && z.measured !== measuredAt.value) { ctx.sizes = z; break; } } } catch (e) { /* ignore */ }
  measuring.value = false;
}
</script>

<style scoped>
.sources { max-width: 100%; overflow-wrap: anywhere; }
.sources :deep(.v-label) { white-space: normal; opacity: 1; }
.path { white-space: normal; word-break: break-all; }
.app-list { container-type: inline-size; border: 1px solid rgba(var(--v-border-color), var(--v-border-opacity)); border-radius: 6px; }
.app-row { display: grid; grid-template-columns: 1fr auto; gap: 0 12px; align-items: center; padding: 4px 10px; border-top: 1px solid rgba(var(--v-border-color), 0.12); }
.app-row:first-of-type { border-top: 0; }
.app-head { display: none; font-size: 0.75rem; opacity: 0.7; }
.app-head span:nth-child(2) { text-align: right; }
.app-size { text-align: right; white-space: nowrap; font-variant-numeric: tabular-nums; }
.app-used { grid-column: 1 / -1; padding-left: 38px; }
.app-stop { grid-column: 1 / -1; padding-left: 14px; }
.app-stop:empty { display: none; }
@container (min-width: 680px) {
  .app-row { grid-template-columns: minmax(170px, 1.2fr) 90px minmax(120px, 1fr) minmax(230px, 1.1fr); }
  .app-head { display: grid; }
  .app-used, .app-stop { grid-column: auto; padding-left: 0; }
  .app-stop:empty { display: block; }
}
</style>
