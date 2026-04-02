const express = require('express');

const router = express.Router();

// DiagnosticReport schema (informal):
// { schemaVersion, generatedAt, targetUrl?, clientInfo?, ipInfo?, dnsInfo?, securityInfo?, perfInfo?, notes? }
// clientInfo may include clientErrors[], resourceSummary[], webVitals{}.
const SCHEMA_VERSION = '1.1.0';

function isPlainObject(value) {
  return value && typeof value === 'object' && !Array.isArray(value);
}

function normalizeNotes(notes) {
  if (Array.isArray(notes)) {
    return notes
      .map((n) => {
        if (typeof n === 'string') return n.trim();
        if (n === null || n === undefined) return '';
        return String(n).trim();
      })
      .filter(Boolean);
  }

  if (typeof notes === 'string') {
    const trimmed = notes.trim();
    return trimmed ? [trimmed] : [];
  }

  return [];
}

function formatTimezoneOffset(minutes) {
  if (typeof minutes !== 'number' || Number.isNaN(minutes)) return null;
  const sign = minutes <= 0 ? '+' : '-';
  const abs = Math.abs(minutes);
  const hours = String(Math.floor(abs / 60)).padStart(2, '0');
  const mins = String(abs % 60).padStart(2, '0');
  return `UTC${sign}${hours}:${mins}`;
}

