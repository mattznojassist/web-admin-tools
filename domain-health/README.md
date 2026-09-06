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

None.

The prior apex `522` is resolved by an exact Worker route that returns plain text `Hello`. The malformed orphan dashboard DNS record was deleted on 2026-09-04 after explicit approval.

The Jellyfin Cloudflare Tunnel was restored on 2026-09-04 with a persistent launchd connector. Its ingress is limited to Jellyfin, and both the public redirect and `/health` endpoint are required monitor checks.

### Jellyfin connector

- LaunchAgent: `~/Library/LaunchAgents/com.mattznojassist.cloudflared-jellyfin.plist`
- Tunnel config: `~/.cloudflared/config.yml`
- Ingress: `jellyfin.mattz.cc` → `http://127.0.0.1:8096`, followed by a `404` catch-all
- Logs: `~/Library/Logs/cloudflared-jellyfin.out.log` and `~/Library/Logs/cloudflared-jellyfin.err.log`
- Persistence was proved with a controlled connector termination: launchd assigned a new PID and public `/health` returned `Healthy` after restart.

## Schedule and alerts

The OpenClaw job `mattz-domain-health` runs at **9:00 AM and 9:00 PM America/New_York**. It sends Matt a Telegram alert only when a required check fails or a known condition changes unexpectedly. Clean runs remain silent.

The approved proxied-host inventory includes `scalloping.mattz.cc`, which is also checked for a successful HTTPS response.
