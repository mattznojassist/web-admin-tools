# Domain Health Dashboard — Production Deployment Handoff

Last updated: September 9, 2026

## Purpose

Resume the production deployment of the private domain-health dashboard at `https://mattz.cc/p/domains` without repeating the completed design, implementation, or QA work.

## Current state

- The local prototype is complete and committed to the private `web-admin-tools` repository.
- Verified source baseline: commit `074c68d` on `main`.
- The dashboard covers all 11 registered domains and uses real sanitized monitor output.
- Current verified result: 10 healthy domains, 1 warning, and 0 failures.
- The known warning is `hashbot-next.on-on.ai` serving HTTP instead of redirecting to HTTPS; HTTPS remains healthy.
- The automated suite passes 26/26 tests.
- Browser QA passed at 390px, 768px, and 1200px with no horizontal overflow or undersized controls.
- Production routes, DNS, Cloudflare Access, tunnels, host services, and secrets have not been changed.

## Confirmed product decisions

- Matt-only access through Cloudflare Access.
- Production path: `mattz.cc/p/domains`.
- Static, alphabetical portfolio grid with separate detail pages.
- Registration, DNS, HTTPS, TLS, and Cloudflare status on every domain card.
- Ninety days of history.
- Both **Run all now** and per-domain **Recheck domain** actions.
- Acknowledgements add notes but never hide or reduce issue severity.
- Automatic light/dark mode with a manual override.
- Status and recheck controls only; no remediation or infrastructure mutation controls.

See `SPEC.md`, `CONTRACT.md`, and `QA.md` for the full product, API, and verification contracts. See `IMPROVEMENTS.md` for the prioritized post-prototype hardening backlog that should be reviewed before production implementation.

## Recommended production architecture

1. **Dedicated Cloudflare Worker**
   - Own only `mattz.cc/p/domains*`.
   - Serve the existing dependency-free frontend.
   - Proxy only same-origin dashboard API requests to the protected origin.
   - Remain separate from the supplements Worker and its routes.

2. **Matt-only Cloudflare Access application**
   - Protect the complete `mattz.cc/p/domains*` path, including API endpoints.
   - Reuse Matt's existing identity/email policy where practical.
   - Verify both page and API requests are blocked before authentication.

3. **Loopback-only Mac mini service**
   - Run `dashboard/server.mjs` as a persistent macOS LaunchAgent.
   - Continue binding the Node service to `127.0.0.1` only.
   - Restart automatically after reboot or process failure.
   - Keep sanitized history and acknowledgements in the Git-ignored `dashboard/data/` directory.

4. **Cloudflare Tunnel origin bridge**
   - Connect the Worker to the loopback-only Mac mini service without opening a router port.
   - Use a dedicated origin hostname and service authentication.
   - Store tunnel/service credentials only in the host's secure credential mechanism; never commit them or expose them to browser code.
   - The exact hostname, DNS record, tunnel mapping, and Access/service policy require Matt's explicit approval before creation.

5. **Scheduled history ingestion**
   - Keep the registered-domain monitor schedule at Monday, Wednesday, and Friday at 3:00 PM Eastern.
   - Update the scheduled workflow so each completed run also writes a sanitized dashboard snapshot.
   - Preserve the existing Telegram alert behavior.
   - Without this connection, the 90-day dashboard history contains only manually triggered runs.

## Alternative deployment choices

1. **Full dashboard through Cloudflare Tunnel — recommended**
   - Preserves Run all, per-domain rechecks, acknowledgements, and scheduled history.
   - Depends on the Mac mini and tunnel being online.

2. **Read-only Worker dashboard**
   - Simpler deployment with published snapshots.
   - Removes or disables Run all, per-domain rechecks, and live acknowledgement writes.

3. **Cloudflare D1/KV-backed dashboard plus runner bridge**
   - More resilient hosted history and state.
   - Requires a larger backend/storage adaptation; the Mac mini bridge is still needed to execute the monitor.

