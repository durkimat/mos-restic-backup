import { defineConfig } from 'vitest/config';
import vue from '@vitejs/plugin-vue';
export default defineConfig({
  plugins: [vue()],
  define: { __PLUGIN_NAME_ID__: JSON.stringify('mos-restic-backup') },
  test: { environment: 'jsdom', include: ['tests/**/*.spec.js'], server: { deps: { inline: ['vuetify'] } }, css: false },
});
