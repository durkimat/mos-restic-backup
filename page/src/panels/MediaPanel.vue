<template>
  <div data-test="media-panel">
    <div class="d-flex align-center mb-2" style="gap: 4px">
      <div class="flex-grow-1"><v-switch v-model="s.media.enabled" color="primary" density="compact" hide-details label="Let this plugin look after the media library" data-test="media-enabled" /></div>
      <InfoButton label="About looking after the library">Switching it on adds a status for the library to Home and runs the nightly sync. Nothing is changed until it runs.</InfoButton>
    </div>
    <template v-if="s.media.enabled">
      <p class="text-body-2">New files and cloud outages: chosen on the Media tab.</p>
      <h4 class="mt-4 mb-1">Where things are</h4>
      <v-text-field v-model="s.media.remote" density="compact" label="Cloud remote" hint="Its rclone name with a colon, for example gdrive: or onedrive:" persistent-hint data-test="media-remote" />
      <v-text-field v-model="s.media.staging" density="compact" label="Local staging folder" hint="On a disk pool. New files are written here first." class="mt-2" />
      <v-text-field v-model="s.media.mount" density="compact" label="Cloud folder" hint="Where the remote is mounted, for example /mnt/remotes/cloud" persistent-hint class="mt-2" />
      <v-text-field v-model="s.media.pool" density="compact" label="Combined library" hint="The mergerfs folder your apps use" persistent-hint class="mt-2" />
      <v-text-field :model-value="(s.media.dirs || []).join(', ')" density="compact" label="Media folders, separated by commas" hint="Only these are kept in step. Other folders in staging (such as downloads) stay local." class="mt-2" @update:model-value="setDirs" />
      <h4 class="mt-4 mb-1">Limits</h4>
      <v-text-field v-model="s.media.bandwidth_limit" density="compact" label="Upload speed limit" hint="For example 8M for 8 megabytes a second, or off" />
      <v-text-field v-model="s.media.min_age" density="compact" label="Leave new files alone for" hint="Files younger than this wait, so half-finished files are never sent. For example 2h." class="mt-2" />
      <v-text-field v-model="s.media.max_duration" density="compact" label="Longest a single run may go on" hint="For example 5h. It stops starting new transfers after this." class="mt-2" />
    </template>
  </div>
</template>

<script setup>
import InfoButton from './InfoButton.vue';
const props = defineProps({ settings: Object });
const s = props.settings;
s.media = s.media || {};
if (s.media.enabled === undefined) s.media.enabled = false;
if (!s.media.mode) s.media.mode = 'keep_both';
if (!s.media.dirs) s.media.dirs = ['movies', 'TV', 'music'];
const setDirs = (v) => { s.media.dirs = String(v).split(',').map((x) => x.trim()).filter(Boolean); };
</script>