function formatClientInfo(clientInfo) {
  if (!isPlainObject(clientInfo)) {
    return ['Not provided.'];
  }

  const lines = [];
  const browser = clientInfo.browser || {};
  const display = clientInfo.display || {};
  const features = clientInfo.features || {};
  const network = clientInfo.network || {};
  const performance = clientInfo.performance || {};
  const hardware = clientInfo.hardware || {};
  const tzOffset = formatTimezoneOffset(browser.timezoneOffsetMinutes);

  lines.push(
    `Browser: ${browser.name || 'unknown'}${browser.version ? ` ${browser.version}` : ''} (${browser.engine || 'unknown engine'})`
  );
  lines.push(`OS: ${browser.os || 'unknown'}${browser.osVersion ? ` ${browser.osVersion}` : ''}`);
  if (browser.language) lines.push(`Language/Locale: ${browser.language}`);
  if (browser.timezone || tzOffset) {
    lines.push(`Timezone: ${browser.timezone || 'unknown'}${tzOffset ? ` (${tzOffset})` : ''}`);
  }
  if (browser.userAgent) lines.push(`User Agent: ${browser.userAgent}`);

  const screen = display.screen || {};
  const viewport = display.viewport || {};
  if (screen.width || screen.height) {
    lines.push(`Screen: ${screen.width || 'unknown'} x ${screen.height || 'unknown'}${screen.colorDepth ? `, ${screen.colorDepth}-bit` : ''}`);
  }
  if (viewport.width || viewport.height) {
    lines.push(`Viewport: ${viewport.width || 'unknown'} x ${viewport.height || 'unknown'}`);
  }
  if (display.devicePixelRatio) {
    lines.push(`Device Pixel Ratio: ${display.devicePixelRatio}`);
  }
  if (display.orientation) {
    lines.push(`Orientation: ${display.orientation}`);
  }
  if (display.touchSupport !== undefined) {
    const points = typeof display.maxTouchPoints === 'number' ? ` (${display.maxTouchPoints} point${display.maxTouchPoints === 1 ? '' : 's'})` : '';
    lines.push(`Touch Support: ${display.touchSupport ? 'yes' : 'no'}${points}`);
  }

  if (Object.keys(features).length) {
    const featureBits = [];
    if (features.cookiesEnabled !== undefined) featureBits.push(`Cookies: ${features.cookiesEnabled ? 'yes' : 'no'}`);
    if (features.localStorage !== undefined) featureBits.push(`localStorage: ${features.localStorage ? 'yes' : 'no'}`);
    if (features.sessionStorage !== undefined) featureBits.push(`sessionStorage: ${features.sessionStorage ? 'yes' : 'no'}`);
    if (features.indexedDB !== undefined) featureBits.push(`IndexedDB: ${features.indexedDB ? 'yes' : 'no'}`);
    if (features.canvas !== undefined) featureBits.push(`Canvas: ${features.canvas ? 'yes' : 'no'}`);
    if (features.webgl !== undefined) featureBits.push(`WebGL: ${features.webgl ? 'yes' : 'no'}`);
    if (features.webgl2 !== undefined) featureBits.push(`WebGL2: ${features.webgl2 ? 'yes' : 'no'}`);
    if (features.webrtc !== undefined) featureBits.push(`WebRTC: ${features.webrtc ? 'yes' : 'no'}`);
    if (features.websocket !== undefined) featureBits.push(`WebSocket: ${features.websocket ? 'yes' : 'no'}`);
    if (features.serviceWorker !== undefined) featureBits.push(`Service Worker: ${features.serviceWorker ? 'yes' : 'no'}`);
    if (features.workers !== undefined) featureBits.push(`Web Workers: ${features.workers ? 'yes' : 'no'}`);
    if (features.clipboard && features.clipboard.supported !== undefined) featureBits.push(`Clipboard API: ${features.clipboard.supported ? 'yes' : 'no'}`);
    if (features.notifications && features.notifications.supported !== undefined) {
      featureBits.push(
        `Notifications: ${features.notifications.supported ? `permission=${features.notifications.permission || 'unknown'}` : 'unsupported'}`
      );
    }
    if (features.geolocation && features.geolocation.supported !== undefined) {
      featureBits.push(
        `Geolocation: ${features.geolocation.supported ? `permission=${features.geolocation.permission || 'unknown'}` : 'unsupported'}`
      );
    }
    if (featureBits.length) {
      lines.push(`Features: ${featureBits.join('; ')}`);
    }
  }

  if (Object.keys(network).length) {
    if (network.online !== undefined) lines.push(`Online: ${network.online ? 'yes' : 'no'}`);
    if (network.doNotTrack !== undefined && network.doNotTrack !== null) {
      lines.push(`Do Not Track: ${network.doNotTrack === '1' ? 'enabled' : 'disabled'}`);
    }
    if (network.connection) {
      const c = network.connection;
      lines.push(
        `Connection: type=${c.effectiveType || 'unknown'}, downlink=${c.downlink || 'unknown'} Mbps, rtt=${c.rtt || 'unknown'} ms, saveData=${c.saveData ? 'yes' : 'no'}`
      );
    }
  }

  if (Object.keys(performance).length) {
    if (performance.loadTimeMs !== undefined && performance.loadTimeMs !== null) {
      lines.push(`Page Load Time: ${performance.loadTimeMs} ms`);
    }
    if (performance.domContentLoadedMs !== undefined && performance.domContentLoadedMs !== null) {
      lines.push(`DOMContentLoaded: ${performance.domContentLoadedMs} ms`);
    }
    if (performance.resourceCount !== undefined && performance.resourceCount !== null) {
      lines.push(`Resource Count: ${performance.resourceCount}`);
    }
    if (performance.totalTransferSizeBytes !== undefined && performance.totalTransferSizeBytes !== null) {
      lines.push(`Total Transfer Size: ${performance.totalTransferSizeBytes} bytes`);
    }
  }

  if (Object.keys(hardware).length) {
    if (hardware.hardwareConcurrency !== undefined && hardware.hardwareConcurrency !== null) {
      lines.push(`Hardware Concurrency: ${hardware.hardwareConcurrency}`);
    }
    if (hardware.deviceMemory !== undefined && hardware.deviceMemory !== null) {
      lines.push(`Device Memory (GB): ${hardware.deviceMemory}`);
    }
    if (hardware.gpu) {
      lines.push(`GPU: ${hardware.gpu.renderer || 'unknown'}${hardware.gpu.vendor ? ` (${hardware.gpu.vendor})` : ''}`);
    }
  }

  if (clientInfo.collectedAt) {
    lines.push(`Collected At: ${clientInfo.collectedAt}`);
  }

  return lines.length ? lines : ['Provided but empty.'];
}

