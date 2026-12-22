<template>
  <div data-test="tests-panel">
    <div class="d-flex align-center mb-1" style="gap: 4px"><h4>Spot check</h4><InfoButton label="About the spot check">Restores a handful of random files into a temporary folder and compares them with the originals. A backup you have never restored is only a hope.</InfoButton></div>
    <v-switch v-model="s.restore_verify.enabled" color="primary" density="compact" hide-details label="Regularly prove that backups can be restored" />
    <v-text-field v-if="s.restore_verify.enabled" v-model.number="s.restore_verify.sample_files" type="number" min="1" density="compact" label="How many files to check" />
    <div class="d-flex align-center mt-5 mb-1" style="gap: 4px"><h4>Nightly practice restore of the settings</h4><InfoButton label="About the nightly practice restore">Restores everything in /boot and the Docker settings from the local backup into a scratch folder and compares every file, so a broken backup of the NAS itself shows up the next morning. Once a week the same is done from the off-site copy. It waits while the library copy or the media mover is running.</InfoButton></div>
    <v-switch v-model="s.rehearsal.enabled" color="primary" density="compact" hide-details label="Restore the NAS settings every night and compare them" data-test="rehearsal-enabled" />

    <div class="d-flex align-center mt-5 mb-1" style="gap: 4px"><h4>Written recovery guide</h4><InfoButton label="About the recovery guide">A plain-text guide and a list of what exists on this NAS, so you can recover even if the NAS is gone. It contains no passwords.</InfoButton></div>
    <v-switch v-model="s.publish.enabled" color="primary" density="compact" hide-details label="Keep a step-by-step restore guide next to the off-site backups" />

  </div>
</template>

<script setup>
import InfoButton from './InfoButton.vue';
// The switches for the practice restores. Their results are on Home; what each one does is explained next to it.
const props = defineProps({ settings: Object });
const s = props.settings;
s.restore_verify = s.restore_verify || { enabled: false, sample_files: 20 };
s.rehearsal = s.rehearsal || { enabled: true };
s.publish = s.publish || { enabled: false };
</script>
