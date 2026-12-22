<template>
  <!-- the undo point switches: part of the Settings form, saved with its Save button like everything else -->
  <div data-test="options">
    <div class="d-flex align-center mb-1" style="gap: 4px">
      <div class="flex-grow-1"><v-switch v-model="u.enabled" color="primary" density="compact" hide-details label="Keep undo points of my app folders, on a schedule" data-test="opt-enabled" /></div>
      <InfoButton label="About scheduled undo points">Every hour the NAS takes an undo point of each folder when one is due, and removes old ones by the schedule you set for that folder.</InfoButton>
    </div>
    <div class="d-flex align-center mb-1" style="gap: 4px">
      <div class="flex-grow-1"><v-switch v-model="u.backup_source.enabled" color="primary" density="compact" hide-details label="Back up from an undo point, so my apps never need stopping" data-test="opt-backup" /></div>
      <InfoButton label="About backing up from an undo point">The nightly backup copies from a frozen undo point, so apps keep running. Folders that cannot have undo points are backed up the old way.</InfoButton>
    </div>
    <div v-if="u.backup_source.enabled" class="d-flex align-center mb-1" style="gap: 4px">
      <v-select v-model="u.backup_source.container_mode" :items="modeItems" density="compact" hide-details class="flex-grow-1" label="Apps you listed under 'Stop while backing up'" data-test="opt-mode" />
      <InfoButton label="About stopping apps">Paused: frozen for the second the undo point takes, then they carry on. Left running: the copy is as if the power had failed, which databases cope with. Stopped: stopped for the whole backup.</InfoButton>
    </div>
    <div class="d-flex align-center mb-1" style="gap: 4px">
      <div class="flex-grow-1"><v-switch v-model="u.auto_convert_new_apps" color="primary" density="compact" hide-details label="Protect new app folders automatically" data-test="opt-auto" /></div>
      <InfoButton label="About protecting new app folders">The hourly job looks for new app folders, so a new app is picked up within the hour. Its folder is converted (that app restarts once) and gets the standard schedule. If a backup is running it waits for the next hour.</InfoButton>
    </div>
  </div>
</template>

<script setup>
import { computed } from 'vue';
import InfoButton from './InfoButton.vue';

const props = defineProps({ settings: Object });
const u = computed(() => props.settings.snapshots);
const modeItems = [
  { value: 'pause', title: 'Pause for about a second (recommended)' },
  { value: 'live', title: 'Leave running' },
  { value: 'stop', title: 'Stop for the whole backup (old way)' },
];
</script>
