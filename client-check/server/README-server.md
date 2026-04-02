# Client Check Server (API)

Express.js backend that complements the static client checker. It adds IP/network intelligence, DNS/domain diagnostics, security checks, performance probes, and report compilation to turn client-collected data into ticket-ready output.

## Getting Started
```bash
cd server
npm install
npm start
```
- Listens on `PORT` (default `4000`).
- CORS is currently permissive (`origin: '*'`); tighten for production. The server trusts `X-Forwarded-*` headers when behind proxies.
- Development: `npm run dev` (nodemon).

## Configuration
- **Port:** `PORT` (default `4000`).
- **IP lookup provider:** `IPLOOKUP_API_URL` (or `IPINFO_API_URL`), `IPLOOKUP_API_KEY` (or `IPINFO_API_KEY`), `IPLOOKUP_API_KEY_PARAM` (default `token`), `IPLOOKUP_API_KEY_HEADER` (optional header-based auth), `IPLOOKUP_TIMEOUT_MS` (default `4000`).
- **Threat lookup provider (optional):** `THREATLOOKUP_API_URL`, `THREATLOOKUP_API_KEY`, `THREATLOOKUP_API_KEY_PARAM` (default `apikey`), `THREATLOOKUP_API_KEY_HEADER`, `THREATLOOKUP_TIMEOUT_MS` (default `4000`).
- If provider URLs are omitted, the related endpoints return graceful diagnostics (`note: ...`) instead of errors.

## API overview
Base path: `/api`

### Health & request introspection
- **GET `/api/health`** — uptime/status.
  ```bash
  curl http://localhost:4000/api/health
  ```
  ```json
  {"status":"ok","uptimeSeconds":12.3,"timestamp":"2026-02-07T18:51:00.000Z"}
  ```
- **GET `/api/request-info`** — echoes limited request details.
  ```bash
  curl http://localhost:4000/api/request-info
  ```
  ```json
  {"ip":"203.0.113.10","method":"GET","path":"/api/request-info","headers":{"host":"localhost:4000","user-agent":"curl/8.0.1"}}
  ```

### IP & network intelligence
Base: `/api/ip-info`
- **GET `/api/ip-info`** — GeoIP/ASN/proxy hints (provider-backed, best-effort).
  ```bash
  curl http://localhost:4000/api/ip-info
  ```
  ```json
  {"ip":"203.0.113.10","geo":{"country":"US","region":"California","city":"San Francisco"},"asn":{"asn":"AS1234","name":"Example ISP"},"proxyHints":{"vpn":false,"proxy":false},"note":null}
  ```
  If unconfigured: `{ "geo": null, "asn": null, "proxyHints": null, "note": "ipLookupProvider: not configured" }`.

### DNS & domain tools
Base: `/api/dns`
- **GET `/api/dns/lookup?host=example.com`** — A/AAAA/CNAME/MX/NS/TXT with partial-failure notes.
  ```bash
  curl "http://localhost:4000/api/dns/lookup?host=example.com"
  ```
  ```json
  {"host":"example.com","records":{"A":["93.184.216.34"],"AAAA":[],"MX":[{"exchange":"mx.example.com","priority":10}]},"meta":{"note":null}}
  ```
- **GET `/api/dns/propagation?host=example.com`** — compares A/AAAA answers across public resolvers.
  ```bash
  curl "http://localhost:4000/api/dns/propagation?host=example.com"
  ```
  ```json
  {"host":"example.com","resolvers":[{"resolver":"Cloudflare","A":["93.184.216.34"]},{"resolver":"Google","A":["93.184.216.34"],"errors":["AAAA: ENODATA"]}],"meta":{"note":"Best-effort propagation check."}}
  ```

### Security tools
Base: `/api/security`
- **GET `/api/security/https-check?url=https://example.com`** — TLS/cert + common security headers (optional `port` override).
  ```bash
  curl "http://localhost:4000/api/security/https-check?url=https://example.com"
  ```
  ```json
  {"target":{"url":"https://example.com/","port":443},"tls":{"protocol":"TLSv1.3"},"certificate":{"subjectCN":"www.example.org","issuer":"Example CA"},"securityHeaders":{"strict-transport-security":"max-age=63072000","x-frame-options":"SAMEORIGIN"},"meta":{"checkedAt":"2026-02-07T20:00:00.000Z"}}
  ```
