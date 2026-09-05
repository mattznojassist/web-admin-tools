# mattz.cc Domain Health

Read-only health checks for the public web surface of `mattz.cc`.

## Checks

- Cloudflare proxied-host inventory and Worker-route drift
- Permanent HTTP-to-HTTPS upgrades preserving the exact path and query
- Expected HTTPS status or Cloudflare Access boundary
- TLS certificate validation and expiry warning threshold
- Required security headers on the supplements site
- Exact approved body content for the plain-text apex root
- Explicitly tracked known issues, reported as warnings without hiding new failures

The monitor never changes DNS, Cloudflare settings, routes, certificates, or services.

## Run

The host wrapper obtains a sanitized DNS/route inventory through the existing protected Cloudflare helper, then runs the checks:

```bash
bash domain-health/run-mattz-domain-health.sh
```

Useful modes:

```bash
ruby domain-health/check-domain-health.rb --validate-config
bash domain-health/run-mattz-domain-health.sh --quiet
bash domain-health/run-mattz-domain-health.sh --json
```

Exit status is `0` when all required checks pass. Known, documented problems are warnings. A new outage, redirect failure, TLS problem, missing security header, or Cloudflare inventory drift exits `1`.

## Current known issues

- `jellyfin.mattz.cc` reaches Cloudflare but its named tunnel is unavailable (`1033`), while Jellyfin itself remains healthy locally.

The prior apex `522` is resolved by an exact Worker route that returns plain text `Hello`. The malformed orphan dashboard DNS record was deleted on 2026-09-04 after explicit approval.

The Jellyfin condition remains visible as a warning pending an explicit access-path decision. It is not treated as a healthy endpoint.

## Schedule and alerts

The OpenClaw job `mattz-domain-health` runs at **9:00 AM and 9:00 PM America/New_York**. It sends Matt a Telegram alert only when a required check fails or a known condition changes unexpectedly. Clean runs and the unchanged known Jellyfin warning remain silent.
