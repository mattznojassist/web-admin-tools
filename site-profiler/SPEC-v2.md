# Site Profiler v2 — Specification

**Version:** 2.2  
**Date:** 2026-04-02  
**Location:** `Projects/web-admin-tools/site-profiler/site-profile.sh`  
**Builds on:** SPEC.md v1.2 — read that spec FIRST for all v1 implementation details (ANSI handling, output helpers, JSON temp file format with `KEY=value` / `LISTNAME+=value`, portability rules, error handling). This spec only covers what's new/changed in v2.

---

## 1. What's New in v2

- **Scan levels** — `--level quick|standard|deep` controls how much work to do
- **12 new sections** on top of the 14 from v1 (26 total)
- **New checks:** cookies, HTTP/2-3, performance, WAF, subdomains, DNS security, well-known files, JS version detection, API discovery, multi-page crawl, content delivery analysis, accessibility

---

## 2. Scan Levels

New flag: `--level <quick|standard|deep>` (default: `standard`)

### 2.1 Quick (~10-15 seconds)

Minimum viable profile. Fast enough to run in a pipeline.

| Section | ID |
|---------|----|
| DNS Records | `dns` |
| HTTP Response Headers | `headers` |
| Security Headers | `security` |
| SSL/TLS Certificate | `tls` |
| Page Content Analysis | `page` |
| Technology Fingerprints | `tech` |
| IP & Hosting Info | `hosting` |

**7 sections.** Skips: WHOIS (slow), redirects, scripts enumeration, external domains, robots.txt, optional tools, all v2 sections.

### 2.2 Standard (~30-60 seconds) — DEFAULT

Everything from quick, plus deeper analysis. Good balance of speed and coverage.

| Section | ID | New in v2? |
|---------|----|------------|
| *All quick sections* | | |
| WHOIS Summary | `whois` | |
| Redirect Chain | `redirects` | |
| Scripts & Stylesheets | `assets` | |
| External Domains | `externals` | |
| Robots.txt & Sitemap | `robots` | |
| Cookie Analysis | `cookies` | ✅ |
| HTTP/2 & HTTP/3 Detection | `http-version` | ✅ |
| Response Performance Metrics | `perf` | ✅ |
| WAF Detection | `waf` | ✅ |
| DNS Security (DNSSEC/DMARC/SPF) | `dns-security` | ✅ |
| Well-Known Files | `well-known` | ✅ |
| Content Delivery Analysis | `cdn-analysis` | ✅ |
| Accessibility Quick Check | `a11y` | ✅ |
| WhatWeb *(if installed)* | `whatweb` | |
| Nmap *(if installed)* | `nmap` | |

**Up to 22 sections.**

### 2.3 Deep (~60-180 seconds)

Everything from standard, plus expensive/network-heavy checks.

| Section | ID | New in v2? |
|---------|----|------------|
| *All standard sections* | | |
| Subdomain Discovery (crt.sh) | `subdomains` | ✅ |
| JavaScript Version Detection | `js-versions` | ✅ |
| API Endpoint Discovery | `api-discovery` | ✅ |
| Multi-Page Crawl | `crawl` | ✅ |

**Up to 26 sections.**

### Level Override

`--sections` still works and overrides `--level`. If both are provided, `--sections` wins.

`--level` can be combined with `--sections +cookies,subdomains` (additive) to add specific sections on top of a level.

**Parser rule:** If the `--sections` value starts with `+`, it's additive mode (add to current level). Otherwise it's override mode (replaces the level entirely, same as v1). Examples:
- `--level quick --sections +cookies` → quick sections + cookies
- `--level quick --sections cookies,dns` → ONLY cookies and dns (override)
- `--sections dns,tech` → same as v1 (no level, just those sections + dependencies)

**Dependency resolution timing:** Dependencies are resolved AFTER applying additive sections. So `--level quick --sections +crawl` adds crawl, then resolves crawl's dependencies (`page`, `tech`, `robots`), adding any that aren't already in quick. Final set = quick sections + crawl + page + tech + robots (page was already in quick, so no duplication).

---

## 3. New CLI Options

| Flag | Description | Default |
|------|-------------|---------|
| `--level <quick\|standard\|deep>` | Scan depth (see §2) | `standard` |
| `--sections +<list>` | Add sections to current level (prefix with `+`) | — |
| `--crawl-depth <N>` | Pages to follow in multi-page crawl (deep level) | 3 |
| `--crawl-max <N>` | Maximum pages to visit during crawl | 10 |