function formatIpInfo(ipInfo) {
  if (!isPlainObject(ipInfo)) {
    return ['Not provided.'];
  }

  const lines = [];
  if (ipInfo.ip) lines.push(`IP: ${ipInfo.ip}`);
  if (Array.isArray(ipInfo.ipChain) && ipInfo.ipChain.length) {
    lines.push(`IP Chain: ${ipInfo.ipChain.join(' -> ')}`);
  }
  if (ipInfo.geo) {
    const g = ipInfo.geo;
    const parts = [g.city, g.region, g.country].filter(Boolean).join(', ');
    lines.push(`Geo: ${parts || 'unknown'}${g.latitude && g.longitude ? ` (${g.latitude}, ${g.longitude})` : ''}${g.timezone ? ` [${g.timezone}]` : ''}`);
  }
  if (ipInfo.asn) {
    const a = ipInfo.asn;
    lines.push(`ASN: ${a.asn || 'unknown'}${a.name ? ` (${a.name})` : ''}${a.route ? `, route ${a.route}` : ''}`);
  }
  if (Array.isArray(ipInfo.reverseDns) && ipInfo.reverseDns.length) {
    lines.push(`Reverse DNS: ${ipInfo.reverseDns.join(', ')}`);
  }
  if (ipInfo.proxyHints) {
    const p = ipInfo.proxyHints;
    const hints = [];
    if (p.vpn !== undefined) hints.push(`vpn=${p.vpn ? 'yes' : 'no'}`);
    if (p.proxy !== undefined) hints.push(`proxy=${p.proxy ? 'yes' : 'no'}`);
    if (p.tor !== undefined) hints.push(`tor=${p.tor ? 'yes' : 'no'}`);
    if (hints.length) lines.push(`Proxy/VPN hints: ${hints.join(', ')}`);
  }
  if (ipInfo.note) lines.push(`Note: ${ipInfo.note}`);

  return lines.length ? lines : ['Provided but empty.'];
}

function formatDnsInfo(dnsInfo) {
  if (!isPlainObject(dnsInfo)) {
    return ['Not provided.'];
  }

  const lines = [];
  if (dnsInfo.host) lines.push(`Host: ${dnsInfo.host}`);

  if (dnsInfo.records && typeof dnsInfo.records === 'object') {
    const recordLines = [];
    Object.keys(dnsInfo.records).forEach((type) => {
      const values = dnsInfo.records[type];
      if (Array.isArray(values)) {
        if (values.length === 0) return;
        recordLines.push(`${type}: ${values.map((v) => (typeof v === 'object' ? JSON.stringify(v) : String(v))).join(', ')}`);
      }
    });
    if (recordLines.length) {
      lines.push(...recordLines);
    }
  }

  if (dnsInfo.meta && typeof dnsInfo.meta === 'object') {
    if (dnsInfo.meta.queriedAt) lines.push(`Queried At: ${dnsInfo.meta.queriedAt}`);
    if (dnsInfo.meta.note) lines.push(`Note: ${dnsInfo.meta.note}`);
  }

  return lines.length ? lines : ['Provided but empty.'];
}

