# Registered Domain Health

Read-only health checks for every domain in Matt's Cloudflare Registrar account and the public web surfaces configured in the visible Cloudflare zones.

## Checks

- Registered-domain inventory drift
- Registration expiration, auto-renew, registrar lock, and authoritative nameservers
- Cloudflare zone status, proxied-host inventory, and Worker-route drift
- Permanent HTTP-to-HTTPS upgrades preserving the exact path and query
- Expected HTTPS status or Cloudflare Access boundary
- TLS certificate validation and expiry warning threshold
- Required security headers on the supplements site
- Exact approved body content for the plain-text apex root
- Explicitly tracked known issues, reported as warnings without hiding new failures

The monitor never changes registrations, DNS, Cloudflare settings, routes, certificates, or services.

## Coverage

The registered-domain inventory currently contains 13 domains:

- `hashbot.ai`
- `iah2027.com`
- `mattz.cc`
- `mattznoj.ai`
- `mattznoj.com`
- `mattznoj.me`
- `mattznojassist.com`
- `notoe.ai`
- `notoe.org`
- `o2h3.cc`
- `o2h3.org`
- `on-on.ai`
- `znoj.net`

All 13 receive registrar, expiry, auto-renew, lock, and public nameserver checks. Twelve also have DNS zones visible to the protected multi-zone token and receive zone/inventory checks. `iah2027.com` is present in the registrar inventory but has no visible zone or web target in that token's zone inventory. `mattznoj.ai` has an active zone with no web targets yet, so it receives registration, nameserver, zone-state, DNS-inventory, and Worker-route checks until the professional site is deployed.

Web checks cover the active apex or subdomain sites across `hashbot.ai`, `mattz.cc`, `mattznojassist.com`, `notoe.ai`, `notoe.org`, `o2h3.cc`, `o2h3.org`, `on-on.ai`, and `znoj.net`. The four legacy `notoe.org` surfaces are checked for exact permanent redirects to their `notoe.ai` equivalents. Registered domains without web DNS are still covered by the registration and nameserver checks.

## Run

The host wrapper obtains a sanitized DNS/route inventory through the existing protected Cloudflare helper, then runs the checks:

```bash
bash domain-health/run-registered-domain-health.sh
```

Useful modes:

```bash
ruby domain-health/check-domain-health.rb --config domain-health/targets-all.json --validate-config
bash domain-health/run-registered-domain-health.sh --quiet
bash domain-health/run-registered-domain-health.sh --json
```

Exit status is `0` when all required checks pass. Known, documented problems are warnings. A new outage, redirect failure, TLS problem, missing security header, or Cloudflare inventory drift exits `1`.

## Current known issues

`hashbot-next.on-on.ai` currently serves HTTP with status 200 instead of permanently redirecting to HTTPS. HTTPS itself returns 200 with a valid certificate. The monitor records this as a known warning and will fail if the condition changes unexpectedly.

The prior apex `522` is resolved by an exact Worker route that returns plain text `Hello`. The malformed orphan dashboard DNS record was deleted on 2026-09-04 after explicit approval.

The Jellyfin Cloudflare Tunnel was restored on 2026-09-04 with a persistent launchd connector. Its ingress is limited to Jellyfin, and both the public redirect and `/health` endpoint are required monitor checks.

### Jellyfin connector

- LaunchAgent: `~/Library/LaunchAgents/com.mattznojassist.cloudflared-jellyfin.plist`
- Tunnel config: `~/.cloudflared/config.yml`
- Ingress: `jellyfin.mattz.cc` → `http://127.0.0.1:8096`, followed by a `404` catch-all
- Logs: `~/Library/Logs/cloudflared-jellyfin.out.log` and `~/Library/Logs/cloudflared-jellyfin.err.log`
- Persistence was proved with a controlled connector termination: launchd assigned a new PID and public `/health` returned `Healthy` after restart.

## Schedule and alerts

The deterministic LaunchAgent `com.mattznojassist.domain-health-scheduled` runs at **3:00 PM America/New_York every Monday, Wednesday, and Friday**. It sends Matt a Telegram alert only when a required check fails or a known condition changes unexpectedly. Clean runs remain silent.

The approved proxied-host inventory includes `scalloping.mattz.cc`, which is also checked for a successful HTTPS response.
