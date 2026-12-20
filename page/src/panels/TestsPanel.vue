<template>
  <div data-test="tests-panel">
    <p class="text-body-2 mb-3">Practice restores prove that a backup can really be restored. A backup nobody has restored is only a hope. They run quietly at night and wait while the library copy is running.</p>
    <h4 class="mb-1">Spot check</h4>
    <v-switch v-model="s.restore_verify.enabled" color="primary" density="compact" hide-details label="Regularly prove that backups can be restored" />
    <div class="text-caption mb-2">Restores a handful of random files into a temporary folder and compares them with the originals. A backup you have never restored is only a hope.</div>
    <v-text-field v-if="s.restore_verify.enabled" v-model.number="s.restore_verify.sample_files" type="number" min="1" density="compact" label="How many files to check" />
    <h4 class="mt-5 mb-1">Nightly practice restore of the settings</h4>
    <v-switch v-model="s.rehearsal.enabled" color="primary" density="compact" hide-details label="Every night, restore the boot flash files and Docker settings into a scratch folder and compare them with the originals" data-test="rehearsal-enabled" />
    <div class="text-caption mb-2">Restores everything in /boot and the Docker settings from the local backup into a scratch folder and compares every file, so a broken backup of the NAS itself shows up the next morning. Once a week the same is done from the off-site copy. It waits while the library copy or the media mover is running.</div>

    <h4 class="mt-5 mb-1">Written recovery guide</h4>
    <v-switch v-model="s.publish.enabled" color="primary" density="compact" hide-details label="Keep a step-by-step restore guide next to the off-site backups" />
    <div class="text-caption">A plain-text guide and a list of what exists on this NAS, so you can recover even if the NAS is gone. It contains no passwords.</div>

  </div>
</template>

<script setup>
// The switches for the practice restores. Their results are on Home; what each one does is explained next to it.
const props = defineProps({ settings: Object });
const s = props.settings;
s.restore_verify = s.restore_verify || { enabled: false, sample_files: 20 };
s.rehearsal = s.rehearsal || { enabled: true };
s.publish = s.publish || { enabled: false };
</script>
