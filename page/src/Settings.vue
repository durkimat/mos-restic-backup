<template>
  <div>
    <v-alert v-if="loadError" type="error" variant="tonal" class="mb-4">{{ loadError }}</v-alert>
    <v-skeleton-loader v-if="!s" type="card" />
    <template v-else>
      <v-alert v-if="problems.length" type="warning" variant="tonal" class="mb-4" title="Fix before saving">
        <ul class="pl-4"><li v-for="p in problems" :key="p">{{ p }}</li></ul>
      </v-alert>

      <v-expansion-panels multiple :model-value="[0]">
        <v-expansion-panel title="General">
          <v-expansion-panel-text>
            <v-switch v-model="s.enabled" color="primary" label="Enable scheduled backups" hint="Off: no jobs are scheduled (except the boot checks). You can still run jobs by hand." persistent-hint />
            <v-switch v-model="s.alerts.notify" color="primary" label="Send MOS notifications for problems" />
            <v-text-field v-model.number="s.alerts.stale_hours" type="number" min="1" label="Warn when the last backup is older than (hours)" />
          </v-expansion-panel-text>
        </v-expansion-panel>

        <v-expansion-panel title="Locations">
          <v-expansion-panel-text>
            <v-switch v-model="s.local_repo.enabled" color="primary" label="Local repository" />
            <v-text-field v-model="s.local_repo.path" label="Local repository folder" hint="On a different disk from the data it protects, e.g. /mnt/<pool>/backups/restic-local" persistent-hint :disabled="!s.local_repo.enabled" />
            <v-text-field v-model="s.log_dir" label="Logs and status folder" hint="On a data pool, not the boot flash" persistent-hint />
            <v-text-field v-model="s.cache_dir" label="restic cache folder" hint="Temporary working space, also used for the flash bundle (about 1 GB free)" persistent-hint />
            <v-text-field v-model="s.restic_binary" label="restic program" />
            <v-text-field v-model="s.password_file" label="Repository password file" hint="Create it yourself (one line, chmod 600). The plugin never shows or stores the password." persistent-hint />
          </v-expansion-panel-text>
        </v-expansion-panel>

        <v-expansion-panel title="Cloud repository">
          <v-expansion-panel-text>
            <v-switch v-model="s.cloud_repo.enabled" color="primary" label="Copy backups to a cloud repository" />
            <v-select v-model="s.cloud_repo.remote" :items="remotes" label="rclone remote" :disabled="!s.cloud_repo.enabled" hint="Choose the remote to use. Configure remotes in the MOS rclone plugin." persistent-hint />
            <v-text-field v-model="s.cloud_repo.dir" label="Folder on the remote" :disabled="!s.cloud_repo.enabled" />
            <v-text-field v-model="s.cloud_repo.bandwidth_limit" label="Upload limit (e.g. 8M, empty = unlimited)" :disabled="!s.cloud_repo.enabled" />
            <v-text-field v-model.number="s.cloud_repo.transactions_per_second" type="number" min="1" label="Requests per second" :disabled="!s.cloud_repo.enabled" />
          </v-expansion-panel-text>
        </v-expansion-panel>

        <v-expansion-panel title="What to back up">
          <v-expansion-panel-text>
            <v-switch v-model="s.sources.include_boot" color="primary" label="Boot flash (/boot)" />
            <v-switch v-model="s.sources.include_docker_state" color="primary" label="MOS Docker state (/var/lib/docker/mos)" />
            <v-text-field v-model="s.sources.appdata_dir" :label="`Docker appdata folder (empty = MOS setting: ${appdata || '?'})`" hint="Every folder inside it is backed up automatically, so new containers are covered" persistent-hint />
            <v-combobox v-model="s.sources.extra_paths" multiple chips closable-chips label="Extra folders to back up" hint="Type a path and press Enter" persistent-hint class="mt-2" />
            <v-combobox v-model="s.sources.excludes" multiple chips closable-chips label="Exclude patterns" hint="restic patterns, e.g. **/node_modules" persistent-hint class="mt-2" />
            <v-combobox v-model="s.stop_containers" :items="containerNames" multiple chips closable-chips label="Containers to stop while the local copy is taken" hint="Needed for containers that keep a database in appdata. Not gluetun if others use its network." persistent-hint class="mt-2" />

            <h4 class="mt-6 mb-2">Coverage check</h4>
            <div class="text-caption mb-2">Folders that running or stopped containers use but that are not backed up. Back them up, or ignore them on purpose (for example media).</div>
            <div v-if="!uncovered.length" class="text-body-2">Every container folder is covered or ignored.</div>
            <div v-for="u in uncovered" :key="u.name + u.path" class="d-flex align-center flex-wrap mb-1">
              <span class="mr-2"><b>{{ u.name }}</b>: <code>{{ u.path }}</code></span>
              <v-btn size="x-small" class="mr-1" @click="addExtra(u.path)">Back up</v-btn>
              <v-btn size="x-small" variant="outlined" @click="addIgnore(u.path)">Ignore</v-btn>
            </div>
            <v-combobox v-model="s.sources.ignore_uncovered" multiple chips closable-chips label="Folders intentionally not backed up" class="mt-3" />
          </v-expansion-panel-text>
        </v-expansion-panel>

        <v-expansion-panel title="Retention">
          <v-expansion-panel-text>
            <div class="text-caption mb-2">How many daily, weekly and monthly snapshots to keep.</div>
            <v-row>
              <v-col cols="12" md="6"><h4>Local</h4>
                <v-text-field v-model.number="s.retention.local.daily" type="number" min="0" label="Daily" />
                <v-text-field v-model.number="s.retention.local.weekly" type="number" min="0" label="Weekly" />
                <v-text-field v-model.number="s.retention.local.monthly" type="number" min="0" label="Monthly" /></v-col>
              <v-col cols="12" md="6"><h4>Cloud</h4>
                <v-text-field v-model.number="s.retention.cloud.daily" type="number" min="0" label="Daily" />
                <v-text-field v-model.number="s.retention.cloud.weekly" type="number" min="0" label="Weekly" />
                <v-text-field v-model.number="s.retention.cloud.monthly" type="number" min="0" label="Monthly" /></v-col>
            </v-row>
            <v-select v-model="s.maintenance_weekday" :items="weekdays" item-title="t" item-value="v" label="Weekly cleanup and integrity check on" />
          </v-expansion-panel-text>
        </v-expansion-panel>

        <v-expansion-panel title="Boot flash protection">
          <v-expansion-panel-text>
            <v-switch v-model="s.second_flash.enabled" color="primary" label="Keep a second internal boot flash in sync" />
            <v-select v-model="s.second_flash.serial" :items="diskItems" item-title="t" item-value="v" label="Second flash" :disabled="!s.second_flash.enabled" hint="Create it once with MOS 'install to disk' (backup option), then choose it here. The current boot flash cannot be chosen." persistent-hint />
            <v-text-field v-model="s.second_flash.label" label="Its volume label" :disabled="!s.second_flash.enabled" />
            <v-switch v-model="s.flash_bundle.enabled" color="primary" label="Weekly encrypted boot flash bundle in the cloud" class="mt-3" />
            <v-text-field v-model.number="s.flash_bundle.keep" type="number" min="1" label="Bundles to keep" :disabled="!s.flash_bundle.enabled" />
            <v-switch v-model="s.restore_verify.enabled" color="primary" label="Monthly restore test" class="mt-3" />
            <v-text-field v-model.number="s.restore_verify.sample_files" type="number" min="1" label="Files to restore and compare" :disabled="!s.restore_verify.enabled" />
            <v-switch v-model="s.publish.enabled" color="primary" label="Publish the restore guide and scripts next to the cloud repository" class="mt-3" />
          </v-expansion-panel-text>
        </v-expansion-panel>

        <v-expansion-panel title="Schedule">
          <v-expansion-panel-text>
            <div class="text-caption mb-2">Cron format: minute hour day month weekday. Example: <code>30 3 * * *</code> = 03:30 every day.</div>
            <v-text-field v-for="k in cronKeys" :key="k.key" v-model="s.schedule[k.key]" :label="k.label" :rules="[cronRule]" />
            <div class="text-caption">Wait for another job's lock before starting (seconds, 0 = do not wait):</div>
            <v-text-field v-model="s.wait_for_lock.file" label="Lock file of the other job (optional)" />
            <v-text-field v-model.number="s.wait_for_lock.seconds" type="number" min="0" label="Seconds to wait" />
          </v-expansion-panel-text>
        </v-expansion-panel>
      </v-expansion-panels>

      <div class="mt-4">
        <v-btn color="primary" :disabled="problems.length > 0" :loading="saving" @click="save">Save and apply</v-btn>
        <v-btn class="ml-2" variant="outlined" @click="load">Discard changes</v-btn>
      </div>
      <v-snackbar v-model="snack" timeout="6000">{{ snackText }}</v-snackbar>
    </template>
  </div>
