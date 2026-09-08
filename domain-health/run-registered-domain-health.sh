#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
INVENTORY_HELPER="${CLOUDFLARE_ZONE_INVENTORY_HELPER:-$SCRIPT_DIR/cloudflare-zone-inventory.rb}"
INVENTORY_FILE="$(mktemp)"

cleanup() {
  rm -f -- "$INVENTORY_FILE"
}
trap cleanup EXIT

if [[ ! -f "$INVENTORY_HELPER" ]]; then
  echo "Cloudflare zone inventory helper not found: $INVENTORY_HELPER" >&2
  exit 2
fi

ruby "$INVENTORY_HELPER" > "$INVENTORY_FILE"
ruby "$SCRIPT_DIR/check-domain-health.rb" \
  --config "$SCRIPT_DIR/targets-all.json" \
  --inventory "$INVENTORY_FILE" \
  "$@"
