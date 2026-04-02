const DEFAULT_RESULT = {
  listed: null,
  sources: null,
  riskScore: null,
  rawProviderResponse: null,
  note: null,
};

function buildRequestUrl(baseUrl, host, apiKey, apiKeyParam) {
  let url = baseUrl.trim();

  if (url.includes('{host}')) {
    url = url.replace('{host}', encodeURIComponent(host));
  } else if (url.includes('{target}')) {
    url = url.replace('{target}', encodeURIComponent(host));
  } else {
    const separator = url.includes('?') ? '&' : '?';
    url = `${url}${separator}target=${encodeURIComponent(host)}`;
  }

  if (apiKey) {
    const paramName = apiKeyParam || 'apikey';
    const separator = url.includes('?') ? '&' : '?';
    url = `${url}${separator}${encodeURIComponent(paramName)}=${encodeURIComponent(apiKey)}`;
  }

  return url;
}

function mapResponse(data) {
  if (!data || typeof data !== 'object') {
    return { ...DEFAULT_RESULT, note: 'threatLookupProvider: empty response' };
  }

  const listed = data.listed ?? data.blacklisted ?? data.malicious ?? data.blocked ?? null;
  const sources = Array.isArray(data.sources)
    ? data.sources
    : Array.isArray(data.lists)
      ? data.lists
      : Array.isArray(data.engines)
        ? data.engines
        : null;
  const riskScore = Number.isFinite(Number(data.risk))
    ? Number(data.risk)
    : Number.isFinite(Number(data.score))
      ? Number(data.score)
      : null;

  const rawProviderResponse = {
    listed: data.listed,
    blacklisted: data.blacklisted,
    malicious: data.malicious,
    blocked: data.blocked,
    sources: data.sources || data.lists || data.engines,
    risk: data.risk ?? data.score,
    detail: data.detail || data.message,
  };

  return {
    listed: typeof listed === 'boolean' ? listed : null,
    sources,
    riskScore,
    rawProviderResponse,
    note: null,
  };
}

async function threatCheck(host) {
  const base = { ...DEFAULT_RESULT };

  const apiUrl = process.env.THREATLOOKUP_API_URL;
  const apiKey = process.env.THREATLOOKUP_API_KEY;
  const apiKeyParam = process.env.THREATLOOKUP_API_KEY_PARAM || 'apikey';
  const apiKeyHeader = process.env.THREATLOOKUP_API_KEY_HEADER;

  if (!apiUrl) {
    return { ...base, note: 'threatLookupProvider: not configured' };
  }

  const headers = {};
  const includeQueryKey = apiKey && !apiKeyHeader ? apiKey : null;
  if (apiKey && apiKeyHeader) {
    headers[apiKeyHeader] = apiKey;
  }

  const requestUrl = buildRequestUrl(apiUrl, host, includeQueryKey, apiKeyParam);

  const controller = new AbortController();
  const timeout = Number(process.env.THREATLOOKUP_TIMEOUT_MS) || 4000;
  const timer = setTimeout(() => controller.abort(), timeout);

  try {
    const response = await fetch(requestUrl, { headers, signal: controller.signal });

    if (!response.ok) {
      const body = await response.text().catch(() => '');
      console.error('Threat lookup provider returned non-OK status', response.status, body);
      return { ...base, note: `threatLookupProvider: ${response.status} ${response.statusText}` };
    }

    let data;
    try {
      data = await response.json();
    } catch (err) {
      console.error('Threat lookup provider returned invalid JSON', err);
      return { ...base, note: 'threatLookupProvider: invalid JSON response' };
    }

    const mapped = mapResponse(data);
    return { ...base, ...mapped };
  } catch (err) {
    if (err.name === 'AbortError') {
      console.error('Threat lookup provider request timed out');
      return { ...base, note: 'threatLookupProvider: timeout' };
    }
    console.error('Threat lookup provider request failed', err);
    return { ...base, note: 'threatLookupProvider: lookup failed' };
  } finally {
    clearTimeout(timer);
  }
}

module.exports = {
  threatCheck,
};
