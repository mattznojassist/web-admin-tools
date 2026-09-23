# Domain Health Dashboard — Production Deployment Handoff

Last updated: September 9, 2026

## Purpose

Resume operation or future improvements for the private domain-health dashboard at `https://domains.mattz.cc/` without repeating the completed design, implementation, deployment, or QA work.

## Current state

- The production dashboard is deployed from the private `web-admin-tools` repository.
- Review the latest `main` commit and deployment notes before resuming.
- The dashboard covers all 13 registered domains and uses real sanitized monitor output.
- Current verified result: 12 healthy domains, 1 warning, and 0 failures; the complete production monitor reports 244 passes, one warning, and zero failures.
- The known warning is `hashbot-next.on-on.ai` serving HTTP instead of redirecting to HTTPS; HTTPS remains healthy.
- The automated suite passes 37/37 tests.
- Browser QA passed at 390px, 768px, and 1200px with no horizontal overflow or undersized controls.
- Matt selected `domains.mattz.cc` on September 9, 2026, allowing a direct Tunnel deployment without a Worker.
- The two host LaunchAgents, shared-Tunnel ingress, proxied DNS record, and Matt-only Access application are installed and verified.
- The deterministic scheduler completed a real run through the shared lock/history writer, and the old LLM-backed job is disabled.
- Unauthenticated production requests are blocked by Access; Matt-authenticated browser verification remains the only open acceptance check.

## Confirmed product decisions

- Matt-only access through Cloudflare Access.
- Production hostname: `domains.mattz.cc`.
- Static, alphabetical portfolio grid with separate detail pages.
- Registration, DNS, HTTPS, TLS, and Cloudflare status on every domain card.
- Ninety days of history.
- Both **Run all now** and per-domain **Recheck domain** actions.
- Acknowledgements add notes but never hide or reduce issue severity.
- Automatic light/dark mode with a manual override.
- Status and recheck controls only; no remediation or infrastructure mutation controls.

See `SPEC.md`, `CONTRACT.md`, and `QA.md` for the full product, API, and verification contracts. See `IMPROVEMENTS.md` for the prioritized post-prototype hardening backlog that should be reviewed before production implementation.

## Recommended production architecture

1. **Matt-only Cloudflare Access application**
   - Protect the complete `domains.mattz.cc` hostname, including API endpoints.
   - Reuse Matt's existing identity/email policy where practical.
   - Verify both page and API requests are blocked before authentication.

2. **Loopback-only Mac mini service**
   - Run `dashboard/server.mjs` as a persistent macOS LaunchAgent.
   - Continue binding the Node service to `127.0.0.1` only.
   - Restart automatically after reboot or process failure.
   - Keep sanitized history and acknowledgements in the Git-ignored `dashboard/data/` directory.

3. **Cloudflare Tunnel origin bridge**
   - Add `domains.mattz.cc` as a second ingress on the existing healthy named Tunnel, pointing to `http://127.0.0.1:4173`.
   - Keep the existing Jellyfin ingress unchanged and preserve the final `http_status:404` rule.
   - Store tunnel/service credentials only in the host's secure credential mechanism; never commit them or expose them to browser code.
   - Matt approved `domains.mattz.cc` as the production hostname on September 9, 2026.

4. **Scheduled history ingestion**
   - Keep the registered-domain monitor schedule at Monday, Wednesday, and Friday at 3:00 PM Eastern.
   - Update the scheduled workflow so each completed run also writes a sanitized dashboard snapshot.
   - Preserve the existing Telegram alert behavior.
   - Without this connection, the 90-day dashboard history contains only manually triggered runs.

## Alternative deployment choices

1. **Direct dashboard through Cloudflare Tunnel — selected**
   - Preserves Run all, per-domain rechecks, acknowledgements, and scheduled history.
   - Depends on the Mac mini and tunnel being online.

2. **Read-only Worker dashboard**
   - Simpler deployment with published snapshots.
   - Removes or disables Run all, per-domain rechecks, and live acknowledgement writes.

3. **Cloudflare D1/KV-backed dashboard plus runner bridge**
   - More resilient hosted history and state.
   - Requires a larger backend/storage adaptation; the Mac mini bridge is still needed to execute the monitor.

