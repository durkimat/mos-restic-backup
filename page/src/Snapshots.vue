<template>
  <div>
    <p class="text-body-2 mb-4">
      A <b>snapshot</b> is an instant, frozen copy of a folder. It costs almost no space until files change, so you can keep many.
      Use them to get back a deleted file or undo a bad app update in seconds. They live on the same disks as the folder, so they
      <b>do not replace your backups</b>: if a disk dies, only the backups help.
    </p>
    <v-alert v-if="error" type="error" variant="tonal" class="mb-4">{{ error }}</v-alert>
    <v-alert v-if="list && !list.pools.length" type="info" variant="tonal" class="mb-4" data-test="no-btrfs">
      None of your storage pools can take snapshots (they need the btrfs filesystem). Nothing here is needed on those pools.
    </v-alert>

    <!-- options -->
    <v-card class="pa-4 mb-4" data-test="options">
      <h3 class="mb-2">Settings</h3>
      <v-switch v-model="opt.enabled" color="primary" density="compact" hide-details label="Keep scheduled snapshots of my app folders" data-test="opt-enabled" @update:model-value="saveOpts" />
      <div class="text-caption ml-12 mb-2">An hourly job takes a snapshot of each folder below when it is due, and removes old ones by the schedule you set for each folder.</div>
      <v-switch v-model="opt.backup" color="primary" density="compact" hide-details label="Back up from a snapshot instead of stopping my apps" data-test="opt-backup" @update:model-value="saveOpts" />
      <div class="text-caption ml-12 mb-2">The nightly backup copies from a frozen snapshot, so apps keep running. Folders that cannot be snapshotted are backed up the old way.</div>
      <v-select v-if="opt.backup" v-model="opt.mode" :items="modeItems" density="compact" hide-details class="ml-12 mb-2" style="max-width: 520px" label="Apps you listed under 'Stop while backing up'" data-test="opt-mode" @update:model-value="saveOpts" />
      <div v-if="opt.backup" class="text-caption ml-12 mb-2">Paused: frozen for the second the snapshot takes, then they carry on. Left running: the copy is as if the power had failed, which databases cope with. Stopped: stopped for the whole backup.</div>
      <v-switch v-model="opt.auto" color="primary" density="compact" hide-details label="Protect new app folders automatically" data-test="opt-auto" @update:model-value="saveOpts" />
      <div class="text-caption ml-12 mb-2">The hourly snapshot job looks for new app folders, so a new app is picked up within the hour, not straight away. Its folder is converted (that app restarts once) and gets the standard snapshot schedule. If a backup is running at that moment it waits for the next hour.</div>
      <div v-if="optNote" class="text-caption mt-2" :class="optNote.ok ? 'text-success' : 'text-error'">{{ optNote.text }}</div>
    </v-card>

    <!-- pools -->
    <v-row v-if="list && list.pools.length" class="mb-1">
      <v-col v-for="p in list.pools" :key="p.mount" cols="12" md="6">
        <v-card class="pa-4 h-100" data-test="pool">
          <div class="d-flex align-center mb-1">
            <v-icon :color="poolLevel(p)" size="small" class="mr-2">mdi-circle</v-icon><strong>{{ p.mount }}</strong>
            <v-spacer /><span class="text-caption">{{ p.free_percent }}% free</span>
          </div>
          <v-progress-linear :model-value="100 - p.free_percent" :color="p.free_percent < 10 ? 'warning' : 'primary'" height="6" rounded class="mb-2" />
          <div class="text-body-2">Disk error counters: <b>{{ p.device_errors ? `${p.device_errors} not zero` : 'all zero' }}</b></div>
          <div class="d-flex align-center flex-wrap" style="gap: 6px">
            <span class="text-body-2">Disk check (scrub):</span>
            <v-chip v-if="scrub(p).running" size="x-small" color="info" variant="tonal">Running</v-chip>
            <v-chip v-else-if="scrub(p).overdue" size="x-small" color="warning" variant="tonal" data-test="scrub-due">Due</v-chip>
            <v-chip v-else-if="scrub(p).errors" size="x-small" color="error" variant="tonal">Problems found</v-chip>
          </div>
          <div class="text-body-2" data-test="scrub-last">{{ scrub(p).last ? `Last run ${when(scrub(p).last / 1000)}${scrub(p).duration ? ' (took ' + scrub(p).duration + ')' : ''}: ${p.scrub.summary || p.scrub.status}` : 'Never run' }}</div>
          <div class="text-body-2" data-test="scrub-next">{{ scrub(p).scheduled ? `${scrub(p).scheduleText}${scrub(p).next ? ', next ' + when(scrub(p).next.getTime() / 1000) : ''}` : 'No scrub is scheduled.' }} <span class="text-caption">(set in the MOS pool settings)</span></div>
          <div v-if="scrub(p).level === 'warn' || scrub(p).level === 'bad'" class="text-caption mt-1" :class="scrub(p).level === 'bad' ? 'text-error' : 'text-warning'">{{ scrub(p).text }}</div>
        </v-card>
      </v-col>
    </v-row>

    <!-- folders with snapshots -->
    <h3 class="text-subtitle-1 mb-2">Folders with snapshots</h3>
    <v-row>
      <v-col v-for="p in policies" :key="p.id" cols="12" md="6">
        <v-card class="pa-4 h-100" data-test="policy">
          <div class="d-flex align-center mb-1">
            <v-icon :color="levelColor[p.level]" size="small" class="mr-2">mdi-circle</v-icon>
            <strong>{{ p.name }}</strong><v-spacer />
            <v-chip v-if="p.enabled === false" size="x-small" variant="tonal">paused</v-chip>
          </div>
          <div class="text-caption mb-1" style="word-break: break-all">{{ p.path }}</div>
          <div class="text-body-2">{{ p.text }}</div>
          <div class="text-caption mb-2">Every {{ p.every_hours }} h · keeps {{ keepText(p.keep) }}</div>
          <template v-if="p.is_subvolume">
            <v-btn size="small" variant="outlined" class="mr-1" :loading="busy === 'now' + p.id" @click="snapNow(p)">Snapshot now</v-btn>
            <v-btn size="small" color="primary" variant="tonal" class="mr-1" prepend-icon="mdi-backup-restore" data-test="open-restore" @click="openRestore(p)">Get files back</v-btn>
            <v-btn size="small" variant="text" icon="mdi-cog-outline" title="Schedule and settings" data-test="open-policy" @click="openPolicy(p)" />
          </template>
          <v-btn v-else size="small" color="warning" variant="tonal" @click="openConvert(p.path, false)">Convert it first</v-btn>
          <div v-if="notes[p.id]" class="text-caption mt-2" :class="notes[p.id].ok ? 'text-success' : 'text-error'">{{ notes[p.id].text }}</div>
        </v-card>
      </v-col>
      <v-col v-if="list && !policies.length" cols="12"><v-alert type="info" variant="tonal">No folder has scheduled snapshots yet. Convert an app folder below, or add a folder.</v-alert></v-col>
    </v-row>

    <!-- not yet protected -->
    <h3 class="text-subtitle-1 mt-4 mb-2">App folders without snapshots</h3>
    <v-card class="pa-2 mb-2">
      <div v-if="list && list.unconverted.length && opt.auto" class="pa-3 pb-0 text-body-2" data-test="auto-note">Automatic protection is on: these are converted by the hourly job within the hour (waiting for the next run).</div>
      <div v-if="list && list.unconverted.length">
        <div v-for="u in list.unconverted" :key="u" class="row-item" data-test="unconverted">
          <div class="row-text"><strong>{{ u.split('/').pop() }}</strong><div class="text-caption path">{{ u }}</div></div>
          <v-btn size="small" variant="outlined" data-test="convert" @click="openConvert(u, true)">Protect it...</v-btn>
        </div>
      </div>
      <div v-else class="pa-3 text-body-2">Every folder in your app data folder already has snapshots.</div>
    </v-card>
    <v-btn size="small" variant="outlined" prepend-icon="mdi-folder-plus-outline" @click="addPicker = true">Add another folder...</v-btn>

    <!-- leftovers -->
    <template v-if="list && list.old_folders.length">
      <h3 class="text-subtitle-1 mt-6 mb-2">Left over from a conversion or rollback</h3>
      <v-alert type="info" variant="tonal" density="compact" class="mb-2">These are the folders as they were before. Keep them until you have checked that your apps work, then remove them to free the space.</v-alert>
      <v-card class="pa-2">
        <div v-for="o in list.old_folders" :key="o" class="row-item" data-test="old-folder">
          <div class="row-text text-body-2 path">{{ o }}</div>
          <v-btn size="small" color="error" variant="text" @click="oldDlg = { path: o, ok: false, result: null }">Remove...</v-btn>
        </div>
      </v-card>
    </template>
    <template v-if="list && list.unmanaged.length">
      <h3 class="text-subtitle-1 mt-6 mb-2">Snapshots no schedule manages</h3>
      <v-card class="pa-3 text-body-2"><div v-for="u in list.unmanaged" :key="u.id">{{ u.id }}: {{ u.count }} snapshot(s) in {{ u.mount }}/.snapshots/rollback/{{ u.id }}</div></v-card>
    </template>

    <FolderPicker v-model="addPicker" start="/mnt" title="Choose a folder to protect with snapshots" @select="addFolder" />

    <!-- convert dialog -->
    <v-dialog v-model="conv.open" max-width="640" persistent :fullscreen="xs">
      <v-card class="pa-4" data-test="convert-dialog">
        <h3 class="mb-2">Protect {{ conv.path.split('/').pop() }} with snapshots</h3>
        <v-progress-linear v-if="conv.loading" indeterminate class="mb-2" />
        <template v-if="conv.plan">
          <p class="text-body-2 mb-2">To take snapshots, this folder has to become a <b>subvolume</b>. It looks and works exactly the same. It takes a few seconds: the data is not copied, only shared.</p>
          <ul class="text-body-2 mb-2 pl-4">
            <li>Size: <b>{{ bytes(conv.plan.size_bytes) }}</b>, {{ conv.plan.items.toLocaleString() }} items</li>
            <li v-if="conv.plan.apps.length">These apps are stopped for the swap and started again: <b>{{ conv.plan.apps.join(', ') }}</b></li>
            <li v-else>No running app uses this folder.</li>
            <li>The original is kept (hidden) until you remove it, so you can undo this.</li>
          </ul>
          <v-alert v-for="b in conv.plan.blockers" :key="b" type="error" variant="tonal" density="compact" class="mb-1">{{ b }}</v-alert>
          <v-alert v-for="w in conv.plan.warnings" :key="w" type="warning" variant="tonal" density="compact" class="mb-1">{{ w }}</v-alert>
          <v-checkbox v-if="conv.plan.ok" v-model="conv.policy" density="compact" hide-details label="Also take snapshots automatically (every 6 hours, keeping a week or two)" />
        </template>
        <v-alert v-if="conv.result" :type="conv.result.state === 'ok' ? 'success' : 'error'" variant="tonal" class="mt-2" data-test="convert-result">{{ conv.result.message }}</v-alert>
        <div class="d-flex mt-3"><v-spacer />
          <v-btn variant="text" :disabled="conv.running" @click="conv.open = false">{{ conv.result ? 'Close' : 'Cancel' }}</v-btn>
          <v-btn v-if="!conv.result" color="primary" :disabled="!conv.plan || !conv.plan.ok" :loading="conv.running" data-test="convert-go" @click="convertGo">Convert</v-btn>
        </div>
      </v-card>
    </v-dialog>

    <!-- remove old folder -->
    <v-dialog :model-value="!!oldDlg" max-width="520" persistent :fullscreen="xs">
      <v-card v-if="oldDlg" class="pa-4">
        <h3 class="mb-2">Remove the old folder</h3>
        <p class="text-body-2 mb-2" style="word-break: break-all">{{ oldDlg.path }}</p>
        <v-checkbox v-model="oldDlg.ok" density="compact" hide-details label="I have checked that my apps work, the old folder is not needed" />
        <v-alert v-if="oldDlg.result" :type="oldDlg.result.state === 'ok' ? 'success' : 'error'" variant="tonal" class="mt-2">{{ oldDlg.result.message }}</v-alert>
        <div class="d-flex mt-3"><v-spacer />
          <v-btn variant="text" @click="oldDlg = null; load()">Close</v-btn>
          <v-btn v-if="!oldDlg.result" color="error" :disabled="!oldDlg.ok" :loading="oldDlg.running" @click="removeOld">Remove it</v-btn>
        </div>
      </v-card>
    </v-dialog>

    <!-- policy dialog -->
    <v-dialog :model-value="!!pd" max-width="560" persistent :fullscreen="xs">
      <v-card v-if="pd" class="pa-4" data-test="policy-dialog">
        <h3 class="mb-2">Snapshots of {{ pd.name }}</h3>
        <v-switch v-model="pd.enabled" color="primary" density="compact" hide-details label="Take snapshots on a schedule" />
        <v-select v-model="pd.every_hours" :items="everyItems" density="compact" hide-details label="Take one every" class="mt-2" />
        <div class="text-caption mt-3 mb-1">Keep (the newest snapshot of each period is kept):</div>
        <div class="d-flex flex-wrap" style="gap: 12px">
          <v-text-field v-for="k in keepKeys" :key="k.key" v-model.number="pd.keep[k.key]" type="number" min="0" density="compact" hide-details :label="k.label" style="max-width: 130px" />
        </div>
        <div class="text-caption mt-2">Snapshots you take by hand are never removed automatically.</div>
        <v-expansion-panels variant="accordion" class="mt-3"><v-expansion-panel title="Stop snapshots and delete them">
          <v-expansion-panel-text>
            <p class="text-body-2 mb-2">Removes all {{ pd.count }} snapshots of this folder and stops the schedule. The folder itself is not touched.</p>
            <v-text-field v-model="pd.confirm" density="compact" hide-details label="Type DELETE to confirm" style="max-width: 240px" />
            <v-btn class="mt-2" size="small" color="error" variant="tonal" :disabled="pd.confirm !== 'DELETE'" :loading="pd.busy" @click="dropPolicy">Delete snapshots</v-btn>
          </v-expansion-panel-text>
        </v-expansion-panel></v-expansion-panels>
        <v-alert v-if="pd.note" type="error" variant="tonal" density="compact" class="mt-2">{{ pd.note }}</v-alert>
        <div class="d-flex mt-3"><v-spacer /><v-btn variant="text" @click="pd = null">Cancel</v-btn><v-btn color="primary" :loading="pd.saving" data-test="policy-save" @click="savePolicy">Save</v-btn></div>
      </v-card>
    </v-dialog>

    <!-- restore / rollback dialog -->
    <v-dialog :model-value="!!rd" max-width="860" persistent :fullscreen="xs">
      <v-card v-if="rd" class="pa-4" data-test="restore-dialog">
        <h3 class="mb-2">Get files back: {{ rd.policy.name }}</h3>
        <div class="text-caption mb-1">1. Choose a snapshot</div>
        <v-list density="compact" border max-height="200" style="overflow-y: auto" class="mb-3">
          <v-list-item v-for="sn in rd.policy.snapshots" :key="sn.name" :active="rd.snap && rd.snap.name === sn.name" color="primary" data-test="snapshot" @click="pickSnap(sn)">
            <v-list-item-title>{{ when(sn.epoch) }} <span class="text-caption">({{ agoE(sn.epoch) }})</span> <v-chip v-if="sn.tag === 'manual'" size="x-small" class="ml-1">by hand</v-chip></v-list-item-title>
            <template #append><v-btn size="x-small" variant="text" color="error" title="Delete this snapshot" icon="mdi-delete-outline" @click.stop="delSnap(sn)" /></template>
          </v-list-item>
          <v-list-item v-if="!rd.policy.snapshots.length" title="No snapshots yet" />
        </v-list>
        <template v-if="rd.snap">
          <v-tabs v-model="rd.tab" density="compact" class="mb-2"><v-tab value="files">Some files</v-tab><v-tab value="whole">Whole folder</v-tab></v-tabs>
          <div v-if="rd.tab === 'files'">
            <div class="text-caption mb-1">2. Tick what you need (tick nothing for everything)</div>
            <v-breadcrumbs :items="crumbs" density="compact" class="pa-0 mb-1"><template #item="{ item }"><a href="#" class="text-primary" @click.prevent="browse(item.path)">{{ item.title }}</a></template></v-breadcrumbs>
            <v-progress-linear v-if="rd.loading" indeterminate />
            <v-list density="compact" border max-height="240" style="overflow-y: auto" class="mb-2">
              <v-list-item v-for="it in rd.items" :key="it.name" data-test="entry">
                <template #prepend><v-checkbox-btn :model-value="rd.selected.includes(relOf(it))" density="compact" @update:model-value="tick(it, $event)" /></template>
                <v-list-item-title><a v-if="it.type === 'dir'" href="#" @click.prevent="browse(rd.path.replace(/\/$/, '') + '/' + it.name)"><v-icon size="small" class="mr-1">mdi-folder-outline</v-icon>{{ it.name }}</a><span v-else><v-icon size="small" class="mr-1">mdi-file-outline</v-icon>{{ it.name }}</span></v-list-item-title>
                <template #append><span class="text-caption">{{ it.type === 'dir' ? '' : bytes(it.size) }}</span></template>
              </v-list-item>
              <v-list-item v-if="!rd.items.length && !rd.loading" title="Nothing here" />
            </v-list>
            <div class="text-caption mb-1">3. Where should they go?</div>
            <!-- only the two radios live inside the group: a checkbox or field inside it would write into the group's value -->
            <v-radio-group v-model="rd.mode" hide-details density="compact">
              <v-radio value="custom" label="Into a separate folder (safe)" />
              <v-radio value="original" label="Back where they were (replaces the live files)" />
            </v-radio-group>
            <div v-if="rd.mode === 'custom'" class="ml-8 mb-1" style="max-width: 560px"><v-text-field v-model="rd.target" density="compact" hide-details label="Restore into this folder" /></div>
            <div v-if="rd.mode === 'original'" class="ml-8">
              <v-select v-model="rd.overwrite" :items="[{ value: 'always', title: 'Replace files that exist' }, { value: 'never', title: 'Keep files that exist, restore only what is missing' }]" density="compact" hide-details style="max-width: 460px" class="mb-1" />
              <v-checkbox v-model="rd.stop" density="compact" hide-details label="Stop the apps that use this folder while restoring (recommended)" data-test="stop-apps" />
              <v-text-field v-model="rd.confirm" density="compact" hide-details label="Type RESTORE to confirm" style="max-width: 240px" data-test="restore-confirm" />
            </div>
            <div class="mt-2">
              <v-btn variant="outlined" class="mr-2" :loading="rd.running === 'dry'" :disabled="!!rd.running" @click="runRestore(true)">Preview (changes nothing)</v-btn>
              <v-btn color="primary" :loading="rd.running === 'real'" :disabled="!!rd.running || (rd.mode === 'original' && rd.confirm !== 'RESTORE') || (rd.mode === 'custom' && !rd.target.startsWith('/'))" data-test="restore-go" @click="runRestore(false)">Restore</v-btn>
            </div>
          </div>
          <div v-else>
            <v-alert type="warning" variant="tonal" density="compact" class="mb-2">
              The whole folder goes back to how it was at <b>{{ when(rd.snap.epoch) }}</b>. Everything changed since then is undone. Apps that use it are stopped and started again.
              The folder as it is now is kept (hidden) until you remove it, so you can undo the rollback.
            </v-alert>
            <v-text-field v-model="rd.confirm" density="compact" hide-details label="Type ROLLBACK to confirm" style="max-width: 260px" data-test="rollback-confirm" />
            <v-btn class="mt-2" color="error" :disabled="rd.confirm !== 'ROLLBACK' || !!rd.running" :loading="rd.running === 'roll'" data-test="rollback-go" @click="runRollback">Roll back</v-btn>
          </div>
        </template>
        <v-alert v-if="rd.result" :type="rd.result.state === 'ok' ? 'success' : 'error'" variant="tonal" class="mt-3" data-test="restore-result">{{ rd.result.message }}</v-alert>
        <div class="d-flex mt-3"><v-spacer /><v-btn variant="text" :disabled="!!rd.running" @click="rd = null; load()">Close</v-btn></div>
      </v-card>
    </v-dialog>
  </div>
