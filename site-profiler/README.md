# Site Profiler

Comprehensive website profiling script that chains multiple reconnaissance techniques to build a detailed profile of any website's tech stack, architecture, hosting, security posture, and external dependencies.

## What It Detects

- **DNS**: A, AAAA, CNAME, MX, TXT, NS records
- **WHOIS**: Registrar, creation/expiry dates, nameservers
- **HTTP Headers**: Server, X-Powered-By, Via, CDN indicators
- **Security Headers**: HSTS, CSP, X-Frame-Options, Referrer-Policy, etc.
- **SSL/TLS**: Certificate details, issuer, SAN, TLS version
- **Redirect Chain**: Full redirect path (HTTP → HTTPS, www → apex, etc.)
- **Page Content**: Title, meta description, generator, Open Graph tags, viewport
- **Scripts & Stylesheets**: All external JS/CSS resources loaded
- **Technology Fingerprints**: 35+ pattern checks for frameworks, CMS, analytics, CDN, build tools
- **External Services**: All third-party domains referenced in the page
- **Inline Script Analysis**: Global variables, data layers, framework markers
- **IP/Hosting**: Reverse DNS, ASN, organization, network name, country
- **robots.txt & Sitemap**: Full robots.txt + sitemap URL extraction
- **WhatWeb** (optional): Deep scan with 1,800+ plugins if installed
- **Nmap** (optional): HTTP fingerprinting scripts if installed

## Usage

```bash
# Basic scan
bash site-profile.sh https://example.com

# With JSON output
bash site-profile.sh example.com --json

# Save to specific directory
bash site-profile.sh example.com --json --output ~/reports/

# Shorthand (https:// added automatically)
bash site-profile.sh queens.mattz.cc
```

## Requirements

**Built-in (macOS):** curl, dig, whois, openssl, jq, python3, grep

**Optional (enhanced detection):**
- `whatweb` — Deep technology fingerprinting (1,800+ plugins): `brew install whatweb`
- `nmap` — Port/service/HTTP script scanning: `brew install nmap`

## Output

- **Terminal**: Colored, sectioned report
- **Text file**: Always saved to `/tmp/site-profile-<domain>-<timestamp>.txt` (or `--output` dir)
- **JSON file**: Optional with `--json` flag

## See Also

- [RESEARCH.md](RESEARCH.md) — Full tool research (every major tool in this space)
- [../client-check/](../client-check/) — Client-side browser/network diagnostic tool