All v1 flags remain unchanged: `--json`, `--output`, `--quiet`, `--sections`, `--timeout`, `--user-agent`, `--help`, `--version`.

---

## 4. New Sections — Detailed Specifications

### 4.1 Cookie Analysis (`cookies`) — Standard

Capture and analyze all cookies set during page load.

**Tool:** Two sources combined — NO extra HTTP request needed:
1. Add `-c "$TMP_COOKIES"` to the existing page-fetch `curl` command (the one that writes `$TMP_HTML`). This writes a Netscape cookie jar file alongside the page HTML. Gives: name, domain, path, expiry, value. Does NOT include Secure/HttpOnly/SameSite flags.
2. Parse `Set-Cookie` headers from `$TMP_HEADERS` (already captured in headers section) — gives the security flags.

**Match cookies between sources by name+domain.** The cookie jar file is the definitive list of cookies received. The `Set-Cookie` headers provide security flag details.

**Extract and display:**
- Cookie name, domain, path, value (truncated to 40 chars)
- Flags: `Secure`, `HttpOnly`, `SameSite` (from `Set-Cookie` headers — NOT from the cookie jar file)
- Expiry: session vs persistent (with expiry date)
- Classification:
  - **Session/Auth:** `session`, `sess`, `token`, `auth`, `csrf`, `jwt`, `sid`
  - **Tracking:** `_ga`, `_gid`, `_fbp`, `_gcl`, `hubspot`, `_uet`, `_tt_`
  - **Consent:** `cookieconsent`, `CookieControl`, `eupubconsent`, `OptanonConsent`
  - **CDN/Perf:** `__cf`, `__cfduid`, `_vercel`, `akamai`
  - **Other:** anything not matching above categories

**Security warnings:**
- ⚠ Cookie without `Secure` flag
- ⚠ Cookie without `HttpOnly` flag (if session/auth category)
- ⚠ `SameSite=None` without `Secure`
- ⚠ Third-party tracking cookies present

**JSON schema addition:**
```json
"cookies": [
  {
    "name": "_ga",
    "domain": ".example.com",
    "secure": true,
    "httponly": false,
    "samesite": "Lax",
    "category": "tracking",
    "persistent": true,
    "expires": "2028-04-01"
  }
]
```

### 4.2 HTTP/2 & HTTP/3 Detection (`http-version`) — Standard

Probe what HTTP versions the server supports.

**Method:**
```bash
# HTTP/2
H2_STATUS=$(curl -sI --http2 --max-time $TIMEOUT -o /dev/null -w '%{http_version}' "$URL" 2>/dev/null || echo "")

# HTTP/3 (only if curl supports it — check with curl --version | grep HTTP3)
H3_STATUS=$(curl -sI --http3 --max-time $TIMEOUT -o /dev/null -w '%{http_version}' "$URL" 2>/dev/null || echo "")

# ALPN negotiation
ALPN=$(echo | openssl s_client -alpn h2,http/1.1 -connect "$DOMAIN:443" -servername "$DOMAIN" 2>/dev/null | grep "ALPN protocol:" || true)
```

**Display:**
```
  HTTP/1.1: ✓ (baseline)
  HTTP/2:   ✓ (via ALPN: h2)
  HTTP/3:   ✓ (alt-svc: h3=":443")
```

**Also check:** `Alt-Svc` header from the headers section — if it contains `h3=`, HTTP/3 is supported even if curl can't test it.

**Portability notes:**
- `%{http_version}` was added in curl 7.50.0. macOS ships 8.7.1+ so this works.
- `--http3` requires curl compiled with HTTP/3 support (nghttp3/ngtcp2 or quiche). macOS default curl does NOT have this. Always check `curl --version | grep -i http3` first. If unsupported, use `Alt-Svc` header detection only and note "HTTP/3 advertised via Alt-Svc (curl can't verify)."
- `--http2` is widely supported on both macOS and Linux.

**JSON:**
```json
"http_versions": {
  "http1": true,
  "http2": true,
  "http3": true,
  "http3_source": "alt-svc"
}
```

**Q&A Clarification:** If HTTP/3 is advertised via `Alt-Svc` but curl can't verify (no `--http3` support), set `"http3": true` with `"http3_source": "alt-svc"`. The server IS advertising HTTP/3 capability. If curl CAN verify, set `"http3_source": "curl"`. If neither Alt-Svc nor curl confirms, set `"http3": false` and omit `http3_source`.

