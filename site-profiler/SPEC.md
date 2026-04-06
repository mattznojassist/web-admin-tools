# Site Profiler — Script Specification

**Version:** 1.2  
**Date:** 2026-04-01  
**Location:** `Projects/web-admin-tools/site-profiler/site-profile.sh`

---

## 1. Purpose

A single shell script that takes a URL and produces a comprehensive profile of the target website. Chains multiple passive reconnaissance techniques — DNS, HTTP headers, TLS, content analysis, technology fingerprinting, hosting intelligence — into one structured report.

**Not a vulnerability scanner.** This is information gathering only. No active exploitation, no brute-forcing, no auth bypass attempts.

---

## 2. Usage

```bash
bash site-profile.sh <url> [options]

# Examples
bash site-profile.sh https://example.com
bash site-profile.sh example.com --json
bash site-profile.sh example.com --json --output ~/reports
bash site-profile.sh example.com --quiet          # summary only
bash site-profile.sh example.com --sections dns,headers,tech
```

### Options

| Flag | Description | Default |
|------|-------------|---------|
| `--json` | Also produce JSON output file | off |
| `--output <dir>` | Save reports to this directory | `/tmp/` |
| `--quiet` | Print summary section only to terminal (all sections still run and save to report file) | off |
| `--sections <list>` | Comma-separated list of sections to run (see §4). Auto-includes dependencies (see §4.15). | all |
| `--timeout <sec>` | Per-request timeout for curl and dig (see §6 for scope) | 15 |
| `--user-agent <str>` | Custom User-Agent string | Chrome 130 UA |
| `--help`, `-h` | Print usage and exit | — |
| `--version` | Print script version and exit | — |

### Input Normalization

- **Bare domain** (`example.com`) → try `https://` first; if curl gets a connection error (exit code 7 or 35), retry with `http://`
- **Explicit protocol** (`http://example.com`) → respect it as-is. Do NOT override to HTTPS when user explicitly provided `http://`.
- Trailing slashes stripped for consistency
- Domain extracted by stripping protocol, path, port, auth
- **Validation:** Domain must contain at least one dot. Reject obviously invalid input (empty, whitespace-only, bare IP without port context is OK).

---

## 3. Output

### 3.1 Terminal (stdout)

Colored, sectioned output. Each section has a header bar:
```
━━━ Section Name ━━━
```

Findings use prefixed indicators:
- `✓` — present / detected (green)
- `⚠` — missing / warning (yellow)
- **Bold key:** value (key-value pairs)
- Indented lines for lists (4 spaces)

### 3.2 Text Report

Plain-text mirror of terminal output with ANSI codes stripped, saved automatically:
- Default: `/tmp/site-profile-<domain>-<YYYYMMDD-HHMMSS>.txt`
- Custom: `<output-dir>/<domain>-<YYYYMMDD-HHMMSS>.txt`

**ANSI stripping approach:** Output helper functions should write colored text to stdout and stripped text to the report file. Use `sed 's/\x1b\[[0-9;]*m//g'` to strip ANSI when writing to file. Do NOT use `exec > >(tee ...)` — it races on macOS. Instead, each output helper (`section`, `kv`, `ok`, `warn`, `indent`) should explicitly write to both stdout (with color) and append to `$REPORT` (stripped).

### 3.3 JSON Report (optional, `--json`)

Structured JSON file with all collected data, saved alongside the text report.

**JSON generation approach:** Do NOT interpolate bash variables into a Python heredoc — page titles, descriptions, and other scraped content will contain quotes, backticks, and special characters that break string interpolation. Instead:
1. Each section appends its raw data to a temp file (e.g., `$TMPDIR/sp-data-$$`) using **prefixed keys** to distinguish fields and list items. Format:
   - Scalar values: `KEY=value` (one per line), e.g., `TITLE=Example Domain`
   - List items: `LISTNAME+=value` (one item per line), e.g., `SCRIPT+=/assets/app.js`
   - This makes parsing unambiguous — the Python/jq script splits on first `=`, groups `+=` items into arrays.
