const express = require('express');
const http = require('node:http');
const https = require('node:https');

const router = express.Router();

const REDIRECT_STATUSES = new Set([301, 302, 303, 307, 308]);
const HEADER_SUBSET_KEYS = [
  'content-type',
  'content-length',
  'location',
  'cache-control',
  'expires',
  'etag',
  'last-modified',
  'content-encoding',
  'vary',
  'server',
  'date',
];

const MAX_REDIRECTS = 5;
const PER_REQUEST_TIMEOUT_MS = 8000;
const OVERALL_TIMEOUT_MS = 20000;
const BODY_BYTE_LIMIT = 128 * 1024; // Best-effort safeguard; we don't store bodies.
const USER_AGENT = 'client-check-perf/1.0';

function validateHttpUrl(raw) {
  if (!raw || typeof raw !== 'string') return null;
  try {
    const parsed = new URL(raw);
    if (!['http:', 'https:'].includes(parsed.protocol)) return null;
    if (!parsed.hostname) return null;
    if (!parsed.pathname) parsed.pathname = '/';
    return parsed;
  } catch (err) {
    return null;
  }
}

function resolveRedirect(location, baseUrl) {
  try {
    const target = new URL(location, baseUrl);
    if (!['http:', 'https:'].includes(target.protocol)) return null;
    return target.toString();
  } catch (err) {
    return null;
  }
}

function pickHeadersSubset(headers) {
  const subset = {};
  HEADER_SUBSET_KEYS.forEach((key) => {
    const value = getHeaderValue(headers, key);
    if (value !== null && value !== undefined) {
      subset[key] = value;
    }
  });
  return subset;
}

function getHeaderValue(headers, key) {
  const value = headers[key];
  if (Array.isArray(value)) return value[0];
  return value || null;
}

function parseCacheHeaders(headers) {
  const cacheControl = getHeaderValue(headers, 'cache-control');
  const expires = getHeaderValue(headers, 'expires');
  const etag = getHeaderValue(headers, 'etag');
  const lastModified = getHeaderValue(headers, 'last-modified');

  const directives = cacheControl
    ? cacheControl
        .split(',')
        .map((d) => d.trim().toLowerCase())
        .filter(Boolean)
    : [];

  const directiveSet = new Set(directives);

  const maxAgeDirective = directives.find((d) => d.startsWith('max-age='));
  const sMaxAgeDirective = directives.find((d) => d.startsWith('s-maxage='));

  const maxAgeSeconds = maxAgeDirective ? Number.parseInt(maxAgeDirective.split('=')[1], 10) : null;
  const sMaxAgeSeconds = sMaxAgeDirective ? Number.parseInt(sMaxAgeDirective.split('=')[1], 10) : null;

  const isCacheable = cacheControl
    ? !(directiveSet.has('no-store') || directiveSet.has('no-cache'))
    : null;

  return {
    cacheControl,
    expires,
    etag,
    lastModified,
    maxAgeSeconds: Number.isFinite(maxAgeSeconds) ? maxAgeSeconds : null,
    sMaxAgeSeconds: Number.isFinite(sMaxAgeSeconds) ? sMaxAgeSeconds : null,
    hasEtag: Boolean(etag),
    hasLastModified: Boolean(lastModified),
    isCacheable,
    directives: directives.length > 0 ? directives : undefined,
  };
}

function detectCompression(headers) {
  const encoding = getHeaderValue(headers, 'content-encoding');
  if (!encoding) return 'none';
  return encoding;
}

function hrDiffMs(start, end) {
  if (!start || !end) return null;
  const diff = end - start;
  return Number(diff) / 1_000_000;
}

function buildTimings(timestamps) {
  const { start, dnsLookupAt, tcpConnectionAt, tlsHandshakeAt, firstByteAt, endAt } = timestamps;

  return {
    dnsLookupMs: dnsLookupAt ? hrDiffMs(start, dnsLookupAt) : null,
    tcpConnectMs: tcpConnectionAt ? hrDiffMs(dnsLookupAt || start, tcpConnectionAt) : null,
    tlsHandshakeMs: tlsHandshakeAt ? hrDiffMs(tcpConnectionAt || dnsLookupAt || start, tlsHandshakeAt) : null,
    timeToFirstByteMs: firstByteAt ? hrDiffMs(start, firstByteAt) : null,
    totalTimeMs: endAt ? hrDiffMs(start, endAt) : null,
  };
}

