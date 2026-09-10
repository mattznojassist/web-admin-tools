# Production operations

The production dashboard runs as two macOS LaunchAgents:

- `com.mattznojassist.domain-health-dashboard` keeps the loopback Node service running.
- `com.mattznojassist.domain-health-scheduled` runs the deterministic monitor Monday, Wednesday, and Friday at 3:00 PM local time.

The tracked plists are templates. Replace `__HOME__`, `__NODE__`, and `__PROJECT__` only in copies installed under `~/Library/LaunchAgents`. The scheduled template also requires `SET_LOCALLY` to be replaced with the host-local Telegram destination. Never commit the destination or credentials.

Cloudflare Tunnel maps `domains.mattz.cc` to `http://127.0.0.1:4173`. Cloudflare Access protects the entire hostname for Matt only. The existing Jellyfin ingress remains unchanged and the final catch-all remains `http_status:404`.

`cloudflare-access.rb` idempotently creates or verifies the Access application and clones the approved email selector from the existing Matt-only supplements policy. It reads Cloudflare credentials from the protected host credential file and never prints the token or email address.

```bash
ruby dashboard/ops/cloudflare-access.rb
```

## Local checks

```bash
plutil -lint dashboard/ops/*.plist dashboard/ops/*.plist.example
curl --fail --silent http://127.0.0.1:4173/healthz
curl --fail --silent http://127.0.0.1:4173/readyz
launchctl print gui/$(id -u)/com.mattznojassist.domain-health-dashboard
launchctl print gui/$(id -u)/com.mattznojassist.domain-health-scheduled
```

## Rollback

1. Disable the `domains.mattz.cc` Access application or Tunnel DNS route.
2. Remove only the `domains.mattz.cc` ingress rule and reload the existing Tunnel LaunchAgent.
3. Boot out the two domain-health LaunchAgents.
4. Preserve `dashboard/data/` unless deletion is explicitly requested.
