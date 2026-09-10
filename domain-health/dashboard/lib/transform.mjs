import { createHash } from "node:crypto";

export const STATUS_PRECEDENCE = Object.freeze({ healthy: 0, "no-data": 1, warning: 2, failure: 3 });
const CATEGORY_META = Object.freeze({
  registration: ["Registration", "Valid and protected"],
  dns: ["DNS", "Expected records present"],
  https: ["HTTPS", "Endpoints responding"],
  tls: ["TLS", "Certificates valid"],
  cloudflare: ["Cloudflare", "Zone and routes match"]
});

export function worstStatus(statuses, { ignoreNoData = false } = {}) {
  const valid = statuses.filter((status) => status in STATUS_PRECEDENCE && !(ignoreNoData && status === "no-data"));
  if (!valid.length) return "no-data";
  return valid.reduce((worst, status) => STATUS_PRECEDENCE[status] > STATUS_PRECEDENCE[worst] ? status : worst, "healthy");
}

export function sanitizeText(value, maxLength = 500) {
  let text = String(value ?? "")
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, "")
    .replace(/\x1b\[[0-9;]*m/g, "")
    .replace(/(?:\/Users|\/home|\/private|\/tmp|\/var\/folders)\/[^\s,;]+/gi, "[internal path]")
    .replace(/(?:bearer\s+|(?:api[_ -]?key|token|secret|password)\s*[:=]\s*)[^\s,;]+/gi, "[redacted]")
    .replace(/\b(?:sk|pk|ghp|github_pat|cf)-[A-Za-z0-9_-]{12,}\b/g, "[redacted]")
    .replace(/\b(?:\d{1,3}\.){3}\d{1,3}\b/g, "[redacted address]")
    .replace(/(?<![A-Za-z0-9])(?:[A-Fa-f0-9]{0,4}:){2,7}[A-Fa-f0-9]{0,4}(?![A-Za-z0-9])/g, "[redacted address]")
    .replace(/\s+/g, " ")
    .trim();
  if (text.length > maxLength) text = `${text.slice(0, maxLength - 1)}…`;
  return text;
}

function normalizedIncidentMessage(message) {
  return sanitizeText(message).toLowerCase()
    .replace(/\b\d{4}-\d{2}-\d{2}t[^\s]+/g, "<time>")
    .replace(/\b\d+\s+more days\b/g, "<days>");
}

export function stableIncidentId(domain, category, name, message) {
  if (domain && typeof domain === "object") {
    const incident = domain;
    domain = incident.domain;
    category = incident.category ?? "uncategorized";
    name = incident.name;
    message = incident.message;
  }
  return createHash("sha256")
    .update([domain, category, sanitizeText(name).toLowerCase(), normalizedIncidentMessage(message)].join("\0"))
    .digest("hex")
    .slice(0, 24);
}

function resultStatus(checks) {
  if (!checks.length) return "no-data";
  if (checks.some((check) => check.level === "fail")) return "failure";
  if (checks.some((check) => check.level === "warn")) return "warning";
  return "healthy";
}

function summaryFor(category, status, checks) {
  if (status === "no-data") return "No recent data";
  const issues = checks.filter((check) => check.level === "warn" || check.level === "fail");
  if (issues.length) return issues.length === 1 ? issues[0].message : `${issues.length} issues need attention`;
  return CATEGORY_META[category][1];
}

function categoryShell(key) {
  return { status: "no-data", label: CATEGORY_META[key][0], summary: "No recent data", checks: [] };
}

function domainForHost(hostname, registeredDomains) {
  return registeredDomains.find((domain) => hostname === domain || hostname.endsWith(`.${domain}`)) ?? null;
}

function levelName(level) {
  const normalized = String(level ?? "").toUpperCase();
  return ({ PASS: "pass", WARN: "warn", FAIL: "fail", INFO: "info" })[normalized] ?? "info";
}

function addCheck(domainMap, domain, category, result) {
  if (!domain || !domainMap.has(domain) || !CATEGORY_META[category]) return;
  domainMap.get(domain).categories[category].checks.push({
    level: levelName(result.level),
    name: sanitizeText(result.name, 160),
    message: sanitizeText(result.message)
  });
}