</template>

<script setup>
import { ref, reactive, computed, onMounted, onUnmounted } from 'vue';
import { useDisplay } from 'vuetify';
import FolderPicker from './panels/FolderPicker.vue';
import { fetchSnapList, snapLs, subvolPlan, fetchSettings, saveSettings, doAction, ago, fmtBytes, levelColor, scrubInfo } from './status.js';

const list = ref(null); const settings = ref(null); const error = ref(''); const busy = ref(''); const notes = ref({}); const optNote = ref(null);
const opt = reactive({ enabled: false, backup: false, mode: 'pause', auto: false });
const addPicker = ref(false); const oldDlg = ref(null); const pd = ref(null); const rd = ref(null);
const conv = reactive({ open: false, path: '', loading: false, plan: null, policy: true, running: false, result: null });
const { xs } = useDisplay();
const bytes = fmtBytes;
const modeItems = [
  { value: 'pause', title: 'Pause for about a second (recommended)' },
  { value: 'live', title: 'Leave running' },
  { value: 'stop', title: 'Stop for the whole backup (old way)' },
];
const everyItems = [1, 2, 3, 6, 12, 24].map((h) => ({ value: h, title: h === 1 ? 'hour' : h === 24 ? 'day' : `${h} hours` }));
const keepKeys = [{ key: 'hourly', label: 'Latest hours' }, { key: 'daily', label: 'Days' }, { key: 'weekly', label: 'Weeks' }, { key: 'monthly', label: 'Months' }];
const when = (e) => new Date(e * 1000).toLocaleString([], { weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
const agoE = (e) => ago(new Date(e * 1000).toISOString());
const keepText = (k) => [['hourly', 'hourly'], ['daily', 'daily'], ['weekly', 'weekly'], ['monthly', 'monthly']].filter(([key]) => k && k[key] > 0).map(([key, w]) => `${k[key]} ${w}`).join(', ') || 'nothing automatically';
const scrub = (p) => scrubInfo(p);
const poolLevel = (p) => { const l = scrub(p).level; return p.device_errors > 0 || l === 'bad' ? 'error' : p.free_percent < 10 || l === 'warn' ? 'warning' : 'success'; };

const policies = computed(() => ((list.value && list.value.policies) || []).map((p) => {
  const age = p.newest_epoch ? (Date.now() / 1000 - p.newest_epoch) / 3600 : null; let level = 'ok'; let text;
  if (!p.is_subvolume) { level = 'warn'; text = 'This folder is not a subvolume yet, so it cannot be snapshotted.'; }
  else if (age == null) { level = 'none'; text = 'No snapshot yet. The first one is taken within the hour.'; }
  else if (p.enabled !== false && age > Math.max(3, (p.every_hours || 6) * 2.5)) { level = 'warn'; text = `No new snapshot for ${Math.round(age)} hours. Latest: ${agoE(p.newest_epoch)}.`; }
  else text = `Latest snapshot ${agoE(p.newest_epoch)}. ${p.count} kept.`;
  return { ...p, name: p.path.split('/').filter(Boolean).pop(), level, text };
}));

let timer;
async function load() {
  try {
    const [l, s] = await Promise.all([fetchSnapList(), fetchSettings()]);
    list.value = l; settings.value = s; error.value = '';
    const sn = s.snapshots || {};
    Object.assign(opt, { enabled: !!sn.enabled, backup: !!(sn.backup_source && sn.backup_source.enabled), mode: (sn.backup_source && sn.backup_source.container_mode) || 'pause', auto: !!sn.auto_convert_new_apps });
  } catch (e) { error.value = `Could not read the snapshots: ${e.message || e}`; }
}
async function mutate(fn) {
  const cur = await fetchSettings(); cur.snapshots = cur.snapshots || {}; fn(cur.snapshots);
  await saveSettings(cur); settings.value = cur;
}
async function saveOpts() {
  try {
    await mutate((sn) => {
      sn.enabled = opt.enabled; sn.auto_convert_new_apps = opt.auto;
      sn.backup_source = { ...(sn.backup_source || {}), enabled: opt.backup, container_mode: opt.mode };
    });
    optNote.value = { ok: true, text: 'Saved.' };
  } catch (e) { optNote.value = { ok: false, text: `Could not save: ${e.message || e}` }; }
}
async function act(action, label, timeout) { return doAction(await fetchSettings(), action, label, timeout || 600000); }
async function snapNow(p) {
  busy.value = `now${p.id}`;
  try { const r = await act({ type: 'snapshot_create', policy: p.id }, 'Snapshot'); notes.value = { ...notes.value, [p.id]: { ok: r.state === 'ok', text: r.message } }; } catch (e) { notes.value = { ...notes.value, [p.id]: { ok: false, text: String(e.message || e) } }; }
  busy.value = ''; load();
}
// ---- convert ----
async function openConvert(path, policy) {
  Object.assign(conv, { open: true, path, loading: true, plan: null, policy, running: false, result: null });
  try { conv.plan = await subvolPlan(path); } catch (e) { conv.result = { state: 'failed', message: `Could not check the folder: ${e.message || e}` }; }
  conv.loading = false;
}
async function convertGo() {
  conv.running = true;
  try { conv.result = await act({ type: 'subvol_convert', path: conv.path, policy: conv.policy }, 'Convert folder', 3600000); } catch (e) { conv.result = { state: 'failed', message: String(e.message || e) }; }
  conv.running = false; load();
}
async function addFolder(path) {
  try {
    const plan = await subvolPlan(path);
    if (plan.blockers && plan.blockers.some((b) => /already is a subvolume/.test(b))) {
      await mutate((sn) => {
        sn.enabled = true; sn.policies = sn.policies || [];
        if (!sn.policies.some((p) => p.path === path)) sn.policies.push({ id: path.replace(/^\/mnt\//, '').replace(/\//g, '__'), path, enabled: true, every_hours: 6, keep: { hourly: 4, daily: 7, weekly: 4, monthly: 0 } });
      });
      load();
    } else openConvert(path, true);
  } catch (e) { error.value = `Could not check that folder: ${e.message || e}`; }
}
async function removeOld() {
  oldDlg.value.running = true;
  try { oldDlg.value.result = await act({ type: 'subvol_cleanup', path: oldDlg.value.path }, 'Remove old folder', 3600000); } catch (e) { oldDlg.value.result = { state: 'failed', message: String(e.message || e) }; }
  oldDlg.value.running = false;
}

// ---- policy ----
function openPolicy(p) { pd.value = reactive({ id: p.id, name: p.name, count: p.count, enabled: p.enabled !== false, every_hours: p.every_hours || 6, keep: { hourly: 0, daily: 0, weekly: 0, monthly: 0, ...(p.keep || {}) }, confirm: '', note: '', saving: false, busy: false }); }
async function savePolicy() {
  const d = pd.value; d.saving = true; d.note = '';
  try {
    await mutate((sn) => { const t = (sn.policies || []).find((x) => x.id === d.id); if (t) { t.enabled = d.enabled; t.every_hours = d.every_hours; t.keep = { ...d.keep }; } });
    pd.value = null; load();
  } catch (e) { d.note = `Could not save: ${e.message || e}`; d.saving = false; }
}
async function dropPolicy() {
  const d = pd.value; d.busy = true; d.note = '';
  try {
    const p = list.value.policies.find((x) => x.id === d.id);
    for (const sn of p.snapshots) { const r = await act({ type: 'snapshot_delete', policy: d.id, snapshot: sn.name }, 'Delete snapshot'); if (r.state !== 'ok') throw new Error(r.message); }
    await mutate((sn) => { sn.policies = (sn.policies || []).filter((x) => x.id !== d.id); });
    pd.value = null; load();
  } catch (e) { d.note = String(e.message || e); d.busy = false; }
}

// ---- restore / rollback ----
const crumbs = computed(() => {
  if (!rd.value) return [];
  const parts = rd.value.path.split('/').filter(Boolean); const out = [{ title: 'Top', path: '/' }];
  parts.forEach((p, i) => out.push({ title: p, path: `/${parts.slice(0, i + 1).join('/')}` }));
  return out;
});
const relOf = (it) => `${rd.value.path.replace(/^\/|\/$/g, '')}${rd.value.path === '/' ? '' : '/'}${it.name}`;
function tick(it, on) { const r = relOf(it); rd.value.selected = on ? [...new Set([...rd.value.selected, r])] : rd.value.selected.filter((x) => x !== r); }
function stamp() { return new Date().toISOString().slice(0, 16).replace(/[-:T]/g, '').replace(/^(\d{8})/, '$1-'); }
function openRestore(p) {
  const pool = p.path.split('/').slice(0, 3).join('/');
  rd.value = reactive({ policy: p, snap: null, tab: 'files', path: '/', items: [], loading: false, selected: [], mode: 'custom', target: `${pool}/restore-${stamp()}`, overwrite: 'never', stop: true, confirm: '', running: '', result: null });
}
async function pickSnap(sn) { rd.value.snap = sn; rd.value.selected = []; rd.value.result = null; await browse('/'); }
async function browse(path) {
  rd.value.loading = true;
  try { const r = await snapLs(rd.value.policy.id, rd.value.snap.name, path); if (r.error) rd.value.result = { state: 'failed', message: r.error }; else { rd.value.path = r.path; rd.value.items = r.items || []; } }
  catch (e) { rd.value.result = { state: 'failed', message: `Could not open the snapshot: ${e.message || e}` }; }
  rd.value.loading = false;
}
async function runRestore(dry) {
  const d = rd.value; d.running = dry ? 'dry' : 'real'; d.result = null;
  try {
    d.result = await act({ type: 'snapshot_restore', policy: d.policy.id, snapshot: d.snap.name, includes: d.selected, mode: d.mode, target: d.mode === 'custom' ? d.target : '', overwrite: d.overwrite, dry_run: dry, confirm: d.mode === 'original' ? (dry ? 'RESTORE' : d.confirm) : '', stop_apps: d.stop }, dry ? 'Snapshot restore preview' : 'Snapshot restore', 6 * 3600000);
  } catch (e) { d.result = { state: 'failed', message: String(e.message || e) }; }
  d.running = '';
}
async function runRollback() {
  const d = rd.value; d.running = 'roll'; d.result = null;
  try { d.result = await act({ type: 'snapshot_rollback', policy: d.policy.id, snapshot: d.snap.name, confirm: d.confirm }, 'Folder rollback', 6 * 3600000); } catch (e) { d.result = { state: 'failed', message: String(e.message || e) }; }
  d.running = '';
}
async function delSnap(sn) {
  const d = rd.value;
  try {
    const r = await act({ type: 'snapshot_delete', policy: d.policy.id, snapshot: sn.name }, 'Delete snapshot');
    if (r.state === 'ok') { d.policy.snapshots = d.policy.snapshots.filter((x) => x.name !== sn.name); if (d.snap && d.snap.name === sn.name) { d.snap = null; d.items = []; } } else d.result = r;
  } catch (e) { d.result = { state: 'failed', message: String(e.message || e) }; }
}

onMounted(() => { load(); timer = setInterval(() => { if (!rd.value && !pd.value && !conv.open && !oldDlg.value) load(); }, 30000); });
onUnmounted(() => clearInterval(timer));
</script>

<style scoped>
.path { white-space: normal; word-break: break-all; }
.row-item { display: flex; align-items: center; flex-wrap: wrap; gap: 4px 12px; padding: 8px 12px; border-top: 1px solid rgba(var(--v-border-color), 0.12); }
.row-item:first-child { border-top: 0; }
.row-text { flex: 1 1 14rem; min-width: 0; }
</style>
