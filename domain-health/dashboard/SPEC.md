# Private Domain Health Dashboard Specification

## Product goal

Provide Matt with a private, mobile-first view of the health of every registered domain, without turning the monitor into a configuration or repair console.

## Confirmed decisions

1. Access is private to Matt through Cloudflare Access.
2. The landing page leads with the full registered-domain portfolio.
3. The layout is static, simple, and minimal.
4. Every domain card shows Registration, DNS, HTTPS, TLS, and Cloudflare status.
5. Cards open separate domain detail pages.
6. Detail pages retain and display 90 days of check history.
7. Provide both **Run all now** and **Recheck domain** actions.
8. Prevent overlapping runs and show progress and completion states.
9. Use four states: Healthy, Warning, Failure, and No recent data.
10. Pair every status color with an icon and visible text.
11. Show history as a compact status strip followed by warnings and failures only.
12. Known issues may be acknowledged with a note, but remain visible, counted, and monitored.
13. Keep the domain grid alphabetically ordered.
14. Above the grid, show overall status, last run, next scheduled run, Run all now, and counts for all four states.
15. Follow the device light/dark preference and provide a small manual override toggle.
16. Detail pages provide status, acknowledgement notes, and recheck only—no remediation links, commands, or configuration controls.
17. The intended production route is `https://mattz.cc/p/domains`.

## Information architecture

### Portfolio page

- Compact header and theme toggle
- Overall status bar
  - Overall state
  - Healthy, Warning, Failure, and No recent data counts
  - Last completed run
  - Next scheduled run
  - Run all now
- Fixed alphabetical domain grid
- One card per registered domain
- Five consistent status rows per card

### Domain detail page

- Back link to the portfolio
- Domain name, overall state, last check, and Recheck domain
- Registration, DNS, HTTPS, TLS, and Cloudflare status rows
- Checked endpoints and individual results
- 90-day run strip
- Warning/failure incident list only
- Optional acknowledgement note attached to an incident

## State rules

- **Failure**: one or more required checks failed.
- **Warning**: no failure, but one or more known or non-blocking warnings remain.
- **Healthy**: all checks that apply to the domain passed.
- **No recent data**: no completed run is available within the freshness window.
- A category that does not apply may display **No recent data** without making an otherwise checked domain unhealthy.
- Overall portfolio state is the worst current domain state.

## Interaction rules

- Only one monitor process may run at a time.
- A duplicate action is disabled while a run is in progress.
- A domain recheck uses the same atomic registered-domain monitor execution, then refreshes the selected domain and portfolio data.
- Completion and failure messages use an `aria-live` region.
- Acknowledging a warning never removes it or changes its severity.

## Mobile and accessibility requirements

- Start at 320px; enhance at wider breakpoints.
- Interactive targets are at least 44×44px with 8px spacing.
- Root text is at least 16px with 1.5 body line height.
- Use `dvh`/`svh`, safe-area insets, and `viewport-fit=cover`.
- Provide visible keyboard focus, button active states, semantic headings, and reduced-motion support.
- Never depend on hover or color alone.
- Domain cards retain DOM order and do not move when their status changes.

## Privacy and security

- Production content is protected by Cloudflare Access for Matt only.
- Responses use private/no-store caching, noindex, no-referrer, frame denial, and a restrictive CSP.
- Dashboard data contains sanitized check results only; credentials and raw Cloudflare record contents are never stored in browser-visible data.
- Manual-run endpoints are same-origin, authenticated, and reject concurrent requests.
- No DNS, registrar, Worker-route, or service mutation is available from this dashboard.

## Production architecture boundary

The local prototype can invoke the existing host monitor directly. Production manual rechecks require an authenticated bridge from the private Worker route to the host runner or a separately approved execution design. No production route, Cloudflare Access policy, secret, tunnel, or DNS change is authorized by this specification alone.