2. At the end, a single Python script reads that temp file and builds the JSON.
3. Alternative: if `jq` is available (check with `command -v`), use `jq -n` with `--arg` flags to safely build JSON without Python. Fall back to Python if `jq` missing.

**JSON nesting:** Keep `inline_markers` and `inline_script_count` at the root level as shown in the schema. The schema is intentionally flat for simplicity — don't add extra nesting objects.

Schema:

```json
{
  "url": "https://example.com",
  "domain": "example.com",
  "timestamp": "2026-04-01T23:00:00Z",
  "dns": {
    "a": ["93.184.216.34"],
    "aaaa": ["2606:2800:220:1:248:1893:25c8:1946"],
    "cname": [],
    "mx": ["10 mail.example.com."],
    "txt": ["v=spf1 ..."],
    "ns": ["ns1.example.com.", "ns2.example.com."]
  },
  "whois": {
    "registrar": "...",
    "created": "...",
    "expires": "...",
    "nameservers": ["..."]
  },
  "http": {
    "status_code": 200,
    "server": "cloudflare",
    "powered_by": "",
    "via": "",
    "headers": { "key": "value" }
  },
  "security_headers": {
    "strict_transport_security": "max-age=31536000",
    "content_security_policy": "...",
    "x_content_type_options": "nosniff",
    "x_frame_options": "DENY",
    "referrer_policy": "strict-origin-when-cross-origin",
    "permissions_policy": "..."
  },
  "tls": {
    "version": "TLSv1.3",
    "subject": "CN=example.com",
    "issuer": "C=US, O=Let's Encrypt, CN=E6",
    "not_before": "2026-03-01",
    "not_after": "2026-05-30",
    "san": ["example.com", "www.example.com"]
  },
  "redirect_chain": [
    { "url": "http://example.com", "status": 301 },
    { "url": "https://example.com", "status": 200 }
  ],
  "page": {
    "title": "Example Domain",
    "description": "...",
    "generator": "",
    "viewport": "width=device-width, initial-scale=1",
    "og_type": "website",
    "og_image": ""
  },
  "scripts": ["/assets/app.js", "https://cdn.example.com/lib.js"],
  "stylesheets": ["/assets/style.css"],
  "technologies": ["Cloudflare", "Vite", "React"],
  "external_domains": ["cdn.example.com", "fonts.googleapis.com"],
  "inline_script_count": 5,
  "inline_markers": ["dataLayer", "gtag"],
  "hosting": {
    "ip": "93.184.216.34",
    "reverse_dns": "...",
    "organization": "Edgecast Inc.",
    "asn": "AS15133",
    "netname": "EDGECAST",
    "country": "US"
  },
  "robots_txt": { "found": true, "sitemap_url": "https://example.com/sitemap.xml" }
}
```

---

## 4. Sections

Each section is independently runnable via `--sections`. Section IDs in parentheses.

### 4.1 DNS Records (`dns`)

Query and display:
- **A** — IPv4 addresses
- **AAAA** — IPv6 addresses
- **CNAME** — Canonical name (reveals CDN/proxy like Cloudflare, AWS)
- **MX** — Mail servers (reveals email provider: Google Workspace, Microsoft 365, etc.)
- **TXT** — SPF, DKIM, DMARC, domain verification tokens (Google, Facebook, etc.)
- **NS** — Nameservers (reveals DNS provider)

**Tool:** `dig +short <TYPE> <domain>`

**Side effect:** Stores first A record as `$IP` for use in later sections. If no A record exists, fall back to first AAAA record. Both `whois` and `dig -x` handle IPv6 addresses on macOS and Linux. If domain is a CNAME with no direct A/AAAA in the short answer, resolve the CNAME target's A record instead.

### 4.2 WHOIS Summary (`whois`)

Extract from domain WHOIS:
- Registrar name
- Creation date
- Expiration date
- Last updated date
- Nameservers
- Registrant organization (if not privacy-protected)
- Registrant country
- DNSSEC status

**Tool:** `whois <domain>` → grep for relevant fields