function targetMaps(config) {
  const byName = new Map();
  for (const target of [...(config.targets ?? []), ...(config.known_issues ?? [])]) {
    try {
      const url = new URL(target.url);
      const domain = domainForHost(url.hostname.toLowerCase(), config.registered_domains);
      if (domain) byName.set(target.name, { target, url, domain });
    } catch { /* Invalid target config is ignored in the browser model. */ }
  }
  return byName;
}

export function transformMonitorResult(raw, config) {
  const registered = [...new Set(config?.registered_domains ?? [])].map(String).sort();
  const zoneDomains = new Set(config?.zone_domains ?? []);
  const parsedCheckedAt = new Date(raw?.checked_at ?? Date.now());
  const checkedAt = Number.isFinite(parsedCheckedAt.getTime())
    ? (typeof raw?.checked_at === "string" ? raw.checked_at : parsedCheckedAt.toISOString())
    : new Date().toISOString();
  const domainMap = new Map(registered.map((name) => [name, {
    name,
    status: "no-data",
    issueCount: 0,
    lastCheckedAt: checkedAt,
    categories: Object.fromEntries(Object.keys(CATEGORY_META).map((key) => [key, categoryShell(key)])),
    endpoints: [],
    incidents: []
  }]));
  const targets = targetMaps(config);

  for (const [targetName, meta] of targets) {
    domainMap.get(meta.domain)?.endpoints.push({
      name: sanitizeText(targetName, 160),
      url: `${meta.url.protocol}//${meta.url.host}${meta.url.pathname}`,
      status: "no-data",
      checks: []
    });
  }

  for (const source of Array.isArray(raw?.results) ? raw.results : []) {
    const result = { level: source?.level, name: sanitizeText(source?.name, 160), message: sanitizeText(source?.message) };
    const targetMeta = targets.get(source?.name);
    if (targetMeta) {
      const domainEntry = domainMap.get(targetMeta.domain);
      const endpoint = domainEntry.endpoints.find((item) => item.name === sanitizeText(source.name, 160));
      const check = { level: levelName(source.level), message: result.message };
      endpoint.checks.push(check);
      addCheck(domainMap, targetMeta.domain, /^TLS\b/i.test(result.message) ? "tls" : "https", result);
      continue;
    }

    if (source?.name === "Domain registrations") {
      for (const domain of registered) addCheck(domainMap, domain, "registration", result);
      continue;
    }
    if (source?.name === "Cloudflare zones") {
      for (const domain of zoneDomains) addCheck(domainMap, domain, "cloudflare", result);
      continue;
    }

    let domain = registered.find((item) => source?.name === item || String(source?.name).startsWith(`${item} `));
    if (!domain) continue;
    if (/DNS inventory$/i.test(source.name)) addCheck(domainMap, domain, "dns", result);
    else if (/Worker routes$/i.test(source.name) || /^Cloudflare zone\b/i.test(result.message)) addCheck(domainMap, domain, "cloudflare", result);
    else if (/nameserver/i.test(result.message)) addCheck(domainMap, domain, "dns", result);
    else addCheck(domainMap, domain, "registration", result);
  }

  for (const domain of domainMap.values()) {
    for (const [key, category] of Object.entries(domain.categories)) {
      category.status = resultStatus(category.checks);
      category.summary = summaryFor(key, category.status, category.checks);
    }
    for (const endpoint of domain.endpoints) endpoint.status = resultStatus(endpoint.checks);
    const applicable = Object.entries(domain.categories)
      .filter(([key]) => key !== "cloudflare" || zoneDomains.has(domain.name))
      .map(([, category]) => category.status);
    domain.status = worstStatus(applicable, { ignoreNoData: true });
    if (domain.status === "no-data" && applicable.some((value) => value === "healthy")) domain.status = "healthy";

    for (const [categoryName, category] of Object.entries(domain.categories)) {
      for (const check of category.checks) {
        if (check.level !== "warn" && check.level !== "fail") continue;
        domain.incidents.push({
          id: stableIncidentId(domain.name, categoryName, check.name, check.message),
          checkedAt,
          status: check.level === "fail" ? "failure" : "warning",
          category: categoryName,
          name: check.name,
          message: check.message
        });
      }
    }
    domain.issueCount = domain.incidents.length;
    domain.endpoints.sort((a, b) => a.name.localeCompare(b.name));
  }

  const domains = [...domainMap.values()];
  const counts = { healthy: 0, warning: 0, failure: 0, noData: 0 };
  for (const domain of domains) counts[domain.status === "no-data" ? "noData" : domain.status] += 1;
  return { checkedAt, overallStatus: worstStatus(domains.map((domain) => domain.status)), counts, domains };
}

