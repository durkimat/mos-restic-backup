<template>
  <v-dialog :model-value="modelValue" max-width="560" @update:model-value="$emit('update:modelValue', $event)">
    <v-card>
      <v-card-title class="text-wrap">{{ title }}</v-card-title>
      <v-card-text>
        <div class="text-body-2 mb-2">Current folder: <code>{{ path }}</code></div>
        <v-alert v-if="error" type="warning" variant="tonal" density="compact" class="mb-2">{{ error }}</v-alert>
        <v-list density="compact" max-height="260" style="overflow-y: auto" border>
          <v-list-item v-if="parent" prepend-icon="mdi-arrow-up" title=".. (go up)" @click="go(parent)" />
          <v-list-item v-for="d in dirs" :key="d" prepend-icon="mdi-folder-outline" :title="d" @click="go(join(path, d))" />
          <v-list-item v-if="!dirs.length && !loading" title="No sub-folders here" />
        </v-list>
        <v-text-field v-model="sub" class="mt-3" density="compact" label="Optional: a new sub-folder name to use inside this folder" hint="It is created for you the first time the backup runs." persistent-hint />
        <div class="text-body-2 mt-2">Will use: <code>{{ chosen }}</code></div>
      </v-card-text>
      <v-card-actions>
        <v-spacer />
        <v-btn variant="text" @click="$emit('update:modelValue', false)">Cancel</v-btn>
        <v-btn color="primary" :disabled="!!error" @click="pick">Use this folder</v-btn>
      </v-card-actions>
    </v-card>
  </v-dialog>
</template>

<script setup>
import { ref, computed, watch } from 'vue';
import { listFolder } from '../status.js';

const props = defineProps({ modelValue: Boolean, start: { type: String, default: '/mnt' }, title: { type: String, default: 'Choose a folder' } });
const emit = defineEmits(['update:modelValue', 'select']);
const path = ref('/mnt'); const parent = ref(null); const dirs = ref([]); const loading = ref(false); const error = ref(''); const sub = ref('');
const join = (a, b) => (a === '/' ? `/${b}` : `${a}/${b}`);
const chosen = computed(() => (sub.value.trim() ? join(path.value, sub.value.trim().replace(/^\/+|\/+$/g, '')) : path.value));

async function go(p) {
  loading.value = true; error.value = '';
  try {
    const r = await listFolder(p);
    if (r.error) { error.value = r.error; } else { path.value = r.path; parent.value = r.parent; dirs.value = r.dirs || []; }
  } catch (e) { error.value = `Cannot open ${p}: ${e.message || e}`; }
  loading.value = false;
}
function pick() { emit('select', chosen.value); emit('update:modelValue', false); }
watch(() => props.modelValue, (v) => { if (v) { sub.value = ''; go(props.start && props.start.startsWith('/') ? props.start : '/mnt'); } });
</script>
