# Dashboard implementation contract

This contract lets the frontend, backend, and tests develop independently. The dashboard is served at the root of `domains.mattz.cc` and binds locally only to `127.0.0.1`.

## File ownership during parallel implementation

- Frontend agent: `public/**` only.
- Backend agent: `server.mjs`, `lib/**`, and `.gitignore` only.
- Test agent: `tests/**` and `fixtures/**` only.
- Primary agent: this contract, documentation, integration fixes, QA, Git, previews, and any deployment work.

## Status vocabulary

API values are lowercase: `healthy`, `warning`, `failure`, `no-data`. The UI always pairs status color with visible text and an icon.

Worst-state precedence is `failure`, `warning`, `no-data`, `healthy`. A non-applicable category may be `no-data` without worsening a domain whose applicable checks are healthy.

## Routes

- `GET /` — portfolio HTML.
- `GET /domain/:domain` — domain-detail HTML shell.
- `GET /api/portfolio` — current portfolio JSON.
- `GET /api/domains/:domain` — one domain with current categories, endpoints, history, and incidents.
- `POST /api/run` — run the complete registered-domain monitor.
- `POST /api/domains/:domain/run` — run the same atomic complete monitor, then return the requested domain.
- `POST /api/incidents/:incidentId/acknowledgement` — save `{ "note": "..." }`; acknowledgement never alters severity.
- `GET /healthz` — minimal liveness response.
- `GET /readyz` — configuration readiness response.

All mutating responses use JSON. Concurrent run attempts return HTTP `409`. Invalid input returns `400`, unknown domain/incident returns `404`, and unexpected failures return `500` with a sanitized message.

## Portfolio response

```json
{
  "generatedAt": "2026-09-09T05:00:00Z",
  "lastRunAt": "2026-09-09T04:55:00Z",
  "nextRunAt": "2026-09-09T19:00:00Z",
  "run": { "active": false, "startedAt": null, "scope": null },
  "overallStatus": "warning",
  "counts": { "healthy": 10, "warning": 1, "failure": 0, "noData": 0 },
  "domains": [
    {
      "name": "example.com",
      "status": "healthy",
      "issueCount": 0,
      "lastCheckedAt": "2026-09-09T04:55:00Z",
      "categories": {
        "registration": { "status": "healthy", "label": "Registration", "summary": "Valid and protected" },
        "dns": { "status": "healthy", "label": "DNS", "summary": "Expected records present" },
        "https": { "status": "healthy", "label": "HTTPS", "summary": "Endpoints responding" },
        "tls": { "status": "healthy", "label": "TLS", "summary": "Certificates valid" },
        "cloudflare": { "status": "healthy", "label": "Cloudflare", "summary": "Zone and routes match" }
      }
    }
  ]
}
```

`domains` is always alphabetical and contains all configured registered domains.

## Domain-detail response

```json
{
  "domain": { "name": "example.com", "status": "warning", "lastCheckedAt": "2026-09-09T04:55:00Z", "categories": {} },
  "run": { "active": false, "startedAt": null, "scope": null },
  "endpoints": [
    { "name": "www.example.com", "url": "https://www.example.com/", "status": "healthy", "checks": [{ "level": "pass", "message": "HTTPS returned expected status 200" }] }
  ],
  "history": [
    { "checkedAt": "2026-09-09T04:55:00Z", "status": "warning", "counts": { "pass": 10, "warn": 1, "fail": 0 } }
  ],
  "incidents": [
    { "id": "stable-id", "checkedAt": "2026-09-09T04:55:00Z", "status": "warning", "name": "www.example.com", "message": "Known issue unchanged", "acknowledgement": { "note": "Expected behavior", "updatedAt": "2026-09-09T05:02:00Z" } }
  ]
}
```

History contains at most 90 days and is chronological newest-first. Incidents include warnings and failures only. Browser-visible data is sanitized and never includes credentials, tokens, raw DNS record values, internal file paths, or command output.

## Storage

- `data/history.jsonl`: one sanitized completed portfolio snapshot per line, pruned to 90 days.
- `data/acknowledgements.json`: object keyed by stable incident ID.
- `data/run.lock`: exclusive local run lock, removed in `finally`/signal cleanup.
- `data/` is ignored by Git except an optional `.gitkeep`.

Writes use a temporary file plus atomic rename. The existing `run-registered-domain-health.sh --json` command is the only monitor execution path.

## Mobile acceptance criteria

- Base layout works at 320px; describe behavior at 360px, 768px, and 1200px.
- Root text is at least 16px with body line height 1.5.
- Interactive targets are at least 44×44px with 8px gaps.
- Use `dvh`/`svh`, safe-area insets, `viewport-fit=cover`, visible focus, `:active`, and reduced-motion support.
- Domain card DOM order never changes with status.
- No critical interaction depends on hover or color alone.
