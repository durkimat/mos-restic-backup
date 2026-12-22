<template>
  <div data-test="media-panel">
    <p class="text-body-2 mb-3">Your media library lives in two places: a local folder on your disks and a cloud folder reached through rclone. MOS joins them into one library for Jellyfin. These settings tell the plugin where those parts are and what to do with new files.</p>
    <v-switch v-model="s.media.enabled" color="primary" density="compact" hide-details label="Let this plugin look after the media library" data-test="media-enabled" />
    <div class="text-caption ml-12 mb-3">Switching it on adds a status for the library to Home and runs the nightly sync. Nothing is changed until it runs.</div>
    <template v-if="s.media.enabled">
      <h4 class="mb-1">What should happen to new files?</h4>
      <v-radio-group v-model="s.media.mode" density="compact" hide-details>
        <div v-for="(m, k) in MODES" :key="k" class="mb-2"><v-radio :value="k" :label="m.title" :data-test="'set-mode-' + k" /><div class="text-caption ml-8">{{ m.text }}</div></div>
      </v-radio-group>
      <h4 class="mt-4 mb-1">Where things are</h4>
      <v-text-field v-model="s.media.remote" density="compact" label="Cloud remote (rclone name, with a colon)" hint="The name you gave it in rclone, for example gdrive: or onedrive:" persistent-hint data-test="media-remote" />
      <v-text-field v-model="s.media.staging" density="compact" label="Local staging folder" hint="On a disk pool. New files are written here first." persistent-hint class="mt-2" />
      <v-text-field v-model="s.media.mount" density="compact" label="Cloud folder (where the remote is mounted)" hint="For example /mnt/remotes/cloud" persistent-hint class="mt-2" />
      <v-text-field v-model="s.media.pool" density="compact" label="Combined library (the mergerfs folder your apps use)" class="mt-2" />
      <v-text-field :model-value="(s.media.dirs || []).join(', ')" density="compact" label="Media folders, separated by commas" hint="Only these are kept in step. Other folders in staging (such as downloads) stay local." persistent-hint class="mt-2" @update:model-value="setDirs" />
      <h4 class="mt-4 mb-1">Limits</h4>
      <v-text-field v-model="s.media.bandwidth_limit" density="compact" label="Upload speed limit" hint="For example 8M for 8 megabytes a second, or off" persistent-hint />
      <v-text-field v-model="s.media.min_age" density="compact" label="Leave new files alone for" hint="Files younger than this wait, so half-finished files are never sent. For example 2h." persistent-hint class="mt-2" />
      <v-text-field v-model="s.media.max_duration" density="compact" label="Longest a single run may go on" hint="For example 5h. It stops starting new transfers after this." persistent-hint class="mt-2" />
    </template>
  </div>
</template>

<script setup>
import { MODES } from '../lib/media.js';

const props = defineProps({ settings: Object });
const s = props.settings;
s.media = s.media || {};
if (s.media.enabled === undefined) s.media.enabled = false;
if (!s.media.mode) s.media.mode = 'keep_both';
if (!s.media.dirs) s.media.dirs = ['movies', 'TV', 'music'];
const setDirs = (v) => { s.media.dirs = String(v).split(',').map((x) => x.trim()).filter(Boolean); };
</script>