### 4.3 Response Performance Metrics (`perf`) — Standard

Measure response timing using curl's built-in timing variables.

**Tool:**
```bash
curl -sL -o /dev/null --max-time $TIMEOUT -A "$USER_AGENT" -w \
  'dns_lookup:%{time_namelookup}\ntcp_connect:%{time_connect}\ntls_handshake:%{time_appconnect}\nttfb:%{time_starttransfer}\ntotal:%{time_total}\nsize_download:%{size_download}\nspeed_download:%{speed_download}\nnum_redirects:%{num_redirects}\n' \
  "$URL"
```

**Display:**
```
  DNS Lookup:    0.023s
  TCP Connect:   0.045s
  TLS Handshake: 0.089s
  TTFB:          0.152s
  Total Time:    0.234s
  Download Size: 48,230 bytes (47.1 KB)
  Speed:         206,154 bytes/sec (201.3 KB/s)
  Redirects:     1
```

**Ratings (informational, based on common benchmarks):**
- TTFB < 200ms: ✓ Fast
- TTFB 200-600ms: OK
- TTFB > 600ms: ⚠ Slow
- Total < 1s: ✓ Fast
- Total 1-3s: OK
- Total > 3s: ⚠ Slow

**Notes:**
- These are server-side/network metrics only — not real browser rendering time. State this in the output.
- `%{time_appconnect}` (TLS handshake) returns `0.000000` for HTTP (non-TLS) URLs. Display "N/A" in that case.
- Convert seconds to milliseconds for JSON (multiply by 1000, integer). Display can show seconds with 3 decimal places.

**JSON:**
```json
"performance": {
  "dns_lookup_ms": 23,
  "tcp_connect_ms": 45,
  "tls_handshake_ms": 89,
  "ttfb_ms": 152,
  "total_ms": 234,
  "download_bytes": 48230,
  "speed_bytes_sec": 206154,
  "redirects": 1
}
```

### 4.4 WAF Detection (`waf`) — Standard

Identify Web Application Firewalls from response characteristics.

**Detection Method:** Pattern match on response headers (from existing `$TMP_HEADERS`).

| WAF | Header Signature |
|-----|-----------------|
| Cloudflare WAF | `cf-ray` + `server: cloudflare` (already detected, but note WAF vs CDN) |
| AWS WAF | `x-amzn-waf-` header, `awswaf` in error pages |
| Akamai Kona | `x-akamai-transformed`, `akamaighost` in server header |
| Sucuri | `x-sucuri-id`, `x-sucuri-cache`, server contains `Sucuri` |
| Imperva/Incapsula | `x-iinfo`, `incap_ses_`, `visid_incap_` (in cookies) |
| F5 BIG-IP ASM | `x-waf-status`, `bigipserver` cookie |
| Barracuda | `barra_counter_session` cookie |
| ModSecurity | `server` contains `mod_security` or `NOYB` |
| Fastly WAF | `x-fastly-request-id` + specific error signatures |
| Varnish *(cache/proxy, not WAF)* | `x-varnish`, `via: varnish` |
| DDoS-Guard | `ddos-guard` in server header or cookie |
| StackPath | `x-sp-` headers |

**Also check cookies** (from cookie analysis if available) for WAF-related cookies.

**Display:**
```
  ✓ Cloudflare WAF detected (cf-ray + server header)
  ✓ Varnish cache detected (x-varnish header)
```

**JSON:**
```json
"waf": ["Cloudflare", "Varnish"]
```

### 4.5 DNS Security (`dns-security`) — Standard

Check DNS-level security configurations.

**Checks:**

1. **DNSSEC:**
   ```bash
   dig +dnssec +short "$DOMAIN" 2>/dev/null | grep -q "RRSIG" && echo "DNSSEC: enabled"
   # Or: dig +cd +short "$DOMAIN" vs dig +short "$DOMAIN" — if different, DNSSEC active
   ```

2. **DMARC:**
   ```bash
   DMARC=$(dig +short +time=$TIMEOUT TXT "_dmarc.$DOMAIN" 2>/dev/null)
   ```
   Parse: `p=none` (monitor only) vs `p=quarantine` vs `p=reject` (strict)

