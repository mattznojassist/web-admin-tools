#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
INVENTORY_HELPER="${MATTZ_CLOUDFLARE_INVENTORY_HELPER:-$SCRIPT_DIR/../../supplement-inventory/scripts/cloudflare-private-web.rb}"
INVENTORY_FILE="$(mktemp)"

cleanup() {
  rm -f -- "$INVENTORY_FILE"
}
trap cleanup EXIT

if [[ ! -f "$INVENTORY_HELPER" ]]; then
  echo "Cloudflare inventory helper not found: $INVENTORY_HELPER" >&2
  exit 2
fi

ruby "$INVENTORY_HELPER" zone-web-inventory > "$INVENTORY_FILE"
ruby "$SCRIPT_DIR/check-domain-health.rb" --inventory "$INVENTORY_FILE" "$@"
