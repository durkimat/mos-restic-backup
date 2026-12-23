<template>
  <div class="job" :data-test="'job-' + job.id">
    <div class="d-flex align-center" style="gap: 8px">
      <v-icon :class="{ spin: !stuck }" :color="stuck ? 'warning' : 'primary'">{{ stuck ? 'mdi-timer-sand' : 'mdi-sync' }}</v-icon>
      <strong class="flex-grow-1">{{ job.name }}</strong>
      <span class="text-caption text-no-wrap" data-test="job-elapsed">{{ ran }}</span>
    </div>
    <div class="text-body-2 mt-1"><v-chip v-if="job.of > 1" size="x-small" variant="tonal" class="mr-2" data-test="job-steps">step {{ job.n }} of {{ job.of }}</v-chip><span data-test="job-step">{{ job.step }}</span></div>
    <v-progress-linear v-if="job.pct != null" :model-value="job.pct" height="8" rounded class="mt-2" data-test="job-bar" />
    <div v-if="job.counters.length" class="d-flex flex-wrap mt-1" style="gap: 4px 12px" data-test="job-counters">
      <span v-if="job.pct != null" class="text-caption font-weight-bold">{{ job.pct }}%</span>
      <span v-for="c in job.counters" :key="c" class="text-caption">{{ c }}</span>
    </div>
    <div v-for="f in job.files || []" :key="f" class="text-caption path" data-test="job-file"><v-icon size="x-small">mdi-file-video-outline</v-icon> {{ f }}</div>
    <div v-if="stuck" class="text-caption text-warning mt-1" data-test="job-quiet"><v-icon size="x-small">mdi-alert-outline</v-icon> {{ qtext }}. A large restore or a cloud listing can stay quiet for a while.</div>
    <v-btn v-if="link" size="x-small" variant="text" class="mt-1" data-test="job-open" @click="$emit('open', job.page)">Open {{ { media: 'Media', restore: 'Restore' }[job.page] || 'Home' }}</v-btn>
  </div>
</template>

<script setup>
import { computed } from 'vue';
import { elapsed, quietText } from '../lib/jobs.js';
const props = defineProps({ job: { type: Object, required: true }, quiet: { type: Number, default: 0 }, now: { type: String, default: '' }, link: { type: Boolean, default: false } });
defineEmits(['open']);
const ran = computed(() => elapsed(props.job.started, props.now));
const stuck = computed(() => props.quiet >= 300);
const qtext = computed(() => quietText(props.quiet));
</script>

<style scoped>
.job { padding: 12px 0; border-bottom: 1px solid rgba(var(--v-border-color), var(--v-border-opacity)); }
.job:last-child { border-bottom: 0; }
.path { overflow-wrap: anywhere; }
.spin { animation: spin 1.2s linear infinite; }
@keyframes spin { to { transform: rotate(360deg); } }
@media (prefers-reduced-motion: reduce) { .spin { animation: none; } }
</style>
