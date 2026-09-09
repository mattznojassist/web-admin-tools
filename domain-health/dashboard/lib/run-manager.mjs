import { spawn } from "node:child_process";
import { unlinkSync } from "node:fs";
import { mkdir, open, readFile, unlink } from "node:fs/promises";
import { dirname, join } from "node:path";
import { transformMonitorResult, sanitizeText } from "./transform.mjs";
import { appendHistory } from "./history.mjs";
import { validateDomain } from "./validation.mjs";

export class RunConflictError extends Error {
  constructor(message = "A domain health check is already running") {
    super(message);
    this.name = "RunConflictError";
    this.code = "RUN_ACTIVE";
  }
}

export class MonitorRunError extends Error {
  constructor(message = "The domain health check could not be completed") {
    super(message);
    this.name = "MonitorRunError";
    this.code = "MONITOR_FAILED";
  }
}

async function defaultExecuteMonitor(monitorPath) {
  return await new Promise((resolve, reject) => {
    const child = spawn(monitorPath, ["--json"], {
      cwd: dirname(monitorPath),
      env: process.env,
      stdio: ["ignore", "pipe", "pipe"]
    });
    let stdout = "";
    let stderr = "";
    const maxBytes = 5 * 1024 * 1024;
    const collect = (target, chunk) => {
      const next = target + chunk.toString("utf8");
      if (Buffer.byteLength(next) > maxBytes) child.kill("SIGTERM");
      return next.slice(0, maxBytes);
    };
    child.stdout.on("data", (chunk) => { stdout = collect(stdout, chunk); });
    child.stderr.on("data", (chunk) => { stderr = collect(stderr, chunk); });
    child.on("error", () => reject(new MonitorRunError()));
    child.on("close", (code) => {
      try {
        const raw = JSON.parse(stdout);
        if ((code === 0 || code === 1) && raw && Array.isArray(raw.results)) return resolve(raw);
      } catch { /* handled below */ }
      const hint = sanitizeText(stderr, 120);
      reject(new MonitorRunError(hint ? `The domain health check could not be completed: ${hint}` : undefined));
    });
  });
}

async function processIsAlive(pid) {
  if (!Number.isInteger(pid) || pid < 1) return false;
  try { process.kill(pid, 0); return true; } catch (error) { return error.code === "EPERM"; }
}

export class RunManager {
  constructor({ monitorPath, dataDir, config, executeMonitor = defaultExecuteMonitor, now = () => new Date() }) {
    this.monitorPath = monitorPath;
    this.dataDir = dataDir;
    this.config = config;
    this.executeMonitor = executeMonitor;
    this.now = typeof now === "function" ? now : () => new Date(now);
    this.historyFile = join(dataDir, "history.jsonl");
    this.lockFile = join(dataDir, "run.lock");
    this.ownsLock = false;
    this.state = { active: false, startedAt: null, scope: null };
  }

  getState() { return { ...this.state }; }

  cleanupSync() {
    if (this.ownsLock) {
      try { unlinkSync(this.lockFile); } catch (error) { if (error.code !== "ENOENT") throw error; }
      this.ownsLock = false;
    }
    this.state = { active: false, startedAt: null, scope: null };
  }

  async acquire(scope, startedAt) {
    await mkdir(this.dataDir, { recursive: true, mode: 0o700 });
    let handle;
    try {
      handle = await open(this.lockFile, "wx", 0o600);
    } catch (error) {
      if (error.code !== "EEXIST") throw error;
      try {
        const lock = JSON.parse(await readFile(this.lockFile, "utf8"));
        if (!(await processIsAlive(lock.pid))) {
          await unlink(this.lockFile).catch(() => {});
          handle = await open(this.lockFile, "wx", 0o600);
        }
      } catch (inner) {
        if (inner.code === "ENOENT") handle = await open(this.lockFile, "wx", 0o600);
      }
      if (!handle) throw new RunConflictError();
    }
    try {
      await handle.writeFile(JSON.stringify({ pid: process.pid, startedAt, scope }), "utf8");
      await handle.close();
      this.ownsLock = true;
    } catch (error) {
      await handle?.close().catch(() => {});
      await unlink(this.lockFile).catch(() => {});
      throw error;
    }
  }

  async release() {
    if (this.ownsLock) {
      await unlink(this.lockFile).catch((error) => { if (error.code !== "ENOENT") throw error; });
      this.ownsLock = false;
    }
    this.state = { active: false, startedAt: null, scope: null };
  }

  async run(scope = "all") {
    const normalizedScope = scope === "all" ? "all" : validateDomain(scope, this.config);
    if (this.state.active) throw new RunConflictError();
    const startedAt = this.now().toISOString();
    this.state = { active: true, startedAt, scope: normalizedScope };
    let acquired = false;
    try {
      await this.acquire(normalizedScope, startedAt);
      acquired = true;
      const raw = await this.executeMonitor(this.monitorPath);
      const snapshot = transformMonitorResult(raw, this.config);
      await appendHistory(this.historyFile, snapshot, this.now());
      return snapshot;
    } catch (error) {
      if (error instanceof RunConflictError || error instanceof MonitorRunError) throw error;
      throw new MonitorRunError();
    } finally {
      if (acquired) await this.release();
      else this.state = { active: false, startedAt: null, scope: null };
    }
  }
}

export { defaultExecuteMonitor };
