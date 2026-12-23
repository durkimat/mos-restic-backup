<template>
  <div data-test="put-back">
    <p class="text-body-2 mb-3">Puts one app's data back as it was in a backup. The app is stopped, its data is replaced, and it is started again. <b>The data it has now is kept aside</b>, not deleted, so you can go back.</p>
    <v-alert v-if="u.error.value" type="error" variant="tonal" class="mb-3">{{ u.error.value }}</v-alert>
    <div v-if="!choices.length && u.data.value" class="text-body-2" data-test="put-none">No app keeps data that can be put back.</div>
    <v-list v-if="choices.length" density="compact" border class="mb-3" data-test="put-list">
      <v-list-item v-for="a in choices" :key="a.name" :active="pick === a.name" color="primary" :data-test="'put-' + a.name" @click="select(a.name)">
        <v-list-item-title>{{ a.name }}</v-list-item-title>
        <v-list-item-subtitle v-if="otherFolders(a)">Data folder: {{ otherFolders(a) }}</v-list-item-subtitle>
        <template #append><v-icon size="small" aria-hidden="true">mdi-chevron-right</v-icon></template>
      </v-list-item>
    </v-list>
    <v-card v-if="app" class="pa-4" data-test="put-card">
      <h3 class="text-subtitle-1 mb-2">Put {{ app.name }} back</h3>
      <v-select v-model="source" :items="sources" density="compact" hide-details label="Take it from" data-test="put-source" class="mb-1" />
      <div class="text-body-2 mb-3" data-test="put-when">{{ when }}</div>
      <div class="d-flex flex-wrap" style="gap: 8px">
        <v-btn variant="outlined" :loading="busy === 'plan'" data-test="put-plan" @click="plan">Show me what will happen</v-btn>
        <v-btn color="primary" variant="flat" :loading="busy === 'run'" data-test="put-go" @click="ask = true">Put it back…</v-btn>
      </div>
      <v-alert v-if="note" :type="note.ok ? 'success' : 'error'" variant="tonal" density="compact" class="mt-3" data-test="put-note">{{ note.text }}</v-alert>
    </v-card>
    <v-dialog v-model="ask" max-width="520" :fullscreen="xs">
      <v-card v-if="app">
        <v-card-title class="text-wrap">Put {{ app.name }} back as it was?</v-card-title>
        <v-card-text>
          <div class="text-body-2">{{ app.name }}{{ app.dependants.length ? ` and ${app.dependants.join(', ')}` : '' }} will be stopped, its data replaced with the newest backup, and then started again.</div>
          <div class="text-body-2 mt-2"><b>{{ when }}</b></div>
          <div class="text-body-2 mt-2">Anything {{ app.name }} saved since that backup is not in the restored copy. The data it has now is kept in a hidden folder next to it, so nothing is lost for good.</div>
        </v-card-text>
        <v-card-actions><v-spacer /><v-btn @click="ask = false">Cancel</v-btn><v-btn color="primary" variant="flat" data-test="put-confirm" @click="run">Put it back</v-btn></v-card-actions>
      </v-card>
    </v-dialog>
  </div>
</template>

<script setup>
import { ref, computed, onMounted } from 'vue';
import { useDisplay } from 'vuetify';
import { useUpdates } from '../lib/useUpdates.js';
import { fetchSettings, doAction, destinationRows, ago, fmtTime } from '../status.js';

const { xs } = useDisplay();
const u = useUpdates();
const pick = ref(''); const source = ref('auto'); const busy = ref(''); const note = ref(null); const ask = ref(false);
const sources = [{ value: 'auto', title: 'The newest backup (local first, then off-site)' }, { value: 'local', title: 'The local backup only' }, { value: 'cloud', title: 'The off-site copy only' }];
const choices = computed(() => u.model.value.apps.filter((a) => a.folders.length));
const app = computed(() => choices.value.find((a) => a.name === pick.value) || null);
// the engine takes the newest backup, the local one first unless it cannot be read
const when = computed(() => {
  const st = u.stat.value; const rows = destinationRows(st).filter((d) => d.lastOk);
  const role = { local: 'local', cloud: 'offsite' }[source.value];
  const row = role ? rows.find((d) => d.role === role) : rows.find((d) => d.role === 'local') || rows[0];
  return row ? `Backup from ${fmtTime(row.lastOk)} (${ago(row.lastOk, st.now)}), ${row.name}.` : 'No finished backup found there yet.';
});
// a folder named like its app says nothing
const otherFolders = (a) => { const n = a.folders.map((f) => f.split('/').pop()); return n.length === 1 && n[0] === a.name ? '' : n.join(', '); };
function select(n) { pick.value = n; note.value = null; }
async function send(type, label, extra) {
  const r = await doAction(await fetchSettings(), { type, container: pick.value, source: source.value, ...extra }, label, 3600000);
  return r;
}
async function plan() { busy.value = 'plan'; note.value = null; try { const r = await send('recover_plan', `Plan for ${pick.value}`); note.value = { ok: r.state === 'ok', text: r.message }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } busy.value = ''; }
async function run() { ask.value = false; busy.value = 'run'; note.value = null; try { const r = await send('recover_app', `Put ${pick.value} back`, { confirm: 'RECOVER' }); note.value = { ok: r.state === 'ok', text: r.message }; } catch (e) { note.value = { ok: false, text: String(e.message || e) }; } busy.value = ''; u.load(); }
onMounted(() => u.load());
defineExpose({ u });
</script>
