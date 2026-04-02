const express = require('express');
const dns = require('node:dns').promises;

const { Resolver } = dns;

const router = express.Router();

const PUBLIC_RESOLVERS = [
  { name: 'Cloudflare', servers: ['1.1.1.1'] },
  { name: 'Google', servers: ['8.8.8.8'] },
  { name: 'Quad9', servers: ['9.9.9.9'] },
];

function normalizeHost(raw) {
  if (!raw || typeof raw !== 'string') return null;
  const trimmed = raw.trim().toLowerCase();
  if (trimmed.endsWith('.')) {
    return trimmed.slice(0, -1);
  }
  return trimmed;
}

function isValidHostname(raw) {
  if (!raw || typeof raw !== 'string') return false;
  const host = raw.trim();

  if (host.length === 0 || host.length > 253) return false;
  if (host.includes('/') || /^https?:\/\//i.test(host)) return false;

  const withoutTrailingDot = host.endsWith('.') ? host.slice(0, -1) : host;
  const labels = withoutTrailingDot.split('.');

  return labels.every((label) => {
    if (label.length === 0 || label.length > 63) return false;
    if (!/^[a-z0-9-]+$/i.test(label)) return false;
    if (label.startsWith('-') || label.endsWith('-')) return false;
    return true;
  });
}

async function resolveTxt(host) {
  const records = await dns.resolveTxt(host);
  // resolveTxt returns an array of string arrays. Flatten and join.
  return records.map((entry) => entry.join(''));
}

async function performLookup(host) {
  const records = {
    A: [],
    AAAA: [],
    CNAME: [],
    MX: [],
    NS: [],
    TXT: [],
  };

  const errors = [];

  const lookups = [
    { type: 'A', fn: () => dns.resolve4(host) },
    { type: 'AAAA', fn: () => dns.resolve6(host) },
    { type: 'CNAME', fn: () => dns.resolveCname(host) },
    { type: 'MX', fn: () => dns.resolveMx(host) },
    { type: 'NS', fn: () => dns.resolveNs(host) },
    { type: 'TXT', fn: () => resolveTxt(host) },
  ];

  for (const lookup of lookups) {
    try {
      const result = await lookup.fn();
      records[lookup.type] = Array.isArray(result) ? result : [];
    } catch (err) {
      const code = err && err.code ? err.code : 'error';
      errors.push(`${lookup.type}: ${code}`);
      records[lookup.type] = [];
    }
  }

  return { records, errors };
}

async function queryResolver(host, resolverConfig) {
  const resolver = new Resolver();
  resolver.setServers(resolverConfig.servers);

  const result = {
    resolver: resolverConfig.name,
    servers: resolverConfig.servers,
    A: [],
    AAAA: [],
    errors: [],
  };

  try {
    result.A = await resolver.resolve4(host);
  } catch (err) {
    result.errors.push(`A: ${err?.code || 'error'}`);
  }

  try {
    result.AAAA = await resolver.resolve6(host);
  } catch (err) {
    result.errors.push(`AAAA: ${err?.code || 'error'}`);
  }

  if (result.errors.length === 0) {
    delete result.errors;
  }

  return result;
}

router.get('/dns/lookup', async (req, res) => {
  const { host: hostParam } = req.query;

  if (!hostParam || !isValidHostname(hostParam)) {
    return res.status(400).json({
      error: 'invalid_host',
      message: 'Query parameter "host" is required and must be a valid hostname/domain.',
    });
  }

  const host = normalizeHost(hostParam);

  try {
    const { records, errors } = await performLookup(host);

    const meta = {
      queriedAt: new Date().toISOString(),
    };
    if (errors.length > 0) {
      meta.note = `Partial results: ${errors.join('; ')}`;
    }

    res.json({ host, records, meta });
  } catch (err) {
    console.error('Error handling /api/dns/lookup', err);
    res.status(500).json({
      error: 'internal_error',
      message: 'Failed to perform DNS lookup',
    });
  }
});

router.get('/dns/propagation', async (req, res) => {
  const { host: hostParam } = req.query;

  if (!hostParam || !isValidHostname(hostParam)) {
    return res.status(400).json({
      error: 'invalid_host',
      message: 'Query parameter "host" is required and must be a valid hostname/domain.',
    });
  }

  const host = normalizeHost(hostParam);

  try {
    const resolverChecks = await Promise.all(
      PUBLIC_RESOLVERS.map((resolverConfig) => queryResolver(host, resolverConfig))
    );

    const meta = {
      queriedAt: new Date().toISOString(),
      note: 'Best-effort propagation check across common public resolvers (A/AAAA only).',
    };

    res.json({ host, resolvers: resolverChecks, meta });
  } catch (err) {
    console.error('Error handling /api/dns/propagation', err);
    res.status(500).json({
      error: 'internal_error',
      message: 'Failed to perform DNS propagation check',
    });
  }
});

module.exports = router;
