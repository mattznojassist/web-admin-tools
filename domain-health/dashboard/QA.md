# Dashboard QA record

Verified locally and at the production boundary on September 9, 2026 against a real sanitized registered-domain monitor result.

## Automated checks

- 37/37 dependency-free Node tests pass.
- Node syntax checks pass for the server, frontend JavaScript, and every library module.
- Tests cover all 13 configured domains, alphabetical order, category mapping, four-state precedence, non-applicable categories, 90-day pruning, incident filtering and stable IDs, acknowledgement validation, concurrent-run rejection, private headers, sanitized errors, and traversal rejection.

## Real monitor integration

- Monitor runtime: approximately 25–32 seconds with bounded Cloudflare API timeouts/retries.
- Latest result: 12 healthy domains, 1 warning, 0 failures.
- Portfolio API returns 11 alphabetically ordered domains.
- `on-on.ai` detail returns five endpoints and the known `hashbot-next.on-on.ai` HTTP warning.
- Acknowledgement save was exercised and confirmed not to alter warning severity; the QA note was removed afterward.
- Concurrent manual runs return HTTP 409 and expose an active-run state through the read-only API.

## Browser checks

System Chrome was run with an isolated temporary profile; the normal browser profile was not used.

- 390×844: one-column grid, no horizontal overflow, no interactive target under 44×44px.
- 768×1024: two-column grid, no horizontal overflow, no interactive target under 44×44px.
- 1200×900: three-column grid, no horizontal overflow, no interactive target under 44×44px.
- Portfolio and `on-on.ai` detail pages render without page or console errors.
- Light, dark, and automatic theme modes work; the manual override persists across reloads.
- Status is always represented by visible text and an icon in addition to color.
- The detail view includes endpoints, the history strip, incident context, acknowledgement form, and a per-domain recheck.

## Security/privacy checks

- Server binds to `127.0.0.1` only.
- Responses use private/no-store caching, noindex, no-referrer, frame denial, restricted permissions, and a same-origin CSP.
- Browser-visible output redacts credential-like values, internal paths, and raw IPv4/IPv6 addresses.
- Mutating endpoints reject cross-origin browser requests.
- Local history, acknowledgements, and lock files are ignored by Git.
- `domains.mattz.cc` routes through the existing named Tunnel while the Node origin remains loopback-only.
- Unauthenticated requests to the page, API, liveness, and readiness endpoints redirect specifically to the approved Cloudflare Access host.
- The existing Jellyfin ingress remains healthy after the shared Tunnel reload.
- The deterministic scheduled LaunchAgent completed a real run, wrote one history snapshot, sent no healthy-run notification, and exited zero.
- The old LLM-backed OpenClaw cron job is disabled.
- Matt-authenticated browser verification remains the final user-side acceptance check.