### 4.3 HTTP Response Headers (`headers`)

Follow redirects and capture final response headers. Display all headers, then extract and highlight:
- `Server` — web server software (nginx, Apache, cloudflare, etc.)
- `X-Powered-By` — backend framework (Express, PHP, ASP.NET, etc.)
- `Via` — proxy chain
- `X-Cache` / `X-Cache-Hits` — caching layer
- `CF-Ray` — Cloudflare indicator
- `X-Vercel-Id` — Vercel indicator
- `X-Amz-*` — AWS indicator
- `X-GitHub-Request-Id` — GitHub Pages indicator

**Tool:** `curl -sI -L --max-time $TIMEOUT --max-redirs 5 <url>`

### 4.4 Security Headers (`security`)

Check presence and value of:

| Header | Impact |
|--------|--------|
| `Strict-Transport-Security` | HTTPS enforcement |
| `Content-Security-Policy` | XSS/injection protection |
| `X-Content-Type-Options` | MIME sniffing prevention |
| `X-Frame-Options` | Clickjacking protection |
| `X-XSS-Protection` | Legacy XSS filter |
| `Referrer-Policy` | Referrer leakage control |
| `Permissions-Policy` | Feature restrictions (camera, mic, etc.) |
| `Cross-Origin-Opener-Policy` | Cross-origin isolation |
| `Cross-Origin-Resource-Policy` | Resource sharing control |

Mark each as ✓ (present + value) or ⚠ (missing).

### 4.5 SSL/TLS Certificate (`tls`)

Extract via openssl:
- Subject (CN)
- Issuer (CA)
- Valid from / to
- Subject Alternative Names (SAN)
- TLS protocol version (via curl)

**Tool:** `openssl s_client` piped to `openssl x509`, plus `curl -w '%{ssl_version}'`

### 4.6 Redirect Chain (`redirects`)

Trace the full redirect path from input URL to final destination:
- Each hop: URL → HTTP status code
- Total redirect count
- Note HTTP→HTTPS upgrades, www→apex (or vice versa), path redirects

**Tool:** `curl -sIL` and parse the multi-response output. Each redirect produces a new set of headers in the output. Parse each `HTTP/` status line and its `Location:` header to build the chain. `curl -w '%{num_redirects} %{url_effective}'` gives the final summary.

**Implementation note:** `curl -w` only fires once at the end — it does NOT give per-hop data. To get per-hop info, parse the raw `-sIL` header output by splitting on `HTTP/` status lines.

### 4.7 Page Content Analysis (`page`)

Fetch the rendered HTML and extract:
- `<title>` tag
- `<meta name="description">` content
- `<meta name="generator">` content (WordPress, Hugo, etc.)
- `<meta name="viewport">` (mobile responsiveness indicator)
- Open Graph tags: `og:type`, `og:image`, `og:site_name`
- Twitter Card tags: `twitter:card`, `twitter:site`
- `<link rel="canonical">` (canonical URL)
- Favicon path
- Language (`<html lang="...">`)

**Tool:** `curl -sL` with realistic User-Agent, then grep/sed extraction

**Implementation note on meta tag parsing:** Meta tags can have `name` before or after `content` — handle both orderings:
- `<meta name="description" content="...">` 
- `<meta content="..." name="description">`
Use two grep patterns per tag, or a single regex that matches either order via `grep -iE '(name="description"[^>]*content="|content="[^"]*"[^>]*name="description")'`.

### 4.8 Scripts & Stylesheets (`assets`)

Extract from HTML:
- All `<script src="...">` URLs (external JS)
- All `<link rel="stylesheet" href="...">` URLs (external CSS)
- Count of `<script>` tags total (inline + external)
- Interesting inline script markers: global variables (`window.__*`), data layers, framework hydration markers

Deduplicate and sort. Cap at 30 scripts / 20 stylesheets to keep output manageable.

### 4.9 Technology Fingerprints (`tech`)

Pattern-match against headers + HTML body to detect technologies. Categories:

