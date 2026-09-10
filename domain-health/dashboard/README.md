# Domain Health Dashboard

Private domain-health dashboard for `domains.mattz.cc`.

The dashboard uses the existing read-only registered-domain monitor. It does not change registrations, DNS, routes, certificates, or services.

## Local run

```bash
node dashboard/server.mjs
```

Open `http://127.0.0.1:4173/`.

The server binds to loopback only. **Run all now** and **Recheck domain** invoke the existing registered-domain monitor. Every completed execution is stored locally in `dashboard/data/history.jsonl`; only the most recent 90 days are retained.

Runtime baseline: Node.js 22 and Ruby 2.6 or newer. CI exercises Node.js 22 with current Ruby on both macOS and Ubuntu.

## Files

- `SPEC.md` — confirmed product and interaction decisions
- `RESUME.md` — production deployment handoff, approval gates, verification, and rollback plan
- `IMPROVEMENTS.md` — prioritized efficiency, reliability, security, and maintainability backlog
- `schedule.json` — shared M/W/F 3 PM Eastern schedule and freshness threshold
- `scheduled-run.mjs` — deterministic scheduled history ingestion and failure/recovery notifier
- `server.mjs` — loopback-only local server and manual-run API
- `lib/transform.mjs` — sanitized monitor-output transformation
- `public/` — dependency-free HTML, CSS, and JavaScript
- `tests/` — transformation and endpoint tests
- `ops/` — LaunchAgent templates and production operations notes
- `data/` — local run history and acknowledgement notes; ignored by Git

## Verification

```bash
node --test dashboard/tests/*.test.mjs
node --check dashboard/server.mjs
node --check dashboard/public/app.js
```

The automated suite covers transformation, category/status precedence, 90-day pruning, acknowledgements, exclusive run locking, API security headers, sanitization, and traversal rejection. See `QA.md` for the primary browser verification record.

## Production boundary

The selected route is `https://domains.mattz.cc/`, protected for Matt only by Cloudflare Access. The production origin remains a loopback-only service reached through Cloudflare Tunnel.

Production uses `scheduled-run.mjs` through a macOS LaunchAgent on Monday, Wednesday, and Friday at 3:00 PM Eastern. Scheduled and manual checks share the same lock and 90-day history path; failure and recovery alerts are generated deterministically without an LLM turn.
