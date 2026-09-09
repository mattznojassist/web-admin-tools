#!/usr/bin/env node
import { createServer } from "node:http";
import { readFile, stat } from "node:fs/promises";
import { dirname, extname, join, relative, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { readAcknowledgements, readHistory, pruneSnapshots, updateAcknowledgement } from "./lib/history.mjs";
import { domainDetailFromSnapshots, portfolioFromSnapshots } from "./lib/transform.mjs";
import { RunConflictError, RunManager } from "./lib/run-manager.mjs";
import { nextScheduledRun } from "./lib/schedule.mjs";
import { validateAcknowledgement, validateDomain, validateIncidentId } from "./lib/validation.mjs";

export const HOST = "127.0.0.1";
export const DEFAULT_PORT = 4173;
export const BASE_PATH = "/p/domains";
const HERE = dirname(fileURLToPath(import.meta.url));
export const DEFAULT_PATHS = Object.freeze({
  config: resolve(HERE, "..", "targets-all.json"),
  monitor: resolve(HERE, "..", "run-registered-domain-health.sh"),
  public: resolve(HERE, "public"),
  data: resolve(HERE, "data")
});

const SECURITY_HEADERS = Object.freeze({
  "Cache-Control": "private, no-store, max-age=0",
  "Content-Security-Policy": "default-src 'self'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'; object-src 'none'; img-src 'self' data:; style-src 'self'; script-src 'self'; connect-src 'self'",
  "Permissions-Policy": "camera=(), microphone=(), geolocation=(), payment=(), usb=()",
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
  "X-Frame-Options": "DENY",
  "X-Robots-Tag": "noindex, nofollow, noarchive"
});

const MIME_TYPES = Object.freeze({
  ".css": "text/css; charset=utf-8",
  ".html": "text/html; charset=utf-8",
  ".ico": "image/x-icon",
  ".js": "text/javascript; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".png": "image/png",
  ".svg": "image/svg+xml",
  ".webp": "image/webp"
});

function send(res, status, body, contentType) {
  res.writeHead(status, { ...SECURITY_HEADERS, "Content-Type": contentType, "Content-Length": Buffer.byteLength(body) });
  res.end(body);
}

function sendJson(res, status, value) {
  send(res, status, JSON.stringify(value), "application/json; charset=utf-8");
}

function sendError(res, status, code, message) {
  sendJson(res, status, { error: { code, message } });
}

async function parseJsonBody(req) {
  if (!String(req.headers["content-type"] ?? "").toLowerCase().startsWith("application/json")) {
    const error = new Error("Content-Type must be application/json");
    error.status = 400;
    throw error;
  }
  let body = "";
  for await (const chunk of req) {
    body += chunk.toString("utf8");
    if (Buffer.byteLength(body) > 64 * 1024) {
      const error = new Error("Request body is too large");
      error.status = 400;
      throw error;
    }
  }
  try { return JSON.parse(body); } catch {
    const error = new Error("Request body must be valid JSON");
    error.status = 400;
    throw error;
  }
}

function safeDecode(segment) {
  try { return decodeURIComponent(segment); } catch { return null; }
}

function hasValidMutationOrigin(req) {
  const fetchSite = String(req.headers["sec-fetch-site"] ?? "").toLowerCase();
  if (fetchSite && fetchSite !== "same-origin" && fetchSite !== "none") return false;
  const origin = req.headers.origin;
  if (!origin) return true;
  const proto = String(req.headers["x-forwarded-proto"] ?? "http").split(",")[0].trim();
  const expected = `${proto}://${req.headers.host}`;
  return origin === expected;
}

async function serveFile(res, publicDir, requested) {
  const publicRoot = resolve(publicDir);
  const file = resolve(publicRoot, requested);
  const relation = relative(publicRoot, file);
  if (!relation || relation.startsWith("..") || relation.includes("\0")) return false;
  try {
    if (!(await stat(file)).isFile()) return false;
    const body = await readFile(file);
    send(res, 200, body, MIME_TYPES[extname(file).toLowerCase()] ?? "application/octet-stream");
    return true;
  } catch (error) {
    if (error.code === "ENOENT") return false;
    throw error;
  }
}

export async function createApp(options = {}) {
  const paths = { ...DEFAULT_PATHS, ...(options.paths ?? {}) };
  const config = options.config ?? JSON.parse(await readFile(paths.config, "utf8"));
  const now = options.now ?? (() => new Date());
  const runManager = options.runManager ?? new RunManager({
    monitorPath: paths.monitor,
    dataDir: paths.data,
    config,
    executeMonitor: options.executeMonitor,
    now
  });
  const historyFile = join(paths.data, "history.jsonl");
  const acknowledgementsFile = join(paths.data, "acknowledgements.json");

  async function loadSnapshots() {
    return pruneSnapshots(await readHistory(historyFile), now());
  }

  function nextRun() { return nextScheduledRun(now()); }

  const handler = async (req, res) => {
    try {
      const url = new URL(req.url, `http://${HOST}`);
      const path = url.pathname;

      if (req.method === "POST" && path.startsWith(`${BASE_PATH}/api/`) && !hasValidMutationOrigin(req)) {
        return sendError(res, 403, "ORIGIN_REJECTED", "Cross-origin requests are not allowed");
      }

      if (req.method === "GET" && (path === BASE_PATH || path === `${BASE_PATH}/`)) {
        const body = await readFile(join(paths.public, "index.html"));
        return send(res, 200, body, MIME_TYPES[".html"]);
      }
      if (req.method === "GET" && path.startsWith(`${BASE_PATH}/domain/`)) {
        const encoded = path.slice(`${BASE_PATH}/domain/`.length);
        if (!encoded || encoded.includes("/")) return sendError(res, 404, "NOT_FOUND", "Not found");
        const domain = safeDecode(encoded);
        try { validateDomain(domain, config); } catch { return sendError(res, 404, "UNKNOWN_DOMAIN", "Unknown domain"); }
        const body = await readFile(join(paths.public, "index.html"));
        return send(res, 200, body, MIME_TYPES[".html"]);
      }

      if (req.method === "GET" && path === `${BASE_PATH}/api/portfolio`) {
        const portfolio = portfolioFromSnapshots(await loadSnapshots(), config, runManager.getState(), {
          now: now(), nextRunAt: nextRun()
        });
        return sendJson(res, 200, portfolio);
      }
      if (req.method === "GET" && path.startsWith(`${BASE_PATH}/api/domains/`)) {
        const suffix = path.slice(`${BASE_PATH}/api/domains/`.length);
        if (!suffix || suffix.includes("/")) return sendError(res, 404, "NOT_FOUND", "Not found");
        const decoded = safeDecode(suffix);
        let domain;
        try { domain = validateDomain(decoded, config); } catch { return sendError(res, 404, "UNKNOWN_DOMAIN", "Unknown domain"); }
        const detail = domainDetailFromSnapshots(domain, await loadSnapshots(), config, await readAcknowledgements(acknowledgementsFile), runManager.getState());
        return sendJson(res, 200, detail);
      }

      if (req.method === "POST" && path === `${BASE_PATH}/api/run`) {
        await runManager.run("all");
        const portfolio = portfolioFromSnapshots(await loadSnapshots(), config, runManager.getState(), {
          now: now(), nextRunAt: nextRun()
        });
        return sendJson(res, 200, portfolio);
      }
      if (req.method === "POST" && path.startsWith(`${BASE_PATH}/api/domains/`) && path.endsWith("/run")) {
        const encoded = path.slice(`${BASE_PATH}/api/domains/`.length, -"/run".length);
        if (!encoded || encoded.includes("/")) return sendError(res, 404, "NOT_FOUND", "Not found");
        const decoded = safeDecode(encoded);
        let domain;
        try { domain = validateDomain(decoded, config); } catch { return sendError(res, 404, "UNKNOWN_DOMAIN", "Unknown domain"); }
        await runManager.run(domain);
        const detail = domainDetailFromSnapshots(domain, await loadSnapshots(), config, await readAcknowledgements(acknowledgementsFile), runManager.getState());
        return sendJson(res, 200, detail);
      }
      if (req.method === "POST" && path.startsWith(`${BASE_PATH}/api/incidents/`) && path.endsWith("/acknowledgement")) {
        const encoded = path.slice(`${BASE_PATH}/api/incidents/`.length, -"/acknowledgement".length);
        const decoded = safeDecode(encoded);
        let incidentId;
        try { incidentId = validateIncidentId(decoded); } catch { return sendError(res, 400, "INVALID_INCIDENT_ID", "Invalid incident ID"); }
        const snapshots = await loadSnapshots();
        const exists = snapshots.some((snapshot) => snapshot.domains?.some((domain) => domain.incidents?.some((incident) => incident.id === incidentId)));
        if (!exists) return sendError(res, 404, "UNKNOWN_INCIDENT", "Unknown incident");
        let body;
        try { body = validateAcknowledgement(await parseJsonBody(req)); } catch (error) {
          return sendError(res, error.status ?? 400, "INVALID_ACKNOWLEDGEMENT", error.message);
        }
        const acknowledgement = { note: body.note, updatedAt: now().toISOString() };
        await updateAcknowledgement(acknowledgementsFile, incidentId, acknowledgement);
        return sendJson(res, 200, { incidentId, acknowledgement });
      }

      if (req.method === "GET" && path.startsWith(`${BASE_PATH}/`)) {
        const requested = safeDecode(path.slice(`${BASE_PATH}/`.length));
        if (requested && !requested.includes("\\") && await serveFile(res, paths.public, requested)) return;
      }

      const apiPath = path.startsWith(`${BASE_PATH}/api/`);
      if (apiPath && !["GET", "POST"].includes(req.method)) return sendError(res, 405, "METHOD_NOT_ALLOWED", "Method not allowed");
      return sendError(res, 404, "NOT_FOUND", "Not found");
    } catch (error) {
      if (error instanceof RunConflictError) return sendError(res, 409, "RUN_ACTIVE", error.message);
      return sendError(res, 500, "INTERNAL_ERROR", "The request could not be completed");
    }
  };
  handler.config = config;
  handler.paths = paths;
  handler.runManager = runManager;
  return handler;
}

export async function startServer(options = {}) {
  const handler = await createApp(options);
  const server = createServer((req, res) => handler(req, res));
  server.once("close", () => handler.runManager.cleanupSync?.());
  const port = Number.isInteger(options.port) ? options.port : DEFAULT_PORT;
  await new Promise((resolveReady, reject) => {
    server.once("error", reject);
    server.listen(port, HOST, resolveReady);
  });
  return server;
}

const isEntrypoint = process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (isEntrypoint) {
  startServer().then((server) => {
    const address = server.address();
    process.stdout.write(`Domain health dashboard listening on http://${HOST}:${address.port}${BASE_PATH}\n`);
    const shutdown = () => {
      server.close(() => process.exit(0));
    };
    process.once("SIGINT", shutdown);
    process.once("SIGTERM", shutdown);
  }).catch(() => {
    process.stderr.write("Domain health dashboard failed to start\n");
    process.exitCode = 1;
  });
}
