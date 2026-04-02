# Site Profiler — Tool Research

Compiled April 1, 2026. Tools for gathering tech stack, architecture, design choices, scripts, internal/external services, and hosting providers from web pages.

---

## Tech Stack Detection (What's this site built with?)

### Wappalyzer — The Gold Standard
- **Type:** Browser extension + API + NPM CLI
- **Install:** `npm i -g wappalyzer` (CLI) or browser extension
- **Detects:** CMS, frameworks, JS libraries, analytics, CDN, hosting, ecommerce, fonts, payment processors
- **Fingerprint DB:** 1,800+ technologies, community-maintained
- **Output:** JSON
- **Pricing:** Free extension; API paid for bulk (50 free lookups/mo)
- **URL:** https://www.wappalyzer.com
- **GitHub:** https://github.com/wappalyzer/wappalyzer

### BuiltWith — Most Comprehensive Database
- **Type:** Web-based + API
- **Detects:** Tech stack + historical adoption data (tracks changes over time)
- **Coverage:** CDN, hosting, analytics, widgets, frameworks, email providers, advertising, payment
- **Pricing:** Free for basic web lookups; plans from $295/mo for bulk/API
- **URL:** https://builtwith.com
- **Best for:** Competitive intelligence, historical tech tracking

### WhatRuns — Free Chrome Extension
- **Type:** Browser extension only
- **Detects:** Frameworks, CMS, fonts, analytics, CDN, widgets
- **Pricing:** Free
- **URL:** https://www.whatruns.com
- **Best for:** Quick one-off lookups while browsing

### Stackcrawler — Newer Alternative
- **Type:** Web-based
- **URL:** https://stackcrawler.com
- **Best for:** Wappalyzer alternative with different detection approach

---

## Open Source CLI Tools (Scriptable, local, free)

### WhatWeb ⭐ — Most Feature-Rich OSS Scanner
- **Type:** CLI (Ruby)
- **Install:** Pre-installed in Kali; `brew install whatweb` or clone from GitHub
- **Detects:** CMS, server software, JS frameworks, cookies, headers, error pages, email addresses, SQL errors, file uploads
- **Plugins:** 1,800+
- **Aggression Levels:** 1 (stealthy/passive) → 4 (aggressive/heavy)
- **Output:** JSON, XML, MongoDB, CSV, verbose, brief
- **Usage:** `whatweb example.com` or `whatweb -a 3 --log-json=out.json example.com`
- **GitHub:** https://github.com/urbanadventurer/WhatWeb
- **Best for:** Deep single-site profiling with structured output

### webanalyze — Go Port of Wappalyzer
- **Type:** CLI (Go, single binary)
- **Install:** `go install github.com/rverton/webanalyze/cmd/webanalyze@latest`
- **Detects:** Same technologies as Wappalyzer (uses its fingerprint DB)
- **Features:** Mass scanning, crawl depth, JSON output
- **Usage:** `webanalyze -host example.com -crawl 2`
- **GitHub:** https://github.com/rverton/webanalyze
- **Best for:** Fast bulk scanning with Wappalyzer accuracy

### wappalyzergo — ProjectDiscovery's Go Library
- **Type:** Go library (used inside httpx)
- **GitHub:** https://github.com/projectdiscovery/wappalyzergo
- **Best for:** Embedding Wappalyzer detection in Go programs

### httpx ⭐ — Swiss Army Knife HTTP Prober
- **Type:** CLI (Go)
- **Install:** `go install github.com/projectdiscovery/httpx/cmd/httpx@latest`
- **Key flags:**
  - `-tech-detect` — Wappalyzer-based technology detection
  - `-title` — page title
  - `-status-code` — HTTP status
  - `-cdn` — CDN detection (Cloudflare, Akamai, etc.)
  - `-tls-grab` — TLS certificate info
  - `-web-server` — server header
  - `-hash md5` — response body hash
  - `-jarm` — JARM TLS fingerprint
- **Output:** JSON, CSV, or line-based
- **Usage:** `echo example.com | httpx -tech-detect -title -status-code -cdn -web-server -json`
- **GitHub:** https://github.com/projectdiscovery/httpx
- **Best for:** Quick CLI one-liner combining multiple probes

---

## Infrastructure & Hosting Detection

### Shodan — "Search Engine for the Internet"
- **Type:** Web + API + CLI
- **Install:** `pip install shodan` then `shodan init <API_KEY>`
- **Reveals:** Hosting provider, open ports, running services, OS, SSL certs, organization, ASN, geolocation, vulnerabilities (CVEs)
- **Pricing:** Free web lookups; API from $59/mo (or free with limited queries)
- **Usage:** `shodan host <IP>` or web search `hostname:example.com`
- **URL:** https://shodan.io
- **Best for:** Infrastructure-level intelligence (ports, services, hosting)

### Censys — Academic-Grade Internet Scanner
- **Type:** Web + API
- **Reveals:** TLS certificates, protocols, services, OS, hosting, ASN, banner data
- **Differentiator:** Daily IPv4/IPv6 scans, stronger TLS/certificate coverage than Shodan
- **Pricing:** Free tier (250 queries/mo); paid plans for bulk
- **URL:** https://censys.io
- **Best for:** Certificate and TLS-focused reconnaissance

### urlscan.io ⭐ — Full Page Render + Analysis
- **Type:** Web + API
- **Submits URL → sandbox renders → shows:**
  - Every script loaded (with SHA256 hashes)
  - All external services/domains contacted
  - DNS requests made during page load
  - Cookies set (name, domain, flags)
  - Full HTTP transaction log (every request/response)
  - Page DOM and screenshot
  - Technologies detected
  - Hosting/IP/ASN info
  - Certificate chain
  - Redirect chain
  - Links found on page