3. **SPF (from existing TXT records):**
   Parse SPF record strictness:
   - `+all` — ⚠ Permissive (anyone can send)
   - `~all` — Soft fail (monitor mode)
   - `-all` — ✓ Strict (reject unauthorized)
   - `?all` — Neutral

4. **BIMI:**
   ```bash
   BIMI=$(dig +short +time=$TIMEOUT TXT "default._bimi.$DOMAIN" 2>/dev/null)
   ```
   Shows brand logo URL if configured.

5. **MTA-STS:**
   ```bash
   MTA_STS=$(dig +short +time=$TIMEOUT TXT "_mta-sts.$DOMAIN" 2>/dev/null)
   ```

**Display:**
```
  DNSSEC:   ⚠ Not enabled
  DMARC:    ✓ p=reject (strict)
  SPF:      ✓ -all (hard fail)
  BIMI:     ✓ Brand logo configured
  MTA-STS:  ⚠ Not configured
```

**JSON:**
```json
"dns_security": {
  "dnssec": false,
  "dmarc_policy": "reject",
  "dmarc_raw": "v=DMARC1; p=reject; ...",
  "spf_qualifier": "-all",
  "spf_raw": "v=spf1 include:_spf.google.com -all",
  "bimi": true,
  "mta_sts": false
}
```

### 4.6 Well-Known Files (`well-known`) — Standard

Check for standard well-known endpoints and informational files.

**Files to check (HTTP HEAD or GET, short timeout):**

| Path | Purpose |
|------|---------|
| `/.well-known/security.txt` | Security contact, bug bounty info |
| `/security.txt` | Fallback location for security.txt |
| `/.well-known/change-password` | Password change redirect (browser support) |
| `/.well-known/openid-configuration` | OAuth/OIDC provider config |
| `/humans.txt` | Team/credits info |
| `/ads.txt` | Authorized digital sellers (advertising) |
| `/app-ads.txt` | Mobile app advertising authorization |
| `/.well-known/apple-app-site-association` | iOS universal links |
| `/.well-known/assetlinks.json` | Android app links |

**Method:** `curl -sI --max-time 5 -w '%{http_code}\n%{content_type}' "$URL/<path>"` — check for 200 AND appropriate Content-Type.

**Soft-404 prevention:** Many SPAs return 200 for every URL. Guard against this:
- `security.txt`, `humans.txt`, `ads.txt`, `robots.txt` → must be `text/plain` (not `text/html`)
- `openid-configuration`, `assetlinks.json` → must be `application/json`
- `apple-app-site-association` → must be `application/json` or `application/pkcs7-mime`
- If Content-Type is `text/html` for any of the above, treat as "not found" (soft-404).

For `security.txt` specifically: if found (200 + text/plain), also fetch and display first 10 lines (contains Contact, Policy, Hiring info).

**Display:**
```
  ✓ security.txt (Contact: security@example.com, Bug Bounty: https://...)
  ✓ openid-configuration (OAuth/OIDC provider detected)
  ⚠ humans.txt: not found
  ✓ ads.txt (23 entries)
  ✓ apple-app-site-association (iOS universal links)
  ⚠ assetlinks.json: not found
```

**JSON:**
```json
"well_known": {
  "security_txt": true,
  "security_txt_contact": "security@example.com",
  "change_password": false,
  "openid_configuration": true,
  "humans_txt": false,
  "ads_txt": true,
  "app_ads_txt": false,
  "apple_app_site_association": true,
  "assetlinks_json": false
}
```

**Rate limiting note:** These are 9 HTTP requests. Run them sequentially with short timeouts (5s each) to avoid looking like a scanner. Total additional time: ~10-20s worst case (mostly 404s return fast).

### 4.7 Content Delivery Analysis (`cdn-analysis`) — Standard

Analyze caching and CDN behavior from response headers.

**Extract from existing headers (`$TMP_HEADERS`):**

| Header | What it reveals |
|--------|----------------|
| `CF-Cache-Status` | Cloudflare cache: HIT/MISS/DYNAMIC/BYPASS |
| `X-Cache` | Generic cache: HIT/MISS (used by CloudFront, Varnish, etc.) |
| `X-Cache-Hits` | Varnish: number of cache hits |
| `Age` | Time in cache (seconds) — higher = better caching |
| `Cache-Control` | Caching policy (max-age, no-cache, immutable, etc.) |
| `ETag` | Entity tag for conditional requests |
| `Last-Modified` | Last change date |
| `Vary` | Headers that cause cache variants |
| `X-Served-By` | CDN edge node identifier |
| `X-Edge-Location` | Edge POP location |

