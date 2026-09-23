# Domain Health Dashboard — Improvement Backlog

Last reviewed: September 9, 2026

## Purpose

Preserve the efficiency, reliability, security, and maintainability improvements identified during the post-prototype review. Matt approved and completed the straightforward direct-Tunnel deployment on September 9, 2026; future infrastructure changes still require exact approval.

## Verified baseline

- The deterministic monitor covers 13 registered domains; current result and web-target counts are recorded in the latest live validation.
- Latest live result: 244 passes, one known warning, and zero failures.
- Direct deterministic execution takes approximately 25–32 seconds with the hardened Cloudflare inventory path; network latency accounts for much of the variation.
- The most recent scheduled OpenClaw agent turn took approximately 39 seconds.
- The dashboard test suite passes 37/37 tests in approximately 0.1 seconds.
- Existing deterministic components already perform the checks:
  - `../cloudflare-zone-inventory.rb` collects a sanitized Cloudflare/registrar inventory.
  - `../check-domain-health.rb` checks registration, nameservers, HTTP, HTTPS, TLS, redirects, response bodies, headers, and inventory drift.
  - `../run-registered-domain-health.sh` safely joins inventory collection and checking.
  - `lib/` transforms, validates, locks, and retains dashboard data.
- A deterministic LaunchAgent now runs the exact wrapper, records dashboard history, and handles failure/recovery delivery. The former LLM-backed scheduled job is disabled.

## Deployment status

- Completed: deterministic scheduler/notifier, overall run deadline and process-group cleanup, bounded Cloudflare API retry/timeouts, shared schedule configuration, four-day stale presentation, unified scheduled/manual locking and history, direct Tunnel routing, Access boundary checks, liveness/readiness endpoints, and macOS/Ubuntu CI.
- Remaining Priority 0 work: versioned structured result schema and stronger cross-process history integrity tests.
- Remaining Priority 1 work: registrar/authoritative nameserver comparison, richer readiness/logging/corruption handling, and the additional fault-injection cases listed below.

## Priority 0 — high-priority follow-up

### 1. Replace the scheduled LLM turn with a deterministic job runner

**Problem:** The model adds time, cost, and behavioral variability while only launching a fixed command and selecting failure lines.

**Proposed implementation:**

- Add a deterministic scheduled entry point that invokes the existing monitor exactly once.
- Validate the machine-readable result before using it.
- Feed successful completed snapshots through the same dashboard history path used by manual runs.
- Generate concise alert text from structured failure/change data.
- Deliver only new failures, changed failures, recovery, or a deliberately configured reminder.
- Persist a small alert-state/outbox file so a transient Telegram failure can be retried.
- Schedule this entry point at 3:00 PM America/New_York every Monday, Wednesday, and Friday through the approved host scheduler.
- Retire the LLM-backed job only after the replacement has completed an end-to-end proof run.

**Acceptance criteria:**

- A clean run executes without starting an LLM session or sending a message.
- A simulated failure produces the expected deterministic alert.
- An unchanged repeated failure does not spam Matt.
- A recovery produces one recovery notification.
- A delivery failure remains queued and retries later.
- The scheduled result appears in dashboard history.

### 2. Add explicit deadlines, retries, and child-process cleanup

**Problem:** The dashboard monitor child has no overall deadline. Cloudflare API requests have no explicit connection/read timeout, retry policy, or 429/5xx backoff.

**Proposed implementation:**

- Apply explicit open/read/write timeouts to every Cloudflare API request.
- Retry only transient failures with bounded exponential backoff and jitter.
- Respect `Retry-After` for HTTP 429 where present.
- Give the complete monitor run a hard wall-clock deadline.
- On deadline or shutdown, send SIGTERM, wait briefly, then send SIGKILL if needed.
- Always release the run lock and record a sanitized execution-failure event.

**Acceptance criteria:**

- Tests cover timeout, retry success, retry exhaustion, malformed JSON, and child termination.
- No failed or timed-out run leaves a live child or permanent lock.
- Browser-visible errors remain generic and sanitized; actionable details stay in local logs.

### 3. Enforce freshness independently from 90-day retention

**Problem:** A result can remain displayed as healthy for nearly 90 days even if the M/W/F scheduler has stopped.

**Proposed implementation:**

- Define a freshness threshold based on the scheduled cadence; four days is the initial recommendation.
- Mark the portfolio and domains as **No recent data** or explicitly **Stale** after the threshold.
- Surface the last successful scheduled run separately from the last manual run.
- Add a dead-man check for missed scheduled executions.

**Acceptance criteria:**

- A retained but stale snapshot cannot display as current healthy data.
- Weekend and holiday boundaries do not create false stale states.
- Tests cover Monday/Wednesday/Friday transitions and daylight-saving changes.

### 4. Create one shared schedule configuration

**Problem:** The dashboard calculates the next run from hardcoded weekdays/time while the actual scheduler has its own independent configuration.

**Proposed implementation:**

- Store the schedule and timezone in one versioned configuration source.
- Use it to create/verify the scheduled job, calculate the next run, evaluate freshness, and drive tests/documentation.
- Fail deployment verification when the live scheduler differs from the shared configuration.

**Acceptance criteria:**

- Changing the shared schedule updates the displayed next run and deployment verification without editing application code.
- Schedule tests cover Eastern daylight and standard time.

### 5. Replace message-based classification with a versioned result schema

**Problem:** The dashboard currently infers domain/category/check type from result names and human-readable message text. Wording changes can silently reclassify results.

**Proposed implementation:**

