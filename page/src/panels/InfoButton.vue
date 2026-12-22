<template>
  <!-- an explanation kept out of the way: opens on tap or Enter (a hover tooltip would not work on a phone) -->
  <v-menu location="bottom start" max-width="340" :close-on-content-click="false">
    <template #activator="{ props: menu }"><v-btn v-bind="menu" icon="mdi-information-outline" variant="text" size="small" :aria-label="label" /></template>
    <v-card class="pa-3 text-body-2"><slot /></v-card>
  </v-menu>
</template>

<script setup>
defineProps({ label: { type: String, required: true } });
</script>