function formatSecurityInfo(securityInfo) {
  if (!isPlainObject(securityInfo)) {
    return ['Not provided.'];
  }

  const lines = [];
  const target = securityInfo.target || {};
  if (target.url || target.host) {
    lines.push(`Target: ${target.url || target.host}${target.port ? ` (port ${target.port})` : ''}`);
  }

  if (securityInfo.tls) {
    const tls = securityInfo.tls;
    const tlsParts = [];
    if (tls.protocol) tlsParts.push(tls.protocol);
    if (tls.cipher) tlsParts.push(tls.cipher);
    if (tls.alpnProtocol) tlsParts.push(`ALPN=${tls.alpnProtocol}`);
    if (tlsParts.length) lines.push(`TLS: ${tlsParts.join(', ')}`);
  }

  if (securityInfo.certificate) {
    const cert = securityInfo.certificate;
    const cn = cert.subjectCN || cert.commonName;
    const issuer = cert.issuer;
    const expiry = cert.validTo || cert.expires || cert.expiry;
    const days = cert.daysUntilExpiry;
    const parts = [];
    if (cn) parts.push(`CN ${cn}`);
    if (issuer) parts.push(`issuer ${issuer}`);
    if (expiry) parts.push(`validTo ${expiry}`);
    if (typeof days === 'number') parts.push(`daysUntilExpiry ${days}`);
    if (parts.length) lines.push(`Certificate: ${parts.join(', ')}`);
  }

  if (securityInfo.securityHeaders) {
    const headers = securityInfo.securityHeaders;
    const headerList = [];
    ['strict-transport-security', 'content-security-policy', 'x-frame-options', 'x-content-type-options', 'referrer-policy', 'permissions-policy'].forEach(
      (key) => {
        if (headers[key]) headerList.push(`${key}: ${headers[key]}`);
      }
    );
    if (headerList.length) {
      lines.push('Security Headers:');
      headerList.forEach((h) => lines.push(`  - ${h}`));
    }
  }

  if (securityInfo.meta && securityInfo.meta.note) {
    lines.push(`Note: ${securityInfo.meta.note}`);
  }

  if (securityInfo.note) {
    lines.push(`Note: ${securityInfo.note}`);
  }

  return lines.length ? lines : ['Provided but empty.'];
}

function formatPerfInfo(perfInfo) {
  if (!isPlainObject(perfInfo)) {
    return ['Not provided.'];
  }

  const lines = [];
  if (perfInfo.target && typeof perfInfo.target === 'object') {
    const t = perfInfo.target;
    if (t.input || t.normalized) {
      lines.push(`Target: ${t.normalized || t.input}`);
    }
  }
  if (perfInfo.final) {
    const final = perfInfo.final;
    const pieces = [];
    if (final.url) pieces.push(final.url);
    if (final.statusCode) pieces.push(`status ${final.statusCode}`);
    if (final.compression) pieces.push(`compression=${final.compression}`);
    if (final.cache && typeof final.cache === 'object') {
      const cachePieces = [];
      if (final.cache.isCacheable !== undefined) cachePieces.push(`cacheable=${final.cache.isCacheable}`);
      if (final.cache.maxAgeSeconds !== undefined) cachePieces.push(`max-age=${final.cache.maxAgeSeconds}`);
      if (cachePieces.length) pieces.push(cachePieces.join(', '));
    }
    if (pieces.length) lines.push(`Final: ${pieces.join('; ')}`);
  }

  if (Array.isArray(perfInfo.chain) && perfInfo.chain.length) {
    lines.push(`Redirect hops: ${perfInfo.chain.length}`);
  }

  if (perfInfo.meta && perfInfo.meta.note) {
    lines.push(`Note: ${perfInfo.meta.note}`);
  }

  if (perfInfo.note) {
    lines.push(`Note: ${perfInfo.note}`);
  }

  return lines.length ? lines : ['Provided but empty.'];
}

function formatNotes(notes) {
  if (!Array.isArray(notes) || notes.length === 0) return ['None.'];
  return notes.map((n) => n || '(empty note)');
}

function formatClientErrors(clientInfo) {
  if (!clientInfo || !Array.isArray(clientInfo.clientErrors) || clientInfo.clientErrors.length === 0) {
    return null;
  }
  return clientInfo.clientErrors.map((e) => {
    const msg = (e.message || '').replace(/\n/g, ' ').slice(0, 120);
    const loc = e.filename ? ` @ ${e.filename}${e.line != null ? ':' + e.line : ''}` : '';
    return `[${e.type || 'error'}] ${msg}${loc}`;
  });
}

