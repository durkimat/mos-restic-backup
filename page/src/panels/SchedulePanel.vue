<template>
  <div>
    <v-expansion-panels v-if="jobs.length" v-model="opened" multiple variant="accordion">
      <v-expansion-panel v-for="j in jobs" :key="j.key" eager>
        <v-expansion-panel-title><span><b>{{ j.title }}</b><span class="d-block text-caption">{{ describe(spec(j.key)) }}</span></span></v-expansion-panel-title>
        <v-expansion-panel-text>
          <div class="d-flex justify-end"><InfoButton :label="`About ${j.title}`">{{ j.help }}<div class="text-caption mt-2">Cron: <code>{{ s.schedule[j.key] }}</code></div></InfoButton></div>
      <v-row dense>
        <v-col cols="12" md="4"><v-select :model-value="spec(j.key).freq" density="compact" label="How often" :items="FREQUENCIES" item-title="t" item-value="v" @update:model-value="setFreq(j.key, $event)" /></v-col>
        <v-col v-if="needsTime(j.key)" cols="12" md="3"><v-text-field :model-value="time(j.key)" type="time" density="compact" label="At what time" @update:model-value="setTime(j.key, $event)" /></v-col>
        <v-col v-if="spec(j.key).freq === 'monthly'" cols="12" md="3"><v-select :model-value="spec(j.key).dom" density="compact" label="Day of the month" :items="doms" @update:model-value="patch(j.key, { dom: $event })" /></v-col>
        <v-col v-if="spec(j.key).freq === 'hours'" cols="12" md="3"><v-select :model-value="spec(j.key).every" density="compact" label="Every" :items="everys" item-title="t" item-value="v" @update:model-value="patch(j.key, { every: $event })" /></v-col>
      </v-row>
      <div v-if="spec(j.key).freq === 'weekdays'" class="d-flex flex-wrap">
        <v-checkbox v-for="w in WEEKDAYS" :key="w.v" :model-value="(spec(j.key).days || []).includes(w.v)" density="compact" hide-details :label="w.t" class="mr-2" @update:model-value="toggleDay(j.key, w.v, $event)" />
      </div>
      <v-text-field v-if="spec(j.key).freq === 'custom'" :model-value="spec(j.key).cron" density="compact" label="Cron text (minute hour day month weekday)" :error-messages="validCron(spec(j.key).cron) ? [] : ['Not a valid schedule']" @update:model-value="patch(j.key, { cron: $event })" />
      <div v-if="next(j.key).length" class="text-caption">Next: {{ next(j.key)[0].toLocaleString([], { weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }) }}</div>
        </v-expansion-panel-text>
      </v-expansion-panel>
    </v-expansion-panels>
    <div v-if="!jobs.length" class="text-body-2">Nothing to time until this is switched on above.</div>
  </div>
</template>

<script setup>
import InfoButton from './InfoButton.vue';
import { ref, computed } from 'vue';
import { FREQUENCIES, WEEKDAYS, fromCron, toCron, describe, validCron, nextRuns } from '../lib/schedule.js';

