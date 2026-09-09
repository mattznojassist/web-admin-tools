# Domain Health Dashboard

Local prototype and production design for the private domain-health dashboard intended for `mattz.cc/p/domains`.

The dashboard uses the existing read-only registered-domain monitor. It does not change registrations, DNS, routes, certificates, or services.

## Local run

```bash
node dashboard/server.mjs
```

Open `http://127.0.0.1:4173/p/domains`. The loopback root is not an alias.

The server binds to loopback only. **Run all now** and **Recheck domain** invoke the existing registered-domain monitor. Every completed execution is stored locally in `dashboard/data/history.jsonl`; only the most recent 90 days are retained.

## Files

- `SPEC.md` — confirmed product and interaction decisions
- `RESUME.md` — production deployment handoff, approval gates, verification, and rollback plan
- `IMPROVEMENTS.md` — prioritized efficiency, reliability, security, and maintainability backlog
- `server.mjs` — loopback-only local server and manual-run API
- `lib/transform.mjs` — sanitized monitor-output transformation
- `public/` — dependency-free HTML, CSS, and JavaScript
- `tests/` — transformation and endpoint tests
- `data/` — local run history and acknowledgement notes; ignored by Git

## Verification

```bash
node --test dashboard/tests/*.test.mjs
node --check dashboard/server.mjs
node --check dashboard/public/app.js
```

The automated suite covers transformation, category/status precedence, 90-day pruning, acknowledgements, exclusive run locking, API security headers, sanitization, and traversal rejection. See `QA.md` for the primary browser verification record.

## Production boundary

The selected route is `https://mattz.cc/p/domains`, protected for Matt only. Production deployment and manual-run bridging require separate approval after prototype review.

The existing scheduled monitor currently runs outside this local server. A production design must explicitly feed those scheduled results into dashboard history; otherwise only dashboard-triggered runs would appear in the 90-day view.
