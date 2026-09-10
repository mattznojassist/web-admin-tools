(() => {
  "use strict";

  const BASE_PATH = "";
  const CATEGORY_ORDER = ["registration", "dns", "https", "tls", "cloudflare"];
  const STATUS = {
    healthy: { label: "Healthy", icon: "✓" },
    warning: { label: "Warning", icon: "!" },
    failure: { label: "Failure", icon: "×" },
    "no-data": { label: "No recent data", icon: "?" },
  };
  const CHECK_LEVEL = {
    pass: { label: "Passed", icon: "✓" },
    warn: { label: "Warning", icon: "!" },
    fail: { label: "Failed", icon: "×" },
    info: { label: "Information", icon: "i" },
  };
  const THEME_MODES = ["auto", "light", "dark"];

  const app = document.querySelector("#app");
  const liveRegion = document.querySelector("#live-region");
  const generatedAt = document.querySelector("#generated-at");
  const themeButton = document.querySelector("#theme-toggle");
  const themeIcon = document.querySelector("#theme-icon");
  const themeLabel = document.querySelector("#theme-label");

  let currentView = null;
  let activeRun = false;
  let runPollTimer = null;

  function el(tag, options = {}, children = []) {
    const node = document.createElement(tag);
    if (options.className) node.className = options.className;
    if (options.text !== undefined) node.textContent = String(options.text);
    if (options.attrs) {
      Object.entries(options.attrs).forEach(([name, value]) => {
        if (value !== undefined && value !== null) node.setAttribute(name, String(value));
      });
    }
    const items = Array.isArray(children) ? children : [children];
    items.filter(Boolean).forEach((child) => node.append(child));
    return node;
  }

  function normalizeStatus(value) {
    return Object.hasOwn(STATUS, value) ? value : "no-data";
  }

  function statusBadge(value) {
    const status = normalizeStatus(value);
    const meta = STATUS[status];
    return el("span", { className: `status-badge status-badge--${status}` }, [
      el("span", { text: meta.icon, attrs: { "aria-hidden": "true" } }),
      el("span", { text: meta.label }),
    ]);
  }

  function announce(message) {
    liveRegion.textContent = "";
    window.setTimeout(() => { liveRegion.textContent = message; }, 10);
  }

  function formatTime(value, fallback = "Not available") {
    if (!value) return fallback;
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) return fallback;
    return new Intl.DateTimeFormat(undefined, {
      dateStyle: "medium",
      timeStyle: "short",
    }).format(date);
  }

  function setDocumentTitle(label) {
    document.title = label ? `${label} · Domain Health` : "Domain Health";
  }

  async function fetchJson(url, options = {}) {
    const response = await fetch(url, {
      credentials: "same-origin",
      cache: "no-store",
      headers: {
        Accept: "application/json",
        ...(options.body ? { "Content-Type": "application/json" } : {}),
        ...(options.headers || {}),
      },
      ...options,
    });

    let payload = null;
    try {
      payload = await response.json();
    } catch {
      payload = null;
    }

    if (!response.ok) {
      const error = new Error(payload?.message || payload?.error?.message || `Request failed (${response.status})`);
      error.status = response.status;
      throw error;
    }
    return payload;
  }

  function loadingState(title = "Loading domain health", copy = "Fetching the latest sanitized monitor results.") {
    app.setAttribute("aria-busy", "true");
    app.replaceChildren(
      el("section", { className: "state-panel", attrs: { "aria-labelledby": "loading-title" } }, [
        el("div", { className: "spinner", attrs: { "aria-hidden": "true" } }),
        el("div", {}, [
          el("h1", { text: title, attrs: { id: "loading-title" } }),
          el("p", { text: copy }),
        ]),
      ]),
    );
  }

  function errorState(error, retry) {
    app.setAttribute("aria-busy", "false");
    const retryButton = el("button", { className: "button", text: "Try again", attrs: { type: "button" } });
    retryButton.addEventListener("click", retry);
    app.replaceChildren(
      el("section", { className: "state-panel state-panel--error", attrs: { "aria-labelledby": "error-title" } }, [
        el("div", {}, [
          el("h1", { text: "Couldn’t load domain health", attrs: { id: "error-title" } }),
          el("p", { text: error?.message || "The dashboard could not reach the monitor API." }),
        ]),
        retryButton,
      ]),
    );
  }

  function categoryRows(categories = {}) {
    return el("div", { className: "category-list" }, CATEGORY_ORDER.map((key) => {
      const category = categories[key] || {};
      return el("div", { className: "category-row" }, [
        el("span", { className: "category-name", text: category.label || titleCase(key) }),
        el("span", { className: "category-detail" }, [
          statusBadge(category.status),
          el("span", { className: "category-summary", text: category.summary || "No recent result" }),
        ]),
      ]);
    }));
  }

  function titleCase(value) {
    return String(value).replace(/(^|[-_\s])\w/g, (letter) => letter.toUpperCase()).replace(/[-_]/g, " ");
  }

  function runNotice(run) {
    if (!run?.active) return null;
    const scope = run.scope ? ` for ${run.scope}` : "";
    return el("div", { className: "run-notice", attrs: { role: "status" } }, [
      el("span", { text: "↻", attrs: { "aria-hidden": "true" } }),
      el("span", { text: `Health check in progress${scope}. Started ${formatTime(run.startedAt, "recently")}.` }),
    ]);
  }

  function updateRunState(run) {
    activeRun = Boolean(run?.active);
    document.querySelectorAll("[data-run-action]").forEach((button) => {
      button.disabled = activeRun;
      if (activeRun) button.setAttribute("aria-disabled", "true");
      else button.removeAttribute("aria-disabled");
    });
    scheduleRunPoll(activeRun);
  }

  function scheduleRunPoll(shouldPoll) {
    if (runPollTimer) window.clearTimeout(runPollTimer);
    runPollTimer = null;
    if (shouldPoll) {
      runPollTimer = window.setTimeout(() => {
        if (currentView?.type === "detail") loadDetail(currentView.domain, { preserveContent: true });
        else loadPortfolio({ preserveContent: true });
      }, 5000);
    }
  }

  function createRunButton(label, handler) {
    const button = el("button", {
      className: "button",
      text: label,
      attrs: { type: "button", "data-run-action": "true" },
    });
    button.disabled = activeRun;
    button.addEventListener("click", handler);
    return button;
  }

  async function startRun(url, label, refresh) {
    if (activeRun) return;
    activeRun = true;
    updateRunState({ active: true });
    announce(`${label} started.`);
    try {
      await fetchJson(url, { method: "POST" });
      announce(`${label} completed.`);
      await refresh();
    } catch (error) {
      if (error.status === 409) {
        announce("A health check is already running. The dashboard will refresh when it finishes.");
        scheduleRunPoll(true);
      } else {
        announce(`${label} failed. ${error.message}`);
        activeRun = false;
        updateRunState({ active: false });
      }
    }
  }

  function countTile(label, value, status) {
    return el("div", { className: "status-count" }, [
      el("span", { className: `count-value`, text: Number.isFinite(Number(value)) ? value : 0 }),
      el("span", { className: "count-label" }, [
        el("span", { text: STATUS[status].icon, attrs: { "aria-hidden": "true" } }),
        document.createTextNode(` ${label}`),
      ]),
    ]);
  }

  function portfolioSummary(data) {
    const runButton = createRunButton("Run all now", () => startRun(
      `${BASE_PATH}/api/run`,
      "Portfolio health check",
      () => loadPortfolio({ preserveContent: true }),
    ));
    const counts = data.counts || {};
    return el("section", { className: "summary", attrs: { "aria-labelledby": "portfolio-summary-title" } }, [
      el("div", { className: "summary-heading" }, [
        el("div", { className: "summary-status" }, [
          el("h2", { text: "Portfolio", attrs: { id: "portfolio-summary-title" } }),
          statusBadge(data.overallStatus),
        ]),
        runButton,
      ]),
      el("dl", { className: "run-timing" }, [
        el("div", {}, [
          el("dt", { text: "Last completed" }),
          el("dd", { text: formatTime(data.lastRunAt) }),
        ]),
        el("div", {}, [
          el("dt", { text: "Next scheduled" }),
          el("dd", { text: formatTime(data.nextRunAt) }),
        ]),
      ]),
      el("div", { className: "status-counts", attrs: { "aria-label": "Domain status counts" } }, [
        countTile("Healthy", counts.healthy, "healthy"),
        countTile("Warning", counts.warning, "warning"),
        countTile("Failure", counts.failure, "failure"),
        countTile("No data", counts.noData, "no-data"),
      ]),
    ]);
  }

  function domainCard(domain) {
    const status = normalizeStatus(domain.status);
    const issueCount = Number(domain.issueCount) || 0;
    return el("a", {
      className: "domain-card",
      attrs: { href: `${BASE_PATH}/domain/${encodeURIComponent(domain.name)}` },
    }, [
      el("div", { className: "card-heading" }, [
        el("div", {}, [
          el("h2", { className: "card-title", text: domain.name }),
          el("p", { className: "issue-count", text: `${issueCount} ${issueCount === 1 ? "issue" : "issues"} · Checked ${formatTime(domain.lastCheckedAt)}` }),
        ]),
        statusBadge(status),
      ]),
      categoryRows(domain.categories),
    ]);
  }

  async function loadPortfolio({ preserveContent = false } = {}) {
    currentView = { type: "portfolio" };
    setDocumentTitle("");
    if (!preserveContent) loadingState();
    try {
      const data = await fetchJson(`${BASE_PATH}/api/portfolio`);
      const domains = Array.isArray(data.domains)
        ? [...data.domains].sort((a, b) => String(a.name).localeCompare(String(b.name)))
        : [];
      generatedAt.textContent = data.generatedAt ? `Updated ${formatTime(data.generatedAt)}` : "";

      const children = [
        el("header", { className: "page-header" }, [
          el("h1", { text: "Registered domains" }),
          el("p", { className: "page-intro", text: "Registration, DNS, HTTPS, TLS, and Cloudflare health at a glance." }),
        ]),
      ];
      if (data.stale) {
        children.push(el("div", { className: "run-notice", attrs: { role: "alert" } }, [
          el("span", { text: "!", attrs: { "aria-hidden": "true" } }),
          el("span", { text: "The last completed check is stale. Run the monitor to refresh domain status." }),
        ]));
      }
      const notice = runNotice(data.run);
      if (notice) children.push(notice);
      children.push(portfolioSummary(data));

      if (domains.length) {
        children.push(el("section", { className: "stack", attrs: { "aria-labelledby": "domain-grid-title" } }, [
          el("div", { className: "section-heading" }, [
            el("h2", { text: `${domains.length} domains`, attrs: { id: "domain-grid-title" } }),
            el("span", { className: "helper-text", text: "Alphabetical" }),
          ]),
          el("div", { className: "domain-grid" }, domains.map(domainCard)),
        ]));
      } else {
        children.push(el("section", { className: "state-panel state-panel--error" }, [
          el("div", {}, [
            el("h2", { text: "No domains configured" }),
            el("p", { text: "The monitor returned an empty domain portfolio." }),
          ]),
        ]));
      }

      app.replaceChildren(...children);
      app.setAttribute("aria-busy", "false");
      updateRunState(data.run);
    } catch (error) {
      errorState(error, () => loadPortfolio());
    }
  }

  function endpointCard(endpoint) {
    const checks = Array.isArray(endpoint.checks) ? endpoint.checks : [];
    return el("article", { className: "endpoint-card" }, [
      el("div", { className: "endpoint-heading" }, [
        el("div", {}, [
          el("h3", { text: endpoint.name || "Endpoint" }),
          el("p", { className: "endpoint-url", text: endpoint.url || "URL not available" }),
        ]),
        statusBadge(endpoint.status),
      ]),
      checks.length
        ? el("ul", { className: "check-list" }, checks.map((check) => {
          const level = Object.hasOwn(CHECK_LEVEL, check.level) ? check.level : "info";
          const meta = CHECK_LEVEL[level];
          return el("li", { className: "check-item" }, [
            el("span", { className: `check-icon--${level}`, text: meta.icon, attrs: { "aria-label": meta.label } }),
            el("span", { text: check.message || "No result details" }),
          ]);
        }))
        : el("p", { className: "empty-copy", text: "No individual checks were returned." }),
    ]);
  }

  function historyPanel(history) {
    const rows = Array.isArray(history) ? history : [];
    const panel = el("section", { className: "panel stack", attrs: { "aria-labelledby": "history-title" } }, [
      el("div", { className: "section-heading" }, [
        el("div", {}, [
          el("h2", { text: "90-day history", attrs: { id: "history-title" } }),
          el("p", { className: "helper-text", text: "Newest result first" }),
        ]),
      ]),
    ]);

    if (!rows.length) {
      panel.append(el("p", { className: "empty-copy", text: "No historical runs are available yet." }));
      return panel;
    }

    const strip = el("div", { className: "history-strip", attrs: { role: "list", "aria-label": "Historical run statuses" } },
      rows.map((row) => {
        const status = normalizeStatus(row.status);
        const counts = row.counts || {};
        const label = `${formatTime(row.checkedAt)}: ${STATUS[status].label}; ${counts.pass || 0} passed, ${counts.warn || 0} warnings, ${counts.fail || 0} failed`;
        return el("span", {
          className: `history-cell history-cell--${status}`,
          text: STATUS[status].icon,
          attrs: { role: "listitem", "aria-label": label, title: label },
        });
      }),
    );
    panel.append(
      el("div", { className: "history-scroll", attrs: { tabindex: "0", "aria-label": "Scroll through 90-day status history" } }, strip),
      el("div", { className: "history-legend", attrs: { "aria-label": "History legend" } }, [
        legendItem("healthy"), legendItem("warning"), legendItem("failure"), legendItem("no-data"),
      ]),
    );
    return panel;
  }

  function legendItem(status) {
    return el("span", {}, [
      el("span", { className: `history-cell history-cell--${status}`, text: STATUS[status].icon, attrs: { "aria-hidden": "true" } }),
      document.createTextNode(STATUS[status].label),
    ]);
  }

  function incidentCard(incident, domainName) {
    const status = normalizeStatus(incident.status);
    const article = el("article", { className: `incident-card incident-card--${status}` });
    article.append(
      el("div", { className: "incident-heading" }, [
        el("div", {}, [
          el("h3", { text: incident.name || "Monitor issue" }),
          el("p", { className: "timestamp", text: formatTime(incident.checkedAt) }),
        ]),
        statusBadge(status),
      ]),
      el("p", { className: "incident-message", text: incident.message || "No incident details were returned." }),
    );

    if (incident.acknowledgement?.note) {
      article.append(el("div", { className: "acknowledgement" }, [
        el("p", { className: "meta-label", text: "Acknowledged" }),
        el("p", { text: incident.acknowledgement.note }),
        el("p", { className: "timestamp", text: `Updated ${formatTime(incident.acknowledgement.updatedAt)}` }),
      ]));
    }

    const formId = `ack-${safeId(incident.id)}`;
    const textarea = el("textarea", {
      attrs: {
        id: formId,
        name: "note",
        maxlength: "500",
        required: "",
        placeholder: "Add context without changing this issue’s severity",
      },
    });
    if (incident.acknowledgement?.note) textarea.value = incident.acknowledgement.note;
    const saveButton = el("button", { className: "button button--secondary", text: "Save acknowledgement", attrs: { type: "submit" } });
    const form = el("form", { className: "ack-form" }, [
      el("label", { text: "Acknowledgement note", attrs: { for: formId } }),
      textarea,
      saveButton,
    ]);
    form.addEventListener("submit", async (event) => {
      event.preventDefault();
      const note = textarea.value.trim();
      if (!note) {
        textarea.focus();
        announce("Enter an acknowledgement note before saving.");
        return;
      }
      saveButton.disabled = true;
      saveButton.textContent = "Saving…";
      try {
        await fetchJson(`${BASE_PATH}/api/incidents/${encodeURIComponent(incident.id)}/acknowledgement`, {
          method: "POST",
          body: JSON.stringify({ note }),
        });
        announce("Acknowledgement saved. The issue remains active and monitored.");
        await loadDetail(domainName, { preserveContent: true });
      } catch (error) {
        saveButton.disabled = false;
        saveButton.textContent = "Save acknowledgement";
        announce(`Acknowledgement was not saved. ${error.message}`);
      }
    });
    article.append(form);
    return article;
  }

  function safeId(value) {
    return String(value || "incident").replace(/[^a-zA-Z0-9_-]/g, "-");
  }

  async function loadDetail(domainName, { preserveContent = false } = {}) {
    currentView = { type: "detail", domain: domainName };
    setDocumentTitle(domainName);
    if (!preserveContent) loadingState(`Loading ${domainName}`, "Fetching current checks and 90-day history.");
    try {
      const data = await fetchJson(`${BASE_PATH}/api/domains/${encodeURIComponent(domainName)}`);
      const domain = data.domain || { name: domainName, status: "no-data", categories: {} };
      generatedAt.textContent = domain.lastCheckedAt ? `Checked ${formatTime(domain.lastCheckedAt)}` : "";

      const recheckButton = createRunButton("Recheck domain", () => startRun(
        `${BASE_PATH}/api/domains/${encodeURIComponent(domainName)}/run`,
        `${domainName} health check`,
        () => loadDetail(domainName, { preserveContent: true }),
      ));

      const children = [
        el("a", { className: "back-link", text: "← All domains", attrs: { href: BASE_PATH } }),
      ];
      const notice = runNotice(data.run);
      if (notice) children.push(notice);
      children.push(
        el("section", { className: "panel stack", attrs: { "aria-labelledby": "domain-title" } }, [
          el("div", { className: "detail-heading" }, [
            el("div", { className: "detail-title-group" }, [
              el("p", { className: "eyebrow", text: "Registered domain" }),
              el("h1", { text: domain.name, attrs: { id: "domain-title" } }),
              statusBadge(domain.status),
            ]),
            recheckButton,
          ]),
          el("div", { className: "detail-meta" }, [
            el("div", { className: "detail-meta-item" }, [
              el("span", { className: "meta-label", text: "Last checked" }),
              el("span", { text: formatTime(domain.lastCheckedAt) }),
            ]),
            el("div", { className: "detail-meta-item" }, [
              el("span", { className: "meta-label", text: "History" }),
              el("span", { text: "90 days" }),
            ]),
            el("div", { className: "detail-meta-item" }, [
              el("span", { className: "meta-label", text: "Access" }),
              el("span", { text: "Private" }),
            ]),
          ]),
          categoryRows(domain.categories),
        ]),
      );

      const endpoints = Array.isArray(data.endpoints) ? data.endpoints : [];
      const incidents = Array.isArray(data.incidents) ? data.incidents : [];
      const detailLayout = el("div", { className: "detail-layout" }, [
        el("section", { className: "panel stack", attrs: { "aria-labelledby": "endpoints-title" } }, [
          el("div", { className: "section-heading" }, [
            el("div", {}, [
              el("h2", { text: "Checked endpoints", attrs: { id: "endpoints-title" } }),
              el("p", { className: "helper-text", text: `${endpoints.length} ${endpoints.length === 1 ? "endpoint" : "endpoints"}` }),
            ]),
          ]),
          endpoints.length
            ? el("div", { className: "endpoint-list" }, endpoints.map(endpointCard))
            : el("p", { className: "empty-copy", text: "No active website endpoints are configured for this domain." }),
        ]),
        historyPanel(data.history),
        el("section", { className: "panel panel--wide stack", attrs: { "aria-labelledby": "incidents-title" } }, [
          el("div", { className: "section-heading" }, [
            el("div", {}, [
              el("h2", { text: "Warnings and failures", attrs: { id: "incidents-title" } }),
              el("p", { className: "helper-text", text: "Acknowledgements add context but do not change severity." }),
            ]),
          ]),
          incidents.length
            ? el("div", { className: "incident-list" }, incidents.map((incident) => incidentCard(incident, domainName)))
            : el("p", { className: "empty-copy", text: "No warnings or failures in the retained history." }),
        ]),
      ]);
      children.push(detailLayout);

      app.replaceChildren(...children);
      app.setAttribute("aria-busy", "false");
      updateRunState(data.run);
    } catch (error) {
      errorState(error, () => loadDetail(domainName));
    }
  }

  function getRoute() {
    const path = window.location.pathname.replace(/\/+$/, "") || "/";
    if (path === "/") return { type: "portfolio" };
    const prefix = `${BASE_PATH}/domain/`;
    if (!path.startsWith(prefix)) return { type: "not-found" };
    let domain;
    try {
      domain = decodeURIComponent(path.slice(prefix.length));
    } catch {
      return { type: "not-found" };
    }
    if (!domain || domain.includes("/") || !/^[a-z0-9.-]+$/i.test(domain)) return { type: "not-found" };
    return { type: "detail", domain };
  }

  function notFound() {
    setDocumentTitle("Not found");
    app.setAttribute("aria-busy", "false");
    app.replaceChildren(el("section", { className: "state-panel state-panel--error" }, [
      el("div", {}, [
        el("h1", { text: "Page not found" }),
        el("p", { text: "This dashboard route does not exist." }),
      ]),
      el("a", { className: "button", text: "View all domains", attrs: { href: BASE_PATH } }),
    ]));
  }

  function getSavedTheme() {
    try {
      const saved = localStorage.getItem("domain-health-theme");
      return THEME_MODES.includes(saved) ? saved : "auto";
    } catch {
      return "auto";
    }
  }

  function applyTheme(mode) {
    if (mode === "auto") document.documentElement.removeAttribute("data-theme");
    else document.documentElement.setAttribute("data-theme", mode);
    const labels = { auto: "Auto", light: "Light", dark: "Dark" };
    const icons = { auto: "◐", light: "☀", dark: "☾" };
    themeLabel.textContent = labels[mode];
    themeIcon.textContent = icons[mode];
    themeButton.setAttribute("aria-label", `Theme: ${labels[mode].toLowerCase()}. Activate to change.`);
  }

  let themeMode = getSavedTheme();
  applyTheme(themeMode);
  themeButton.addEventListener("click", () => {
    themeMode = THEME_MODES[(THEME_MODES.indexOf(themeMode) + 1) % THEME_MODES.length];
    try { localStorage.setItem("domain-health-theme", themeMode); } catch { /* Storage can be unavailable. */ }
    applyTheme(themeMode);
    announce(`Theme set to ${themeMode}.`);
  });

  const route = getRoute();
  if (route.type === "portfolio") loadPortfolio();
  else if (route.type === "detail") loadDetail(route.domain);
  else notFound();
})();