function performRequest(urlString, timeoutMs = PER_REQUEST_TIMEOUT_MS) {
  return new Promise((resolve, reject) => {
    const urlObj = new URL(urlString);
    const isHttps = urlObj.protocol === 'https:';
    const httpModule = isHttps ? https : http;

    const timestamps = {
      start: process.hrtime.bigint(),
      dnsLookupAt: null,
      tcpConnectionAt: null,
      tlsHandshakeAt: null,
      firstByteAt: null,
      endAt: null,
    };

    let settled = false;
    let bytesRead = 0;
    let bodyLimitReached = false;
    let lastResponse = null;

    const finalize = (response, note) => {
      if (settled) return;
      settled = true;
      if (!timestamps.endAt) {
        timestamps.endAt = process.hrtime.bigint();
      }

      const activeResponse = response || lastResponse;
      const headers = activeResponse ? activeResponse.headers || {} : {};
      const statusCode = activeResponse ? activeResponse.statusCode || null : null;

      const hop = {
        url: urlString,
        statusCode,
        isRedirect: statusCode ? REDIRECT_STATUSES.has(statusCode) && Boolean(headers.location) : false,
        headersSubset: pickHeadersSubset(headers),
        timings: buildTimings(timestamps),
        note: note || undefined,
        _rawHeaders: headers,
      };

      resolve(hop);
    };

    const request = httpModule.request(
      {
        protocol: urlObj.protocol,
        hostname: urlObj.hostname,
        port: urlObj.port || (isHttps ? 443 : 80),
        path: `${urlObj.pathname || '/'}${urlObj.search || ''}`,
        method: 'GET',
        headers: {
          'User-Agent': USER_AGENT,
          Accept: '*/*',
        },
      },
      (response) => {
        lastResponse = response;
        timestamps.firstByteAt = process.hrtime.bigint();

        response.on('data', (chunk) => {
          if (!chunk) return;
          bytesRead += chunk.length;
          if (bytesRead > BODY_BYTE_LIMIT && !bodyLimitReached) {
            bodyLimitReached = true;
            response.destroy();
          }
        });

        response.on('end', () => {
          timestamps.endAt = process.hrtime.bigint();
          finalize(response, bodyLimitReached ? 'body_truncated' : undefined);
        });

        response.on('close', () => {
          finalize(response, bodyLimitReached ? 'body_truncated' : 'connection_closed');
        });

        response.on('error', (err) => {
          if (bodyLimitReached) {
            finalize(response, 'body_truncated');
          } else if (!settled) {
            reject(err);
          }
        });
      }
    );

    request.on('socket', (socket) => {
      socket.once('lookup', () => {
        timestamps.dnsLookupAt = process.hrtime.bigint();
      });
      socket.once('connect', () => {
        timestamps.tcpConnectionAt = process.hrtime.bigint();
      });
      socket.once('secureConnect', () => {
        timestamps.tlsHandshakeAt = process.hrtime.bigint();
      });
    });

    request.on('timeout', () => {
      request.destroy(new Error('request_timeout'));
    });

    request.on('error', (err) => {
      if (bodyLimitReached && (err.code === 'ECONNRESET' || err.message === 'socket hang up')) {
        finalize(lastResponse, 'body_truncated');
      } else if (!settled) {
        reject(err);
      }
    });

    request.setTimeout(timeoutMs);
    request.end();
  });
}

router.get('/perf/http-check', async (req, res) => {
  const { url: urlParam } = req.query;

  const parsed = validateHttpUrl(urlParam);
  if (!parsed) {
    return res.status(400).json({
      error: 'invalid_url',
      message: 'Query parameter "url" is required and must be a valid http(s) URL.',
    });
  }

  const normalizedTarget = parsed.toString();
  const startedAt = new Date();
  const overallStartMs = Date.now();
  const metaNotes = [];
  const chain = [];

  let currentUrl = normalizedTarget;

  try {
    for (let i = 0; i < MAX_REDIRECTS + 1; i += 1) {
      if (Date.now() - overallStartMs > OVERALL_TIMEOUT_MS) {
        metaNotes.push('overall_timeout');
        break;
      }

      const hop = await performRequest(currentUrl, PER_REQUEST_TIMEOUT_MS);
      chain.push(hop);

      const isRedirect = hop.isRedirect;
      const locationHeader = hop._rawHeaders ? hop._rawHeaders.location : null;
      const location = Array.isArray(locationHeader) ? locationHeader[0] : locationHeader;

      if (!isRedirect || !location) {
        break;
      }

      if (i >= MAX_REDIRECTS - 1) {
        metaNotes.push('max_redirects_reached');
        break;
      }

      const nextUrl = resolveRedirect(location, currentUrl);
      if (!nextUrl) {
        metaNotes.push('invalid_redirect_location');
        break;
      }

      currentUrl = nextUrl;
    }
  } catch (err) {
    console.error('Error handling /api/perf/http-check', err);
    return res.status(500).json({ error: 'internal_error', message: 'Failed to perform HTTP check' });
  }

  const completedAt = new Date();
  const finalHop = chain.length > 0 ? chain[chain.length - 1] : null;

  const responsePayload = {
    target: {
      input: urlParam,
      normalized: normalizedTarget,
    },
    chain: chain.map((hop, idx) => ({
      index: idx + 1,
      url: hop.url,
      statusCode: hop.statusCode,
      isRedirect: hop.isRedirect,
      headersSubset: hop.headersSubset,
      timings: hop.timings,
      note: hop.note,
    })),
    final: finalHop
      ? {
          url: finalHop.url,
          statusCode: finalHop.statusCode,
          compression: detectCompression(finalHop._rawHeaders || {}),
          cache: parseCacheHeaders(finalHop._rawHeaders || {}),
          timings: finalHop.timings,
          note: finalHop.note,
        }
      : null,
    meta: {
      startedAt: startedAt.toISOString(),
      completedAt: completedAt.toISOString(),
      totalHops: chain.length,
      maxRedirects: MAX_REDIRECTS,
      note: metaNotes.length > 0 ? metaNotes.join(' | ') : undefined,
    },
  };

  res.json(responsePayload);
});

router.get('/perf/lighthouse-stub', (req, res) => {
  const { url: urlParam } = req.query;
  const parsed = validateHttpUrl(urlParam);
  if (!parsed) {
    return res.status(400).json({
      error: 'invalid_url',
      message: 'Query parameter "url" is required and must be a valid http(s) URL.',
    });
  }

  res.json({
    target: {
      input: urlParam,
      normalized: parsed.toString(),
    },
    notImplemented: true,
    message:
      'Lighthouse integration is not implemented in this milestone. It can be added via Puppeteer/Chrome in a separate worker or queued job to avoid blocking API calls.',
  });
});

module.exports = router;