## Approval record

Production approvals and results:

- Deployment architecture choice; direct Tunnel at `domains.mattz.cc` was selected September 9, 2026.
- Tunnel mapping and resulting `domains.mattz.cc` DNS record were approved and applied September 9, 2026.
- The Cloudflare Access application and Matt-only policy were approved and applied September 9, 2026.
- LaunchAgent installation and deterministic scheduled-job replacement were approved and applied September 9, 2026.

Do not ask Matt to paste credentials into chat. Use the existing host-owned secure credential setup.

## Future-change sequence

1. Confirm the exact proposed change with Matt before altering DNS, Tunnel ingress, Access, or host scheduling.
2. Pull `main`, review the latest production commit, and ensure the worktree is clean except for known unrelated files.
3. Run the existing test and syntax suites.
4. Install the LaunchAgent definitions for the loopback Node service and deterministic scheduled runner.
5. Connect scheduled monitor results to the sanitized 90-day history store.
6. Locally prove startup, restart, run locking, history pruning, acknowledgement persistence, and failure recovery.
7. Run the repository safety precheck, inspect staged files, commit, and push.
8. Apply only the approved production change.
9. Complete live acceptance testing.
10. Update the expected inventory when production resources intentionally change.
11. Commit and push deployment-manifest or documentation changes.

## Resume commands

Run from the repository root:

```bash
cd /Users/mattznojassist/.openclaw/workspace/Projects/web-admin-tools
git status --short --branch
git log -1 --oneline
node --test domain-health/dashboard/tests/*.test.mjs
node --check domain-health/dashboard/server.mjs
node --check domain-health/dashboard/public/app.js
```

Before every commit or push:

```bash
~/bin/git-precheck /Users/mattznojassist/.openclaw/workspace/Projects/web-admin-tools
```

Do not stage the unrelated `site-profiler/reports/` directory.

## Production acceptance checklist

- [x] Unauthenticated page request is redirected to Cloudflare Access.
- [x] Unauthenticated API requests cannot read data or trigger runs.
- [ ] Matt can authenticate and load the portfolio at `https://domains.mattz.cc/`.
- [x] All 13 registered domains appear alphabetically in local production-source QA.
- [x] Domain detail pages, endpoints, categories, incidents, and history render correctly in local production-source QA.
- [x] **Run all now** completes and refreshes the portfolio locally.
- [x] Per-domain **Recheck domain** completes and refreshes the selected detail page locally.
- [x] Concurrent run attempts return HTTP 409 and do not start a second monitor process.
- [x] Acknowledgement notes persist without changing incident severity.
- [x] Scheduled runs appear in the 90-day history.
- [x] History older than 90 days is pruned.
- [x] Private/no-store, noindex, no-referrer, frame-denial, permissions, and CSP headers are present locally.
- [x] Browser-visible output contains no credentials, internal paths, raw IP addresses, or unsanitized command output.
- [x] Phone, tablet, and desktop layouts pass without overflow or controls smaller than 44×44px.
- [x] The domain-health monitor accepts the new intentional proxied hostname.
- [x] Repository `main` and the host service source identify the same release commit.

## Rollback plan

1. Disable or remove the `domains.mattz.cc` Tunnel DNS route.
2. Stop and unload the dashboard LaunchAgent.
3. Remove only the dashboard ingress from the shared Tunnel; leave Jellyfin unchanged.
4. Leave the existing registered-domain monitor and its scheduled alerts running unchanged.
5. Preserve `dashboard/data/` for diagnosis unless Matt explicitly requests deletion.
6. Re-run the domain monitor and verify the pre-deployment route inventory and alert behavior.

## Known operational tradeoffs

- With the recommended architecture, manual actions and fresh history depend on the Mac mini and Cloudflare Tunnel being available.
- Local JSON storage is the smallest change from the tested prototype but is less resilient than D1/KV; it is acceptable for the initial private deployment if the directory is included in normal host backups.
- The dashboard must never become a DNS, registrar, Worker-route, certificate, or service repair console.

## Next conversation

Resume by checking the latest production commit, LaunchAgent/Tunnel health, current monitor result, and the remaining authenticated browser acceptance item before making further changes.