function formatResourceSummary(clientInfo) {
  if (!clientInfo || !Array.isArray(clientInfo.resourceSummary) || clientInfo.resourceSummary.length === 0) {
    return null;
  }
  return clientInfo.resourceSummary.map((r) => {
    const tag = r.failed ? 'Failed' : 'Slow';
    const name = (r.name || 'unknown').slice(-80);
    return `[${tag}] ${name} | ${r.durationMs != null ? r.durationMs + ' ms' : '—'}, ${r.transferSize} B${r.responseStatus != null ? ', status ' + r.responseStatus : ''}`;
  });
}

function formatWebVitals(clientInfo) {
  if (!clientInfo || !clientInfo.webVitals || typeof clientInfo.webVitals !== 'object') {
    return null;
  }
  const v = clientInfo.webVitals;
  const lines = [];
  if (v.lcp != null) lines.push(`LCP: ${Math.round(v.lcp)} ms`);
  if (v.fid != null) lines.push(`FID: ${Math.round(v.fid)} ms`);
  if (v.cls != null) lines.push(`CLS: ${v.cls}`);
  return lines.length ? lines : null;
}

function formatReportText(report) {
  const sections = [];
  sections.push('Client Check Diagnostic Report');
  sections.push(`Generated: ${report.generatedAt}`);
  sections.push(`Schema: v${report.schemaVersion}`);
  if (report.targetUrl) {
    sections.push(`Target URL: ${report.targetUrl}`);
  }
  sections.push('');

  const addSection = (title, lines) => {
    if (!lines || lines.length === 0) return;
    sections.push(title);
    lines.forEach((line) => {
      sections.push(`- ${line}`);
    });
    sections.push('');
  };

  addSection('[Client Info]', formatClientInfo(report.clientInfo));

  const clientErrorsLines = formatClientErrors(report.clientInfo);
  if (clientErrorsLines) addSection('[Client Errors]', clientErrorsLines);

  const resourceLines = formatResourceSummary(report.clientInfo);
  if (resourceLines) addSection('[Resource Summary]', resourceLines);

  const webVitalsLines = formatWebVitals(report.clientInfo);
  if (webVitalsLines) addSection('[Web Vitals]', webVitalsLines);

  addSection('[IP Info]', formatIpInfo(report.ipInfo));
  addSection('[DNS Info]', formatDnsInfo(report.dnsInfo));
  addSection('[Security Info]', formatSecurityInfo(report.securityInfo));
  addSection('[Performance Info]', formatPerfInfo(report.perfInfo));
  addSection('[Notes]', formatNotes(report.notes));

  return sections.join('\n').trimEnd();
}

router.post('/report/compile', (req, res) => {
  const format = (req.query.format || '').toString().toLowerCase();

  if (!req.body || typeof req.body !== 'object' || Array.isArray(req.body)) {
    return res.status(400).json({
      error: 'invalid_request',
      message: 'Body must be a JSON object containing optional clientInfo, ipInfo, dnsInfo, securityInfo, perfInfo, and notes fields.',
    });
  }

  if (format === 'pdf') {
    return res.status(501).json({
      error: 'not_implemented',
      message: 'PDF export stub; future work will render the compiled report as a PDF.',
    });
  }

  const report = {
    schemaVersion: SCHEMA_VERSION,
    generatedAt: new Date().toISOString(),
    targetUrl: typeof req.body.targetUrl === 'string' ? req.body.targetUrl.trim() || undefined : undefined,
    clientInfo: isPlainObject(req.body.clientInfo) ? req.body.clientInfo : null,
    ipInfo: isPlainObject(req.body.ipInfo) ? req.body.ipInfo : null,
    dnsInfo: isPlainObject(req.body.dnsInfo) ? req.body.dnsInfo : null,
    securityInfo: isPlainObject(req.body.securityInfo) ? req.body.securityInfo : null,
    perfInfo: isPlainObject(req.body.perfInfo) ? req.body.perfInfo : null,
    notes: normalizeNotes(req.body.notes),
  };

  const text = formatReportText(report);

  res.json({
    json: report,
    text,
  });
});

module.exports = router;
