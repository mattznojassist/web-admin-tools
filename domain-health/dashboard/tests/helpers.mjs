import { readFile } from 'node:fs/promises';

const fixtureUrl = (name) => new URL(`../fixtures/${name}`, import.meta.url);

export async function readFixture(name) {
  return JSON.parse(await readFile(fixtureUrl(name), 'utf8'));
}

export function clone(value) {
  return structuredClone(value);
}

export const idleRun = Object.freeze({
  active: false,
  startedAt: null,
  scope: null,
});