export function buildEmptyPortfolio(config, { now = new Date(), run = { active: false, startedAt: null, scope: null }, nextRunAt = null } = {}) {
  const domains = [...new Set(config?.registered_domains ?? [])].sort().map((name) => ({
    name, status: "no-data", issueCount: 0, lastCheckedAt: null,
    categories: Object.fromEntries(Object.keys(CATEGORY_META).map((key) => [key, {
      status: "no-data", label: CATEGORY_META[key][0], summary: "No recent data"
    }]))
  }));
  return {
    generatedAt: now.toISOString(), lastRunAt: null, nextRunAt, run,
    overallStatus: "no-data",
    counts: { healthy: 0, warning: 0, failure: 0, noData: domains.length }, domains
  };
}

function publicDomain(domain) {
  return {
    name: domain.name, status: domain.status, issueCount: domain.issueCount,
    lastCheckedAt: domain.lastCheckedAt,
    categories: Object.fromEntries(Object.entries(domain.categories).map(([key, value]) => [key, {
      status: value.status, label: value.label, summary: value.summary
    }]))
  };
}

export function portfolioFromSnapshots(snapshots, config, run = { active: false, startedAt: null, scope: null }, options = {}) {
  const now = options.now instanceof Date ? options.now : new Date(options.now ?? Date.now());
  const nextRunAt = options.nextRunAt ?? null;
  const latest = [...snapshots].sort((a, b) => Date.parse(b.checkedAt) - Date.parse(a.checkedAt))[0];
  if (!latest) return buildEmptyPortfolio(config, { now, run, nextRunAt });
  const stale = options.stale === true;
  const domains = latest.domains.map(publicDomain).sort((a, b) => a.name.localeCompare(b.name));
  if (stale) {
    for (const domain of domains) {
      domain.status = "no-data";
      domain.issueCount = 0;
      for (const category of Object.values(domain.categories)) {
        category.status = "no-data";
        category.summary = "Last result is stale";
      }
    }
  }
  return {
    generatedAt: now.toISOString(), lastRunAt: latest.checkedAt, nextRunAt, run,
    stale,
    overallStatus: stale ? "no-data" : latest.overallStatus,
    counts: stale ? { healthy: 0, warning: 0, failure: 0, noData: domains.length } : latest.counts,
    domains
  };
}

export function domainDetailFromSnapshots(domainName, snapshots, config, acknowledgements = {}, run = { active: false, startedAt: null, scope: null }) {
  const newest = [...snapshots].sort((a, b) => Date.parse(b.checkedAt) - Date.parse(a.checkedAt));
  const latestDomain = newest[0]?.domains?.find((item) => item.name === domainName);
  const empty = buildEmptyPortfolio(config).domains.find((item) => item.name === domainName);
  const domain = latestDomain ?? empty;
  if (!domain) return null;
  const history = [];
  const incidentMap = new Map();
  for (const snapshot of newest) {
    const item = snapshot.domains?.find((entry) => entry.name === domainName);
    if (!item) continue;
    const checks = Object.values(item.categories ?? {}).flatMap((category) => category.checks ?? []);
    history.push({
      checkedAt: snapshot.checkedAt,
      status: item.status,
      counts: {
        pass: checks.filter((check) => check.level === "pass").length,
        warn: checks.filter((check) => check.level === "warn").length,
        fail: checks.filter((check) => check.level === "fail").length
      }
    });
    for (const incident of item.incidents ?? []) {
      if (!incidentMap.has(incident.id)) incidentMap.set(incident.id, {
        ...incident,
        acknowledgement: acknowledgements[incident.id] ?? null
      });
    }
  }
  return {
    domain: publicDomain(domain), run,
    endpoints: latestDomain?.endpoints ?? [],
    history,
    incidents: [...incidentMap.values()]
  };
}
