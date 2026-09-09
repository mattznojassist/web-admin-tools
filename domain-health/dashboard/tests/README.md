# Dashboard test contract

Run from the repository root:

```bash
node --test domain-health/dashboard/tests/*.test.mjs
```

The suite uses only Node's built-in `node:test` and `node:assert` modules. The
synthetic fixtures contain the same top-level shape emitted by
`check-domain-health.rb --json`, but no credentials, internal paths, or live DNS
record values.

## Required implementation exports

- `lib/transform.mjs`
  - `STATUS_PRECEDENCE`
  - `worstStatus(statuses, options?)`
  - `sanitizeText(value, maxLength?)`
  - `stableIncidentId(incident)`
  - `transformMonitorResult(raw, config)`
  - `buildEmptyPortfolio(config, options?)`
  - `portfolioFromSnapshots(snapshots, config, run, options?)`
  - `domainDetailFromSnapshots(domain, snapshots, config, acknowledgements, run)`
- `lib/history.mjs`
  - `pruneSnapshots(snapshots, now?)`
- `lib/validation.mjs`
  - `isConfiguredDomain(domain, config)`
  - `validateDomain(domain, config)`
  - `validateIncidentId(id)`
  - `validateAcknowledgement(body)`
- `lib/run-manager.mjs`
  - `RunConflictError`
  - `RunManager` with `getState()` and `run(scope)`

`RunManager` accepts an injectable `executeMonitor` function so locking and
input validation can be tested without executing the live monitor. The tests
also treat stable incident IDs as independent of run timestamps, because an
acknowledgement must remain attached when the same issue recurs.
