#!/usr/bin/env node
import { spawn } from "node:child_process";
import { readFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

import { atomicWrite } from "./lib/history.mjs";
import { RunConflictError, RunManager } from "./lib/run-manager.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const DEFAULT_PATHS = Object.freeze({
  config: resolve(HERE, "..", "targets-all.json"),
  monitor: resolve(HERE, "..", "run-registered-domain-health.sh"),
  data: resolve(HERE, "data")
});

function failureIncidents(snapshot) {
  return snapshot.domains.flatMap((domain) => domain.incidents
    .filter((incident) => incident.status === "failure")
    .map((incident) => ({ ...incident, domain: domain.name })));
}

export function transitionMessage(snapshot, previousFailureIds = []) {
  const failures = failureIncidents(snapshot);
  const currentIds = failures.map(({ id }) => id).sort();
  const previousIds = [...previousFailureIds].sort();
  if (JSON.stringify(currentIds) === JSON.stringify(previousIds)) return { currentIds, message: null };
  if (!currentIds.length && previousIds.length) {
    return { currentIds, message: "✅ Domain health recovered: the latest scheduled check has no failures." };
  }
  const lines = failures.slice(0, 8).map(({ domain, name, message }) => `• ${domain} — ${name}: ${message}`);
  if (failures.length > lines.length) lines.push(`• ${failures.length - lines.length} additional failure(s)`);
  return {
    currentIds,
    message: [`🚨 Domain health: ${failures.length} failure(s) detected.`, ...lines].join("\n")
  };
}

async function readState(file) {
  try {
    const parsed = JSON.parse(await readFile(file, "utf8"));
    return {
      activeFailureIds: Array.isArray(parsed.activeFailureIds) ? parsed.activeFailureIds : [],
      pendingMessages: Array.isArray(parsed.pendingMessages) ? parsed.pendingMessages.filter((value) => typeof value === "string") : []
    };
  } catch (error) {
    if (error.code === "ENOENT" || error instanceof SyntaxError) return { activeFailureIds: [], pendingMessages: [] };
    throw error;
  }
}

async function writeState(file, state) {
  await atomicWrite(file, `${JSON.stringify(state, null, 2)}\n`);
}

function deliver(message, target) {
  return new Promise((resolveDelivery, rejectDelivery) => {
    const executable = process.env.OPENCLAW_BIN || "/opt/homebrew/bin/openclaw";
    const child = spawn(executable, [
      "message", "send", "--channel", "telegram", "--target", target,
      "--message", message, "--json"
    ], { stdio: ["ignore", "ignore", "ignore"] });
    child.once("error", rejectDelivery);
    child.once("close", (code) => code === 0 ? resolveDelivery() : rejectDelivery(new Error("alert delivery failed")));
  });
}

export async function runScheduled(options = {}) {
  const paths = { ...DEFAULT_PATHS, ...(options.paths ?? {}) };
  const config = options.config ?? JSON.parse(await readFile(paths.config, "utf8"));
  const stateFile = join(paths.data, "alert-state.json");
  const state = await readState(stateFile);
  const manager = options.runManager ?? new RunManager({ monitorPath: paths.monitor, dataDir: paths.data, config });

  try {
    const snapshot = await manager.run("all");
    const transition = transitionMessage(snapshot, state.activeFailureIds);
    state.activeFailureIds = transition.currentIds;
    if (transition.message && !state.pendingMessages.includes(transition.message)) state.pendingMessages.push(transition.message);
  } catch (error) {
    if (error instanceof RunConflictError) return { status: "skipped", reason: "run-active" };
    const message = "🚨 Domain health monitor could not complete its scheduled check.";
    if (!state.pendingMessages.includes(message)) state.pendingMessages.push(message);
  }

  state.pendingMessages = state.pendingMessages.slice(-20);
  await writeState(stateFile, state);
  if (!state.pendingMessages.length) return { status: "ok", pending: 0 };
  const target = options.target ?? process.env.DOMAIN_HEALTH_NOTIFY_TARGET;
  if (!target) return { status: "pending", pending: state.pendingMessages.length };

  const send = options.deliver ?? deliver;
  while (state.pendingMessages.length) {
    await send(state.pendingMessages[0], target);
    state.pendingMessages.shift();
    await writeState(stateFile, state);
  }
  return { status: "ok", pending: 0 };
}

const isEntrypoint = process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (isEntrypoint) {
  runScheduled().then((result) => {
    process.stdout.write(`${JSON.stringify(result)}\n`);
    if (result.status === "pending") process.exitCode = 2;
  }).catch(() => {
    process.stderr.write("Scheduled domain health run failed\n");
    process.exitCode = 1;
  });
}
