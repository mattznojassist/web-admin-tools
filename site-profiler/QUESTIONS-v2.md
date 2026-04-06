# Site Profiler v2 — Resolved Implementation Q&A (Archive)

These were the implementation questions raised during the v2 design/spec phase. They are preserved as an archive, but they are **no longer open** — the current `site-profile.sh` implements the agreed behavior.

## Resolutions

1. **Complex JSON structures in `$TMP_DATA`**
   - Arrays of objects are written as JSON-encoded `+=` entries.
   - The Python post-processor attempts `json.loads()` on object-shaped entries before appending.
   - `crawl.new_technologies` is represented as a flat `crawl_new_techs+=...` array of objects, then assembled into the final nested structure.

2. **`check_tech` reusability for crawl mode**
   - Tech detection was refactored to support a crawl/silent mode.
   - During crawl, technology detection runs without polluting the main terminal output or primary top-level tech list.

3. **Cookies curl optimization**
   - Cookie capture is attached to the main page fetch rather than forcing a redundant extra request.
   - Cookie security attributes are merged from `Set-Cookie` headers.

4. **WAF dependency on cookies**
   - WAF detection primarily depends on headers and opportunistically uses cookie evidence when cookie analysis has run.
   - Cookie analysis is not forced as a hard dependency for `waf`.

5. **`--quiet` flag and summary section**
   - Quiet mode suppresses section-by-section terminal output.
   - The summary still prints to terminal by design.

6. **HTTP/3 JSON output logic**
   - If HTTP/3 is advertised via `Alt-Svc` but curl cannot directly verify it, JSON still records HTTP/3 support with source `alt-svc`.
   - If curl verifies it directly, the source is `curl`.

7. **Dependency resolution timing**
   - Dependencies are resolved **after** additive `--sections +...` logic is applied.
   - Example: `--level quick --sections +crawl` adds `crawl`, then adds any required dependent sections.

## Current Status

- **Spec status:** resolved
- **Implementation status:** completed
- **Verification status:** re-checked Apr 6, 2026 against live execution

See also:
- [SPEC-v2.md](SPEC-v2.md)
- [README.md](README.md)
- [site-profile.sh](site-profile.sh)
