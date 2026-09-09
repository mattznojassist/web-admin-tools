import { mkdir, open, readFile, rename, unlink } from "node:fs/promises";
import { dirname } from "node:path";
import { randomUUID } from "node:crypto";

const NINETY_DAYS_MS = 90 * 24 * 60 * 60 * 1000;
const acknowledgementQueues = new Map();

async function ensureParent(file) {
  await mkdir(dirname(file), { recursive: true, mode: 0o700 });
}

async function atomicWrite(file, contents) {
  await ensureParent(file);
  const temp = `${file}.${process.pid}.${randomUUID()}.tmp`;
  let handle;
  try {
    handle = await open(temp, "wx", 0o600);
    await handle.writeFile(contents, "utf8");
    await handle.sync();
    await handle.close();
    handle = undefined;
    await rename(temp, file);
  } finally {
    await handle?.close().catch(() => {});
    await unlink(temp).catch(() => {});
  }
}

export function pruneSnapshots(snapshots, now = new Date()) {
  const cutoff = now.getTime() - NINETY_DAYS_MS;
  return snapshots
    .filter((snapshot) => {
      const timestamp = Date.parse(snapshot?.checkedAt);
      return Number.isFinite(timestamp) && timestamp >= cutoff && timestamp <= now.getTime() + 60_000;
    })
    .sort((a, b) => Date.parse(b.checkedAt) - Date.parse(a.checkedAt));
}

export async function readHistory(file) {
  let text;
  try {
    text = await readFile(file, "utf8");
  } catch (error) {
    if (error.code === "ENOENT") return [];
    throw error;
  }
  const snapshots = [];
  for (const line of text.split("\n")) {
    if (!line.trim()) continue;
    try {
      const parsed = JSON.parse(line);
      if (parsed && typeof parsed === "object") snapshots.push(parsed);
    } catch {
      // A partial or corrupt line is ignored; subsequent valid history remains usable.
    }
  }
  return snapshots;
}

export async function writeHistory(file, snapshots) {
  const payload = snapshots.map((snapshot) => JSON.stringify(snapshot)).join("\n");
  await atomicWrite(file, payload ? `${payload}\n` : "");
}

export async function appendHistory(file, snapshot, now = new Date()) {
  const current = await readHistory(file);
  const pruned = pruneSnapshots([...current, snapshot], now);
  await writeHistory(file, pruned);
  return pruned;
}

export async function readAcknowledgements(file) {
  try {
    const parsed = JSON.parse(await readFile(file, "utf8"));
    return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {};
  } catch (error) {
    if (error.code === "ENOENT" || error instanceof SyntaxError) return {};
    throw error;
  }
}

export async function writeAcknowledgements(file, acknowledgements) {
  await atomicWrite(file, `${JSON.stringify(acknowledgements, null, 2)}\n`);
}

export async function updateAcknowledgement(file, incidentId, acknowledgement) {
  const previous = acknowledgementQueues.get(file) ?? Promise.resolve();
  const operation = previous.catch(() => {}).then(async () => {
    const acknowledgements = await readAcknowledgements(file);
    acknowledgements[incidentId] = acknowledgement;
    await writeAcknowledgements(file, acknowledgements);
    return acknowledgement;
  });
  acknowledgementQueues.set(file, operation);
  try { return await operation; } finally {
    if (acknowledgementQueues.get(file) === operation) acknowledgementQueues.delete(file);
  }
}

export { atomicWrite, NINETY_DAYS_MS };