**Image optimization check (from HTML):**
- Count images: `<img>` tags
- WebP/AVIF usage: check `srcset` and `src` for modern formats
- Lazy loading: count `loading="lazy"` attributes
- `<picture>` element usage (responsive images)

**Display:**
```
  Cache Status: HIT (Cloudflare)
  Cache-Control: public, max-age=0, must-revalidate
  Age: 342s (cached 5m 42s)
  ETag: present
  Images: 12 total, 8 lazy-loaded, 4 WebP, 0 AVIF
  Responsive images: 3 <picture> elements
```

**JSON:**
```json
"cdn_analysis": {
  "cache_status": "HIT",
  "cache_provider": "Cloudflare",
  "cache_control": "public, max-age=0, must-revalidate",
  "age_seconds": 342,
  "etag": true,
  "images_total": 12,
  "images_lazy": 8,
  "images_webp": 4,
  "images_avif": 0,
  "picture_elements": 3
}
```

### 4.8 Accessibility Quick Check (`a11y`) — Standard

Lightweight accessibility check from static HTML analysis. NOT a replacement for axe/Lighthouse — just quick flags.

**Checks (all from `$PAGE_HTML` / `$FLAT_HTML`):**

| Check | How | Good | Bad |
|-------|-----|------|-----|
| `lang` attribute | `<html lang="...">` | ✓ `lang="en"` | ⚠ Missing |
| Viewport meta | Already extracted in page section | ✓ Present | ⚠ Missing |
| Page title | Already extracted | ✓ Present | ⚠ Missing or empty |
| Heading hierarchy | Check `<h1>` exists, count h1-h6 | ✓ Single `<h1>` | ⚠ Multiple `<h1>` or none |
| Image alt text | Count `<img>` with/without `alt` | ✓ 100% coverage | ⚠ X of Y missing alt |
| Form labels | Count `<input>` without associated `<label>` or `aria-label` | ✓ All labeled | ⚠ X unlabeled inputs |
| Skip navigation | Check for `<a href="#main">` or `role="navigation"` | ✓ Present | ⚠ Missing |
| ARIA landmarks | Count `role="main"`, `role="banner"`, `<main>`, `<nav>`, `<header>`, `<footer>` | ✓ Present | — |
| Focus indicators | Check for `outline: none` / `outline: 0` in inline styles or `<style>` blocks | ⚠ Focus suppressed | ✓ Not suppressed |
| Color contrast | *NOT checked* — requires rendering. Note this in output. |

**Display:**
```
  ✓ Language: en
  ✓ Page title: present
  ✓ Viewport: configured
  ✓ Heading: 1x <h1>, 4x <h2>, 2x <h3>
  ⚠ Images: 3 of 12 missing alt text
  ✓ Form labels: all inputs labeled
  ⚠ Skip nav: not detected
  ✓ Landmarks: <main>, <nav>, <header>, <footer>
  Note: Color contrast not checked (requires rendering)
```

**JSON:**
```json
"accessibility": {
  "lang": "en",
  "has_title": true,
  "has_viewport": true,
  "h1_count": 1,
  "headings": {"h1": 1, "h2": 4, "h3": 2, "h4": 0, "h5": 0, "h6": 0},
  "images_total": 12,
  "images_missing_alt": 3,
  "inputs_total": 5,
  "inputs_unlabeled": 0,
  "skip_nav": false,
  "landmarks": ["main", "nav", "header", "footer"],
  "focus_suppressed": false
}
```

### 4.9 Subdomain Discovery via crt.sh (`subdomains`) — Deep

Query Certificate Transparency logs for subdomains.

**Tool:**
```bash
curl -s "https://crt.sh/?q=%25.${DOMAIN}&output=json" --max-time 30 | head -c 500000
```

**Cap at 500KB** — popular domains can return megabytes of cert data.

**Error handling:** crt.sh sometimes returns HTML error pages when overloaded. Check that the response starts with `[` (valid JSON array). If it starts with `<`, treat as unavailable.

**Parse:** Use `python3` to extract unique `name_value` fields, deduplicate, strip wildcard prefix (`*.`), sort. Cap output at 50 subdomains.

