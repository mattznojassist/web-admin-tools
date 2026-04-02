# Client Check - Project Manifest

**Project ID:** `client-check-001`  
**Goal:** Create a comprehensive web diagnostic tool with static (client-side) and dynamic (server-side) capabilities for checking, reporting, and debugging web issues.

---

## Architecture Overview

```
client-check/
├── static/                 # V1: Pure HTML/CSS/JS (hostable anywhere)
│   ├── index.html
│   ├── check.js
│   └── style.css
├── server/                 # V2: Node.js backend for advanced checks
│   ├── src/
│   ├── package.json
│   └── Dockerfile
└── docs/
    └── deployment.md
```

---

## Milestone 1: Static Client Checker (MVP)
**Model Tier:** Standard (sonnet)  
**Verification:** Level 1 (critic review)  
**Deliverable:** Fully functional static page

### Checks Included:

**Browser & Platform**
- Browser name, version, engine
- Operating system & version
- User agent string
- Language/locale
- Timezone

**Display & Viewport**
- Screen resolution & color depth
- Viewport size
- Device pixel ratio
- Touch support
- Orientation

**Features & APIs**
- JavaScript (implicit)
- Cookies enabled
- LocalStorage / SessionStorage
- IndexedDB
- WebGL / WebGL2
- Canvas support
- WebRTC support
- WebSocket support
- Service Worker support
- Web Workers support
- Clipboard API
- Notifications API (permission)
- Geolocation (permission status)

**Network (Client-Side)**
- Online/offline status
- Connection type (effectiveType, downlink, rtt)
- Do Not Track status

**Performance**
- Page load time
- DOM ready time
- Time to first byte (TTFB)
- Resource count & sizes

**Hardware**
- Hardware concurrency (CPU cores)
- Device memory (if available)
- GPU renderer (via WebGL)
- Battery status (if available)

**Output**
- One-click copy (plain text & JSON)
- Shareable URL with encoded results
- QR code for mobile sharing

---

## Milestone 2: Server Backend Foundation
**Model Tier:** Standard (sonnet)  
**Verification:** Level 1  
**Deliverable:** Node.js server with core API structure

### Components:
- Express.js server scaffold
- API routing structure
- Client IP detection (v4/v6, behind proxies)
- Request headers capture
- CORS configuration for static page integration
- Docker containerization

---

## Milestone 3: IP & Network Intelligence
**Model Tier:** Standard (sonnet)  
**Verification:** Level 1  
**Deliverable:** GeoIP and network information APIs

### Checks:
- IPv4 and IPv6 detection
- GeoIP lookup (country, region, city, coords)
- ISP / ASN identification
- Reverse DNS (PTR record)
- Proxy/VPN detection hints

---

## Milestone 4: DNS & Domain Tools
**Model Tier:** Standard (sonnet)  
**Verification:** Level 1  
**Deliverable:** DNS diagnostic endpoints

### Checks:
- A/AAAA record lookup
- MX records
- TXT records (SPF, DKIM, DMARC)
- NS records
- CNAME resolution
- DNS propagation checker (multi-resolver)
- WHOIS lookup

---

## Milestone 5: SSL & Security Tools
**Model Tier:** Advanced (opus) - security-critical  
**Verification:** Level 2 (consensus)  
**Deliverable:** Security analysis endpoints

### Checks:
- SSL certificate details (issuer, expiry, chain)
- Certificate transparency logs
- TLS version & cipher suites
- HSTS status
- Common port scan (21, 22, 25, 80, 443, 3306, 5432, etc.)
- Blacklist/DNSBL checker
- Security headers analysis (CSP, X-Frame-Options, etc.)

---

## Milestone 6: Performance & Audit Tools
**Model Tier:** Standard (sonnet)  
**Verification:** Level 1  
**Deliverable:** Performance analysis endpoints

### Checks:
- HTTP response headers analysis
- Redirect chain tracer
- Response time from multiple regions (if possible)
- Compression detection (gzip, brotli)
- Cache header analysis
- Lighthouse score integration (optional, via API or puppeteer)

---

## Milestone 7: Reporting & Export
**Model Tier:** Economy (haiku)  
**Verification:** Level 0 (trust)  
**Deliverable:** Export functionality

### Features:
- JSON export (full diagnostic data)
- PDF report generation
- Historical session tracking (localStorage + optional server-side)
- Comparison between runs

---

## Milestone 8: Documentation & Deployment
**Model Tier:** Economy (haiku)  
**Verification:** Level 0  
**Deliverable:** Deployment guides and docs

### Deliverables:
- Static page deployment (GitHub Pages, Cloudflare Pages, Netlify)
- Server deployment (Docker, VPS, cloud functions)
- API documentation
- User guide

---

## Budget Estimate

| Milestone | Tier | Est. Cost |
|-----------|------|-----------|
| 1. Static MVP | Standard | ~$0.15 |
| 2. Server Foundation | Standard | ~$0.10 |
| 3. IP & Network | Standard | ~$0.08 |
| 4. DNS Tools | Standard | ~$0.12 |
| 5. SSL & Security | Advanced | ~$0.25 |
| 6. Performance | Standard | ~$0.10 |
| 7. Reporting | Economy | ~$0.03 |
| 8. Documentation | Economy | ~$0.02 |
| **Total** | | **~$0.85** |

---

## Approval Gate

**Awaiting approval to proceed with Milestone 1.**

- [ ] Approve project plan
- [ ] Confirm technology choices (Node.js backend)
- [ ] Any additional checks to include?
- [ ] Priority order (static first, then server)?

---

## Execution Strategy

1. **Phase 1:** Complete static checker (Milestone 1) — immediately usable
2. **Phase 2:** Server foundation + IP tools (Milestones 2-3)
3. **Phase 3:** Domain & security tools (Milestones 4-5)
4. **Phase 4:** Polish (Milestones 6-8)

Human approval gate after Phase 1 before proceeding to server work.
