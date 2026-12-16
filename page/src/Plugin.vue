<template>
  <div>
    <h2 class="mb-4">Restic Backup</h2>
    <v-tabs v-model="tab" class="mb-4">
      <v-tab value="status">Status</v-tab>
      <v-tab value="settings">Setup</v-tab>
    </v-tabs>
    <Setup v-if="tab === 'settings'" />
    <div v-show="tab === 'status'">
    <v-alert v-if="error" type="error" variant="tonal" class="mb-4">Could not read the backup status: {{ error }}</v-alert>
    <v-alert :type="alertType" variant="tonal" class="mb-4" :title="titles[sum.level]">
      <div v-if="!sum.reasons.length">Everything the plugin checks looks healthy.</div>
      <ul v-else class="pl-4"><li v-for="r in sum.reasons" :key="r">{{ r }}</li></ul>
    </v-alert>

    <v-row>
      <v-col cols="12" md="6">
        <v-card class="pa-4 mb-4">
          <h3 class="mb-2">Backups</h3>
          <div v-for="x in dests" :key="x.key">{{ x.name }} ({{ x.role === 'local' ? 'local' : 'off-site' }}): <b>{{ res(x) }}</b>, {{ time(x.finished) }} <span v-if="x.bytes_added != null">({{ bytes(x.bytes_added) }} added)</span></div>
          <div v-if="!dests.length" class="text-caption">No backup has run yet.</div>
          <div>Last full run: {{ time(b.last_run) }}<span v-if="b.duration_seconds"> ({{ Math.round(b.duration_seconds / 60) }} min)</span></div>
          <div class="mt-3">
            <v-btn class="mr-2" size="small" :loading="busy === 'run_backup'" @click="act('run_backup', 'Restic backup')">Back up now</v-btn>
            <v-btn size="small" variant="outlined" :loading="busy === 'run_backup_local'" @click="act('run_backup_local', 'Restic local backup')">Local only</v-btn>
          </div>
        </v-card>
      </v-col>
      <v-col cols="12" md="6">
        <v-card class="pa-4 mb-4">
          <h3 class="mb-2">Boot flash</h3>
          <div>Booted from: <b>{{ flash.boot ? flash.boot.label : '?' }}</b> {{ flash.boot && flash.boot.running_from_backup ? '(BACKUP flash!)' : '' }}</div>
          <div>Second flash sync: <b>{{ res(flash.sync) }}</b>, {{ time(flash.sync && flash.sync.finished) }}</div>
          <div>Flash bundle (cloud): <b>{{ res(flash.bundle) }}</b>, {{ time(flash.bundle && flash.bundle.finished) }}</div>
          <div class="mt-3">
            <v-btn class="mr-2" size="small" :loading="busy === 'run_flash_sync'" @click="act('run_flash_sync', 'Boot flash sync')">Sync second flash</v-btn>
            <v-btn size="small" variant="outlined" :loading="busy === 'run_flash_bundle'" @click="act('run_flash_bundle', 'Flash bundle')">Build bundle</v-btn>
          </div>
        </v-card>
      </v-col>
    </v-row>

    <v-card class="pa-4 mb-4">
      <h3 class="mb-2">Restore test</h3>
      <div>Last result: <b>{{ res(status && status.restore_verify) }}</b>, {{ time(status && status.restore_verify && status.restore_verify.finished) }}
        <span v-if="status && status.restore_verify && status.restore_verify.identical != null"> ({{ status.restore_verify.identical }} files identical)</span></div>
      <v-btn class="mt-3" size="small" :loading="busy === 'run_restore_verify'" @click="act('run_restore_verify', 'Restore test')">Run restore test</v-btn>
    </v-card>

    <p class="text-caption">Status as of {{ time(status && status.now) }}.</p>
    </div>
  </div>
</template>

<script setup>
import { ref, computed, onMounted, onUnmounted } from 'vue';
import { fetchStatus, runAction, summarize, fmtTime, fmtBytes } from './status.js';
import Setup from './Setup.vue';

const tab = ref('status');
const status = ref(null);
const error = ref('');
const busy = ref('');
const sum = computed(() => summarize(status.value));
const b = computed(() => (status.value && status.value.backup) || {});
const dests = computed(() => Object.entries(b.value.destinations || {}).map(([key, v]) => ({ key, name: v.name || key, role: v.role || 'local', ...v })));
const flash = computed(() => (status.value && status.value.flash) || {});
const alertType = computed(() => ({ ok: 'success', warn: 'warning', bad: 'error' }[sum.value.level]));
const titles = { ok: 'Healthy', warn: 'Needs attention', bad: 'Problem' };
const time = fmtTime;
const bytes = fmtBytes;
const res = (o) => (o && o.result ? o.result : 'never run');
let timer;
async function load() { try { status.value = await fetchStatus(); error.value = ''; } catch (e) { error.value = String(e.message || e); } }
async function act(fn, label) { busy.value = fn; try { await runAction(fn, label); } catch (e) { error.value = String(e.message || e); } setTimeout(() => { busy.value = ''; load(); }, 3000); }
onMounted(() => { load(); timer = setInterval(load, 15000); });
onUnmounted(() => clearInterval(timer));
</script>