- Emit `schemaVersion`, `domain`, `category`, `checkCode`, `target`, `status`, and `message` for every result.
- Keep `message` presentation-only.
- Validate monitor output against the schema before history ingestion.
- Make incident identity depend on stable structured fields, not normalized prose.
- Retain a temporary compatibility adapter for old history records if needed.

**Acceptance criteria:**

- Rewording a message does not change its category or incident identity.
- Unknown schema versions fail safely and do not corrupt history.
- Actual `targets-all.json` output is exercised in contract tests.

### 6. Require an authenticated Tunnel edge

**Problem:** The local prototype's same-origin validation is CSRF defense, not authentication. Production needs Cloudflare Access across the entire direct-Tunnel hostname.

**Proposed implementation:**

- Protect the HTML, health, and API routes with the approved Matt-only Cloudflare Access application.
- Keep the Node service bound to loopback and do not open a router port.
- Route the hostname only through the existing named Tunnel and preserve its deny-by-default ingress fallback.
- Keep all credentials in the host's secure credential mechanism and out of Git, URLs, browser code, and logs.

**Acceptance criteria:**

- Matt-authenticated requests succeed through the Tunnel.
- Unauthenticated public page and API requests are redirected to or blocked by Access.
- Authentication failures are logged locally without exposing credential material.

### 7. Unify scheduled and manual run locking/history

**Problem:** A future scheduler that writes history outside `RunManager` could race a manual run, overwrite history, or remain invisible to the UI.

**Proposed implementation:**

- Route scheduled and manual checks through one lock-aware execution service.
- Use one atomic history writer and expose the active scheduled/manual scope through the API.
- Add stale-lock protection using age plus process identity, not PID existence alone.
- Ensure the history read-modify-write path cannot run concurrently across processes.

**Acceptance criteria:**

- Scheduled and manual overlap attempts produce one run and one snapshot.
- PID reuse or a crashed process cannot leave an indefinite lock.
- Concurrent history/acknowledgement tests show no lost updates.

## Priority 1 — correctness and operability

### 8. Close deterministic coverage gaps

- Do not require a registrar `status` field unless Cloudflare begins returning and documenting it; the live API currently omits it.
- Include registrar nameservers in sanitized inventory and compare them with authoritative DNS results instead of checking only that two NS records exist.
- Verify every protected route redirects specifically to the expected Cloudflare Access boundary rather than accepting any HTTP 302. The supplements boundary now has this check; add the dashboard after deployment.
- Treat a known issue's resolution as a change/recovery event instead of silently downgrading it to informational output.
- Strengthen configuration validation for duplicate target names, duplicate domains, invalid status codes, missing zone manifests, unknown keys, and target-to-domain ownership.
- Revisit Registrar pagination only if Cloudflare documents endpoint-specific parameters; generic zone pagination currently returns an empty collection.

### 9. Add production health and diagnostics

- Keep the implemented liveness and readiness endpoints covered by local and live tests.
- Readiness should verify configuration, data-directory access, and runner availability without executing external checks.
- Add structured local logs, rotation, run IDs, duration, retry counts, and sanitized failure categories.
- Preserve the last known good history/acknowledgement files and report corruption instead of silently treating malformed data as empty.
- Pin and document the required Node and Ruby versions; LaunchAgent definitions must use explicit executable paths.

### 10. Expand automated verification and CI

- Add CI for Ruby syntax, shell syntax, JSON/config validation, Node syntax, and the Node test suite.
- Add tests for schedule/DST behavior, successful API mutations, origin rejection, request-size limits, malformed history, process shutdown, alert transitions, and the real configuration contract.
- Keep the repository safety precheck mandatory before every local commit and push.
- Keep live browser and Access verification as deployment checks rather than replacing them with unit tests.

## Priority 2 — performance and maintenance

### 11. Use bounded network concurrency

- Fetch independent Cloudflare zone inventories with a small worker pool.
- Check independent web targets concurrently with a configurable limit.
- Merge results into stable deterministic order after completion.
- Avoid unbounded concurrency to protect Cloudflare limits and local resources.

**Goal:** Reduce manual recheck latency while preserving identical results and predictable API load.

### 12. Reduce unnecessary transfers and parsing

- Permit `HEAD` for status-only targets that are verified to support it; retain `GET` for body/header assertions and incompatible services.
- Cache parsed history in memory and invalidate it only after an atomic write, while still detecting scheduler-written changes.
- Fingerprint static CSS/JavaScript assets and allow long-lived immutable caching for those assets; keep HTML and API responses private/no-store.
- Consider SQLite or Cloudflare D1 only if local JSON history becomes materially large or multi-process access is required.

## Recommended implementation order

1. Versioned result schema and stronger configuration validation.
2. Timeouts, retries, process termination, and normalized execution errors.
3. Shared schedule configuration plus freshness/dead-man logic.
4. Unified lock/history path for scheduled and manual runs.
5. Deterministic scheduler/notifier with alert state and retry outbox.
6. Production origin authentication and health endpoints.
7. CI and expanded fault-injection tests.
8. Bounded concurrency and transfer/caching optimizations after correctness is proved.

## Guardrails

- The monitor remains read-only and must never change registrations, DNS, routes, certificates, Access, or services.
- Do not remove the current scheduled job until the deterministic replacement is proven.
- Do not make DNS, Tunnel, Worker-route, Access, LaunchAgent, or scheduler changes without Matt's explicit approval for the exact change.
- Do not place secrets in commands, URLs, Git, browser code, logs, or documentation.
- Run the repository safety precheck before every commit and push.