const props = defineProps({ settings: Object, keys: { type: Array, default: null } });
const s = props.settings;
s.schedule = s.schedule || {};
const all = computed(() => [
  { key: 'backup', title: 'Backup', help: 'Takes the backup and copies it to your other locations. Some apps pause briefly.' },
  ...(s.second_flash && s.second_flash.enabled ? [{ key: 'flash_sync', title: 'Second boot flash update', help: 'Keeps the spare boot flash identical to the main one.' }] : []),
  ...(s.second_flash && s.second_flash.enabled ? [{ key: 'flash_compare', title: 'Spare flash check', help: 'Compares every file on the spare flash with the main one, and checks its boot menu, boot entry and file system. Changes nothing.' }] : []),
  ...(s.second_flash && s.second_flash.enabled && s.boot_test && s.boot_test.enabled ? [{ key: 'boot_test', title: 'Spare flash boot test', help: 'Starts the NAS once from the spare flash, checks that everything comes up, then returns to the main flash. The NAS is unavailable for about 10 minutes. It waits while the library copy is running.' }, { key: 'boot_test_retry', title: 'Boot test retries', help: 'Tries again later the same day when the boot test had to wait.' }] : []),
  ...(s.media && s.media.enabled ? [{ key: 'media_sync', title: 'Media sync', help: 'Sends new media files to the cloud (or moves them, depending on the media setting). Files younger than the minimum age wait for the next run.' }, { key: 'media_check', title: 'Media check', help: 'Compares the local and cloud copies by name and size, both ways, and measures each side. It changes nothing.' }, { key: 'media_status', title: 'Media status', help: 'A quick look every ten minutes: is the cloud mount answering, is the cloud reachable, is there room.' }] : []),
  ...(s.flash_bundle && s.flash_bundle.enabled ? [{ key: 'flash_bundle', title: 'Boot flash bundle', help: 'Stores an encrypted copy of the boot flash off-site (about 1 GB each time).' }] : []),
  ...(s.updates && s.updates.enabled ? [{ key: 'updates', title: 'App updates', help: 'Looks for newer versions of your apps, tells you, and updates the ones you set to update automatically (a snapshot is taken first, and a version that does not start is undone).' }] : []),
  ...(s.rehearsal && s.rehearsal.enabled ? [{ key: 'rehearsal', title: 'Nightly practice restore (settings)', help: 'Restores the boot flash files and Docker settings from the local backup into a scratch folder and compares every file. Skipped while the library copy or the media mover is running.' }, { key: 'rehearsal_cloud', title: 'Off-site practice restore', help: 'The same, from the off-site copy (downloads about 1 GB).' }, { key: 'rehearsal_apps', title: 'App practice restore', help: 'Each night restores one app\'s data from the backup and starts a copy of it with no network, to prove it can be recovered. Takes the app rehearsed longest ago.' }, { key: 'rehearsal_pool', title: 'New pool practice restore', help: 'Builds a brand-new mirrored pool on temporary files, restores several small apps into it, starts one, then checks everything still reads with one disk taken away.' }] : []),
  ...(s.restore_verify && s.restore_verify.enabled ? [{ key: 'restore_verify', title: 'Restore test', help: 'Proves backups work by restoring a few files and comparing them.' }] : []),
]);
const jobs = computed(() => (props.keys ? all.value.filter((j) => props.keys.includes(j.key)) : all.value));
// with only one time to set there is nothing to choose between: show it open
const opened = ref(jobs.value.length === 1 ? [0] : []);
const doms = Array.from({ length: 28 }, (_, i) => i + 1);
const everys = [1, 2, 3, 4, 6, 8, 12].map((v) => ({ v, t: `${v} hour${v > 1 ? 's' : ''}` }));
const cache = {};
const spec = (k) => { const c = s.schedule[k] || ''; if (!cache[k] || cache[k].cron !== c) cache[k] = { spec: fromCron(c), cron: c }; return cache[k].spec; };
const set = (k, sp) => { s.schedule[k] = toCron(sp); delete cache[k]; };
const patch = (k, p) => set(k, { ...spec(k), ...p });
const needsTime = (k) => ['daily', 'weekdays', 'monthly'].includes(spec(k).freq);
const time = (k) => `${String(spec(k).hour ?? 3).padStart(2, '0')}:${String(spec(k).minute ?? 0).padStart(2, '0')}`;
const setTime = (k, v) => { const [h, m] = (v || '03:00').split(':').map(Number); patch(k, { hour: h, minute: m }); };
function setFreq(k, f) {
  const cur = spec(k); const base = { hour: cur.hour ?? 3, minute: cur.minute ?? 30 };
  if (f === 'daily') set(k, { freq: 'daily', ...base });
  else if (f === 'weekdays') set(k, { freq: 'weekdays', ...base, days: cur.days || [0] });
  else if (f === 'monthly') set(k, { freq: 'monthly', ...base, dom: cur.dom || 1 });
  else if (f === 'hours') set(k, { freq: 'hours', minute: cur.minute ?? 0, every: cur.every || 6 });
  else set(k, { freq: 'custom', cron: s.schedule[k] || '30 3 * * *' });
}
function toggleDay(k, d, on) { const days = new Set(spec(k).days || []); if (on) days.add(d); else days.delete(d); patch(k, { days: [...days] }); }
const next = (k) => nextRuns(s.schedule[k] || '', 3);
</script>
