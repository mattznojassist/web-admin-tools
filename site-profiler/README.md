# Site Profiler

Comprehensive website profiling script for fast, structured reconnaissance of a site's tech stack, hosting, security posture, delivery path, and external dependencies.

## Status

- **Current script:** `site-profile.sh`
- **Current version:** v2.0 (`bash site-profile.sh --version`)
- **State:** implemented and runnable
- **Output modes:** terminal report, text file, optional JSON
- **Portability target:** bash 3.2+ on macOS/Linux

## Key v2 Features

- **Scan levels:** `quick`, `standard`, `deep`
- **Additive sections:** `--sections +cookies,http-version`
- **Crawl controls:** `--crawl-depth`, `--crawl-max`
- **Summary-only quiet mode:** `--quiet` suppresses section-by-section terminal output but still prints the summary
- **Expanded JSON output:** arrays/objects for richer structured results

## What It Detects

### Core profiling
- **DNS:** A, AAAA, CNAME, MX, TXT, NS records
- **WHOIS:** registrar, creation/expiry dates, nameservers
- **HTTP headers:** server, X-Powered-By, Via, CDN indicators
- **Security headers:** HSTS, CSP, X-Frame-Options, Referrer-Policy, etc.
- **SSL/TLS:** certificate details, issuer, SAN, TLS version
- **Redirect chain:** HTTP → HTTPS, www → apex, intermediate hops
- **Page content:** title, meta description, generator, Open Graph tags, viewport
- **Scripts & stylesheets:** external JS/CSS resources
- **Technology fingerprints:** frameworks, CMS, analytics, CDN, build tools
- **External services:** third-party domains referenced in the page
- **Inline script markers:** global variables, data layers, framework markers
- **IP / hosting:** reverse DNS, ASN, org, network, country
- **robots.txt / sitemap:** robots parsing + sitemap extraction

### v2 additions
- **Cookies**
- **HTTP/2 + HTTP/3 detection**
- **Performance metrics / TTFB**
- **WAF detection**
- **DNS security:** DNSSEC / DMARC / SPF
- **Well-known files**
- **CDN / delivery analysis**
- **Accessibility quick checks**
- **Subdomain discovery**
- **JavaScript version detection**
- **API endpoint discovery**
- **Multi-page crawl**

### Optional enhanced detection
- **WhatWeb** — deep tech fingerprinting if installed
- **Nmap** — extra HTTP/service probing if installed

## Scan Levels

### Quick
Fast baseline profile.

Includes:
- `dns`
- `headers`
- `security`
- `tls`
- `page`
- `tech`
- `hosting`

### Standard
Default mode. Good balance of speed and coverage.

Includes quick plus:
- `whois`
- `redirects`
- `assets`
- `externals`
- `robots`
- `cookies`
- `http-version`
- `perf`
- `waf`
- `dns-security`
- `well-known`
- `cdn-analysis`
- `a11y`
- `whatweb` *(if installed)*
- `nmap` *(if installed)*

### Deep
Adds more network-heavy discovery.

Includes standard plus:
- `subdomains`
- `js-versions`
- `api-discovery`
- `crawl`

## Usage

```bash
# Standard scan (default)
bash site-profile.sh https://example.com

# Quick scan with JSON output
bash site-profile.sh example.com --level quick --json

# Deep scan
bash site-profile.sh github.com --level deep

# Add specific sections on top of a level
bash site-profile.sh example.com --level quick --sections +cookies,http-version

# Override sections entirely
bash site-profile.sh example.com --sections dns,headers,tech

# Limit crawl behavior in deep mode
bash site-profile.sh example.com --level deep --crawl-depth 2 --crawl-max 5

# Summary-only terminal output, still write reports
bash site-profile.sh example.com --quiet --json

# Save to a specific directory
bash site-profile.sh example.com --json --output ~/reports/
```

## CLI Options

| Flag | Purpose |
|---|---|
| `--json` | Also write JSON output |
| `--level <quick\|standard\|deep>` | Choose scan depth |
| `--sections <list>` | Override or add sections (`+cookies,http-version`) |
| `--output <dir>` | Output directory |
| `--quiet` | Summary-only terminal output |
| `--timeout <sec>` | Per-request timeout |
| `--user-agent <str>` | Custom User-Agent |
| `--crawl-depth <N>` | Link depth for crawl |
| `--crawl-max <N>` | Max crawled pages |
| `--help` / `--version` | Show built-in help/version |

## Requirements

**Built-in / expected on macOS:**
- `bash`
- `curl`
- `dig`
- `whois`
- `openssl`
- `jq`
- `python3`
- `grep`

**Optional (enhanced detection):**
- `whatweb` — `brew install whatweb`
- `nmap` — `brew install nmap`

## Output

The script writes:
- **Terminal report** — colorized unless `--quiet`
- **Text report** — always written
- **JSON report** — written when `--json` is enabled

Default output path pattern:
- text: `/tmp/site-profile-<domain>-<timestamp>.txt`
- json: `/tmp/site-profile-<domain>-<timestamp>.json`

## Fixtures and Validation

This repo now includes:
- **checked-in example fixtures** under `fixtures/example.com/` and `fixtures/github.com/`
- a lightweight validation harness: `scripts/test-site-profiler.sh`

Examples:

```bash
# Offline/fixture validation only
bash scripts/test-site-profiler.sh

# Fixture validation + lightweight live checks
bash scripts/test-site-profiler.sh --live
```

The live mode intentionally stays small and currently uses `example.com` to verify:
- quick scans
- additive `--sections +cookies,http-version`
- JSON shape / key-field presence

## Notes

- Bare domains are normalized automatically.
- Dependency resolution happens after additive `--sections +...` handling.
- `--quiet` still prints the final summary by design.
- HTTP/3 may be detected via `Alt-Svc` even if local curl cannot actively verify it.

## See Also

- [SPEC.md](SPEC.md) — original v1 spec
- [SPEC-v2.md](SPEC-v2.md) — v2 feature spec and design notes
- [QUESTIONS.md](QUESTIONS.md) — resolved v1 implementation Q&A archive
- [QUESTIONS-v2.md](QUESTIONS-v2.md) — resolved v2 implementation Q&A archive
- [RESEARCH.md](RESEARCH.md) — tool research and references
- [TODO.md](TODO.md) — current cleanup / follow-up status
- [fixtures/example.com/](fixtures/example.com/) — minimal sample outputs
- [fixtures/github.com/](fixtures/github.com/) — richer cookie / protocol sample outputs
- [scripts/test-site-profiler.sh](scripts/test-site-profiler.sh) — validation harness
- [../client-check/](../client-check/) — client-side browser/network diagnostic tool
