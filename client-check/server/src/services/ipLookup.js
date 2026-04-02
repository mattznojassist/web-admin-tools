// Lightweight IP intelligence lookup helper.
// Uses a pluggable provider configured via environment variables.
// Falls back to null data with a note when not configured or if lookup fails.

const DEFAULT_RESULT = {
  geo: null,
  asn: null,
  proxyHints: null,
  rawProviderResponse: null,
  note: null,
};

function buildRequestUrl(baseUrl, ip, apiKey, apiKeyParam) {
  let url = baseUrl.trim();
  if (url.includes('{ip}')) {
    url = url.replace('{ip}', encodeURIComponent(ip));
  } else {
    const trailingSlash = url.endsWith('/');
    url = `${url}${trailingSlash ? '' : '/'}${encodeURIComponent(ip)}`;
  }

  if (apiKey) {
    const paramName = apiKeyParam || 'token';
    const separator = url.includes('?') ? '&' : '?';
    url = `${url}${separator}${encodeURIComponent(paramName)}=${encodeURIComponent(apiKey)}`;
  }

  return url;
}

function parseLatLon(data) {
  if (!data || typeof data !== 'object') return { latitude: null, longitude: null };

  if (typeof data.loc === 'string' && data.loc.includes(',')) {
    const [latStr, lonStr] = data.loc.split(',');
    const latitude = Number.parseFloat(latStr);
    const longitude = Number.parseFloat(lonStr);
    return {
      latitude: Number.isFinite(latitude) ? latitude : null,
      longitude: Number.isFinite(longitude) ? longitude : null,
    };
  }

  const latitude = data.latitude ?? data.lat ?? data.latitud;
  const longitude = data.longitude ?? data.lon ?? data.lng ?? data.long;

  return {
    latitude: Number.isFinite(Number(latitude)) ? Number(latitude) : null,
    longitude: Number.isFinite(Number(longitude)) ? Number(longitude) : null,
  };
}

function mapAsn(data) {
  if (!data || typeof data !== 'object') return null;

  // ipinfo/ipdata style object
  if (data.asn && typeof data.asn === 'object') {
    const asnCode = data.asn.asn || data.asn.id || data.asn.number || data.asn.asn_number;
    const name = data.asn.name || data.asn.org || data.asn.organization;
    const route = data.asn.route || data.asn.prefix || data.asn.network;
    if (asnCode || name || route) {
      return {
        asn: asnCode || null,
        name: name || null,
        route: route || null,
      };
    }
  }

  // Fallback string (e.g., "AS1234 Example ISP")
  if (typeof data.org === 'string' && data.org.trim().length > 0) {
    const match = data.org.match(/^AS?(\d+)\s+(.+)$/i);
    if (match) {
      return {
        asn: `AS${match[1]}`,
        name: match[2],
        route: null,
      };
    }
    return {
      asn: null,
      name: data.org,
      route: null,
    };
  }

  if (typeof data.asn === 'string' && data.asn.trim().length > 0) {
    return {
      asn: data.asn,
      name: data.isp || data.org || null,
      route: null,
    };
  }

  return null;
}

function mapProxyHints(data) {
  if (!data || typeof data !== 'object') return null;

  const privacy = data.privacy || data.security;
  if (privacy && typeof privacy === 'object') {
    const hints = {};
    ['vpn', 'proxy', 'tor', 'relay', 'hosting'].forEach((key) => {
      if (privacy[key] !== undefined) {
        hints[key] = Boolean(privacy[key]);
      }
    });
    if (Object.keys(hints).length > 0) {
      return hints;
    }
  }

  return null;
}

function mapProviderResponse(data) {
  if (!data || typeof data !== 'object') {
    return { ...DEFAULT_RESULT };
  }

  const { latitude, longitude } = parseLatLon(data);

  const geo = {
    country: data.country || null,
    region: data.region || data.region_name || data.state || null,
    city: data.city || null,
    latitude,
    longitude,
    timezone: data.timezone || data.time_zone || null,
  };

  const asn = mapAsn(data);
  const proxyHints = mapProxyHints(data);

  const rawProviderResponse = {
    country: data.country,
    region: data.region,
    city: data.city,
    loc: data.loc,
    org: data.org,
    asn: data.asn,
    privacy: data.privacy,
    security: data.security,
  };

  return {
    geo,
    asn,
    proxyHints,
    rawProviderResponse,
    note: null,
  };
}

async function lookupIp(ip) {
  const base = { ...DEFAULT_RESULT };

  if (!ip) {
    return { ...base, note: 'ip: not provided' };
  }

  const apiUrl = process.env.IPLOOKUP_API_URL || process.env.IPINFO_API_URL;
  const apiKey = process.env.IPLOOKUP_API_KEY || process.env.IPINFO_API_KEY;
  const apiKeyParam = process.env.IPLOOKUP_API_KEY_PARAM || 'token';
  const apiKeyHeader = process.env.IPLOOKUP_API_KEY_HEADER;

  if (!apiUrl) {
    return { ...base, note: 'ipLookupProvider: not configured' };
  }

  // If a header name is provided, prefer header-based auth. Otherwise, append as query param.
  const includeQueryKey = apiKey && !apiKeyHeader ? apiKey : null;
  const headers = {};
  if (apiKey && apiKeyHeader) {
    headers[apiKeyHeader] = apiKey;
  }

  const requestUrl = buildRequestUrl(apiUrl, ip, includeQueryKey, apiKeyParam);

  const controller = new AbortController();
  const timeout = Number(process.env.IPLOOKUP_TIMEOUT_MS) || 4000;
  const timer = setTimeout(() => controller.abort(), timeout);

  try {
    const response = await fetch(requestUrl, { headers, signal: controller.signal });

    if (!response.ok) {
      const body = await response.text().catch(() => '');
      console.error('IP lookup provider returned non-OK status', response.status, body);
      return { ...base, note: `ipLookupProvider: ${response.status} ${response.statusText}` };
    }

    let data;
    try {
      data = await response.json();
    } catch (err) {
      console.error('IP lookup provider returned invalid JSON', err);
      return { ...base, note: 'ipLookupProvider: invalid JSON response' };
    }

    const mapped = mapProviderResponse(data);
    return { ...base, ...mapped };
  } catch (err) {
    if (err.name === 'AbortError') {
      console.error('IP lookup provider request timed out');
      return { ...base, note: 'ipLookupProvider: timeout' };
    }
    console.error('IP lookup provider request failed', err);
    return { ...base, note: 'ipLookupProvider: lookup failed' };
  } finally {
    clearTimeout(timer);
  }
}

module.exports = {
  lookupIp,
};
