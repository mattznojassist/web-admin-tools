const express = require('express');
const http = require('node:http');
const https = require('node:https');

const router = express.Router();

function validateHttpUrl(raw) {
  if (!raw || typeof raw !== 'string') return null;
  try {
    const parsed = new URL(raw.trim());
    if (!['http:', 'https:'].includes(parsed.protocol) || !parsed.hostname) return null;
    return parsed;
  } catch (err) {
    return null;
  }
}

function getJson(urlString) {
  return new Promise((resolve) => {
    const u = new URL(urlString);
    const mod = u.protocol === 'https:' ? https : http;
    const req = mod.request(
      urlString,
      { method: 'GET' },
      (res) => {
        const chunks = [];
        res.on('data', (chunk) => chunks.push(chunk));
        res.on('end', () => {
          try {
            const body = Buffer.concat(chunks).toString('utf8');
            resolve(res.statusCode === 200 ? JSON.parse(body) : null);
          } catch (_) {
            resolve(null);
          }
        });
      }
    );
    req.on('error', () => resolve(null));
    req.setTimeout(15000, () => {
      req.destroy();
      resolve(null);
    });
    req.end();
  });
}

router.get('/check-url', async (req, res) => {
  const { url: urlParam } = req.query;
  const parsed = validateHttpUrl(urlParam);
  if (!parsed) {
    return res.status(400).json({
      error: 'invalid_url',
      message: 'Query parameter "url" is required and must be a valid http(s) URL.',
    });
  }

  const urlString = parsed.toString();
  const host = parsed.hostname;
  const base = `${req.protocol}://${req.get('host') || 'localhost'}`.replace(/\/+$/, '');

  const dnsUrl = `${base}/api/dns/lookup?host=${encodeURIComponent(host)}`;
  const perfUrl = `${base}/api/perf/http-check?url=${encodeURIComponent(urlString)}`;
  const securityUrl = parsed.protocol === 'https:' ? `${base}/api/security/https-check?url=${encodeURIComponent(urlString)}` : null;

  const tasks = [
    getJson(dnsUrl),
    getJson(perfUrl),
    securityUrl ? getJson(securityUrl) : Promise.resolve(null),
  ];

  try {
    const [dnsInfo, perfInfo, securityInfo] = await Promise.all(tasks);
    res.json({
      targetUrl: urlString,
      dnsInfo: dnsInfo || null,
      perfInfo: perfInfo || null,
      securityInfo: securityInfo || null,
    });
  } catch (err) {
    console.error('Error handling /api/check-url', err);
    res.status(500).json({ error: 'internal_error', message: 'Failed to run URL checks' });
  }
});

module.exports = router;
