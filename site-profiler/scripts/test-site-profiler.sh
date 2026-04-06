#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/site-profile.sh"
FIXTURES_EXAMPLE="$ROOT/fixtures/example.com"
FIXTURES_GITHUB="$ROOT/fixtures/github.com"
TMPDIR_SP="$(mktemp -d)"
RUN_LIVE=0

cleanup() {
  rm -rf "$TMPDIR_SP"
}
trap cleanup EXIT

usage() {
  cat <<'EOF'
Usage: bash scripts/test-site-profiler.sh [--live]

Default:
  Validate checked-in fixture files only (no network required).

Options:
  --live    Also run lightweight live checks against example.com
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --live)
      RUN_LIVE=1
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

require_file() {
  local path="$1"
  [[ -f "$path" ]] || { echo "Missing required file: $path" >&2; exit 1; }
}

json_assert() {
  local file="$1"
  local filter="$2"
  local message="$3"
  jq -e "$filter" "$file" >/dev/null || { echo "JSON assertion failed: $message ($file)" >&2; exit 1; }
}

printf 'Validating checked-in fixtures...\n'
require_file "$FIXTURES_EXAMPLE/README.md"
require_file "$FIXTURES_EXAMPLE/quick.txt"
require_file "$FIXTURES_EXAMPLE/quick.json"
require_file "$FIXTURES_GITHUB/README.md"
require_file "$FIXTURES_GITHUB/quick-plus-cookies-http-version.txt"
require_file "$FIXTURES_GITHUB/quick-plus-cookies-http-version.json"

json_assert "$FIXTURES_EXAMPLE/quick.json" '.domain == "example.com"' 'quick fixture should target example.com'
json_assert "$FIXTURES_EXAMPLE/quick.json" 'has("dns") and has("page") and has("technologies")' 'quick fixture should include core sections'
json_assert "$FIXTURES_GITHUB/quick-plus-cookies-http-version.json" '.domain == "github.com"' 'additive fixture should target github.com'
json_assert "$FIXTURES_GITHUB/quick-plus-cookies-http-version.json" 'has("cookies") and has("http_versions")' 'additive fixture should include cookies + http_versions'

printf 'Fixture validation passed.\n'

if [[ $RUN_LIVE -eq 1 ]]; then
  printf '\nRunning lightweight live checks...\n'

  bash "$SCRIPT" example.com --level quick --quiet --json --timeout 8 --output "$TMPDIR_SP" >/dev/null
  LIVE_QUICK_JSON="$(ls -1t "$TMPDIR_SP"/*.json | head -n 1)"
  require_file "$LIVE_QUICK_JSON"
  json_assert "$LIVE_QUICK_JSON" '.domain == "example.com"' 'live quick run should target example.com'
  json_assert "$LIVE_QUICK_JSON" 'has("dns") and has("page") and has("technologies")' 'live quick run should include core sections'
  printf '  ✓ live quick scan\n'

  rm -f "$TMPDIR_SP"/*
  bash "$SCRIPT" github.com --level quick --sections +cookies,http-version --quiet --json --timeout 8 --output "$TMPDIR_SP" >/dev/null
  LIVE_PLUS_JSON="$(ls -1t "$TMPDIR_SP"/*.json | head -n 1)"
  require_file "$LIVE_PLUS_JSON"
  json_assert "$LIVE_PLUS_JSON" '.domain == "github.com"' 'live additive run should target github.com'
  json_assert "$LIVE_PLUS_JSON" 'has("cookies") and has("http_versions")' 'live additive run should include cookies + http_versions'
  printf '  ✓ live additive cookies/http-version scan\n'

  printf 'Live validation passed.\n'
fi

printf '\nAll Site Profiler checks passed.\n'
