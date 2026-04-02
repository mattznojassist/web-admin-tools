const express = require('express');
const net = require('node:net');

const { checkHttps } = require('../services/tlsCheck');
const { scanPorts } = require('../services/portScan');
const { threatCheck } = require('../services/threatLookup');

const router = express.Router();

function isValidHostname(raw) {
  if (!raw || typeof raw !== 'string') return false;
  const host = raw.trim();
  if (host.length === 0 || host.length > 253) return false;
  if (host.includes('/') || host.includes(' ')) return false;
  const withoutTrailingDot = host.endsWith('.') ? host.slice(0, -1) : host;
  const labels = withoutTrailingDot.split('.');
  return labels.every((label) => {
    if (label.length === 0 || label.length > 63) return false;
    if (!/^[a-z0-9-]+$/i.test(label)) return false;
    if (label.startsWith('-') || label.endsWith('-')) return false;
    return true;
  });
}

function normalizeHost(raw) {
  if (!raw || typeof raw !== 'string') return null;
  const trimmed = raw.trim();
  if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
    return trimmed.slice(1, -1);
  }
  return trimmed;
}

function isValidHostOrIp(raw) {
  if (!raw || typeof raw !== 'string') return false;
  const normalized = normalizeHost(raw);
  if (!normalized) return false;
  if (net.isIP(normalized) !== 0) return true;
  return isValidHostname(normalized);
}

function parseHttpsUrl(value) {
  try {
    const parsed = new URL(value);
    if (parsed.protocol !== 'https:' || !parsed.hostname) {
      return null;
    }
    return parsed;
  } catch (err) {
    return null;
  }
}

function parsePortOverride(portParam) {
  if (!portParam) return null;
  const port = Number.parseInt(portParam, 10);
  if (!Number.isInteger(port) || port <= 0 || port > 65535) return undefined;
  return port;
}

router.get('/security/https-check', async (req, res) => {
  const { url: urlParam, port: portParam } = req.query;

  const parsedUrl = parseHttpsUrl(urlParam);
  if (!parsedUrl) {
    return res.status(400).json({
      error: 'invalid_url',
      message: 'Query parameter "url" is required, must start with https://, and include a valid host.',
    });
  }

  const parsedPort = parsePortOverride(portParam);
  if (portParam !== undefined && parsedPort === undefined) {
    return res.status(400).json({
      error: 'invalid_port',
      message: 'If provided, "port" must be an integer between 1 and 65535.',
    });
  }

  const portOverride = parsedPort || (parsedUrl.port ? Number(parsedUrl.port) : 443);

  try {
    const result = await checkHttps(parsedUrl.toString(), portOverride);
    res.json(result);
  } catch (err) {
    console.error('Error handling /api/security/https-check', err);
    res.status(500).json({ error: 'internal_error', message: 'Failed to perform HTTPS check' });
  }
});

router.get('/security/port-scan', async (req, res) => {
  const { host, ports } = req.query;

  if (!host || !isValidHostOrIp(host)) {
    return res.status(400).json({
      error: 'invalid_host',
      message: 'Query parameter "host" is required and must be a valid hostname or IP address.',
    });
  }

  try {
    const normalizedHost = normalizeHost(host);
    const result = await scanPorts(normalizedHost, ports);
    res.json(result);
  } catch (err) {
    console.error('Error handling /api/security/port-scan', err);
    res.status(500).json({ error: 'internal_error', message: 'Failed to perform port scan' });
  }
});

router.get('/security/threat-check', async (req, res) => {
  const { host } = req.query;

  if (!host || !isValidHostOrIp(host)) {
    return res.status(400).json({
      error: 'invalid_host',
      message: 'Query parameter "host" is required and must be a valid hostname or IP address.',
    });
  }

  try {
    const normalizedHost = normalizeHost(host);
    const lookup = await threatCheck(normalizedHost);

    res.json({
      host: normalizedHost,
      listed: lookup.listed,
      sources: lookup.sources,
      riskScore: lookup.riskScore,
      rawProviderResponse: lookup.rawProviderResponse,
      note: lookup.note || null,
      meta: {
        checkedAt: new Date().toISOString(),
      },
    });
  } catch (err) {
    console.error('Error handling /api/security/threat-check', err);
    res.status(500).json({ error: 'internal_error', message: 'Failed to perform threat check' });
  }
});

module.exports = router;
