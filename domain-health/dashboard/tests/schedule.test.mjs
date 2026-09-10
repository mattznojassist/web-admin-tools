import test from 'node:test';
import assert from 'node:assert/strict';

import { nextScheduledRun, SCHEDULE, snapshotIsStale } from '../lib/schedule.mjs';

test('shared schedule describes Monday, Wednesday, and Friday at 3 PM Eastern', () => {
  assert.deepEqual(SCHEDULE.weekdays, ['Mon', 'Wed', 'Fri']);
  assert.equal(SCHEDULE.hour, 15);
  assert.equal(SCHEDULE.minute, 0);
  assert.equal(SCHEDULE.timeZone, 'America/New_York');
});

test('next run respects Eastern daylight and standard time', () => {
  assert.equal(nextScheduledRun(new Date('2026-09-09T18:30:00Z')), '2026-09-09T19:00:00.000Z');
  assert.equal(nextScheduledRun(new Date('2026-12-02T19:30:00Z')), '2026-12-02T20:00:00.000Z');
});

test('freshness is independent from 90-day history retention', () => {
  const now = new Date('2026-09-09T20:00:00Z');
  assert.equal(snapshotIsStale('2026-09-06T20:00:00Z', now), false);
  assert.equal(snapshotIsStale('2026-09-05T19:59:59Z', now), true);
  assert.equal(snapshotIsStale('not-a-date', now), true);
});