</template>

<script setup>
import { ref, computed, onMounted } from 'vue';
import { fetchSettings, fetchRemotes, fetchContainers, fetchDisks, fetchAppdata, saveSettings } from './status.js';

const s = ref(null);
const loadError = ref('');
const remotes = ref([]);
const containers = ref([]);
const disks = ref([]);
const appdata = ref('');
const saving = ref(false);
const snack = ref(false);
const snackText = ref('');
const weekdays = [{ t: 'Monday', v: 1 }, { t: 'Tuesday', v: 2 }, { t: 'Wednesday', v: 3 }, { t: 'Thursday', v: 4 }, { t: 'Friday', v: 5 }, { t: 'Saturday', v: 6 }, { t: 'Sunday', v: 7 }];
const cronKeys = [
  { key: 'backup', label: 'Backup' }, { key: 'flash_sync', label: 'Second flash sync' },
  { key: 'flash_bundle', label: 'Flash bundle' }, { key: 'restore_verify', label: 'Restore test' },
];
const cronRule = (v) => !v || /^(@reboot|\S+\s+\S+\s+\S+\s+\S+\s+\S+)$/.test(v.trim()) || 'Use five fields, e.g. 30 3 * * *';

const containerNames = computed(() => containers.value.map((c) => c.name));
const uncovered = computed(() => containers.value.flatMap((c) => (c.uncovered || []).filter((p) => !(s.value.sources.extra_paths || []).includes(p) && !(s.value.sources.ignore_uncovered || []).includes(p)).map((p) => ({ name: c.name, path: p }))));
const diskItems = computed(() => [{ t: 'None', v: '' }, ...disks.value.filter((d) => !d.is_boot).map((d) => ({ t: `${d.model} ${d.serial} (${Math.round(d.size / 1e9)} GB)${d.labels.length ? ' [' + d.labels.join(',') + ']' : ''}`, v: d.serial }))]);

