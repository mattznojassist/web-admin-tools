# Questions for Site Profiler v2 Implementation

1. **Complex JSON Structures in `$TMP_DATA`:**
   v2 introduces nested arrays of objects (e.g., `cookies` array of dicts, `api_discovery.endpoints` array of dicts). Our current Python script parses `+=` into arrays of strings. 
   *Question:* For arrays of objects, should we JSON-encode the dicts in bash (e.g., `cookies+={"name": "_ga", "secure": true...}`) and update the Python script to `json.loads()` any string that looks like a JSON object before appending it?
   Additionally, `crawl.new_technologies` uses URL paths as keys. If a path contains a dot (e.g., `/api/v1.1`), `key.split(".")` in the Python script will break the path into nested objects. How should we escape or delimit keys that contain dots?

2. **`check_tech` Reusability for Crawl Section:**
   The `crawl` section requires running `check_tech` on subpages to find "new" technologies. However, the existing `check_tech` function directly calls `print_ok` (which writes to the terminal) and appends to the main `technologies+=` array in JSON. 
   *Question:* Should I refactor `check_tech` to accept a mode/flag so that when run during `crawl`, it runs silently and returns an array of found technologies instead of mutating the global JSON/terminal output?

3. **Cookies curl optimization:**
   The `cookies` section specifies running a new `curl -sL -c <cookiefile>` request. However, the `page` section already runs `curl -sL` to get the HTML.
   *Question:* To save an HTTP request, should I add `-c "$TMP_COOKIES"` to the main `page` section's `curl` command and let the `cookies` section just read that file, rather than making a duplicate request?

4. **WAF Dependency on Cookies:**
   The `waf` section says "Also check cookies (from cookie analysis if available)". The dependency table does not enforce `cookies` as a strict dependency for `waf`.
   *Question:* If `cookies` is not run (e.g., user runs `--level quick --sections +waf`), should `waf` just skip the cookie-based WAF checks, or should we force `cookies` to run as a dependency to ensure accurate WAF detection?

5. **`--quiet` Flag and Summary Section:**
   The v1 spec mentions `--quiet` prints "summary section only to terminal", but v1 didn't actually implement a summary section. v2 formally introduces the Summary section at the end.
   *Question:* Should the Summary section explicitly ignore the `$QUIET` flag so that it prints to the terminal even when `--quiet` is used, while all other sections remain suppressed?

6. **HTTP/3 JSON Output Logic:**
   For `http-version`, if `curl` doesn't support `--http3` but `Alt-Svc: h3` is present, we note it in the terminal.
   *Question:* In the JSON output, if HTTP/3 is advertised via `Alt-Svc` but curl couldn't verify it due to lack of support, should `"http3": true` still be set, or should it be `false` with `"http3_source": "alt-svc"`?

7. **Dependency Resolution Timing:**
   In v2, users can do `--level quick --sections +crawl`.
   *Question:* Should dependency resolution happen *after* applying the `--sections +<list>` additions? (i.e., `crawl` is added, which then forces `page`, `tech`, and `robots` to be added if they aren't already in the `quick` level).