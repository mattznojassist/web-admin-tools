const express = require('express');
const dns = require('node:dns').promises;
const net = require('node:net');

const { lookupIp } = require('../services/ipLookup');

const router = express.Router();

function normalizeIp(raw) {
  if (!raw || typeof raw !== 'string') return null;

  let ip = raw.trim();

  // Handle IPv6 in brackets with optional port: [2001:db8::1]:443
  const bracketMatch = ip.match(/^\[([^\]]+)\](?::\d+)?$/);
  if (bracketMatch) {
    ip = bracketMatch[1];
  }

  // Handle IPv4 with port suffix
  const ipv4WithPort = ip.match(/^(\d{1,3}(?:\.\d{1,3}){3})(?::\d+)?$/);
  if (ipv4WithPort) {
    ip = ipv4WithPort[1];
  }

  if (ip.startsWith('::ffff:')) {
    ip = ip.substring(7);
  }

  // Drop IPv6 zone index if present (e.g., fe80::1%lo0)
  ip = ip.split('%')[0];

  return ip;
}

function addUniqueIp(candidate, seen, chain) {
  if (!candidate || net.isIP(candidate) === 0) {
    return;
  }
  if (!seen.has(candidate)) {
    seen.add(candidate);
    chain.push(candidate);
  }
}

function buildIpChain(req) {
  const seen = new Set();
  const chain = [];

  const xForwardedFor = req.headers['x-forwarded-for'];
  if (typeof xForwardedFor === 'string' && xForwardedFor.trim().length > 0) {
    xForwardedFor.split(',').forEach((part) => {
      addUniqueIp(normalizeIp(part), seen, chain);
    });
  }

  const extraHeaders = ['x-real-ip', 'cf-connecting-ip', 'x-client-ip', 'fastly-client-ip'];
  extraHeaders.forEach((header) => {
    const value = req.headers[header];
    if (typeof value === 'string') {
      addUniqueIp(normalizeIp(value), seen, chain);
    }
  });

  addUniqueIp(normalizeIp(req.ip), seen, chain);

  return chain;
}

async function reverseLookup(ip) {
  if (!ip || net.isIP(ip) === 0) {
    return null;
  }

  try {
    const records = await dns.reverse(ip);
    if (!records || records.length === 0) {
      return null;
    }
    return records;
  } catch (err) {
    // Expected failures (no PTR record, etc.) are treated as null.
    const ignorableCodes = ['ENOTFOUND', 'ESERVFAIL', 'EREFUSED', 'ETIMEOUT', 'EAI_AGAIN'];
    if (err && ignorableCodes.includes(err.code)) {
      return null;
    }
    console.warn('Reverse DNS lookup failed', err);
    return null;
  }
}

router.get('/ip-info', async (req, res) => {
  try {
    const ipChain = buildIpChain(req);
    const normalizedReqIp = normalizeIp(req.ip);
    const primaryIp = normalizedReqIp && net.isIP(normalizedReqIp) !== 0 ? normalizedReqIp : ipChain[0] || null;

    const lookup = await lookupIp(primaryIp);
    const reverseDns = await reverseLookup(primaryIp);

    res.json({
      ip: primaryIp,
      ipChain: ipChain.length > 0 ? ipChain : null,
      geo: lookup.geo,
      asn: lookup.asn,
      reverseDns,
      proxyHints: lookup.proxyHints,
      rawProviderResponse: lookup.rawProviderResponse,
      note: lookup.note || null,
    });
  } catch (err) {
    console.error('Error handling /api/ip-info', err);
    res.status(500).json({
      error: 'internal_error',
      message: 'Failed to retrieve IP intelligence',
    });
  }
});

module.exports = router;