**Frontend Frameworks:**
React, Next.js, Vue.js, Nuxt, Angular, Svelte, SvelteKit, Astro, Solid, jQuery, htmx, Alpine.js, Lit

**CSS Frameworks:**
Tailwind CSS, Bootstrap, Bulma, Foundation, Material UI

**CMS / Site Builders:**
WordPress, Shopify, Wix, Squarespace, Webflow, Ghost, Drupal, Joomla, Hugo, Gatsby, Eleventy, Jekyll, Pelican

**Analytics & Tracking:**
Google Analytics, Google Tag Manager, Facebook Pixel, Hotjar, Segment, Plausible, Fathom, Matomo, Mixpanel, Amplitude, PostHog

**CDN / Hosting / Edge:**
Cloudflare, Vercel, Netlify, AWS CloudFront, AWS S3, Google Cloud, Fastly, Akamai, Azure CDN, GitHub Pages, Fly.io, Railway

**Build Tools / Bundlers:**
Vite, Webpack, Parcel, esbuild, Rollup, Turbopack

**Services & Integrations:**
Google Fonts, Font Awesome, reCAPTCHA, hCaptcha, Stripe, PayPal, Intercom, Crisp, Zendesk, LiveChat, Drift, Sentry, Datadog, New Relic, Auth0, Firebase, Supabase

**Email Providers** (from MX/TXT records):
Google Workspace, Microsoft 365, Zoho, Fastmail, ProtonMail, Mailgun, SendGrid, Postmark, Amazon SES

**Detection Method:**
- Simple `grep -qi` against combined headers + HTML body + DNS results (for email providers)
- Each technology has 1-3 signature patterns (strings that reliably indicate presence)
- No regex complexity — plain string matching for reliability
- Check both HTML content AND response headers (some tech only shows in headers)
- Email provider detection uses MX record data from §4.1, not page content

**False Positive Prevention — IMPORTANT:**
Some technology names are common English words. Use specific patterns, not bare words:
- ❌ `"ghost"` → matches "ghost stories", "ghost pepper"
- ✅ `"ghost.org"` or `"content/themes"` (Ghost CMS paths)
- ❌ `"hugo"` → matches names, "Hugo Boss"
- ✅ `"gohugo.io"` or `"hugo-version"` or `"hugo_gen"` 
- ❌ `"drift"` → common word
- ✅ `"js.driftt.com"` or `"drift.com"`
- ❌ `"crisp"` → common word  
- ✅ `"crisp.chat"`
- ❌ `"parcel"` → common word
- ✅ `"parcelRequire"` or `"parcel-bundler"`
- ❌ `"svelte"` → English word meaning slender
- ✅ `"svelte/" ` or `"__svelte"` or `".svelte-"`
- ❌ `"vite"` → Italian/French word, appears in "invite", "vitesse"
- ✅ `"/@vite/"` or `"vite/modulepreload"` or `"vite-plugin"`

**General rule:** If a tech name is ≤5 letters or a common English/foreign word, require a path separator, domain, prefix, or framework-specific marker — never match the bare word alone.

### 4.10 External Domains (`externals`)

Extract all unique external domains referenced in the page:
- From `src="https://..."` and `href="https://..."` attributes
- Strip to domain only (no paths)
- Exclude the target domain itself
- Sort and deduplicate
- Cap at 40

This reveals third-party dependencies: CDNs, analytics, fonts, ads, chat widgets, payment processors, etc.

### 4.11 IP & Hosting Info (`hosting`)

For the resolved IP address:
- **Reverse DNS** — `dig -x <IP>`
- **IP WHOIS** — query for: Organization, ASN, Network name, Country
- This reveals the actual hosting provider (AWS, Cloudflare, Hetzner, DigitalOcean, etc.)

**Tool:** `whois <IP>` → grep for org/ASN/country fields

### 4.12 Robots.txt & Sitemap (`robots`)

Fetch `<url>/robots.txt`:
- If valid (not HTML), display first 25 lines
- Extract `Sitemap:` directive URL
- Note `Disallow` rules (reveals hidden paths/admin areas)
- Detect if robots.txt is missing (returns HTML or 404)