const problems = computed(() => {
  const v = s.value; const p = [];
  if (!v) return p;
  if (v.local_repo.enabled && !v.local_repo.path) p.push('Choose the local repository folder.');
  if (v.enabled && !v.local_repo.enabled && !v.cloud_repo.enabled) p.push('Enable at least one repository.');
  if (v.enabled && !v.log_dir) p.push('Choose the logs and status folder.');
  if (v.enabled && !v.cache_dir) p.push('Choose the restic cache folder.');
  if (v.cloud_repo.enabled && !v.cloud_repo.remote) p.push('Choose the rclone remote for the cloud repository.');
  if (v.second_flash.enabled && !v.second_flash.serial) p.push('Choose the second flash, or turn that option off.');
  if (v.flash_bundle.enabled && !v.cloud_repo.enabled) p.push('The flash bundle needs the cloud repository.');
  if (v.restore_verify.enabled && !v.local_repo.enabled && !v.cloud_repo.enabled) p.push('The restore test needs a repository.');
  Object.entries(v.schedule || {}).forEach(([k, c]) => { if (c && cronRule(c) !== true && k !== 'boot_check') p.push(`Schedule for ${k} is not valid cron.`); });
  return p;
});

function addExtra(p) { s.value.sources.extra_paths = [...(s.value.sources.extra_paths || []), p]; }
function addIgnore(p) { s.value.sources.ignore_uncovered = [...(s.value.sources.ignore_uncovered || []), p]; }

async function load() {
  loadError.value = '';
  try {
    s.value = await fetchSettings();
    const [r, c, d, a] = await Promise.allSettled([fetchRemotes(), fetchContainers(), fetchDisks(), fetchAppdata()]);
    if (r.status === 'fulfilled') remotes.value = r.value.remotes || [];
    if (c.status === 'fulfilled') containers.value = c.value.containers || [];
    if (d.status === 'fulfilled') disks.value = d.value.disks || [];
    if (a.status === 'fulfilled') appdata.value = a.value.appdata || '';
  } catch (e) { loadError.value = `Could not load the settings: ${e.message || e}`; }
}

async function save() {
  saving.value = true;
  try {
    await saveSettings(s.value);
    snackText.value = 'Saved. MOS will confirm when the settings and schedules are applied.';
  } catch (e) { snackText.value = `Could not save: ${e.message || e}`; }
  snack.value = true; saving.value = false;
}
onMounted(load);
</script>
