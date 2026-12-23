// What the page says when the NAS cannot be read: nothing may look like a fact that was never read.
import { describe, it, expect, vi, afterEach } from 'vitest';
import { mount, flushPromises } from '@vue/test-utils';
import { createVuetify } from 'vuetify';
import * as components from 'vuetify/components';
import * as directives from 'vuetify/directives';
import MediaPage from '../src/MediaPage.vue';
import RestoreHub from '../src/RestoreHub.vue';
import Snapshots from '../src/Snapshots.vue';
import { doAction, fetchStatus } from '../src/status.js';

const vuetify = createVuetify({ components, directives });
const open = async (c) => { const w = mount(c, { global: { plugins: [vuetify] } }); await flushPromises(); return w; };
const signedOut = () => { global.fetch = vi.fn(async () => ({ ok: false, status: 401, json: async () => ({}) })); };
global.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
afterEach(() => { vi.useRealTimers(); });

describe('when the status cannot be read', () => {
  it('says what to do instead of a bare status code', async () => {
    signedOut();
    await expect(fetchStatus()).rejects.toThrow('sign-in has expired');
    global.fetch = vi.fn(async () => { throw new TypeError('Failed to fetch'); });
    await expect(fetchStatus()).rejects.toThrow('cannot be reached');
  });
  it('the Media page does not offer to switch itself on', async () => {
    signedOut();
    const w = await open(MediaPage);
    expect(w.find('[data-test="media-enable"]').exists()).toBe(false);
    expect(w.text()).toContain('sign-in has expired');
    w.unmount();
  });
  it('the Restore page makes no claim about what is proven', async () => {
    signedOut();
    const w = await open(RestoreHub);
    expect(w.get('[data-test="hub-error"]').text()).toContain('sign-in has expired');
    expect(w.text()).not.toContain('Not fully proven');
    expect(w.text()).not.toContain('Nothing restored yet');
    w.unmount();
  });
  it('the Undo points page does not say every folder is covered', async () => {
    signedOut();
    const w = await open(Snapshots);
    expect(w.text()).toContain('sign-in has expired');
    expect(w.text()).not.toContain('already has undo points');
    w.unmount();
  });
});

describe('waiting for a long action', () => {
  const run = (statusAnswer) => {
    global.fetch = vi.fn(async (url) => (url.endsWith('/plugins/query') ? statusAnswer() : { ok: true, json: async () => ({ status: 'started' }) }));
    return doAction({}, { type: 'restore' }, 'Restore', 3600000);
  };
  it('carries on past a missed progress check', async () => {
    vi.useFakeTimers();
    let n = 0;
    const p = run(async () => {
      n += 1;
      if (n < 4) throw new TypeError('Failed to fetch');
      return { ok: true, json: async () => ({ success: true, output: { actions: { restore: { state: 'ok', message: 'done', finished: new Date().toISOString() } } } }) };
    });
    await vi.advanceTimersByTimeAsync(20000);
    expect(await p).toMatchObject({ state: 'ok', message: 'done' });
  });
  it('says the result is unknown, not that it failed to run, when contact stays lost', async () => {
    vi.useFakeTimers();
    const p = run(async () => { throw new TypeError('Failed to fetch'); });
    await vi.advanceTimersByTimeAsync(200000);
    expect((await p).message).toContain('may still be running');
  });
});

describe('a restore and a closed page', () => {
  const answer = (status) => { global.fetch = vi.fn(async (url, opts) => ({ ok: true, json: async () => ({ success: true, output: JSON.parse(opts.body).args[0] === '--status' ? status : { destinations: [] } }) })); };
  it('says how the last one ended', async () => {
    answer({ now: new Date().toISOString(), actions: { restore: { state: 'failed', message: 'restic could not finish the restore', finished: new Date().toISOString() } } });
    const w = await open(RestoreHub);
    expect(w.get('[data-test="latest-restore"]').text()).toContain('Restore failed');
    w.unmount();
  });
  it('says one is running only while its job is listed', async () => {
    const actions = { restore: { state: 'running', message: 'restoring...', finished: new Date().toISOString() } };
    answer({ actions, jobs: { restore: { name: 'Restore' } } });
    let w = await open(RestoreHub);
    expect(w.get('[data-test="latest-restore"]').text()).toContain('A restore is running');
    w.unmount();
    answer({ actions });
    w = await open(RestoreHub);
    expect(w.find('[data-test="latest-restore"]').exists()).toBe(false);
    w.unmount();
  });
});