**Display:**
```
  Source: crt.sh (Certificate Transparency)
  Found: 23 unique subdomains
    api.example.com
    app.example.com
    blog.example.com
    cdn.example.com
    dev.example.com
    mail.example.com
    staging.example.com
    www.example.com
    ... (capped at 50)
```

**Note:** crt.sh can be slow (10-30s) and rate-limited. This is why it's deep-only.

**JSON:**
```json
"subdomains": {
  "source": "crt.sh",
  "count": 23,
  "list": ["api.example.com", "app.example.com", ...]
}
```

### 4.10 JavaScript Version Detection (`js-versions`) — Deep

Try to identify specific versions of detected technologies.

**Methods (combine multiple signals):**

1. **Meta generator tag** (already captured): WordPress, Hugo, Drupal often include version
2. **JS filename patterns:**
   - `react.production.min.js` → check for React version comment in first few bytes
   - `jquery-3.7.1.min.js` → version in filename
   - `vue@3.4.21` → version in CDN URL
   - `bootstrap@5.3.2` → version in CDN URL
3. **Known version endpoints:**
   - WordPress: `curl -s "$URL/wp-includes/version.php"` or parse `<meta name="generator" content="WordPress 6.4.3">`
   - Drupal: `curl -s "$URL/core/install.php"` or CHANGELOG.txt
4. **Inline script version markers:**
   - `React.version`, `Vue.version`, `jQuery.fn.jquery`, `angular.version`
   - Search the first 5 external JS files for version comments (first 500 bytes each)

