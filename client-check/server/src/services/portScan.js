const net = require('node:net');

const DEFAULT_PORTS = [21, 22, 25, 80, 443, 465, 587, 993, 995, 8080, 8443];

function parsePorts(portsParam) {
  if (!portsParam || typeof portsParam !== 'string') {
    return DEFAULT_PORTS;
  }

  const ports = portsParam
    .split(',')
    .map((p) => Number.parseInt(p.trim(), 10))
    .filter((p) => Number.isInteger(p) && p > 0 && p <= 65535);

  if (ports.length === 0) {
    return DEFAULT_PORTS;
  }

  // Deduplicate while preserving order.
  const seen = new Set();
  const unique = [];
  ports.forEach((p) => {
    if (!seen.has(p)) {
      seen.add(p);
      unique.push(p);
    }
  });

  return unique;
}

function mapErrorToStatus(err) {
  if (!err || !err.code) return 'error';

  if (err.code === 'ECONNREFUSED') return 'closed';
  if (err.code === 'ETIMEDOUT') return 'filtered';
  if (['EHOSTUNREACH', 'ENETUNREACH', 'EADDRNOTAVAIL'].includes(err.code)) return 'filtered';

  return 'error';
}

function scanSinglePort(host, port, timeoutMs = 1500) {
  return new Promise((resolve) => {
    const socket = new net.Socket();
    let resolved = false;

    const finalize = (status, errorCode) => {
      if (resolved) return;
      resolved = true;
      socket.destroy();
      resolve({ port, status, error: errorCode || undefined });
    };

    socket.setTimeout(timeoutMs, () => finalize('filtered', 'ETIMEDOUT'));

    socket.once('connect', () => finalize('open'));

    socket.once('error', (err) => {
      const status = mapErrorToStatus(err);
      finalize(status, err.code || undefined);
    });

    socket.connect(port, host);
  });
}

async function scanPorts(host, portsParam) {
  const ports = parsePorts(portsParam);

  const results = await Promise.all(ports.map((port) => scanSinglePort(host, port)));

  const meta = {
    scannedAt: new Date().toISOString(),
    note: 'Lightweight TCP connect scan. Results are best-effort and may vary by firewall or filtering.',
  };

  return { host, ports: results, meta };
}

module.exports = {
  scanPorts,
  DEFAULT_PORTS,
};
