const tls = require('node:tls');
const https = require('node:https');

const SECURITY_HEADER_KEYS = [
  'strict-transport-security',
  'content-security-policy',
  'x-frame-options',
  'x-content-type-options',
  'referrer-policy',
  'permissions-policy',
  'x-xss-protection',
];

function parseSubjectAltNames(subjectAltName) {
  if (!subjectAltName || typeof subjectAltName !== 'string') return [];
  return subjectAltName
    .split(',')
    .map((entry) => entry.trim())
    .map((entry) => entry.replace(/^(DNS:|IP Address:)\s*/i, ''))
    .filter(Boolean);
}

function computeExpiry(validTo) {
  if (!validTo) return { daysUntilExpiry: null, isExpired: null };

  const expiryDate = new Date(validTo);
  if (Number.isNaN(expiryDate.getTime())) {
    return { daysUntilExpiry: null, isExpired: null };
  }

  const now = new Date();
  const diffMs = expiryDate - now;
  const daysUntilExpiry = Math.round(diffMs / (1000 * 60 * 60 * 24));
  const isExpired = diffMs < 0;
  return { daysUntilExpiry, isExpired };
}

function formatCertificate(cert) {
  if (!cert || typeof cert !== 'object' || Object.keys(cert).length === 0) {
    return null;
  }

  const subjectCN = cert.subject && cert.subject.CN ? cert.subject.CN : null;
  const issuer = cert.issuer && cert.issuer.CN ? cert.issuer.CN : cert.issuer || null;
  const validFrom = cert.valid_from || null;
  const validTo = cert.valid_to || null;
  const { daysUntilExpiry, isExpired } = computeExpiry(validTo);
  const fingerprint256 = cert.fingerprint256 || null;
  const fingerprint = cert.fingerprint || fingerprint256 || null;
  const subjectAltNames = parseSubjectAltNames(cert.subjectaltname);

  return {
    subjectCN,
    subjectAltNames,
    issuer,
    validFrom,
    validTo,
    daysUntilExpiry,
    isExpired,
    fingerprint,
    fingerprint256,
  };
}

function mapHeaders(headers) {
  const mapped = {};
  SECURITY_HEADER_KEYS.forEach((key) => {
    const value = headers[key];
    if (value === undefined) {
      mapped[key] = null;
      return;
    }

    if (Array.isArray(value)) {
      mapped[key] = value.join(', ');
    } else {
      mapped[key] = value;
    }
  });
  return mapped;
}

function fetchTlsDetails(host, port, timeoutMs = 4000) {
  return new Promise((resolve, reject) => {
    const socket = tls.connect({
      host,
      port,
      servername: host,
      ALPNProtocols: ['h2', 'http/1.1'],
      rejectUnauthorized: false,
    });

    const onError = (err) => {
      cleanup();
      reject(err);
    };

    const onTimeout = () => {
      cleanup();
      socket.destroy();
      reject(new Error('tls_timeout'));
    };

    const onSecureConnect = () => {
      try {
        const protocol = socket.getProtocol();
        const cipherInfo = socket.getCipher();
        const alpnProtocol = socket.alpnProtocol || null;
        const cert = socket.getPeerCertificate();

        const certificate = formatCertificate(cert);

        cleanup();
        socket.end();

        resolve({
          tls: {
            protocol: protocol || null,
            cipher: cipherInfo ? cipherInfo.name : null,
            cipherSuite: cipherInfo || null,
            alpnProtocol,
          },
          certificate,
        });
      } catch (err) {
        cleanup();
        reject(err);
      }
    };

    const cleanup = () => {
      socket.removeListener('error', onError);
      socket.removeListener('secureConnect', onSecureConnect);
      socket.removeListener('timeout', onTimeout);
      socket.setTimeout(0);
    };

    socket.setTimeout(timeoutMs, onTimeout);
    socket.once('error', onError);
    socket.once('secureConnect', onSecureConnect);
  });
}

function fetchSecurityHeaders(urlString, timeoutMs = 5000) {
  return new Promise((resolve, reject) => {
    const request = https.request(
      urlString,
      {
        method: 'GET',
        rejectUnauthorized: false,
      },
      (response) => {
        // Best-effort: we only care about headers, discard body.
        response.resume();

        const headers = response.headers || {};
        resolve(mapHeaders(headers));
      }
    );

    request.on('error', (err) => {
      reject(err);
    });

    request.setTimeout(timeoutMs, () => {
      request.destroy(new Error('http_timeout'));
    });

    request.end();
  });
}

async function checkHttps(targetUrl, overridePort) {
  const parsed = new URL(targetUrl);
  const host = parsed.hostname;
  const port = overridePort || (parsed.port ? Number(parsed.port) : 443);

  // Ensure the request URL includes the chosen port (for header fetch).
  parsed.port = String(port);

  const target = {
    url: parsed.toString(),
    host,
    port,
  };

  const metaNotes = [];
  const meta = {
    checkedAt: new Date().toISOString(),
  };

  let tlsResult = null;
  let certificate = null;
  let securityHeaders = null;

  try {
    const details = await fetchTlsDetails(host, port);
    tlsResult = details.tls || null;
    certificate = details.certificate || null;
  } catch (err) {
    metaNotes.push('TLS check failed');
  }

  try {
    securityHeaders = await fetchSecurityHeaders(parsed.toString());
  } catch (err) {
    metaNotes.push('Failed to fetch security headers');
  }

  if (metaNotes.length > 0) {
    meta.note = metaNotes.join(' | ');
  }

  return {
    target,
    tls: tlsResult,
    certificate,
    securityHeaders,
    meta,
  };
}

module.exports = {
  checkHttps,
};
