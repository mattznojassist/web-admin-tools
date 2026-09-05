# TODO — mattz.cc Domain Health

## Completed

- [x] Inventory proxied web hostnames and Worker routes without exposing Cloudflare credentials.
- [x] Check exact HTTP-to-HTTPS upgrades.
- [x] Check expected HTTPS status, TLS validity/expiry, Access behavior, and security headers.
- [x] Detect unexpected or missing proxied hosts and Worker-route drift.
- [x] Track the three pre-existing endpoint problems as explicit warnings.
- [x] Replace the apex `522` with an exact plain-text `Hello` Worker route.
- [x] Delete the malformed orphan dashboard DNS record after Matt's explicit approval.
- [x] Schedule twice-daily failure/change-only Telegram monitoring.

## Next

- [ ] Confirm whether `jellyfin.mattz.cc` should use Cloudflare Tunnel or remain retired in favor of Tailscale access.
- [ ] Re-evaluate DNSSEC and HSTS only after the domain inventory is clean.