- **GET `/api/security/port-scan?host=example.com&ports=80,443`** — lightweight TCP connect scan (defaults to a small common list when omitted).
  ```bash
  curl "http://localhost:4000/api/security/port-scan?host=example.com&ports=80,443"
  ```
  ```json
  {"host":"example.com","ports":[{"port":80,"status":"open"},{"port":443,"status":"open"}],"meta":{"note":"Best-effort only."}}
  ```
- **GET `/api/security/threat-check?host=example.com`** — optional provider-based threat/blacklist lookup.
  ```bash
  curl "http://localhost:4000/api/security/threat-check?host=example.com"
  ```
  ```json
  {"host":"example.com","listed":false,"sources":["ExampleList"],"riskScore":null,"note":null}
  ```
  If unconfigured: `{ "note": "threatLookupProvider: not configured" }`.

### Performance & audit
Base: `/api/perf`
- **GET `/api/perf/http-check?url=http://example.com`** — redirect chain + per-hop timings and cache/compression hints.
  ```bash
  curl "http://localhost:4000/api/perf/http-check?url=http://example.com"
  ```
  ```json
  {"target":{"input":"http://example.com"},"chain":[{"url":"http://example.com/","statusCode":301,"isRedirect":true},{"url":"https://example.com/","statusCode":200,"isRedirect":false}],"final":{"compression":"gzip","cache":{"isCacheable":true}},"meta":{"totalHops":2}}
  ```
- **GET `/api/perf/lighthouse-stub?url=https://example.com`** — URL validation only; returns a stub with guidance.
  ```bash
  curl "http://localhost:4000/api/perf/lighthouse-stub?url=https://example.com"
  ```
  ```json
  {"notImplemented":true,"message":"Lighthouse integration placeholder","target":{"input":"https://example.com","normalized":"https://example.com/"}}
  ```

### URL check (combined)
Base: `/api`
- **GET `/api/check-url?url=https://example.com`** — runs DNS lookup (host), HTTPS check (if URL is https), and HTTP perf check in parallel; returns one object with `targetUrl`, `dnsInfo`, `securityInfo`, `perfInfo`. Useful for the client "Check this URL" flow.
  ```bash
  curl "http://localhost:4000/api/check-url?url=https://example.com"
  ```
  ```json
  {"targetUrl":"https://example.com/","dnsInfo":{"host":"example.com","records":{"A":["93.184.216.34"]}},"securityInfo":{...},"perfInfo":{...}}
  ```

### Reporting & export
Base: `/api/report`
- **POST `/api/report/compile`** — combine any subset of client/IP/DNS/security/perf data into JSON + plain text. Body may include `targetUrl`, `clientInfo` (with optional `clientErrors`, `resourceSummary`, `webVitals`), `ipInfo`, `dnsInfo`, `securityInfo`, `perfInfo`, `notes`. Schema version 1.1.0. Optional `?format=pdf` returns a `501` stub for future PDF rendering.
  ```bash
  curl -X POST http://localhost:4000/api/report/compile \
    -H "Content-Type: application/json" \
    -d '{"clientInfo":{"browser":{"name":"Chrome"}},"targetUrl":"https://example.com","notes":["User reports slowness"]}'
  ```
  ```json
  {"json":{"schemaVersion":"1.1.0","clientInfo":{...},"targetUrl":"https://example.com","notes":["User reports slowness"]},"text":"Client Check Diagnostic Report..."}
  ```

## Deployment
### Simple Node/VPS
```bash
cd server
npm install
PORT=4000 IPLOOKUP_API_URL=... THREATLOOKUP_API_URL=... npm start
```
- Suitable for a small VPS or behind a reverse proxy. Keep `PORT` aligned with your process manager/service file.
- Adjust CORS and trusted proxy settings for production as needed.

### Docker
```bash
cd server
# Build image
docker build -t client-check-server .
# Run container (example)
docker run --rm -p 4000:4000 \
  -e PORT=4000 \
  -e IPLOOKUP_API_URL="https://ipinfo.io/{ip}" \
  client-check-server
```
The container exposes `4000` by default; override `PORT` and provider env vars as needed.
