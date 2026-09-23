import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import { BASE_PATH, createApp } from '../server.mjs';
import { RunConflictError } from '../lib/run-manager.mjs';
import { readFixture } from './helpers.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const fixturePublic = join(here, '..', 'fixtures', 'public');

async function serveForTest(t, options = {}) {
  const dataDir = await mkdtemp(join(tmpdir(), 'domain-health-dashboard-api-test-'));
  const config = options.config ?? await readFixture('dashboard-config.json');
  const runManager = options.runManager ?? {
    getState: () => ({ active: false, startedAt: null, scope: null }),
    run: async () => { throw new Error('run not expected'); },
  };
  const handler = await createApp({
    config,
    runManager,
    now: () => new Date('2026-09-09T12:00:00Z'),
    paths: { data: dataDir, public: fixturePublic },
  });
  const server = createServer((request, response) => handler(request, response));
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  t.after(async () => {
    await new Promise((resolve) => server.close(resolve));
    await rm(dataDir, { recursive: true, force: true });
  });
  const { port } = server.address();
  return `http://127.0.0.1:${port}`;
}

test('portfolio API returns all configured domains alphabetically with private headers', async (t) => {
  const origin = await serveForTest(t);
  const response = await fetch(`${origin}${BASE_PATH}/api/portfolio`);
  const body = await response.json();

  assert.equal(response.status, 200);
  assert.deepEqual(body.domains.map(({ name }) => name), [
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
  ]);
  assert.match(response.headers.get('cache-control'), /private.*no-store/);
  assert.match(response.headers.get('x-robots-tag'), /noindex/);
  assert.equal(response.headers.get('x-frame-options'), 'DENY');
  assert.match(response.headers.get('content-security-policy'), /default-src 'self'/);
});

test('root dashboard and health endpoints are available without exposing internals', async (t) => {
  const origin = await serveForTest(t);
  const [root, live, ready] = await Promise.all([
    fetch(`${origin}/`),
    fetch(`${origin}/healthz`),
    fetch(`${origin}/readyz`),
  ]);

  assert.equal(root.status, 200);
  assert.match(await root.text(), /<title>Fixture<\/title>/);
  assert.deepEqual(await live.json(), { status: 'ok' });
  assert.deepEqual(await ready.json(), { status: 'ready' });
});

test('HEAD follows root GET routing without a response body', async (t) => {
  const origin = await serveForTest(t);
  const response = await fetch(`${origin}/`, { method: 'HEAD' });
  assert.equal(response.status, 200);
  assert.equal(await response.text(), '');
  assert.match(response.headers.get('content-security-policy'), /default-src 'self'/);
});

test('API maps a concurrent run to HTTP 409 without leaking internals', async (t) => {
  const runManager = {
    getState: () => ({ active: true, startedAt: '2026-09-09T12:00:00Z', scope: 'all' }),
    run: async () => { throw new RunConflictError(); },
  };
  const origin = await serveForTest(t, { runManager });
  const response = await fetch(`${origin}${BASE_PATH}/api/run`, { method: 'POST' });
  const body = await response.json();

  assert.equal(response.status, 409);
  assert.deepEqual(body, {
    error: {
      code: 'RUN_ACTIVE',
      message: 'A domain health check is already running',
    },
  });
});

test('domain routes reject unknown, encoded traversal, and route-confusion values', async (t) => {
  const origin = await serveForTest(t);
  const paths = [
    `${BASE_PATH}/api/domains/example.net`,
    `${BASE_PATH}/api/domains/..%2Fmattz.cc`,
    `${BASE_PATH}/api/domains/mattz.cc%3Fnext%3D%2Fadmin`,
    `${BASE_PATH}/domain/..%2Fmattz.cc`,
  ];

  for (const path of paths) {
    const response = await fetch(`${origin}${path}`);
    assert.equal(response.status, 404, path);
  }
});

test('static-file traversal cannot escape the public directory', async (t) => {
  const origin = await serveForTest(t);
  const response = await fetch(`${origin}${BASE_PATH}/..%2Fserver.mjs`);
  const body = await response.text();

  assert.equal(response.status, 404);
  assert.doesNotMatch(body, /createApp|RunManager|DEFAULT_PATHS/);
});

test('unexpected failures return a generic sanitized 500 response', async (t) => {
  const runManager = {
    getState: () => ({ active: false, startedAt: null, scope: null }),
    run: async () => { throw new Error('private implementation detail'); },
  };
  const origin = await serveForTest(t, { runManager });
  const response = await fetch(`${origin}${BASE_PATH}/api/run`, { method: 'POST' });
  const body = await response.json();

  assert.equal(response.status, 500);
  assert.equal(body.error.code, 'INTERNAL_ERROR');
  assert.equal(body.error.message, 'The request could not be completed');
  assert.doesNotMatch(JSON.stringify(body), /private implementation detail/);
});
