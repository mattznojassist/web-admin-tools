# Questions for `site-profile.sh` Implementation

After reading the `SPEC.md`, I have the following questions to ensure correct implementation:

### 1. Input Normalization & Explicit Protocols
- The spec states: "Bare domain (`example.com`) → try `https://` first; if curl gets a connection error... retry with `http://`."
- **Question:** If the user explicitly provides `http://example.com` (not a bare domain), should the script still force `https://` first, or respect the explicit `http://` scheme provided by the user?

### 2. DNS and IP Resolution Edge Cases
- The spec states: "Stores first A record as `$IP` for use in later sections."
- **Question:** What should happen if a domain only has AAAA (IPv6) records or is a CNAME without a direct A record returned in the short answer? Should IPv6 be used as `$IP`, and will `whois <IP>` and reverse DNS handle the IPv6 address properly across macOS/Linux?

### 3. JSON Data Collection Format
- The spec states: "Each section appends its raw data to a temp file (`$TMPDIR/sp-data-$$`) as simple `KEY=VALUE` lines... or newline-delimited lists... a single Python script reads that temp file".
- **Question:** How should the Python script distinguish between different newline-delimited lists in a single flat text file? Should array items be prefixed (e.g., `SCRIPT=/assets/app.js`) or grouped by headers? 

### 4. Output Visibility for Auto-resolved Dependencies
- The spec states: "If user passes `--sections tech`, the script should silently run `dns`, `headers`, and `page` first (suppressing their terminal output if `--quiet`...)"
- **Question:** If the user runs `bash site-profile.sh example.com --sections tech` (WITHOUT `--quiet`), should the terminal output for the dependencies (`dns`, `headers`, `page`) be displayed, or should ONLY the explicitly requested `tech` section be displayed on the terminal?

### 5. `whatweb` and `nmap` Default Behavior
- The spec lists them under "Sections" and as "Optional".
- **Question:** If `whatweb` or `nmap` are installed on the system, do they run *by default* when no `--sections` flag is provided? Or do they only run when explicitly invoked via `--sections whatweb`? (Given they can take a long time, running them by default might violate the 15-30s expected runtime).

### 6. Command Timeouts
- The spec defines a `--timeout <sec>` option and mentions applying it to `curl` (`--max-time`).
- **Question:** Should this timeout also be enforced on `whois`, `dig`, and `openssl` commands? Note that standard macOS/Linux `whois` and `dig` do not consistently support a simple timeout flag without using external tools like `timeout` or `gtimeout` (which might not be available on macOS by default).

### 7. JSON schema for `inline_markers` and `inline_script_count`
- The spec JSON schema includes `inline_markers` and `inline_script_count` under the root level.
- **Question:** Since these relate to the `assets` section (which parses scripts), shouldn't they be nested under an `assets` object, or are they strictly required at the root level as shown in the example schema?