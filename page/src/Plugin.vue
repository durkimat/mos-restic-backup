<template>
  <div>
    <h2 class="mb-4">Restic Backup</h2>
    <!-- on a phone the icons are dropped and the tabs may scroll, so all five stay reachable -->
    <v-tabs v-model="tab" class="mb-4" show-arrows density="comfortable">
      <v-tab value="status" :prepend-icon="xs ? undefined : 'mdi-heart-pulse'">Status</v-tab>
      <v-tab value="restore" :prepend-icon="xs ? undefined : 'mdi-backup-restore'">Restore</v-tab>
      <v-tab value="snapshots" :prepend-icon="xs ? undefined : 'mdi-camera-timer'">Snapshots</v-tab>
      <v-tab value="updates" :prepend-icon="xs ? undefined : 'mdi-update'">Updates</v-tab>
      <v-tab value="settings" :prepend-icon="xs ? undefined : 'mdi-cog-outline'">Setup</v-tab>
    </v-tabs>
    <Status v-show="tab === 'status'" @restore="openRestore" @snapshots="tab = 'snapshots'" />
    <Restore v-if="tab === 'restore'" :initial-dest="restoreDest" />
    <Snapshots v-if="tab === 'snapshots'" />
    <Updates v-if="tab === 'updates'" />
    <Setup v-if="tab === 'settings'" />
  </div>
</template>

<script setup>
import { ref } from 'vue';
import { useDisplay } from 'vuetify';
import Status from './Status.vue';
import Restore from './Restore.vue';
import Setup from './Setup.vue';
import Snapshots from './Snapshots.vue';
import Updates from './Updates.vue';

const { xs } = useDisplay();
const tab = ref('status');
const restoreDest = ref('');
function openRestore(id) { restoreDest.value = id; tab.value = 'restore'; }
</script>
