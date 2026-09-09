import test from 'node:test';
import assert from 'node:assert/strict';

import {
  isConfiguredDomain,
  validateAcknowledgement,
  validateDomain,
  validateIncidentId,
} from '../lib/validation.mjs';
import { readFixture } from './helpers.mjs';

test('domain validation accepts configured names and rejects unknown names', async () => {
  const config = await readFixture('dashboard-config.json');

  assert.equal(isConfiguredDomain('mattz.cc', config), true);
  assert.equal(isConfiguredDomain('example.net', config), false);
  assert.equal(validateDomain('mattz.cc', config), 'mattz.cc');
  assert.throws(() => validateDomain('example.net', config));
});

test('domain validation rejects path traversal and route-confusion input', async () => {
  const config = await readFixture('dashboard-config.json');
  const hostile = [
    '../mattz.cc',
    'mattz.cc/../../secret',
    '%2e%2e%2fsecret',
    'mattz.cc?next=/admin',
    'mattz.cc#fragment',
    'mattz.cc\nother.example',
    'mattz.cc\\..\\secret',
  ];

  for (const candidate of hostile) {
    assert.equal(isConfiguredDomain(candidate, config), false, candidate);
    assert.throws(() => validateDomain(candidate, config), undefined, candidate);
  }
});

test('acknowledgement validation trims a useful note', () => {
  const result = validateAcknowledgement({ note: '  Expected staging behavior.  ' });
  assert.deepEqual(result, { note: 'Expected staging behavior.' });
});

test('acknowledgement validation rejects malformed, blank, and oversized notes', () => {
  const invalid = [
    null,
    {},
    { note: '' },
    { note: '   ' },
    { note: 42 },
    { note: 'x'.repeat(501) },
    { note: 'line one\u0000line two' },
  ];

  for (const body of invalid) {
    assert.throws(() => validateAcknowledgement(body));
  }
});

test('incident ID validation allows stable IDs and blocks traversal', () => {
  assert.equal(validateIncidentId('4f70c8eafe12abcd'), '4f70c8eafe12abcd');
  for (const candidate of ['../incident', '%2e%2e%2fincident', 'incident/child', '', 'a'.repeat(129)]) {
    assert.throws(() => validateIncidentId(candidate), undefined, candidate);
  }
});
