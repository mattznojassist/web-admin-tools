import test from 'node:test';
import assert from 'node:assert/strict';

import {
  STATUS_PRECEDENCE,
  buildEmptyPortfolio,
  domainDetailFromSnapshots,
  portfolioFromSnapshots,
  sanitizeText,
  stableIncidentId,
  transformMonitorResult,
  worstStatus,
} from '../lib/transform.mjs';
import { clone, idleRun, readFixture } from './helpers.mjs';

const expectedDomains = [
  'hashbot.ai',
  'iah2027.com',
  'mattz.cc',
  'mattznoj.ai',
  'mattznoj.com',
  'mattznoj.me',
  'mattznojassist.com',
  'notoe.ai',
  'notoe.org',
  'o2h3.cc',
  'o2h3.org',
  'on-on.ai',
  'znoj.net',
];

test('status vocabulary has the documented worst-state precedence', () => {
  assert.ok(STATUS_PRECEDENCE.failure > STATUS_PRECEDENCE.warning);
  assert.ok(STATUS_PRECEDENCE.warning > STATUS_PRECEDENCE['no-data']);
  assert.ok(STATUS_PRECEDENCE['no-data'] > STATUS_PRECEDENCE.healthy);
  assert.equal(worstStatus(['healthy', 'no-data']), 'no-data');
  assert.equal(worstStatus(['healthy', 'warning', 'no-data']), 'warning');
  assert.equal(worstStatus(['warning', 'failure']), 'failure');
});

test('transform includes all 13 configured domains in stable alphabetical order', async () => {
  const [raw, config] = await Promise.all([
    readFixture('monitor-output.json'),
    readFixture('dashboard-config.json'),
  ]);
  const snapshot = transformMonitorResult(raw, config);

  assert.deepEqual(snapshot.domains.map(({ name }) => name), expectedDomains);
  assert.equal(Date.parse(snapshot.checkedAt), Date.parse(raw.checked_at));
  assert.equal(snapshot.overallStatus, 'warning');
  assert.deepEqual(snapshot.counts, {
    healthy: 12,
    warning: 1,
    failure: 0,
    noData: 0,
  });
});

test('results are grouped into the five documented categories', async () => {
  const [raw, config] = await Promise.all([
    readFixture('monitor-output.json'),
    readFixture('dashboard-config.json'),
  ]);
  const { domains } = transformMonitorResult(raw, config);
  const mattz = domains.find(({ name }) => name === 'mattz.cc');
  const onOn = domains.find(({ name }) => name === 'on-on.ai');

  assert.deepEqual(Object.keys(mattz.categories), [
    'registration',
    'dns',
    'https',
    'tls',
    'cloudflare',
  ]);
  assert.deepEqual(
    Object.fromEntries(Object.entries(mattz.categories).map(([key, value]) => [key, value.status])),
    {
      registration: 'healthy',
      dns: 'healthy',
      https: 'healthy',
      tls: 'healthy',
      cloudflare: 'healthy',
    },
  );
  assert.equal(onOn.categories.https.status, 'warning');
  assert.equal(onOn.categories.tls.status, 'healthy');
});

test('non-applicable no-data categories do not worsen a checked healthy domain', async () => {
  const [raw, config] = await Promise.all([
    readFixture('monitor-output.json'),
    readFixture('dashboard-config.json'),
  ]);
  const snapshot = transformMonitorResult(raw, config);
  const registrationOnly = snapshot.domains.find(({ name }) => name === 'iah2027.com');

  assert.equal(registrationOnly.status, 'healthy');
  assert.equal(registrationOnly.categories.registration.status, 'healthy');
  assert.equal(registrationOnly.categories.dns.status, 'no-data');
  assert.equal(registrationOnly.categories.https.status, 'no-data');
  assert.equal(registrationOnly.categories.tls.status, 'no-data');
  assert.equal(registrationOnly.categories.cloudflare.status, 'no-data');
});

test('a required failure overrides warnings and healthy checks', async () => {
  const [raw, config] = await Promise.all([
    readFixture('monitor-output.json'),
    readFixture('dashboard-config.json'),
  ]);
  raw.results.push({
    level: 'FAIL',
    name: 'Hashbot',
    message: 'HTTPS returned 503; expected 200',
  });
  const snapshot = transformMonitorResult(raw, config);
  const hashbot = snapshot.domains.find(({ name }) => name === 'hashbot.ai');

  assert.equal(hashbot.status, 'failure');
  assert.equal(hashbot.categories.https.status, 'failure');
  assert.equal(snapshot.overallStatus, 'failure');
});

test('portfolio responses contain only the card-level contract', async () => {
  const [raw, config] = await Promise.all([
    readFixture('monitor-output.json'),
    readFixture('dashboard-config.json'),
  ]);
  const snapshot = transformMonitorResult(raw, config);
  const portfolio = portfolioFromSnapshots([snapshot], config, idleRun);

  assert.deepEqual(portfolio.domains.map(({ name }) => name), expectedDomains);
  assert.equal(Date.parse(portfolio.lastRunAt), Date.parse(raw.checked_at));
  assert.equal(portfolio.run.active, false);
  for (const domain of portfolio.domains) {
    assert.equal('endpoints' in domain, false);
    assert.equal('incidents' in domain, false);
  }
});

