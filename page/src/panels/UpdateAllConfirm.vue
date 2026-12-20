<template>
  <v-dialog v-model="u.allConfirm.open" max-width="520" :fullscreen="xs">
    <v-card v-if="u.allConfirm.open">
      <v-card-title class="text-wrap">Update {{ u.allConfirm.apps.length }} apps?</v-card-title>
      <v-card-text>
        <div class="text-body-2 mb-2"><b>{{ u.allConfirm.apps.map((a) => a.name).join(', ') }}</b></div>
        <div class="text-body-2">They are updated <b>one at a time</b>, each with its own undo point taken first. If one does not start properly it is put back and the rest wait, so a problem never spreads.</div>
        <div v-if="u.allConfirm.others.length" class="text-body-2 mt-2">This also stops {{ u.allConfirm.others.join(', ') }} for a minute or two while the app they depend on is updated.</div>
      </v-card-text>
      <v-card-actions><v-spacer /><v-btn @click="u.allConfirm.open = false">Cancel</v-btn><v-btn color="primary" variant="flat" data-test="update-all-go" @click="u.allGo()">Update them all</v-btn></v-card-actions>
    </v-card>
  </v-dialog>
</template>

<script setup>
import { useDisplay } from 'vuetify';
defineProps({ u: Object });
const { xs } = useDisplay();
</script>