**Tool:** `curl -sL` + content-type check

### 4.15 Section Dependencies

When `--sections` is used, automatically include dependencies:

| Section | Depends On | Reason |
|---------|-----------|--------|
| `tech` | `headers`, `page`, `dns` | Needs response headers, HTML body, and MX records |
| `security` | `headers` | Parses response headers |
| `hosting` | `dns` | Needs resolved IP from A record |
| `assets` | `page` | Parses HTML body |
| `externals` | `page` | Parses HTML body |
| `page` | *(none)* | Fetches HTML independently |
| `dns` | *(none)* | Independent |
| `headers` | *(none)* | Independent |
| `tls` | *(none)* | Independent |
| `redirects` | *(none)* | Independent |
| `whois` | *(none)* | Independent |
| `robots` | *(none)* | Independent |
| `whatweb` | *(none)* | Runs its own scan |
| `nmap` | *(none)* | Runs its own scan |

**Implementation:** If user passes `--sections tech`, the script should run `dns`, `headers`, and `page` as dependencies AND display their output on the terminal (they provide useful context). The `--sections` flag controls which sections *run*, not which sections *display*. All sections that run should display. `--quiet` is the only flag that suppresses terminal output (showing summary only).

### 4.13 WhatWeb Deep Scan (`whatweb`) — Optional

**Default behavior:** Runs automatically if `whatweb` is installed and no `--sections` flag is given. When `--sections` is used, only runs if `whatweb` is in the list.

If `whatweb` is installed:
- Run at aggression level 3 (moderate)
- Display results inline
- Adds depth beyond our pattern matching (1,800+ plugins)
- Expected additional runtime: 3-8 seconds

If not installed: print one-line install hint and skip (no section header).

### 4.14 Nmap HTTP Fingerprint (`nmap`) — Optional

**Default behavior:** Runs automatically if `nmap` is installed and no `--sections` flag is given. When `--sections` is used, only runs if `nmap` is in the list.

If `nmap` is installed:
- Scan ports 80, 443 with service version detection
- Run NSE scripts: `http-headers`, `http-title`, `http-server-header`
- Reveals server version details curl may miss
- Expected additional runtime: 5-15 seconds

If not installed: print one-line install hint and skip (no section header).

---

## 5. Requirements

### Required (must be present)

All standard on macOS and Linux:

| Tool | Used For |
|------|----------|
| `bash` | Shell (v4+ preferred, v3.2 macOS OK) |
| `curl` | HTTP requests, header capture, TLS version |
| `dig` | DNS record queries |
| `whois` | Domain and IP WHOIS lookups |
| `openssl` | TLS certificate inspection |
| `grep` | Pattern matching (use `-i`, `-E` only — no `-P`) |
| `sed` | Text extraction/transformation |
| `sort` | Deduplication |
| `python3` | JSON output generation (only when `--json` used) |

### Optional (enhanced detection)

| Tool | Install | Adds |
|------|---------|------|
| `whatweb` | `brew install whatweb` / `apt install whatweb` | 1,800+ technology plugins, deeper fingerprinting |
| `nmap` | `brew install nmap` / `apt install nmap` | Port scanning, service version detection, NSE scripts |

### Portability Rules

- **No `grep -P`** — PCRE not available on macOS default grep. Use `-E` (extended regex) or `-i` (case-insensitive) only.
- **No bash 4+ features required** — macOS ships bash 3.2. Avoid associative arrays (`declare -A`), `${var,,}` lowercase, `|&` pipe-stderr. Use `$()` not backticks.
- **No GNU-only flags** — e.g., `sed -i` differs between GNU and BSD. Avoid in-place edits.
- **Fallbacks for missing tools** — optional tools (whatweb, nmap) gracefully skip with install hint.

---

## 6. Error Handling

