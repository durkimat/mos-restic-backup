<template>
  <div data-test="undo-pick">
    <p class="text-body-2 mb-3">Undo points are instant copies kept on the same disks, so getting files back from one takes seconds. Pick a folder, then a point in time.</p>
    <v-alert v-if="error" type="error" variant="tonal" class="mb-3">{{ error }}</v-alert>
    <div v-if="loaded && !folders.length" class="text-body-2" data-test="undo-none">No folder has undo points yet. Turn them on in Settings, Undo points.</div>
    <v-list v-if="!chosen && folders.length" density="compact" border data-test="undo-folders">
      <v-list-item v-for="f in folders" :key="f.id" :data-test="'undo-' + f.name" @click="chosen = f">
        <v-list-item-title>{{ f.name }}</v-list-item-title>
        <v-list-item-subtitle>{{ f.count }} undo point{{ f.count === 1 ? '' : 's' }}<span v-if="f.newest_epoch"> · newest {{ ago(new Date(f.newest_epoch * 1000).toISOString()) }}</span></v-list-item-subtitle>
      </v-list-item>
    </v-list>
    <UndoRestore v-if="chosen" :key="chosen.id" :policy="chosen" @close="chosen = null; load()" />
  </div>
</template>

<script setup>
import { ref, computed, onMounted } from 'vue';
import UndoRestore from './UndoRestore.vue';
import { fetchSnapList, ago } from '../status.js';

const list = ref(null); const error = ref(''); const chosen = ref(null); const loaded = ref(false);
const folders = computed(() => ((list.value && list.value.policies) || []).filter((p) => p.is_subvolume && (p.snapshots || []).length).map((p) => ({ ...p, name: p.path.split('/').filter(Boolean).pop() })));
async function load() { try { list.value = await fetchSnapList(); error.value = ''; } catch (e) { error.value = `Could not read the undo points: ${e.message || e}`; } loaded.value = true; }
onMounted(load);
</script>