## Approval gates

Obtain Matt's explicit approval for the following exact changes before applying them:

- Deployment architecture choice; option 1 is recommended.
- Dedicated origin hostname and resulting DNS record.
- Cloudflare Tunnel creation or mapping.
- Worker route `mattz.cc/p/domains*`.
- Cloudflare Access application and Matt-only policy.
- LaunchAgent installation and scheduled-job integration.

Do not ask Matt to paste credentials into chat. Use the existing host-owned secure credential setup.

## Implementation sequence

1. Confirm the architecture choice and exact Cloudflare changes with Matt.
2. Pull `main`, confirm commit `074c68d` or review any newer commits, and ensure the worktree is clean except for known unrelated files.
3. Run the existing test and syntax suites.
4. Add the production Worker adapter without changing the dashboard API contract.
5. Add a LaunchAgent definition and operational documentation for the loopback Node service.
6. Connect scheduled monitor results to the sanitized 90-day history store.
7. Locally prove startup, restart, run locking, history pruning, acknowledgement persistence, and failure recovery.
8. Run the repository safety precheck, inspect staged files, commit, and push.
9. After approval, create the exact Tunnel/DNS mapping, Worker route, and Access policy.
10. Deploy the exact pushed commit and complete live acceptance testing.
11. Update the domain monitor's expected Cloudflare/route inventory so the intentional production resources do not create warnings.
12. Commit and push any deployment-manifest or documentation changes.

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

- [ ] Unauthenticated page request is redirected to or blocked by Cloudflare Access.
- [ ] Unauthenticated API requests cannot read data or trigger runs.
- [ ] Matt can authenticate and load the portfolio at `/p/domains`.
- [ ] All 11 registered domains appear alphabetically.
- [ ] Domain detail pages, endpoints, categories, incidents, and history render correctly.
- [ ] **Run all now** completes and refreshes the portfolio.
- [ ] Per-domain **Recheck domain** completes and refreshes the selected detail page.
- [ ] Concurrent run attempts return HTTP 409 and do not start a second monitor process.
- [ ] Acknowledgement notes persist without changing incident severity.
- [ ] Scheduled runs appear in the 90-day history.
- [ ] History older than 90 days is pruned.
- [ ] Private/no-store, noindex, no-referrer, frame-denial, permissions, and CSP headers are present.
- [ ] Browser-visible output contains no credentials, internal paths, raw IP addresses, or unsanitized command output.
- [ ] Phone, tablet, and desktop layouts pass without overflow or controls smaller than 44×44px.
- [ ] The domain-health monitor accepts the new intentional Worker route and origin hostname.
- [ ] Repository `main`, deployed Worker source, and host service source identify the same release commit.

## Rollback plan

1. Disable or remove the dedicated `mattz.cc/p/domains*` Worker route.
2. Stop and unload the dashboard LaunchAgent.
3. Disable the dedicated Tunnel mapping/origin hostname.
4. Leave the existing registered-domain monitor and its scheduled alerts running unchanged.
5. Preserve `dashboard/data/` for diagnosis unless Matt explicitly requests deletion.
6. Re-run the domain monitor and verify the pre-deployment route inventory and alert behavior.

## Known operational tradeoffs

- With the recommended architecture, manual actions and fresh history depend on the Mac mini and Cloudflare Tunnel being available.
- Local JSON storage is the smallest change from the tested prototype but is less resilient than D1/KV; it is acceptable for the initial private deployment if the directory is included in normal host backups.
- The dashboard must never become a DNS, registrar, Worker-route, certificate, or service repair console.

## Next conversation

Ask Matt to choose the deployment architecture. Recommend:

**1. Full dashboard via Cloudflare Tunnel**, retaining manual rechecks and acknowledgements.

After that choice, present the exact proposed origin hostname, DNS record, Worker route, and Access policy for explicit approval before changing Cloudflare.
