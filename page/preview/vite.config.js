import { defineConfig } from 'vite';
import vue from '@vitejs/plugin-vue';
export default defineConfig({ root: __dirname, plugins: [vue()], define: { __PLUGIN_NAME_ID__: JSON.stringify('mos-restic-backup'), __PLUGIN_VERSION__: JSON.stringify('dev'), __PLUGIN_NAME__: JSON.stringify('Restic Backup') }, server: { host: '0.0.0.0', port: 5199, fs: { allow: ['..'] } } });
