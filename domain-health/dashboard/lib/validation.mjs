const DOMAIN_RE = /^(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/;
const INCIDENT_ID_RE = /^[a-f0-9]{16,64}$/;

export function isConfiguredDomain(domain, config) {
  return typeof domain === "string" &&
    DOMAIN_RE.test(domain) &&
    Array.isArray(config?.registered_domains) &&
    config.registered_domains.includes(domain);
}

export function validateDomain(domain, config) {
  const normalized = typeof domain === "string" ? domain.trim().toLowerCase() : "";
  if (!isConfiguredDomain(normalized, config)) {
    const error = new Error("Unknown domain");
    error.code = "UNKNOWN_DOMAIN";
    throw error;
  }
  return normalized;
}

export function validateIncidentId(value) {
  if (typeof value !== "string" || !INCIDENT_ID_RE.test(value)) {
    const error = new Error("Invalid incident ID");
    error.code = "INVALID_INCIDENT_ID";
    throw error;
  }
  return value;
}

export function validateAcknowledgement(body) {
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    const error = new Error("Request body must be a JSON object");
    error.code = "INVALID_ACKNOWLEDGEMENT";
    throw error;
  }
  const keys = Object.keys(body);
  if (keys.length !== 1 || keys[0] !== "note" || typeof body.note !== "string") {
    const error = new Error("Acknowledgement requires only a note string");
    error.code = "INVALID_ACKNOWLEDGEMENT";
    throw error;
  }
  const note = body.note.trim();
  if (note.length < 1 || note.length > 500) {
    const error = new Error("Acknowledgement note must be 1 to 500 characters");
    error.code = "INVALID_ACKNOWLEDGEMENT";
    throw error;
  }
  if (/\p{Cc}/u.test(note)) {
    const error = new Error("Acknowledgement note contains invalid characters");
    error.code = "INVALID_ACKNOWLEDGEMENT";
    throw error;
  }
  return { note };
}
