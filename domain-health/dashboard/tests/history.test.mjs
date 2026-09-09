import test from 'node:test';
import assert from 'node:assert/strict';

import { pruneSnapshots } from '../lib/history.mjs';

const snapshot = (checkedAt, status = 'healthy') => ({
  checkedAt,
  overallStatus: status,
  counts: { healthy: 1, warning: 0, failure: 0, noData: 0 },
  domains: [],
});

test('history pruning retains at most 90 days and sorts newest first', () => {
  const now = new Date('2026-09-09T12:00:00Z');
  const snapshots = [
    snapshot('2026-09-08T12:00:00Z'),
    snapshot('2026-06-10T11:59:59Z'),
    snapshot('2026-09-09T11:59:00Z', 'warning'),
    snapshot('2026-06-11T12:00:00Z'),
    snapshot('2026-07-01T12:00:00Z'),
  ];

  const actual = pruneSnapshots(snapshots, now);

  assert.deepEqual(actual.map(({ checkedAt }) => checkedAt), [
    '2026-09-09T11:59:00Z',
    '2026-09-08T12:00:00Z',
    '2026-07-01T12:00:00Z',
    '2026-06-11T12:00:00Z',
  ]);
});

test('history pruning does not mutate caller-owned input', () => {
  const now = new Date('2026-09-09T12:00:00Z');
  const snapshots = [
    snapshot('2026-08-01T12:00:00Z'),
    snapshot('2026-09-01T12:00:00Z'),
  ];
  const before = structuredClone(snapshots);

  pruneSnapshots(snapshots, now);

  assert.deepEqual(snapshots, before);
});

test('invalid or implausibly future timestamps cannot pollute retained history', () => {
  const now = new Date('2026-09-09T12:00:00Z');
  const actual = pruneSnapshots([
    snapshot('not-a-date'),
    snapshot('2026-09-09T12:01:01Z'),
    snapshot('2026-09-09T12:00:00Z'),
  ], now);

  assert.deepEqual(actual.map(({ checkedAt }) => checkedAt), ['2026-09-09T12:00:00Z']);
});
