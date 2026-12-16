<template>
  <v-card variant="tonal" :color="color" class="pa-3">
    <div class="d-flex align-center mb-1">
      <v-icon class="mr-2">{{ icon }}</v-icon>
      <strong>{{ headline }}</strong>
    </div>
    <div v-if="error" class="text-caption">Status unavailable</div>
    <template v-else>
      <div class="text-body-2">{{ sum.reasons.length ? sum.reasons[0] : 'All backups healthy' }}</div>
      <div class="text-caption mt-1">
        Local: {{ time(status && status.backup && status.backup.local && status.backup.local.finished) }}<br />
        Cloud: {{ time(status && status.backup && status.backup.cloud && status.backup.cloud.finished) }}
      </div>
    </template>
  </v-card>
</template>

<script setup>
import { ref, computed, onMounted, onUnmounted } from 'vue';
import { fetchStatus, summarize, levelColor, fmtTime } from './status.js';

const status = ref(null);
const error = ref(false);
const sum = computed(() => summarize(status.value));
const headline = computed(() => ({ ok: 'Healthy', warn: 'Needs attention', bad: 'Problem' }[sum.value.level]));
const color = computed(() => levelColor[sum.value.level]);
const icon = computed(() => (sum.value.level === 'ok' ? 'mdi-shield-check' : sum.value.level === 'warn' ? 'mdi-shield-alert-outline' : 'mdi-shield-off'));
const time = fmtTime;
let timer;
async function load() { try { status.value = await fetchStatus(); error.value = false; } catch (e) { error.value = true; } }
onMounted(() => { load(); timer = setInterval(load, 60000); });
onUnmounted(() => clearInterval(timer));
</script>
