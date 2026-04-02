const express = require('express');

const router = express.Router();

const HEADER_ALLOWLIST = [
  'host',
  'user-agent',
  'accept',
  'accept-language',
  'referer',
  'x-forwarded-for',
  'x-forwarded-proto',
  'x-forwarded-host',
  'x-real-ip',
  'accept-encoding',
];

function getClientIp(req) {
  const xForwardedFor = req.headers['x-forwarded-for'];
  if (typeof xForwardedFor === 'string' && xForwardedFor.trim().length > 0) {
    const forwardedIps = xForwardedFor
      .split(',')
      .map((part) => part.trim())
      .filter(Boolean);
    if (forwardedIps.length > 0) {
      return forwardedIps[0];
    }
  }

  if (req.ip) {
    return req.ip;
  }

  if (req.connection && req.connection.remoteAddress) {
    return req.connection.remoteAddress;
  }

  return null;
}

function filterHeaders(headers) {
  const filtered = {};
  HEADER_ALLOWLIST.forEach((key) => {
    if (headers[key] !== undefined) {
      filtered[key] = headers[key];
    }
  });
  return filtered;
}

router.get('/request-info', (req, res) => {
  const payload = {
    ip: getClientIp(req),
    method: req.method,
    path: req.originalUrl || req.url,
    headers: filterHeaders(req.headers),
  };

  res.json(payload);
});

module.exports = router;
