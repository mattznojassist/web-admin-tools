# Web Admin Tools

Project for web administration tools and scripts.

## Tools

- **Client Check** (`client-check/`): A comprehensive client and network diagnostic webapp—static HTML/JS client that captures browser, display, features, network, performance, Web Vitals, failed/slow resources, and optional error/console log; optional Express backend for IP/DNS/security/perf checks and a "URL to check" workflow; single ticket-ready report with download as .txt/.json. See [client-check/README.md](client-check/README.md).

- **Site Profiler** (`site-profiler/`): Comprehensive website profiling script that chains DNS, WHOIS, HTTP headers, security headers, SSL/TLS, content analysis, technology fingerprinting (35+ patterns), external service detection, and hosting intelligence into a single report. Optional WhatWeb and Nmap integration. See [site-profiler/README.md](site-profiler/README.md).

- **Registered Domain Health** (`domain-health/`): Read-only checks for every Cloudflare Registrar domain, registrar expiration/renewal/lock state, nameservers, Cloudflare zone and web-host inventory drift, HTTP-to-HTTPS redirects, HTTPS status/content, TLS expiry, Access behavior, and key security headers. It runs Monday, Wednesday, and Friday at 3:00 PM Eastern with failure/change-only Telegram alerts. See [domain-health/README.md](domain-health/README.md).

## Important Files
- `README.md`: This file
- `TODO.md`: Task tracking
- `client-check/`: Client Check diagnostic tool (see its README)
- `site-profiler/`: Website tech stack & infrastructure profiler (see its README)
- `site-profiler/RESEARCH.md`: Comprehensive research on all web profiling tools