- **Network failures:** Each curl/dig/whois call gets `|| true` so a single failed lookup doesn't abort the script
- **Empty results:** Handle gracefully — display "(none)" not blank space
- **Timeouts:** The `--timeout` flag applies to:
  - `curl` → `--max-time $TIMEOUT`
  - `dig` → `+time=$TIMEOUT` (dig supports this natively)
  - `whois` → no portable timeout flag exists on macOS; accept system defaults (~30s). Do NOT require `timeout`/`gtimeout` binaries.
  - `openssl s_client` → no simple timeout flag; accept system defaults. Typically fast (~2-3s).
- **Invalid URL:** Basic validation — must contain at least one dot after protocol stripping
- **ANSI in report file:** Strip color codes when writing text report (or don't write ANSI at all — use color only for tee'd terminal output)
- **No `set -e`:** Too aggressive for a script where many commands legitimately return non-zero (empty grep matches, no MX records, etc.)

---

## 7. Performance

- **Sequential execution** — simple, predictable, debuggable
- **Expected runtime:** 15-30 seconds for a typical site. Two WHOIS lookups (domain + IP) are the slowest — each can take 3-10 seconds depending on the registry server. DNS, headers, TLS, and page fetch are fast (1-3s each).
- **Single page fetch:** HTML fetched once (`$PAGE_HTML` variable) and reused for all content analysis sections (`page`, `assets`, `tech`, `externals`). Do NOT fetch multiple times.
- **No browser rendering:** This is HTTP-level analysis only. JavaScript-rendered content (SPAs, client-side-only React apps) won't be captured. (That's what urlscan.io and browser-based tools are for.)
- **WHOIS rate limiting:** Some WHOIS servers rate-limit aggressively. If whois fails or returns a rate-limit message, display the warning and continue.

---

## 8. Testing

After implementation, test against these sites (diverse tech stacks):

| Site | Expected Detections |
|------|-------------------|
| `queens.mattz.cc` | Cloudflare, Vite (our own site — known stack) |
| `wordpress.org` | WordPress |
| `shopify.com` | Shopify, likely Google Analytics/GTM |
| `nextjs.org` | Next.js, React, Vercel |
| `github.com` | Complex — should detect multiple services |
| `example.com` | Minimal — should handle gracefully with few/no detections |

**Verify:**
1. Script runs to completion on all sites without errors
2. Text report file is saved and contains no ANSI escape codes
3. `--json` produces valid JSON (`python3 -m json.tool < file.json`)
4. `--quiet` suppresses section output but still saves full report
5. `--sections dns,tech` runs only those sections (plus dependencies)
6. HTTP-only site (if found) falls back gracefully
7. Non-existent domain produces clean error message, not a stack trace
8. Domain with privacy-protected WHOIS still produces output for other sections

---

## 9. Future Enhancements (v2+)

Not in scope for v1, but worth noting:

- **`--compare <url2>`** — side-by-side comparison of two sites
- **`--watch`** — re-run periodically and diff changes
- **`--deep`** — crawl 2-3 pages deep instead of just the index
- **Cookie analysis** — capture and categorize cookies (session, tracking, consent)
- **WAF detection** — identify Web Application Firewalls (Cloudflare WAF, AWS WAF, ModSecurity)
- **Subdomain enumeration** — via DNS brute-force or certificate transparency logs
- **HTTP/2 and HTTP/3 detection** — `curl --http2` / `--http3` probing
- **Performance metrics** — TTFB, total load time, response size
- **urlscan.io API integration** — submit URL and fetch results for JS-rendered analysis
- **Shodan API integration** — pull hosting/port data for the resolved IP
- **Structured CSS analysis** — detect design systems, color palettes, font stacks from stylesheets
- **Batch mode** — accept a file of URLs, produce a comparison table

---

## 9. File Structure

```
Projects/web-admin-tools/site-profiler/
├── README.md           # Usage docs
├── SPEC.md             # This file
├── RESEARCH.md         # Tool research & comparison
└── site-profile.sh     # The script
```

---

_Spec v1.2 — Historical v1 spec. Q&A resolved and implementation completed in `site-profile.sh`; retained as an archive alongside the v2 spec._
