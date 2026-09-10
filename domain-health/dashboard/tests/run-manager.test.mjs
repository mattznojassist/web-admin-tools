import test from 'node:test';
import assert from 'node:assert/strict';
import { chmod, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import { defaultExecuteMonitor, MonitorRunError, RunConflictError, RunManager } from '../lib/run-manager.mjs';
import { readFixture } from './helpers.mjs';

test('run manager rejects a concurrent monitor run and clears state in finally', async (t) => {
  const dataDir = await mkdtemp(join(tmpdir(), 'domain-health-dashboard-test-'));
  t.after(() => rm(dataDir, { recursive: true, force: true }));
  const [config, raw] = await Promise.all([
    readFixture('dashboard-config.json'),
    readFixture('monitor-output.json'),
  ]);
  let release;
  const gate = new Promise((resolve) => { release = resolve; });
  const manager = new RunManager({
    monitorPath: '/test-only/monitor',
    dataDir,
    config,
    now: () => new Date('2026-09-09T04:55:00Z'),
    executeMonitor: async () => {
      await gate;
      return raw;
    },
  });

  const firstRun = manager.run('all');
  await new Promise((resolve) => setImmediate(resolve));
  assert.deepEqual(manager.getState(), {
    active: true,
    startedAt: '2026-09-09T04:55:00.000Z',
    scope: 'all',
  });

  await assert.rejects(manager.run('mattz.cc'), RunConflictError);
  release();
  const snapshot = await firstRun;

  assert.equal(Date.parse(snapshot.checkedAt), Date.parse(raw.checked_at));
  assert.deepEqual(manager.getState(), {
    active: false,
    startedAt: null,
    scope: null,
  });
});

test('run manager rejects unconfigured and traversal scopes before execution', async (t) => {
  const dataDir = await mkdtemp(join(tmpdir(), 'domain-health-dashboard-test-'));
  t.after(() => rm(dataDir, { recursive: true, force: true }));
  const config = await readFixture('dashboard-config.json');
  let executions = 0;
  const manager = new RunManager({
    monitorPath: '/test-only/monitor',
    dataDir,
    config,
    executeMonitor: async () => {
      executions += 1;
      throw new Error('should not execute');
    },
  });

  await assert.rejects(manager.run('../mattz.cc'));
  await assert.rejects(manager.run('example.net'));
  assert.equal(executions, 0);
});

test('default monitor execution enforces its overall deadline', async (t) => {
  const dataDir = await mkdtemp(join(tmpdir(), 'domain-health-timeout-test-'));
  t.after(() => rm(dataDir, { recursive: true, force: true }));
  const monitor = join(dataDir, 'slow-monitor.sh');
  await writeFile(monitor, '#!/bin/sh\nsleep 5\nprintf \'{"results":[]}\\n\'\n', 'utf8');
  await chmod(monitor, 0o700);

  const startedAt = Date.now();
  await assert.rejects(
    defaultExecuteMonitor(monitor, { timeoutMs: 50, killGraceMs: 50 }),
    (error) => error instanceof MonitorRunError && /timed out/i.test(error.message),
  );
  assert.ok(Date.now() - startedAt < 1_000);
});