**Implementation:** Download first 2000 bytes of up to 5 external JS files and search for version strings. Use `curl -sL "$JS_URL" --max-time 5 | head -c 2000` (portable, doesn't require range request support). For relative URLs (e.g., `/assets/app.js`), prepend the base URL. This adds ~5 requests with small payloads.

**Display:**
```
  React: 18.2.0 (from inline script)
  Next.js: 14.1.0 (from /_next/static)
  jQuery: 3.7.1 (from filename)
  WordPress: 6.4.3 (from generator meta)
```

**JSON:**
```json
"versions": {
  "React": "18.2.0",
  "Next.js": "14.1.0"
}
```

### 4.11 API Endpoint Discovery (`api-discovery`) — Deep

Look for exposed API endpoints and documentation.

**Checks:**

1. **Well-known API paths** (HEAD request, check for 200):
   - `/api`, `/api/v1`, `/api/v2`
   - `/graphql`, `/graphql/playground`
   - `/swagger.json`, `/swagger-ui.html`
   - `/openapi.json`, `/openapi.yaml`
   - `/api-docs`, `/docs/api`
   - `/_api`, `/v1`, `/v2`

2. **GraphQL introspection** (if `/graphql` returns 200):
   ```bash
   curl -s -X POST "$URL/graphql" -H "Content-Type: application/json" -d '{"query":"{__typename}"}' --max-time 5
   ```
   If it responds with JSON containing `__typename`, GraphQL is exposed.

3. **Parse JS files for API URLs:**
   - Search downloaded JS files (from js-versions) for patterns: `/api/`, `fetch(`, `axios.`, `XMLHttpRequest`, `graphql`
   - Extract URL-like strings

**Display:**
```
  ✓ /graphql: accessible (GraphQL endpoint)
  ⚠ /graphql: introspection enabled
  ✓ /swagger.json: accessible (API documentation exposed)
  ✓ /api/v2: returns 200
  ⚠ /api/v1: returns 200 (old API version still accessible)
```

**Soft-404 prevention:** Many SPAs return 200 for every path. For each endpoint that returns 200, also check `Content-Type`:
- API/GraphQL endpoints should return `application/json` or `application/graphql`
- Swagger/OpenAPI docs should return `application/json` or `application/yaml`
- If Content-Type is `text/html`, it's likely a soft-404 — mark as "not found (soft-404)"

**Rate limiting:** 10-15 HEAD requests max, 5s timeout each. Sequential.

**JSON:**
```json
"api_discovery": {
  "endpoints": [
    {"path": "/graphql", "status": 200, "type": "graphql", "introspection": true},
    {"path": "/swagger.json", "status": 200, "type": "openapi"},
    {"path": "/api/v2", "status": 200, "type": "rest"}
  ]
}
```

### 4.12 Multi-Page Crawl (`crawl`) — Deep

Follow internal links to discover tech that only loads on specific pages.

**Algorithm:**
1. Start from index page (already fetched in `$TMP_HTML`)
2. Extract internal links (`<a href="...">`) — only follow:
   - Absolute paths starting with `/` (e.g., `/about`, `/blog/post-1`)
   - Full URLs matching `$DOMAIN` (e.g., `https://example.com/about`)
   - **Skip:** relative paths without leading `/` (too complex to resolve portably), anchor links (`#`), `mailto:`, `tel:`, `javascript:`, static assets (`.js`, `.css`, `.png`, `.jpg`, `.svg`, `.pdf`, `.zip`)
3. Deduplicate and take first `--crawl-max` entries (alphabetical order — do NOT use `shuf` or `sort -R`, neither is portable to macOS)
4. Fetch up to `--crawl-max` pages (default 10), following up to `--crawl-depth` link hops (default 3)
5. For each page: save to `$TMPDIR/sp-crawl-$$-N.html`, run tech detection against it, collect scripts, note any NEW technologies not found on the index page
6. Track which techs were already found on the index page. Only report genuinely new discoveries per subpage.

**`check_tech` refactoring:** Add an optional mode parameter to `check_tech`. When called with `mode=crawl`:
- Run silently (no `print_ok` / `print_text` calls)
- Don't write to `$TMP_DATA`
- Instead, append found tech names to a temp file (`$TMPDIR/sp-crawl-techs-$$`)
- The crawl section reads that file, diffs against the index page techs, and reports only new ones

When called without a mode (or `mode=normal`), existing v1 behavior is preserved.

**Display:**
```
  Pages crawled: 8 / 10 max
  Depth reached: 2 hops

  New technologies found on subpages:
    /checkout → Stripe (js.stripe.com)
    /login → Auth0 (auth0.com)
    /blog → Disqus (disqus.com)

  All scripts across site: 45 unique
  All external domains: 18 unique
```

**Implementation constraints:**
- Sequential fetches (don't hammer the server)
- 1-second delay between requests (`sleep 1`)
- Respect `robots.txt` Disallow rules from the robots section (if available)
- Total timeout: `--crawl-max * ($TIMEOUT + 1)` seconds
- Store each page in `$TMPDIR/sp-crawl-$$-N.html`

**JSON:**
```json
"crawl": {
  "pages_crawled": 8,
  "max_depth_reached": 2,
  "new_technologies": {
    "/checkout": ["Stripe"],
    "/login": ["Auth0"],
    "/blog": ["Disqus"]
  },
  "all_scripts_count": 45,
  "all_external_domains_count": 18,
  "all_external_domains": ["stripe.com", "auth0.com", "disqus.com", ...]
}
```

---

## 5. Updated Section Dependencies

Additions to the v1 dependency table:

| Section | Depends On | Level |
|---------|-----------|-------|
| `cookies` | *(none)* — does its own curl | standard |
| `http-version` | *(none)* | standard |
| `perf` | *(none)* — does its own curl | standard |
| `waf` | `headers`; `cookies` is **soft dependency** — if cookies ran, also check cookie-based WAF signatures; if not, skip cookie checks silently | standard |
| `dns-security` | `dns` (for SPF from TXT) | standard |
| `well-known` | *(none)* | standard |
| `cdn-analysis` | `headers`, `page` | standard |
| `a11y` | `page` | standard |
| `subdomains` | *(none)* | deep |
| `js-versions` | `page`, `assets`, `tech` | deep |
| `api-discovery` | *(none)* | deep |
| `crawl` | `page`, `tech`, `robots` | deep |

---

## 6. Updated JSON Schema (Full)

The v2 JSON adds these root-level keys to the v1 schema:

```json
{
  // ... all v1 fields ...
  "cookies": [],
  "http_versions": {},
  "performance": {},
  "waf": [],
  "dns_security": {},
  "well_known": {},
  "cdn_analysis": {},
  "accessibility": {},
  "subdomains": {},
  "versions": {},
  "api_discovery": {},
  "crawl": {}
}
```

Each section only appears in the JSON if it was run (based on level/sections).

### 6.1 JSON Encoding for Complex Objects (Q&A Clarification)

The v1 `$TMP_DATA` format (`KEY=value` / `LISTNAME+=value`) can't natively represent arrays of objects. Here's the approach for v2:

**For arrays of objects** (cookies, api_discovery.endpoints): Write each object as a JSON-encoded string on the `+=` line:
```
cookies+={"name": "_ga", "domain": ".example.com", "secure": true, "httponly": false, "samesite": "Lax", "category": "tracking", "persistent": true, "expires": "2028-04-01"}
```

**Update the Python parser:** When a `+=` value starts with `{`, try `json.loads()` on it before appending. If it parses as JSON, append the parsed object (not the string). If it doesn't parse, append as a plain string (existing behavior).

**For `crawl.new_technologies`** (path-keyed map): Don't use dot-delimited keys (paths contain dots). Instead, write as a flat array of objects:
```
crawl_new_techs+={"path": "/checkout", "techs": ["Stripe"]}
```
The Python script assembles these into the final `crawl.new_technologies` dict.

---

## 7. Execution Order

Sections run in this order (optimized for data dependencies):

1. `dns` — needed by hosting, dns-security, tech (MX)
2. `headers` — needed by security, waf, cdn-analysis, tech
3. `page` — fetch HTML, needed by assets, tech, externals, a11y, cdn-analysis, crawl
4. `whois`
5. `security`
6. `tls`
7. `redirects`
8. `cookies`
9. `http-version`
10. `perf`
11. `assets`
12. `tech`
13. `externals`
14. `hosting`
15. `robots`
16. `waf`
17. `dns-security`
18. `well-known`
19. `cdn-analysis`
20. `a11y`
21. `whatweb` (optional)
22. `nmap` (optional)
23. `subdomains` (deep)
24. `js-versions` (deep)
25. `api-discovery` (deep)
26. `crawl` (deep)
27. **Summary** (always last — **always prints to terminal**, even when `--quiet` is set. This is the "quiet mode" output: suppress all sections, show only the summary.)

---

## 8. Summary Section Update

The summary section should show a one-line overview with level indicator:

```
━━━ Summary (standard scan) ━━━
  Domain:        example.com
  IP:            93.184.216.34 (Edgecast, US)
  Server:        nginx/1.25.3
  TLS:           TLSv1.3
  HTTP Versions: 1.1, 2, 3
  CDN:           Cloudflare (cache HIT)
  WAF:           Cloudflare WAF
  TTFB:          152ms (fast)
  Tech:          Next.js, React, Vercel, Google Analytics
  Security:      7/9 headers present
  DNS Security:  DNSSEC ⚠ | DMARC ✓ (reject) | SPF ✓ (-all)
  Cookies:       8 total (3 tracking, 2 session)
  Accessibility: 2 warnings (3 images missing alt, no skip nav)

  Report: /tmp/site-profile-example.com-20260401-235300.txt
  JSON:   /tmp/site-profile-example.com-20260401-235300.json
  Time:   34s
```

---

## 9. Performance Budget

| Level | Sections | HTTP Requests | Expected Time |
|-------|----------|---------------|---------------|
| quick | 7 | ~5 (dns, headers, page, tls, whois-ip) | 10-15s |
| standard | ~22 | ~20 (+ cookies, perf, well-known checks, dns-security) | 30-60s |
| deep | ~26 | ~40 (+ crt.sh, JS downloads, API probes, crawl pages) | 60-180s |

**Hard timeout:** `--timeout` applies per-request. Total script runtime is not capped but can be estimated from above. Add a `--max-time` flag in future if needed.

---

## 10. Testing

Extend v1 test matrix with new sections:

| Test | Verify |
|------|--------|
| `bash site-profile.sh example.com --level quick` | Completes in <20s, only 7 sections |
| `bash site-profile.sh nextjs.org --level standard` | Cookies, perf, HTTP/2-3, WAF, DNS security all populated |
| `bash site-profile.sh github.com --level deep` | Subdomains found via crt.sh, API endpoints discovered |
| `bash site-profile.sh wordpress.org --level deep` | WP version detected in js-versions |
| `bash site-profile.sh queens.mattz.cc --level standard --json` | Valid JSON with all new fields |
| `bash site-profile.sh example.com --level quick --sections +cookies` | Quick + cookies only |

---

## 11. Backward Compatibility

- Running without `--level` defaults to `standard` (slightly more than v1's "all")
- v1 behavior is closest to `--level standard` minus the new v2 sections
- `--sections dns,headers,tech` still works exactly as before
- JSON schema is additive — v1 fields unchanged, new fields added alongside

---

_Spec v2.2 — All 7 implementation Q&A items resolved. Implementation completed in `site-profile.sh` and re-verified on Apr 6, 2026._