- **Pricing:** Free (50 public scans/day, 5000/mo); paid for private scans + API
- **API:** `curl -X POST "https://urlscan.io/api/v1/scan/" -H "API-Key: $KEY" -d '{"url":"https://example.com"}'`
- **URL:** https://urlscan.io
- **Best for:** Deepest single-URL analysis — shows *everything* a page does at load time

### SecurityTrails — DNS & Domain Intelligence
- **Type:** Web + API
- **Reveals:** Historical DNS records, WHOIS data, subdomains, associated domains, hosting changes over time, sibling domains (same IP/NS)
- **Pricing:** Free (50 queries/mo); paid for bulk
- **URL:** https://securitytrails.com
- **Best for:** DNS history and domain relationships

### DNSdumpster — Free DNS Recon
- **Type:** Web-based (no account needed)
- **Reveals:** Subdomains, MX records, TXT records, hosting providers, visual network map
- **URL:** https://dnsdumpster.com
- **Best for:** Quick free DNS enumeration

### Netcraft Site Report
- **Type:** Web-based
- **Reveals:** Hosting history (changes over time), web server, OS, SSL details, site risk rating, nameservers, phishing status
- **URL:** https://sitereport.netcraft.com
- **Best for:** Hosting history timeline

---

## Deep Recon / Pentest Frameworks

### Nuclei — Template-Based Scanner
- **Type:** CLI (Go)
- **Install:** `go install github.com/projectdiscovery/nuclei/v3/cmd/nuclei@latest`
- **Features:**
  - `-automatic-scan` maps Wappalyzer tech detection → relevant vulnerability templates
  - 9,000+ community detection templates
  - Detects misconfigurations, CVEs, exposed panels, tech versions
- **Usage:** `nuclei -u example.com -automatic-scan`
- **GitHub:** https://github.com/projectdiscovery/nuclei
- **Best for:** Going beyond detection into vulnerability assessment

### Recon-ng — Full Recon Framework
- **Type:** CLI (Python), modular like Metasploit
- **Modules:** Shodan, VirusTotal, WHOIS, DNS, web scraping, social media
- **GitHub:** https://github.com/lanmaster53/recon-ng
- **Best for:** Structured multi-source OSINT gathering

### Nikto — Web Server Scanner
- **Type:** CLI (Perl)
- **Detects:** Server misconfigurations, outdated software, dangerous files/CGIs, missing headers
- **Usage:** `nikto -h example.com`
- **Best for:** Server-side security posture assessment

### Nmap + NSE Scripts
- **Type:** CLI
- **Relevant scripts:** `http-headers`, `http-title`, `http-server-header`, `ssl-cert`, `http-waf-detect`, `http-enum`
- **Usage:** `nmap -sV --script=http-headers,http-title,ssl-cert example.com`
- **Best for:** Port/service enumeration + server fingerprinting

---

## Web-Based All-in-One Services (No install)

| Service | Shows | Free Tier |
|---------|-------|-----------|
| **urlscan.io** | Full page render + all requests/scripts/services/tech | 50 public/day |
| **BuiltWith** | Tech stack, analytics, hosting, historical changes | Basic lookups |
| **Wappalyzer** | Tech stack via extension | Extension free |
| **Netcraft** (sitereport.netcraft.com) | Hosting history, OS, web server, SSL, risk rating | Unlimited |
| **web-check.xyz** | 30+ checks: DNS, WHOIS, SSL, headers, tech, security | Fully free (OSS) |
| **Pentest-Tools.com** | Website recon (server + client tech, virtual hosts) | 2 scans/day |
| **DNSdumpster** | Subdomains, MX, TXT, hosting, network map | Unlimited |
| **SecurityTrails** | DNS history, WHOIS, subdomains, associated domains | 50 queries/mo |

---

## All-in-One OSS Dashboard

### web-check ⭐
- **Type:** Self-hostable web app (Node/React)
- **Runs ~30 checks on a URL:**
  - IP info, DNS records, WHOIS, SSL/TLS details, HTTP headers, cookies
  - Tech stack detection, security headers, open ports
  - Traceroute, redirects, linked pages, sitemap, robots.txt
  - DNSSEC, TLS cipher suites, HSTS, screenshot, social tags
  - Carbon footprint estimate
- **Live instance:** https://web-check.xyz
- **GitHub:** https://github.com/Lissy93/web-check
- **Best for:** Comprehensive visual dashboard, self-hostable for privacy

---

## Quick Reference — What Detects What

| Category | Best Tools |
|----------|-----------|
| **Frontend framework** (React, Vue, etc.) | Wappalyzer, httpx -tech-detect, WhatWeb |
| **CMS** (WordPress, Shopify, etc.) | Wappalyzer, WhatWeb, BuiltWith |
| **JavaScript libraries** | Wappalyzer, urlscan.io (shows every loaded script) |
| **Analytics/tracking** | Wappalyzer, BuiltWith, urlscan.io |
| **CDN provider** | httpx -cdn, Shodan, DNS lookup |
| **Hosting provider** | Shodan, Censys, SecurityTrails, whois |
| **SSL/TLS details** | httpx -tls-grab, Censys, Nmap ssl-cert |
| **Open ports/services** | Shodan, Censys, Nmap |
| **DNS records** | dig/nslookup, DNSdumpster, SecurityTrails |
| **External services called** | urlscan.io (gold standard) |
| **Security headers** | httpx, web-check.xyz, SecurityHeaders.com |
| **Historical changes** | BuiltWith, SecurityTrails, Netcraft |
| **WAF detection** | Nmap http-waf-detect, wafw00f |

---

_Last updated: 2026-04-01_
