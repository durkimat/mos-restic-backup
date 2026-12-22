<template>
  <v-dialog v-model="u.confirm.open" max-width="520" :fullscreen="xs">
    <v-card v-if="u.confirm.app">
      <v-card-title class="text-wrap">Update {{ u.confirm.app.name }}?</v-card-title>
      <v-card-text>
        <div class="text-body-2">This also stops <b>{{ u.confirm.app.dependants.join(', ') }}</b> for a minute or two, because {{ u.confirm.app.dependants.length === 1 ? 'it shares' : 'they share' }} its network. {{ u.confirm.app.dependants.length === 1 ? 'It starts' : 'They start' }} again afterwards.</div>
        <div class="text-body-2 mt-2">An undo point of its data is taken first and the old version is kept, so a bad update undoes itself.</div>
      </v-card-text>
      <v-card-actions><v-spacer /><v-btn @click="u.confirm.open = false">Cancel</v-btn><v-btn color="primary" variant="flat" data-test="update-go" @click="u.confirmGo()">Update now</v-btn></v-card-actions>
    </v-card>
  </v-dialog>
</template>

<script setup>
import { useDisplay } from 'vuetify';
defineProps({ u: Object });
const { xs } = useDisplay();
</script>
