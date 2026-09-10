import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import { runScheduled, transitionMessage } from '../scheduled-run.mjs';

function snapshot(incidents = []) {
  return {
    domains: [{
      name: 'example.com',
      incidents: incidents.map((incident) => ({
        id: incident.id,
        status: incident.status ?? 'failure',
        name: incident.name ?? 'HTTPS',
        message: incident.message ?? 'request failed',
      })),
    }],
  };
}

test('scheduled notifier is quiet while failure state is unchanged', () => {
  const result = transitionMessage(snapshot([{ id: 'same' }]), ['same']);
  assert.deepEqual(result, { currentIds: ['same'], message: null });
});

test('scheduled notifier reports new failures and later recovery', () => {
  const failed = transitionMessage(snapshot([{ id: 'new' }]), []);
  assert.deepEqual(failed.currentIds, ['new']);
  assert.match(failed.message, /1 failure/);
  assert.match(failed.message, /example\.com/);

  const recovered = transitionMessage(snapshot(), ['new']);
  assert.deepEqual(recovered.currentIds, []);
  assert.match(recovered.message, /recovered/i);
});

test('warnings do not create failure alerts', () => {
  const result = transitionMessage(snapshot([{ id: 'warning', status: 'warning' }]), []);
  assert.deepEqual(result, { currentIds: [], message: null });
});

test('a healthy scheduled run needs no delivery target', async (t) => {
  const data = await mkdtemp(join(tmpdir(), 'domain-health-scheduled-test-'));
  t.after(() => rm(data, { recursive: true, force: true }));
  const result = await runScheduled({
    paths: { data },
    config: { registered_domains: [] },
    runManager: { run: async () => snapshot() },
  });
  assert.deepEqual(result, { status: 'ok', pending: 0 });
});