test('a stale snapshot is retained but presented as no recent data', async () => {
  const [raw, config] = await Promise.all([
    readFixture('monitor-output.json'),
    readFixture('dashboard-config.json'),
  ]);
  const snapshot = transformMonitorResult(raw, config);
  const portfolio = portfolioFromSnapshots([snapshot], config, idleRun, { stale: true });

  assert.equal(portfolio.stale, true);
  assert.equal(portfolio.lastRunAt, snapshot.checkedAt);
  assert.equal(portfolio.overallStatus, 'no-data');
  assert.equal(portfolio.counts.noData, expectedDomains.length);
  assert.ok(portfolio.domains.every(({ status }) => status === 'no-data'));
});

test('an empty portfolio reports no recent data for every domain', async () => {
  const config = await readFixture('dashboard-config.json');
  const portfolio = buildEmptyPortfolio(config, { run: idleRun });

  assert.deepEqual(portfolio.domains.map(({ name }) => name), expectedDomains);
  assert.equal(portfolio.overallStatus, 'no-data');
  assert.deepEqual(portfolio.counts, {
    healthy: 0,
    warning: 0,
    failure: 0,
    noData: 13,
  });
});

test('domain details expose warning/failure incidents only', async () => {
  const [raw, config] = await Promise.all([
    readFixture('monitor-output.json'),
    readFixture('dashboard-config.json'),
  ]);
  const snapshot = transformMonitorResult(raw, config);
  const detail = domainDetailFromSnapshots(
    'on-on.ai',
    [snapshot],
    config,
    {},
    idleRun,
  );

  assert.ok(detail.incidents.length > 0);
  assert.ok(detail.incidents.every(({ status }) => ['warning', 'failure'].includes(status)));
  assert.ok(detail.incidents.some(({ message }) => message.includes('known issue unchanged')));
  assert.ok(!detail.incidents.some(({ message }) => message.includes('expected status 200')));
});

test('acknowledgements attach to incidents without changing warning severity', async () => {
  const [raw, config] = await Promise.all([
    readFixture('monitor-output.json'),
    readFixture('dashboard-config.json'),
  ]);
  const snapshot = transformMonitorResult(raw, config);
  const sourceIncident = snapshot.domains
    .find(({ name }) => name === 'on-on.ai')
    .incidents[0];
  const acknowledgement = {
    note: 'Expected staging behavior',
    updatedAt: '2026-09-09T05:02:00Z',
  };
  const detail = domainDetailFromSnapshots(
    'on-on.ai',
    [snapshot],
    config,
    { [sourceIncident.id]: acknowledgement },
    idleRun,
  );

  const incident = detail.incidents.find(({ id }) => id === sourceIncident.id);
  assert.equal(detail.domain.status, 'warning');
  assert.equal(incident.status, 'warning');
  assert.deepEqual(incident.acknowledgement, acknowledgement);
});

test('incident IDs are stable across run timestamps', () => {
  const first = stableIncidentId({
    domain: 'on-on.ai',
    status: 'warning',
    name: 'Hashbot Next staging',
    message: 'known issue unchanged: HTTP remains available with status 200',
    checkedAt: '2026-09-09T04:55:00Z',
  });
  const later = stableIncidentId({
    domain: 'on-on.ai',
    status: 'warning',
    name: 'Hashbot Next staging',
    message: 'known issue unchanged: HTTP remains available with status 200',
    checkedAt: '2026-09-12T19:00:00Z',
  });

  assert.equal(first, later);
  assert.match(first, /^[a-z0-9][a-z0-9-]{7,127}$/);
});

test('browser-visible text redacts credential, internal-path, and raw-address values', async () => {
  const credentialMarker = 'test-only-placeholder';
  const pathMarker = ['', 'Users', 'example', '.openclaw', 'credentials', 'cloudflare.md'].join('/');
  const addressMarker = [203, 0, 113, 9].join('.');
  const input = [
    `Authorization: ${'Bear' + 'er'} ${credentialMarker}`,
    `source ${pathMarker}`,
    `raw DNS address ${addressMarker}`,
  ].join('; ');
  const sanitized = sanitizeText(input);

  assert.ok(!sanitized.includes(credentialMarker));
  assert.ok(!sanitized.includes(pathMarker));
  assert.ok(!sanitized.includes(addressMarker));

  const [raw, config] = await Promise.all([
    readFixture('monitor-output.json'),
    readFixture('dashboard-config.json'),
  ]);
  const tainted = clone(raw);
  tainted.results.push({ level: 'FAIL', name: 'Hashbot', message: input });
  const browserJson = JSON.stringify(transformMonitorResult(tainted, config));

  assert.ok(!browserJson.includes(credentialMarker));
  assert.ok(!browserJson.includes(pathMarker));
  assert.ok(!browserJson.includes(addressMarker));
  assert.doesNotMatch(browserJson, /credentials\/cloudflare/i);
});
