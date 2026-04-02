#!/usr/bin/env bash
# site-profile.sh - Site Profiler

# Set default values
JSON_OUTPUT=0
OUTPUT_DIR="/tmp"
QUIET=0
SECTIONS="all"
LEVEL="standard"
CRAWL_DEPTH=3
CRAWL_MAX=10
TIMEOUT=15
USER_AGENT="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"

# Parse arguments
URL=""

while [[ $# -gt 0 ]]; do
  case $1 in
    --json)
      JSON_OUTPUT=1
      shift
      ;;
    --output)
      OUTPUT_DIR="$2"
      shift 2
      ;;
    --quiet)
      QUIET=1
      shift
      ;;
    --sections)
      SECTIONS="$2"
      shift 2
      ;;
    --timeout)
      TIMEOUT="$2"
      shift 2
      ;;
    --user-agent)
      USER_AGENT="$2"
      shift 2
      ;;
    --level)
      LEVEL="$2"
      shift 2
      ;;
    --crawl-depth)
      CRAWL_DEPTH="$2"
      shift 2
      ;;
    --crawl-max)
      CRAWL_MAX="$2"
      shift 2
      ;;
    --help|-h)
      echo "Usage: bash site-profile.sh <url> [options]"
      echo "Options:"
      echo "  --json                Also produce JSON output file"
      echo "  --level <q|s|d>       Scan level: quick, standard (default), deep"
      echo "  --output <dir>        Save reports to this directory (default: /tmp/)"
      echo "  --quiet               Print summary section only to terminal"
      echo "  --sections <list>     Comma-separated list of sections to run (prefix with + to add to level)"
      echo "  --timeout <sec>       Per-request timeout for curl and dig (default: 15)"
      echo "  --user-agent <str>    Custom User-Agent string"
      echo "  --crawl-depth <N>     Multi-page crawl link depth (default: 3, deep only)"
      echo "  --crawl-max <N>       Max pages to crawl (default: 10, deep only)"
      exit 0
      ;;
    --version)
      echo "Site Profiler v2.0"
      exit 0
      ;;
    *)
      if [[ -z "$URL" ]]; then
        URL="$1"
      else
        echo "Unknown argument: $1"
        exit 1
      fi
      shift
      ;;
  esac
done

if [[ -z "$URL" ]]; then
  echo "Error: URL is required"
  exit 1
fi

# Normalize URL
if [[ "$URL" != http://* && "$URL" != https://* ]]; then
  # Bare domain
  URL_PROTO="https://"
  DOMAIN="$URL"
else
  URL_PROTO=$(echo "$URL" | grep -ioE '^https?://')
  DOMAIN=$(echo "$URL" | sed -E 's|^https?://||' | sed -E 's|/.*||' | sed -E 's|:[0-9]+||' | sed -E 's|.*@||')
fi

# Basic validation
if ! echo "$DOMAIN" | grep -q '\.'; then
  echo "Error: Invalid domain '$DOMAIN' (must contain at least one dot)"
  exit 1
fi

# Strip trailing slash
URL=$(echo "$URL" | sed 's|/$||')

# Test connection if it was a bare domain
if [[ "$URL" != http://* && "$URL" != https://* ]]; then
  if ! curl -sI -L --max-time "$TIMEOUT" "https://$DOMAIN" >/dev/null; then
    URL_PROTO="http://"
  fi
  URL="${URL_PROTO}${DOMAIN}"
fi

TIMESTAMP=$(date -u +"%Y%m%d-%H%M%S")
TIMESTAMP_JSON=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
REPORT="${OUTPUT_DIR}/site-profile-${DOMAIN}-${TIMESTAMP}.txt"
JSON_FILE="${OUTPUT_DIR}/site-profile-${DOMAIN}-${TIMESTAMP}.json"
TMP_DATA="/tmp/sp-data-$$"
TMP_HTML="/tmp/sp-html-$$"
TMP_HEADERS="/tmp/sp-headers-$$"
TMP_COOKIES="/tmp/sp-cookies-$$"
TMP_CRAWL_TECHS="/tmp/sp-crawl-techs-$$"
COOKIES_RAN=0
START_TIME=$(date +%s)

touch "$REPORT"
touch "$TMP_DATA"

echo "url=$URL" >> "$TMP_DATA"
echo "domain=$DOMAIN" >> "$TMP_DATA"
echo "timestamp=$TIMESTAMP_JSON" >> "$TMP_DATA"

# Colors — use $'...' so variables hold actual escape bytes, not literal \033
GREEN=$'\033[0;32m'
YELLOW=$'\033[0;33m'
BOLD=$'\033[1m'
NC=$'\033[0m'

# ANSI stripper for report file
strip_ansi() {
  sed $'s/\033\\[[0-9;]*m//g'
}

# Helper functions
print_header() {
  local title="$1"
  if [[ $QUIET -eq 0 ]]; then
    printf "\n%s━━━ %s ━━━%s\n" "$BOLD" "$title" "$NC"
  fi
  printf "\n━━━ %s ━━━\n" "$title" >> "$REPORT"
}

print_kv() {
  local key="$1"
  local val="$2"
  if [[ -z "$val" ]]; then
    val="(none)"
  fi
  if [[ $QUIET -eq 0 ]]; then
    printf "  %s%s:%s %s\n" "$BOLD" "$key" "$NC" "$val"
  fi
  printf "  %s: %s\n" "$key" "$val" >> "$REPORT"
}

print_ok() {
  local msg="$1"
  if [[ $QUIET -eq 0 ]]; then
    printf "  %s✓%s %s\n" "$GREEN" "$NC" "$msg"
  fi
  printf "  ✓ %s\n" "$msg" | strip_ansi >> "$REPORT"
}

print_warn() {
  local msg="$1"
  if [[ $QUIET -eq 0 ]]; then
    printf "  %s⚠%s %s\n" "$YELLOW" "$NC" "$msg"
  fi
  printf "  ⚠ %s\n" "$msg" | strip_ansi >> "$REPORT"
}

print_indent() {
  local msg="$1"
  if [[ $QUIET -eq 0 ]]; then
    printf "    %s\n" "$msg"
  fi
  printf "    %s\n" "$msg" | strip_ansi >> "$REPORT"
}

print_text() {
  local msg="$1"
  if [[ $QUIET -eq 0 ]]; then
    printf "%s\n" "$msg"
  fi
  printf "%s\n" "$msg" | strip_ansi >> "$REPORT"
}

# Build section list from level
QUICK_SECS="dns headers security tls page tech hosting"
STANDARD_SECS="$QUICK_SECS whois redirects assets externals robots cookies http-version perf waf dns-security well-known cdn-analysis a11y whatweb nmap"
DEEP_SECS="$STANDARD_SECS subdomains js-versions api-discovery crawl"

case "$LEVEL" in
  quick|q) LEVEL_SECS="$QUICK_SECS" ;;
  standard|s) LEVEL_SECS="$STANDARD_SECS" ;;
  deep|d) LEVEL_SECS="$DEEP_SECS" ;;
  *) echo "Error: Unknown level '$LEVEL'. Use quick, standard, or deep."; exit 1 ;;
esac

# Section resolution
if [[ "$SECTIONS" == "all" ]]; then
  # Use level sections
  SEC_LIST=$(echo "$LEVEL_SECS" | tr ' ' '\n')
elif [[ "$SECTIONS" == +* ]]; then
  # Additive mode: level + extra sections
  EXTRA=$(echo "${SECTIONS#+}" | tr ',' '\n')
  SEC_LIST=$(printf "%s\n%s" "$(echo "$LEVEL_SECS" | tr ' ' '\n')" "$EXTRA")
else
  # Override mode: only these sections
  SEC_LIST=$(echo "$SECTIONS" | tr ',' '\n')
fi

# Resolve dependencies (run after additive applied)
resolve_deps() {
  local list="$1"
  # tech -> headers, page, dns
  if echo "$list" | grep -q "^tech$"; then list=$(printf "%s\nheaders\npage\ndns" "$list"); fi
  # security -> headers
  if echo "$list" | grep -q "^security$"; then list=$(printf "%s\nheaders" "$list"); fi
  # hosting -> dns
  if echo "$list" | grep -q "^hosting$"; then list=$(printf "%s\ndns" "$list"); fi
  # assets -> page
  if echo "$list" | grep -q "^assets$"; then list=$(printf "%s\npage" "$list"); fi
  # externals -> page
  if echo "$list" | grep -q "^externals$"; then list=$(printf "%s\npage" "$list"); fi
  # waf -> headers
  if echo "$list" | grep -q "^waf$"; then list=$(printf "%s\nheaders" "$list"); fi
  # dns-security -> dns
  if echo "$list" | grep -q "^dns-security$"; then list=$(printf "%s\ndns" "$list"); fi
  # cdn-analysis -> headers, page
  if echo "$list" | grep -q "^cdn-analysis$"; then list=$(printf "%s\nheaders\npage" "$list"); fi
  # a11y -> page
  if echo "$list" | grep -q "^a11y$"; then list=$(printf "%s\npage" "$list"); fi
  # js-versions -> page, assets, tech
  if echo "$list" | grep -q "^js-versions$"; then list=$(printf "%s\npage\nassets\ntech" "$list"); fi
  # crawl -> page, tech, robots
  if echo "$list" | grep -q "^crawl$"; then list=$(printf "%s\npage\ntech\nrobots" "$list"); fi
  echo "$list" | sort -u
}

SECTIONS_RUN=$(resolve_deps "$SEC_LIST")

# Global state
IP=""

should_run() {
  local sec="$1"
  echo "$SECTIONS_RUN" | grep -q "^${sec}$"
}

# --- SECTION: DNS ---
if should_run "dns"; then
  print_header "DNS Records"
  
  A_REC=$(dig +short +time="$TIMEOUT" A "$DOMAIN" 2>/dev/null)
  AAAA_REC=$(dig +short +time="$TIMEOUT" AAAA "$DOMAIN" 2>/dev/null)
  CNAME_REC=$(dig +short +time="$TIMEOUT" CNAME "$DOMAIN" 2>/dev/null)
  MX_REC=$(dig +short +time="$TIMEOUT" MX "$DOMAIN" 2>/dev/null)
  TXT_REC=$(dig +short +time="$TIMEOUT" TXT "$DOMAIN" 2>/dev/null)
  NS_REC=$(dig +short +time="$TIMEOUT" NS "$DOMAIN" 2>/dev/null)
  
  if [[ -n "$A_REC" ]]; then
    IP=$(echo "$A_REC" | head -n1)
  elif [[ -n "$AAAA_REC" ]]; then
    IP=$(echo "$AAAA_REC" | head -n1)
  elif [[ -n "$CNAME_REC" ]]; then
    CNAME_TARGET=$(echo "$CNAME_REC" | head -n1)
    if [[ -n "$CNAME_TARGET" ]]; then
      A_REC_CNAME=$(dig +short +time="$TIMEOUT" A "$CNAME_TARGET" 2>/dev/null)
      if [[ -n "$A_REC_CNAME" ]]; then
         IP=$(echo "$A_REC_CNAME" | head -n1)
      fi
    fi
  fi
  
  print_kv "A" "$(echo "$A_REC" | tr '\n' ',' | sed 's/,$//')"
  print_kv "AAAA" "$(echo "$AAAA_REC" | tr '\n' ',' | sed 's/,$//')"
  print_kv "CNAME" "$(echo "$CNAME_REC" | tr '\n' ',' | sed 's/,$//')"
  print_kv "MX" "$(echo "$MX_REC" | tr '\n' ',' | sed 's/,$//')"
  print_kv "TXT" "$(echo "$TXT_REC" | tr '\n' ',' | sed 's/,$//')"
  print_kv "NS" "$(echo "$NS_REC" | tr '\n' ',' | sed 's/,$//')"
  
  # JSON
  echo "$A_REC" | while read -r line; do [[ -n "$line" ]] && echo "dns.a+=$line" >> "$TMP_DATA"; done
  echo "$AAAA_REC" | while read -r line; do [[ -n "$line" ]] && echo "dns.aaaa+=$line" >> "$TMP_DATA"; done
  echo "$CNAME_REC" | while read -r line; do [[ -n "$line" ]] && echo "dns.cname+=$line" >> "$TMP_DATA"; done
  echo "$MX_REC" | while read -r line; do [[ -n "$line" ]] && echo "dns.mx+=$line" >> "$TMP_DATA"; done
  echo "$TXT_REC" | while read -r line; do [[ -n "$line" ]] && echo "dns.txt+=$line" >> "$TMP_DATA"; done
  echo "$NS_REC" | while read -r line; do [[ -n "$line" ]] && echo "dns.ns+=$line" >> "$TMP_DATA"; done
fi

# --- SECTION: WHOIS ---
if should_run "whois"; then
  print_header "WHOIS Summary"
  WHOIS_RAW=$(whois "$DOMAIN" 2>/dev/null)
  
  REGISTRAR=$(echo "$WHOIS_RAW" | grep -iE 'Registrar:[ \t]*[^:]' | head -n 1 | sed -E 's/.*Registrar:[ \t]*//i' | tr -d '\r')
  CREATED=$(echo "$WHOIS_RAW" | grep -iE 'Creation Date|Created On' | head -n 1 | sed -E 's/.*(Date|On):[ \t]*//i' | tr -d '\r')
  EXPIRES=$(echo "$WHOIS_RAW" | grep -iE 'Registry Expiry Date|Expiration Date' | head -n 1 | sed -E 's/.*Date:[ \t]*//i' | tr -d '\r')
  NAMESERVERS=$(echo "$WHOIS_RAW" | grep -iE 'Name Server' | sed -E 's/.*Name Server:[ \t]*//i' | tr -d '\r' | tr '[:upper:]' '[:lower:]' | sort -u | tr '\n' ',' | sed 's/,$//')
  
  print_kv "Registrar" "$REGISTRAR"
  print_kv "Created" "$CREATED"
  print_kv "Expires" "$EXPIRES"
  print_kv "Nameservers" "$NAMESERVERS"
  
  echo "whois.registrar=$REGISTRAR" >> "$TMP_DATA"
  echo "whois.created=$CREATED" >> "$TMP_DATA"
  echo "whois.expires=$EXPIRES" >> "$TMP_DATA"
  echo "$NAMESERVERS" | tr ',' '\n' | while read -r ns; do [[ -n "$ns" ]] && echo "whois.nameservers+=$ns" >> "$TMP_DATA"; done
fi

# --- SECTION: HTTP HEADERS ---
if should_run "headers"; then
  print_header "HTTP Response Headers"
  
  curl -sI -L --max-time "$TIMEOUT" --max-redirs 5 -A "$USER_AGENT" "$URL" > "$TMP_HEADERS" || true
  
  STATUS=$(grep -iE '^HTTP/' "$TMP_HEADERS" | tail -n1 | awk '{print $2}' | tr -d '\r')
  SERVER=$(grep -i '^Server:' "$TMP_HEADERS" | tail -n1 | sed 's/^[^:]*: *//I' | tr -d '\r')
  POWERED_BY=$(grep -i '^X-Powered-By:' "$TMP_HEADERS" | tail -n1 | sed 's/^[^:]*: *//I' | tr -d '\r')
  VIA=$(grep -i '^Via:' "$TMP_HEADERS" | tail -n1 | sed 's/^[^:]*: *//I' | tr -d '\r')
  
  print_kv "Status Code" "$STATUS"
  print_kv "Server" "$SERVER"
  [[ -n "$POWERED_BY" ]] && print_kv "Powered By" "$POWERED_BY"
  [[ -n "$VIA" ]] && print_kv "Via" "$VIA"
  
  echo "http.status_code=$STATUS" >> "$TMP_DATA"
  echo "http.server=$SERVER" >> "$TMP_DATA"
  echo "http.powered_by=$POWERED_BY" >> "$TMP_DATA"
  echo "http.via=$VIA" >> "$TMP_DATA"
  
  # All headers json
  grep -v -i '^HTTP/' "$TMP_HEADERS" | tr -d '\r' | while read -r line; do
    if [[ "$line" == *":"* ]]; then
      key=$(echo "$line" | cut -d: -f1 | tr '[:upper:]' '[:lower:]' | tr '-' '_')
      val=$(echo "$line" | cut -d: -f2- | sed 's/^ *//')
      echo "http.headers.${key}=${val}" >> "$TMP_DATA"
    fi
  done
fi

# --- SECTION: SECURITY HEADERS ---
if should_run "security"; then
  print_header "Security Headers"
  
  check_header() {
    local hdr="$1"
    local json_key="$2"
    local val
    val=$(grep -i "^${hdr}:" "$TMP_HEADERS" | tail -n1 | sed 's/^[^:]*: *//I' | tr -d '\r')
    if [[ -n "$val" ]]; then
      print_ok "${hdr}: ${val}"
      echo "security_headers.${json_key}=${val}" >> "$TMP_DATA"
    else
      print_warn "${hdr}: MISSING"
    fi
  }
  
  check_header "Strict-Transport-Security" "strict_transport_security"
  check_header "Content-Security-Policy" "content_security_policy"
  check_header "X-Content-Type-Options" "x_content_type_options"
  check_header "X-Frame-Options" "x_frame_options"
  check_header "X-XSS-Protection" "x_xss_protection"
  check_header "Referrer-Policy" "referrer_policy"
  check_header "Permissions-Policy" "permissions_policy"
  check_header "Cross-Origin-Opener-Policy" "cross_origin_opener_policy"
  check_header "Cross-Origin-Resource-Policy" "cross_origin_resource_policy"
fi

# --- SECTION: TLS ---
if should_run "tls"; then
  print_header "SSL/TLS Certificate"
  
  if [[ "$URL" == https://* ]]; then
    TLS_VER=$(echo | openssl s_client -connect "${DOMAIN}:443" -servername "$DOMAIN" 2>/dev/null | grep -i "Protocol:" | sed 's/.*Protocol: *//' | tr -d ' \r' || true)
    
    CERT_INFO=$(echo | openssl s_client -connect "${DOMAIN}:443" -servername "$DOMAIN" 2>/dev/null | openssl x509 -noout -subject -issuer -dates -ext subjectAltName 2>/dev/null || true)
    
    if [[ -n "$CERT_INFO" ]]; then
      SUBJECT=$(echo "$CERT_INFO" | grep "^subject=" | sed 's/^subject=[ ]*//' | tr -d '\r')
      ISSUER=$(echo "$CERT_INFO" | grep "^issuer=" | sed 's/^issuer=[ ]*//' | tr -d '\r')
      NOT_BEFORE=$(echo "$CERT_INFO" | grep "^notBefore=" | sed 's/^notBefore=//' | tr -d '\r')
      NOT_AFTER=$(echo "$CERT_INFO" | grep "^notAfter=" | sed 's/^notAfter=//' | tr -d '\r')
      SAN=$(echo "$CERT_INFO" | grep "DNS:" | sed 's/DNS://g' | tr -d ' ' | tr -d '\r' | tr ',' '\n' | sort -u)
      
      print_kv "Version" "$TLS_VER"
      print_kv "Subject" "$SUBJECT"
      print_kv "Issuer" "$ISSUER"
      print_kv "Valid From" "$NOT_BEFORE"
      print_kv "Valid To" "$NOT_AFTER"
      
      echo "tls.version=$TLS_VER" >> "$TMP_DATA"
      echo "tls.subject=$SUBJECT" >> "$TMP_DATA"
      echo "tls.issuer=$ISSUER" >> "$TMP_DATA"
      echo "tls.not_before=$NOT_BEFORE" >> "$TMP_DATA"
      echo "tls.not_after=$NOT_AFTER" >> "$TMP_DATA"
      
      if [[ -n "$SAN" ]]; then
        print_kv "Subject Alt Names" ""
        echo "$SAN" | while read -r s; do
          if [[ -n "$s" ]]; then
            print_indent "$s"
            echo "tls.san+=$s" >> "$TMP_DATA"
          fi
        done
      fi
    else
      print_text "Failed to retrieve certificate info."
    fi
  else
    print_text "No TLS for HTTP connection."
  fi
fi

# --- SECTION: REDIRECTS ---
if should_run "redirects"; then
  print_header "Redirect Chain"
  
  CURL_OUT=$(curl -sIL --max-time "$TIMEOUT" -A "$USER_AGENT" "$URL" || true)
  
  echo "$CURL_OUT" | awk -v init_url="$URL" '
    BEGIN { url = init_url; RS="\r\n\r\n"; FS="\r\n" }
    {
      if ($0 ~ /^HTTP\//) {
        status = $1
        sub(/HTTP\/[0-9.]+ /, "", status)
        split(status, sc, " ")
        code = sc[1]
        
        loc = ""
        for(i=2; i<=NF; i++) {
          if (tolower($i) ~ /^location:/) {
            loc = $i
            sub(/^[^:]*: */, "", loc)
          }
        }
        
        print url "|" code
        if (loc != "") {
          url = loc
        }
      }
    }
  ' | while IFS='|' read -r r_url r_status; do
    if [[ -n "$r_url" ]]; then
      print_text "${r_status} -> ${r_url}"
      echo "redirect_chain.url+=${r_url}" >> "$TMP_DATA"
      echo "redirect_chain.status+=${r_status}" >> "$TMP_DATA"
    fi
  done
fi

# --- SECTION: PAGE CONTENT ---
if should_run "page" || should_run "assets" || should_run "tech" || should_run "externals"; then
  curl -sL --max-time "$TIMEOUT" -A "$USER_AGENT" -c "$TMP_COOKIES" "$URL" > "$TMP_HTML" || true
fi

if should_run "page"; then
  print_header "Page Content Analysis"
  
  # Flatten HTML to single line for meta tag parsing (attributes can span multiple lines)
  FLAT_HTML=$(tr '\n\r' ' ' < "$TMP_HTML" | sed 's/  */ /g')
  
  P_TITLE=$(echo "$FLAT_HTML" | grep -io '<title>[^<]*' | sed -e 's/<[Tt][Ii][Tt][Ll][Ee]>//g' | head -n1 | sed 's/^[ \t]*//;s/[ \t]*$//')
  
  # Helper: extract content from meta tag by name or property (handles both attribute orderings)
  extract_meta() {
    local attr="$1"  # name or property
    local val="$2"   # description, generator, og:type, etc.
    echo "$FLAT_HTML" | grep -ioE "<meta[^>]*(${attr}=\"${val}\")[^>]*>" | sed -E 's/.*content="([^"]*)".*/\1/' | head -n1
  }
  
  P_DESC=$(extract_meta "name" "description")
  P_GEN=$(extract_meta "name" "generator")
  P_VP=$(extract_meta "name" "viewport")
  P_OG_TYPE=$(extract_meta "property" "og:type")
  P_OG_IMAGE=$(extract_meta "property" "og:image")
  
  print_kv "Title" "$P_TITLE"
  print_kv "Description" "$P_DESC"
  print_kv "Generator" "$P_GEN"
  print_kv "Viewport" "$P_VP"
  print_kv "OG Type" "$P_OG_TYPE"
  print_kv "OG Image" "$P_OG_IMAGE"
  
  echo "page.title=$P_TITLE" >> "$TMP_DATA"
  echo "page.description=$P_DESC" >> "$TMP_DATA"
  echo "page.generator=$P_GEN" >> "$TMP_DATA"
  echo "page.viewport=$P_VP" >> "$TMP_DATA"
  echo "page.og_type=$P_OG_TYPE" >> "$TMP_DATA"
  echo "page.og_image=$P_OG_IMAGE" >> "$TMP_DATA"
fi

# --- SECTION: ASSETS ---
if should_run "assets"; then
  print_header "Scripts & Stylesheets"
  
  # External Scripts
  grep -io '<script [^>]*src="[^"]*"' "$TMP_HTML" | sed -E 's/.*src="([^"]*)".*/\1/' | sort -u | head -n 30 > /tmp/sp-scripts-$$
  SC_EXT=$(wc -l < /tmp/sp-scripts-$$ | tr -d ' ')
  print_kv "External Scripts" "$SC_EXT found"
  while read -r scr; do
    [[ -z "$scr" ]] && continue
    print_indent "$scr"
    echo "scripts+=$scr" >> "$TMP_DATA"
  done < /tmp/sp-scripts-$$
  
  # External Stylesheets
  grep -io '<link [^>]*rel="stylesheet"[^>]*href="[^"]*"' "$TMP_HTML" | sed -E 's/.*href="([^"]*)".*/\1/' | sort -u | head -n 20 > /tmp/sp-styles-$$
  SS_EXT=$(wc -l < /tmp/sp-styles-$$ | tr -d ' ')
  print_kv "External Stylesheets" "$SS_EXT found"
  while read -r sty; do
    [[ -z "$sty" ]] && continue
    print_indent "$sty"
    echo "stylesheets+=$sty" >> "$TMP_DATA"
  done < /tmp/sp-styles-$$
  
  # Total scripts (inline + external)
  SC_COUNT=$(grep -io '<script' "$TMP_HTML" | wc -l | tr -d ' ')
  print_kv "Total <script> tags" "$SC_COUNT"
  echo "inline_script_count=$SC_COUNT" >> "$TMP_DATA"
  
  # Inline markers
  MARKERS=""
  grep -q "window\.__" "$TMP_HTML" 2>/dev/null && MARKERS="${MARKERS}window.__ "
  grep -q "dataLayer" "$TMP_HTML" 2>/dev/null && MARKERS="${MARKERS}dataLayer "
  grep -q "gtag" "$TMP_HTML" 2>/dev/null && MARKERS="${MARKERS}gtag "
  grep -q "__NEXT_DATA__" "$TMP_HTML" 2>/dev/null && MARKERS="${MARKERS}__NEXT_DATA__ "
  grep -q "__NUXT__" "$TMP_HTML" 2>/dev/null && MARKERS="${MARKERS}__NUXT__ "
  grep -q "Shopify\." "$TMP_HTML" 2>/dev/null && MARKERS="${MARKERS}Shopify "
  grep -q "fbq(" "$TMP_HTML" 2>/dev/null && MARKERS="${MARKERS}fbq "
  grep -q "hj(" "$TMP_HTML" 2>/dev/null && MARKERS="${MARKERS}hj "
  
  if [[ -n "$MARKERS" ]]; then
    print_kv "Inline Markers" "$(echo $MARKERS | sed 's/ $//')"
    for m in $MARKERS; do
      echo "inline_markers+=$m" >> "$TMP_DATA"
    done
  else
    print_kv "Inline Markers" "none detected"
  fi
  
  rm -f /tmp/sp-scripts-$$ /tmp/sp-styles-$$
fi

# --- SECTION: TECH ---
if should_run "tech"; then
  print_header "Technology Fingerprints"
  
  # check_tech [mode] — mode is optional 4th arg: "crawl" runs silently
  check_tech() {
    local name="$1"
    local pattern="$2"
    local source="$3" # html, headers, mx, both
    local mode="${4:-}" # empty or "crawl"
    local html_file="${5:-$TMP_HTML}" # override HTML file for crawl
    local found=0
    
    if [[ "$source" == "html" || "$source" == "both" ]]; then
      grep -qiE "$pattern" "$html_file" 2>/dev/null && found=1
    fi
    if [[ "$source" == "headers" || "$source" == "both" ]]; then
      grep -qiE "$pattern" "$TMP_HEADERS" 2>/dev/null && found=1
    fi
    if [[ "$source" == "mx" ]]; then
      echo "$MX_REC" | grep -qiE "$pattern" && found=1
    fi
    
    if [[ $found -eq 1 ]]; then
      if [[ "$mode" == "crawl" ]]; then
        echo "$name" >> "$TMP_CRAWL_TECHS"
      else
        print_ok "$name"
        echo "technologies+=$name" >> "$TMP_DATA"
      fi
    fi
  }
  
  run_all_tech_checks() {
    local mode="${1:-}"
    local html_file="${2:-$TMP_HTML}"
  # Frontend Frameworks
  check_tech "React" "react(\.production)?\.min\.js|_reactRoot|data-reactroot" "html" "$mode" "$html_file"
  check_tech "Next.js" "_next/static|__NEXT_DATA__" "html" "$mode" "$html_file"
  check_tech "Vue.js" "data-v-|vue\.min\.js|__VUE__" "html" "$mode" "$html_file"
  check_tech "Nuxt" "_nuxt/|__NUXT__" "html" "$mode" "$html_file"
  check_tech "Angular" "ng-version|ng-app" "html" "$mode" "$html_file"
  check_tech "Svelte" "svelte/|__svelte|\.svelte-" "html" "$mode" "$html_file"
  check_tech "Astro" "astro-island" "html" "$mode" "$html_file"
  check_tech "jQuery" "jquery.*\.js" "html" "$mode" "$html_file"
  check_tech "htmx" "htmx\.org|htmx\.min\.js" "html" "$mode" "$html_file"
  check_tech "Alpine.js" "alpinejs|x-data=" "html" "$mode" "$html_file"
  
  # CSS
  check_tech "Tailwind CSS" "tailwindcss|tailwind\.css" "html" "$mode" "$html_file"
  check_tech "Bootstrap" "bootstrap\.min\.css|bootstrap\.css" "html" "$mode" "$html_file"
  
  # CMS / Site Builders
  check_tech "WordPress" "wp-content/|wp-includes/" "html" "$mode" "$html_file"
  check_tech "Shopify" "cdn\.shopify\.com|Shopify\.theme" "both" "$mode" "$html_file"
  check_tech "Wix" "wix\.com|X-Wix-" "both" "$mode" "$html_file"
  check_tech "Squarespace" "squarespace\.com" "both" "$mode" "$html_file"
  check_tech "Webflow" "webflow\.[a-z0-9]+\.css|data-wf-site" "html" "$mode" "$html_file"
  check_tech "Ghost" "ghost\.org|content/themes/" "html" "$mode" "$html_file"
  check_tech "Hugo" "gohugo\.io|hugo-version|hugo_gen" "html" "$mode" "$html_file"
  
  # Analytics
  check_tech "Google Analytics" "google-analytics\.com/analytics\.js|gtag/js" "html" "$mode" "$html_file"
  check_tech "Google Tag Manager" "googletagmanager\.com/gtm\.js" "html" "$mode" "$html_file"
  check_tech "Facebook Pixel" "connect\.facebook\.net/.*/fbevents\.js" "html" "$mode" "$html_file"
  check_tech "Plausible" "plausible\.io/js" "html" "$mode" "$html_file"
  
  # CDN / Hosting
  check_tech "Cloudflare" "cf-ray|cloudflare" "headers" "$mode" "$html_file"
  check_tech "Vercel" "x-vercel-" "headers" "$mode" "$html_file"
  check_tech "Netlify" "x-nf-request-id" "headers" "$mode" "$html_file"
  check_tech "AWS CloudFront" "cloudfront\.net" "both" "$mode" "$html_file"
  check_tech "AWS S3" "s3\.amazonaws\.com|x-amz-" "both" "$mode" "$html_file"
  check_tech "GitHub Pages" "x-github-request-id|github\.io" "both" "$mode" "$html_file"
  
  # Build Tools
  check_tech "Vite" "/@vite/|vite/modulepreload|vite-plugin" "html" "$mode" "$html_file"
  check_tech "Webpack" "webpack-" "html" "$mode" "$html_file"
  check_tech "Parcel" "parcelRequire|parcel-bundler" "html" "$mode" "$html_file"
  
  # Services
  check_tech "Google Fonts" "fonts\.googleapis\.com" "html" "$mode" "$html_file"
  check_tech "Font Awesome" "fontawesome" "html" "$mode" "$html_file"
  check_tech "reCAPTCHA" "google\.com/recaptcha" "html" "$mode" "$html_file"
  check_tech "Stripe" "js\.stripe\.com" "html" "$mode" "$html_file"
  check_tech "Intercom" "widget\.intercom\.io" "html" "$mode" "$html_file"
  check_tech "Sentry" "browser\.sentry-cdn\.com" "html" "$mode" "$html_file"
  check_tech "Datadog" "browser-logs-us\.datadoghq\.com" "html" "$mode" "$html_file"
  
  # Email
  check_tech "Google Workspace Email" "aspmx\.l\.google\.com" "mx" "$mode" "$html_file"
  check_tech "Microsoft 365 Email" "mail\.protection\.outlook\.com" "mx" "$mode" "$html_file"
  check_tech "ProtonMail" "protonmail\.ch" "mx" "$mode" "$html_file"
  }

  # Run tech checks in normal mode
  run_all_tech_checks "" "$TMP_HTML"
fi

# --- SECTION: EXTERNALS ---
if should_run "externals"; then
  print_header "External Domains"
  
  grep -ioE '(src|href)="https?://[^"]+"' "$TMP_HTML" | sed -E 's/.*="https?:\/\/([^/"]+).*/\1/' | sort -u | grep -v -i "^${DOMAIN}$" | head -n 40 > /tmp/sp-ext-$$
  
  while read -r ext; do
    [[ -z "$ext" ]] && continue
    print_indent "$ext"
    echo "external_domains+=$ext" >> "$TMP_DATA"
  done < /tmp/sp-ext-$$
  [[ ! -s /tmp/sp-ext-$$ ]] && print_indent "(none)"
  
  rm -f /tmp/sp-ext-$$
fi

# --- SECTION: HOSTING ---
if should_run "hosting"; then
  print_header "Hosting Info"
  
  if [[ -n "$IP" ]]; then
    REV_DNS=$(dig +short -x "$IP" 2>/dev/null | sed 's/\.$//' | head -n1)
    IP_WHOIS=$(whois "$IP" 2>/dev/null)
    
    IP_ORG=$(echo "$IP_WHOIS" | grep -iE 'Organization|OrgName|descr' | head -n1 | sed -E 's/^[^:]*:[ \t]*//' | tr -d '\r')
    IP_ASN=$(echo "$IP_WHOIS" | grep -iE 'OriginAS|aut-num' | head -n1 | sed -E 's/^[^:]*:[ \t]*//' | tr -d '\r')
    IP_NET=$(echo "$IP_WHOIS" | grep -iE 'NetName' | head -n1 | sed -E 's/^[^:]*:[ \t]*//' | tr -d '\r')
    IP_COUNTRY=$(echo "$IP_WHOIS" | grep -iE 'Country' | head -n1 | sed -E 's/^[^:]*:[ \t]*//' | tr -d '\r')
    
    print_kv "IP" "$IP"
    print_kv "Reverse DNS" "$REV_DNS"
    print_kv "Organization" "$IP_ORG"
    print_kv "ASN" "$IP_ASN"
    print_kv "NetName" "$IP_NET"
    print_kv "Country" "$IP_COUNTRY"
    
    echo "hosting.ip=$IP" >> "$TMP_DATA"
    echo "hosting.reverse_dns=$REV_DNS" >> "$TMP_DATA"
    echo "hosting.organization=$IP_ORG" >> "$TMP_DATA"
    echo "hosting.asn=$IP_ASN" >> "$TMP_DATA"
    echo "hosting.netname=$IP_NET" >> "$TMP_DATA"
    echo "hosting.country=$IP_COUNTRY" >> "$TMP_DATA"
  else
    print_text "No IP resolved."
  fi
fi

# --- SECTION: ROBOTS ---
if should_run "robots"; then
  print_header "Robots.txt"
  
  ROBOTS=$(curl -sL --max-time "$TIMEOUT" -A "$USER_AGENT" "${URL}/robots.txt" || true)
  
  if [[ -z "$ROBOTS" ]]; then
    print_text "Not found (empty response)"
    echo "robots_txt.found=false" >> "$TMP_DATA"
  elif echo "$ROBOTS" | head -n5 | grep -qiE "<html|<!doctype"; then
    print_text "Not found (returned HTML page)"
    echo "robots_txt.found=false" >> "$TMP_DATA"
  else
    echo "robots_txt.found=true" >> "$TMP_DATA"
    SITEMAP=$(echo "$ROBOTS" | grep -i "^sitemap:" | head -n1 | sed -E 's/^[^:]*:[ \t]*//i' | tr -d '\r')
    if [[ -n "$SITEMAP" ]]; then
      print_kv "Sitemap" "$SITEMAP"
      echo "robots_txt.sitemap_url=$SITEMAP" >> "$TMP_DATA"
    fi
    
    print_kv "Content" "(first 25 lines)"
    echo "$ROBOTS" | head -n 25 | while read -r line; do
      [[ -n "$line" ]] && print_indent "$(echo "$line" | tr -d '\r')"
    done
  fi
fi

# --- SECTION: WHATWEB ---
if should_run "whatweb"; then
  if command -v whatweb >/dev/null 2>&1; then
    print_header "WhatWeb Deep Scan"
    WHATWEB_OUT=$(whatweb -a 3 --color=never "$URL" 2>/dev/null || true)
    echo "$WHATWEB_OUT" | while read -r line; do
      print_text "$line"
    done
  elif [[ "$SECTIONS" != "all" ]] && echo "$SECTIONS_RUN" | grep -q "^whatweb$"; then
    print_header "WhatWeb Deep Scan"
    print_text "whatweb not installed. Hint: brew install whatweb"
  fi
fi

# --- SECTION: NMAP ---
if should_run "nmap"; then
  if command -v nmap >/dev/null 2>&1; then
    if [[ -n "$IP" ]]; then
      print_header "Nmap HTTP Fingerprint"
      NMAP_OUT=$(nmap -p 80,443 -sV --script http-headers,http-title,http-server-header -Pn "$IP" 2>/dev/null || true)
      echo "$NMAP_OUT" | while read -r line; do
        print_text "$line"
      done
    fi
  elif [[ "$SECTIONS" != "all" ]] && echo "$SECTIONS_RUN" | grep -q "^nmap$"; then
    print_header "Nmap HTTP Fingerprint"
    print_text "nmap not installed. Hint: brew install nmap"
  fi
fi

# --- SECTION: COOKIES ---
if should_run "cookies"; then
  COOKIES_RAN=1
  print_header "Cookie Analysis"
  
  COOKIE_COUNT=0
  TRACKING_COUNT=0
  SESSION_COUNT=0
  
  if [[ -f "$TMP_COOKIES" ]]; then
    # Parse Netscape cookie jar (skip comment lines)
    while IFS=$'\t' read -r c_domain c_flag c_path c_secure c_expiry c_name c_value; do
      [[ "$c_domain" == \#* ]] && continue
      [[ -z "$c_name" ]] && continue
      COOKIE_COUNT=$((COOKIE_COUNT + 1))
      
      # Classify cookie
      c_category="other"
      c_name_lower=$(echo "$c_name" | tr '[:upper:]' '[:lower:]')
      case "$c_name_lower" in
        *session*|*sess*|*token*|*auth*|*csrf*|*jwt*|*sid*) c_category="session"; SESSION_COUNT=$((SESSION_COUNT + 1)) ;;
        _ga*|_gid*|_fbp*|_gcl*|*hubspot*|_uet*|_tt_*) c_category="tracking"; TRACKING_COUNT=$((TRACKING_COUNT + 1)) ;;
        *cookieconsent*|*cookiecontrol*|*eupubconsent*|*optanonconsent*) c_category="consent" ;;
        __cf*|__cfduid*|_vercel*|*akamai*) c_category="cdn" ;;
      esac
      
      # Check Set-Cookie headers for flags
      c_secure_flag="false"
      c_httponly="false"
      c_samesite=""
      SC_HDR=$(grep -i "^Set-Cookie:.*${c_name}=" "$TMP_HEADERS" 2>/dev/null | head -1 || true)
      if [[ -n "$SC_HDR" ]]; then
        echo "$SC_HDR" | grep -qi "; *Secure" && c_secure_flag="true"
        echo "$SC_HDR" | grep -qi "; *HttpOnly" && c_httponly="true"
        c_samesite=$(echo "$SC_HDR" | grep -ioE 'SameSite=[A-Za-z]+' | head -1 | sed 's/SameSite=//i')
      fi
      
      # Persistent or session?
      c_persistent="false"
      if [[ "$c_expiry" != "0" ]] && [[ -n "$c_expiry" ]]; then
        c_persistent="true"
      fi
      
      # Truncate value
      c_val_short=$(echo "$c_value" | head -c 40)
      
      print_indent "${c_name} (${c_category}) domain=${c_domain}"
      
      # Warnings
      if [[ "$c_secure_flag" == "false" ]]; then
        print_warn "  ${c_name}: missing Secure flag"
      fi
      if [[ "$c_category" == "session" ]] && [[ "$c_httponly" == "false" ]]; then
        print_warn "  ${c_name}: session cookie missing HttpOnly"
      fi
      
      # JSON
      echo "cookies+={\"name\": \"${c_name}\", \"domain\": \"${c_domain}\", \"secure\": ${c_secure_flag}, \"httponly\": ${c_httponly}, \"samesite\": \"${c_samesite}\", \"category\": \"${c_category}\", \"persistent\": ${c_persistent}}" >> "$TMP_DATA"
      
    done < "$TMP_COOKIES"
  fi
  
  if [[ $COOKIE_COUNT -eq 0 ]]; then
    print_text "  No cookies set"
  else
    print_kv "Total Cookies" "$COOKIE_COUNT"
    print_kv "Tracking" "$TRACKING_COUNT"
    print_kv "Session/Auth" "$SESSION_COUNT"
  fi
fi

# --- SECTION: HTTP VERSION ---
if should_run "http-version"; then
  print_header "HTTP Version Detection"
  
  H1="true"
  H2="false"
  H3="false"
  H3_SOURCE=""
  
  # HTTP/2 check
  H2_VER=$(curl -sI --http2 --max-time "$TIMEOUT" -o /dev/null -w '%{http_version}' "$URL" 2>/dev/null || echo "")
  if [[ "$H2_VER" == "2" ]] || [[ "$H2_VER" == "2.0" ]]; then
    H2="true"
    print_ok "HTTP/2: supported"
  else
    print_kv "HTTP/2" "not detected"
  fi
  
  # ALPN check
  ALPN=$(echo | openssl s_client -alpn h2,http/1.1 -connect "$DOMAIN:443" -servername "$DOMAIN" 2>/dev/null | grep "ALPN protocol:" | sed 's/.*ALPN protocol: *//' | tr -d '\r' || true)
  if [[ -n "$ALPN" ]]; then
    print_kv "ALPN" "$ALPN"
  fi
  
  # HTTP/3 check
  CURL_HAS_H3=0
  curl --version 2>/dev/null | grep -qi "http3" && CURL_HAS_H3=1
  if [[ "$CURL_HAS_H3" -gt 0 ]]; then
    H3_VER=$(curl -sI --http3 --max-time "$TIMEOUT" -o /dev/null -w '%{http_version}' "$URL" 2>/dev/null || echo "")
    if [[ "$H3_VER" == "3" ]]; then
      H3="true"
      H3_SOURCE="curl"
      print_ok "HTTP/3: supported (verified by curl)"
    fi
  fi
  
  # Fallback: check Alt-Svc header
  if [[ "$H3" == "false" ]] && [[ -f "$TMP_HEADERS" ]]; then
    ALT_SVC=$(grep -i "^alt-svc:" "$TMP_HEADERS" | head -1 | tr -d '\r' || true)
    if echo "$ALT_SVC" | grep -qi "h3="; then
      H3="true"
      H3_SOURCE="alt-svc"
      print_ok "HTTP/3: advertised via Alt-Svc (curl can't verify)"
    fi
  fi
  
  [[ "$H3" == "false" ]] && print_kv "HTTP/3" "not detected"
  
  echo "http_versions.http1=$H1" >> "$TMP_DATA"
  echo "http_versions.http2=$H2" >> "$TMP_DATA"
  echo "http_versions.http3=$H3" >> "$TMP_DATA"
  [[ -n "$H3_SOURCE" ]] && echo "http_versions.http3_source=$H3_SOURCE" >> "$TMP_DATA"
fi

# --- SECTION: PERFORMANCE ---
if should_run "perf"; then
  print_header "Response Performance"
  
  PERF_OUT=$(curl -sL -o /dev/null --max-time "$TIMEOUT" -A "$USER_AGENT" -w \
    'dns_lookup:%{time_namelookup}\ntcp_connect:%{time_connect}\ntls_handshake:%{time_appconnect}\nttfb:%{time_starttransfer}\ntotal:%{time_total}\nsize_download:%{size_download}\nspeed_download:%{speed_download}\nnum_redirects:%{num_redirects}\n' \
    "$URL" 2>/dev/null || true)
  
  P_DNS=$(echo "$PERF_OUT" | grep "^dns_lookup:" | cut -d: -f2)
  P_TCP=$(echo "$PERF_OUT" | grep "^tcp_connect:" | cut -d: -f2)
  P_TLS=$(echo "$PERF_OUT" | grep "^tls_handshake:" | cut -d: -f2)
  P_TTFB=$(echo "$PERF_OUT" | grep "^ttfb:" | cut -d: -f2)
  P_TOTAL=$(echo "$PERF_OUT" | grep "^total:" | cut -d: -f2)
  P_SIZE=$(echo "$PERF_OUT" | grep "^size_download:" | cut -d: -f2)
  P_SPEED=$(echo "$PERF_OUT" | grep "^speed_download:" | cut -d: -f2)
  P_REDIR=$(echo "$PERF_OUT" | grep "^num_redirects:" | cut -d: -f2)
  
  print_kv "DNS Lookup" "${P_DNS}s"
  print_kv "TCP Connect" "${P_TCP}s"
  if [[ "$P_TLS" == "0.000000" ]]; then
    print_kv "TLS Handshake" "N/A (no TLS)"
  else
    print_kv "TLS Handshake" "${P_TLS}s"
  fi
  print_kv "TTFB" "${P_TTFB}s"
  print_kv "Total Time" "${P_TOTAL}s"
  print_kv "Download Size" "${P_SIZE} bytes"
  print_kv "Speed" "${P_SPEED} bytes/sec"
  print_kv "Redirects" "$P_REDIR"
  
  # Rating
  TTFB_MS=$(echo "$P_TTFB" | awk '{printf "%d", $1 * 1000}')
  if [[ $TTFB_MS -lt 200 ]]; then
    print_ok "TTFB: Fast (<200ms)"
  elif [[ $TTFB_MS -lt 600 ]]; then
    print_text "  TTFB: OK (200-600ms)"
  else
    print_warn "TTFB: Slow (>600ms)"
  fi
  
  print_text "  Note: Server-side metrics only, not browser rendering time."
  
  # JSON (convert to ms integers)
  DNS_MS=$(echo "$P_DNS" | awk '{printf "%d", $1 * 1000}')
  TCP_MS=$(echo "$P_TCP" | awk '{printf "%d", $1 * 1000}')
  TLS_MS=$(echo "$P_TLS" | awk '{printf "%d", $1 * 1000}')
  TOTAL_MS=$(echo "$P_TOTAL" | awk '{printf "%d", $1 * 1000}')
  SPEED_INT=$(echo "$P_SPEED" | awk '{printf "%d", $1}')
  SIZE_INT=$(echo "$P_SIZE" | awk '{printf "%d", $1}')
  REDIR_INT=$(echo "$P_REDIR" | awk '{printf "%d", $1}')
  
  echo "performance.dns_lookup_ms=$DNS_MS" >> "$TMP_DATA"
  echo "performance.tcp_connect_ms=$TCP_MS" >> "$TMP_DATA"
  echo "performance.tls_handshake_ms=$TLS_MS" >> "$TMP_DATA"
  echo "performance.ttfb_ms=$TTFB_MS" >> "$TMP_DATA"
  echo "performance.total_ms=$TOTAL_MS" >> "$TMP_DATA"
  echo "performance.download_bytes=$SIZE_INT" >> "$TMP_DATA"
  echo "performance.speed_bytes_sec=$SPEED_INT" >> "$TMP_DATA"
  echo "performance.redirects=$REDIR_INT" >> "$TMP_DATA"
fi

# --- SECTION: WAF ---
if should_run "waf"; then
  print_header "WAF / Proxy Detection"
  
  WAF_FOUND=""
  
  waf_check() {
    local name="$1" pattern="$2" source="$3"
    case "$source" in
      headers) grep -qiE "$pattern" "$TMP_HEADERS" 2>/dev/null && WAF_FOUND="${WAF_FOUND}${name}\n" && print_ok "$name detected" && echo "waf+=$name" >> "$TMP_DATA" ;;
      cookies)
        if [[ $COOKIES_RAN -eq 1 ]] && [[ -f "$TMP_COOKIES" ]]; then
          grep -qiE "$pattern" "$TMP_COOKIES" 2>/dev/null && WAF_FOUND="${WAF_FOUND}${name}\n" && print_ok "$name detected (cookie)" && echo "waf+=$name" >> "$TMP_DATA"
        fi ;;
    esac
  }
  
  waf_check "Cloudflare" "cf-ray|server:.*cloudflare" "headers"
  waf_check "AWS WAF" "x-amzn-waf-" "headers"
  waf_check "Akamai" "x-akamai-transformed|akamaighost" "headers"
  waf_check "Sucuri" "x-sucuri-id|x-sucuri-cache" "headers"
  waf_check "Fastly" "x-fastly-request-id" "headers"
  waf_check "Varnish" "x-varnish|via:.*varnish" "headers"
  waf_check "DDoS-Guard" "ddos-guard" "headers"
  waf_check "StackPath" "x-sp-" "headers"
  waf_check "Imperva" "incap_ses_|visid_incap_" "cookies"
  waf_check "F5 BIG-IP" "bigipserver" "cookies"
  waf_check "Barracuda" "barra_counter_session" "cookies"
  
  [[ -z "$WAF_FOUND" ]] && print_text "  No WAF/proxy detected"
fi

# --- SECTION: DNS SECURITY ---
if should_run "dns-security"; then
  print_header "DNS Security"
  
  # DNSSEC
  DNSSEC_OUT=$(dig +dnssec +short "$DOMAIN" 2>/dev/null || true)
  if echo "$DNSSEC_OUT" | grep -q "RRSIG"; then
    print_ok "DNSSEC: enabled"
    echo "dns_security.dnssec=true" >> "$TMP_DATA"
  else
    print_warn "DNSSEC: not enabled"
    echo "dns_security.dnssec=false" >> "$TMP_DATA"
  fi
  
  # DMARC
  DMARC_RAW=$(dig +short +time="$TIMEOUT" TXT "_dmarc.$DOMAIN" 2>/dev/null | tr -d '"' || true)
  if [[ -n "$DMARC_RAW" ]]; then
    DMARC_POLICY=$(echo "$DMARC_RAW" | grep -ioE 'p=[a-z]+' | head -1 | sed 's/p=//i')
    case "$DMARC_POLICY" in
      reject) print_ok "DMARC: p=reject (strict)" ;;
      quarantine) print_ok "DMARC: p=quarantine" ;;
      none) print_warn "DMARC: p=none (monitor only)" ;;
      *) print_kv "DMARC" "$DMARC_RAW" ;;
    esac
    echo "dns_security.dmarc_policy=$DMARC_POLICY" >> "$TMP_DATA"
    echo "dns_security.dmarc_raw=$DMARC_RAW" >> "$TMP_DATA"
  else
    print_warn "DMARC: not configured"
  fi
  
  # SPF (from existing TXT records)
  SPF_RAW=$(echo "$TXT_REC" | tr -d '"' | grep -i "v=spf1" | head -1 || true)
  if [[ -n "$SPF_RAW" ]]; then
    SPF_QUAL=$(echo "$SPF_RAW" | grep -ioE '[-~+?]all' | tail -1 || true)
    case "$SPF_QUAL" in
      -all) print_ok "SPF: -all (hard fail)" ;;
      "~all") print_kv "SPF" "~all (soft fail)" ;;
      "+all") print_warn "SPF: +all (permissive!)" ;;
      "?all") print_kv "SPF" "?all (neutral)" ;;
      *) print_kv "SPF" "$SPF_RAW" ;;
    esac
    echo "dns_security.spf_qualifier=$SPF_QUAL" >> "$TMP_DATA"
    echo "dns_security.spf_raw=$SPF_RAW" >> "$TMP_DATA"
  else
    print_warn "SPF: not configured"
  fi
  
  # BIMI
  BIMI_RAW=$(dig +short +time="$TIMEOUT" TXT "default._bimi.$DOMAIN" 2>/dev/null | tr -d '"' || true)
  if [[ -n "$BIMI_RAW" ]]; then
    print_ok "BIMI: configured"
    echo "dns_security.bimi=true" >> "$TMP_DATA"
  else
    print_kv "BIMI" "not configured"
    echo "dns_security.bimi=false" >> "$TMP_DATA"
  fi
  
  # MTA-STS
  MTA_STS_RAW=$(dig +short +time="$TIMEOUT" TXT "_mta-sts.$DOMAIN" 2>/dev/null | tr -d '"' || true)
  if [[ -n "$MTA_STS_RAW" ]]; then
    print_ok "MTA-STS: configured"
    echo "dns_security.mta_sts=true" >> "$TMP_DATA"
  else
    print_kv "MTA-STS" "not configured"
    echo "dns_security.mta_sts=false" >> "$TMP_DATA"
  fi
fi

# --- SECTION: WELL-KNOWN FILES ---
if should_run "well-known"; then
  print_header "Well-Known Files"
  
  check_well_known() {
    local path="$1"
    local label="$2"
    local expect_type="$3"  # text/plain, application/json, any
    local json_key="$4"
    
    local full_url="${URL}${path}"
    local resp
    resp=$(curl -sI --max-time 5 -A "$USER_AGENT" "$full_url" 2>/dev/null || true)
    local code=$(echo "$resp" | grep -iE '^HTTP/' | tail -1 | awk '{print $2}')
    local ctype=$(echo "$resp" | grep -i '^content-type:' | tail -1 | sed 's/^[^:]*: *//i' | tr -d '\r' | cut -d';' -f1 | tr -d ' ')
    
    if [[ "$code" == "200" ]]; then
      # Soft-404 check
      if [[ "$expect_type" != "any" ]] && echo "$ctype" | grep -qi "text/html"; then
        print_kv "$label" "not found (soft-404)"
        echo "well_known.${json_key}=false" >> "$TMP_DATA"
        return
      fi
      print_ok "$label: found"
      echo "well_known.${json_key}=true" >> "$TMP_DATA"
      
      # Fetch security.txt content
      if [[ "$json_key" == "security_txt" ]]; then
        local content
        content=$(curl -sL --max-time 5 -A "$USER_AGENT" "$full_url" 2>/dev/null | head -10 || true)
        local contact=$(echo "$content" | grep -i "^Contact:" | head -1 | sed 's/^[^:]*: *//i')
        [[ -n "$contact" ]] && print_indent "Contact: $contact" && echo "well_known.security_txt_contact=$contact" >> "$TMP_DATA"
      fi
    else
      print_kv "$label" "not found"
      echo "well_known.${json_key}=false" >> "$TMP_DATA"
    fi
  }
  
  check_well_known "/.well-known/security.txt" "security.txt" "text/plain" "security_txt"
  check_well_known "/security.txt" "security.txt (root)" "text/plain" "security_txt_root"
  check_well_known "/.well-known/change-password" "change-password" "text/plain" "change_password"
  check_well_known "/.well-known/openid-configuration" "openid-configuration" "application/json" "openid_configuration"
  check_well_known "/humans.txt" "humans.txt" "text/plain" "humans_txt"
  check_well_known "/ads.txt" "ads.txt" "text/plain" "ads_txt"
  check_well_known "/.well-known/apple-app-site-association" "apple-app-site-association" "application/json" "apple_app_site_association"
  check_well_known "/.well-known/assetlinks.json" "assetlinks.json" "application/json" "assetlinks_json"
fi

# --- SECTION: CDN ANALYSIS ---
if should_run "cdn-analysis"; then
  print_header "Content Delivery Analysis"
  
  # Cache headers
  CF_CACHE=$(grep -i "^CF-Cache-Status:" "$TMP_HEADERS" 2>/dev/null | tail -1 | sed 's/^[^:]*: *//i' | tr -d '\r' || true)
  X_CACHE=$(grep -i "^X-Cache:" "$TMP_HEADERS" 2>/dev/null | tail -1 | sed 's/^[^:]*: *//i' | tr -d '\r' || true)
  CACHE_CTRL=$(grep -i "^Cache-Control:" "$TMP_HEADERS" 2>/dev/null | tail -1 | sed 's/^[^:]*: *//i' | tr -d '\r' || true)
  AGE_HDR=$(grep -i "^Age:" "$TMP_HEADERS" 2>/dev/null | tail -1 | sed 's/^[^:]*: *//i' | tr -d '\r' || true)
  ETAG_HDR=$(grep -i "^ETag:" "$TMP_HEADERS" 2>/dev/null | tail -1 || true)
  
  CACHE_STATUS=""
  CACHE_PROV=""
  if [[ -n "$CF_CACHE" ]]; then
    CACHE_STATUS="$CF_CACHE"
    CACHE_PROV="Cloudflare"
  elif [[ -n "$X_CACHE" ]]; then
    CACHE_STATUS="$X_CACHE"
    CACHE_PROV="CDN"
  fi
  
  [[ -n "$CACHE_STATUS" ]] && print_kv "Cache Status" "${CACHE_STATUS}${CACHE_PROV:+ ($CACHE_PROV)}"
  [[ -n "$CACHE_CTRL" ]] && print_kv "Cache-Control" "$CACHE_CTRL"
  [[ -n "$AGE_HDR" ]] && print_kv "Age" "${AGE_HDR}s"
  [[ -n "$ETAG_HDR" ]] && print_kv "ETag" "present"
  
  # Image analysis from HTML
  if [[ -f "$TMP_HTML" ]]; then
    IMG_TOTAL=$(grep -ioE '<img[[:space:]]' "$TMP_HTML" | wc -l | tr -d ' ')
    IMG_LAZY=$(grep -ioE 'loading="lazy"' "$TMP_HTML" | wc -l | tr -d ' ')
    IMG_WEBP=$(grep -ioE '\.webp' "$TMP_HTML" | wc -l | tr -d ' ')
    IMG_AVIF=$(grep -ioE '\.avif' "$TMP_HTML" | wc -l | tr -d ' ')
    PICTURE_EL=$(grep -ioE '<picture' "$TMP_HTML" | wc -l | tr -d ' ')
    
    print_kv "Images" "${IMG_TOTAL} total, ${IMG_LAZY} lazy-loaded, ${IMG_WEBP} WebP, ${IMG_AVIF} AVIF"
    print_kv "Responsive" "${PICTURE_EL} <picture> elements"
  fi
  
  echo "cdn_analysis.cache_status=$CACHE_STATUS" >> "$TMP_DATA"
  echo "cdn_analysis.cache_provider=$CACHE_PROV" >> "$TMP_DATA"
  echo "cdn_analysis.cache_control=$CACHE_CTRL" >> "$TMP_DATA"
  [[ -n "$AGE_HDR" ]] && echo "cdn_analysis.age_seconds=$AGE_HDR" >> "$TMP_DATA"
  [[ -n "$ETAG_HDR" ]] && echo "cdn_analysis.etag=true" >> "$TMP_DATA"
  echo "cdn_analysis.images_total=${IMG_TOTAL:-0}" >> "$TMP_DATA"
  echo "cdn_analysis.images_lazy=${IMG_LAZY:-0}" >> "$TMP_DATA"
  echo "cdn_analysis.images_webp=${IMG_WEBP:-0}" >> "$TMP_DATA"
  echo "cdn_analysis.images_avif=${IMG_AVIF:-0}" >> "$TMP_DATA"
  echo "cdn_analysis.picture_elements=${PICTURE_EL:-0}" >> "$TMP_DATA"
fi

# --- SECTION: ACCESSIBILITY ---
if should_run "a11y"; then
  print_header "Accessibility Quick Check"
  
  if [[ -f "$TMP_HTML" ]]; then
    FLAT_A11Y=$(tr '\n\r' ' ' < "$TMP_HTML" | sed 's/  */ /g')
    
    # Language
    A_LANG=$(echo "$FLAT_A11Y" | grep -ioE '<html[^>]*lang="[^"]*"' | grep -ioE 'lang="[^"]*"' | sed 's/lang="//;s/"//' | head -1)
    if [[ -n "$A_LANG" ]]; then
      print_ok "Language: $A_LANG"
    else
      print_warn "Language: missing <html lang>"
    fi
    echo "accessibility.lang=$A_LANG" >> "$TMP_DATA"
    
    # Title
    if [[ -n "$P_TITLE" ]]; then
      print_ok "Page title: present"
      echo "accessibility.has_title=true" >> "$TMP_DATA"
    else
      print_warn "Page title: missing"
      echo "accessibility.has_title=false" >> "$TMP_DATA"
    fi
    
    # Heading counts
    H1_CT=$(grep -ioE '<h1[> ]' "$TMP_HTML" | wc -l | tr -d ' ')
    H2_CT=$(grep -ioE '<h2[> ]' "$TMP_HTML" | wc -l | tr -d ' ')
    H3_CT=$(grep -ioE '<h3[> ]' "$TMP_HTML" | wc -l | tr -d ' ')
    if [[ $H1_CT -eq 1 ]]; then
      print_ok "Heading: ${H1_CT}x <h1>, ${H2_CT}x <h2>, ${H3_CT}x <h3>"
    elif [[ $H1_CT -eq 0 ]]; then
      print_warn "Heading: no <h1> found"
    else
      print_warn "Heading: ${H1_CT}x <h1> (should be 1)"
    fi
    echo "accessibility.h1_count=$H1_CT" >> "$TMP_DATA"
    
    # Images missing alt
    IMG_ALL=$(grep -ioE '<img[[:space:]][^>]*>' "$TMP_HTML" | wc -l | tr -d ' ')
    IMG_WITH_ALT=$(grep -ioE '<img[[:space:]][^>]*alt=' "$TMP_HTML" | wc -l | tr -d ' ')
    IMG_NO_ALT=$((IMG_ALL - IMG_WITH_ALT))
    if [[ $IMG_NO_ALT -eq 0 ]] && [[ $IMG_ALL -gt 0 ]]; then
      print_ok "Images: all ${IMG_ALL} have alt text"
    elif [[ $IMG_ALL -eq 0 ]]; then
      print_text "  Images: none found"
    else
      print_warn "Images: ${IMG_NO_ALT} of ${IMG_ALL} missing alt text"
    fi
    echo "accessibility.images_total=$IMG_ALL" >> "$TMP_DATA"
    echo "accessibility.images_missing_alt=$IMG_NO_ALT" >> "$TMP_DATA"
    
    # Landmarks
    LANDMARKS=""
    grep -qiE '<main[> ]|role="main"' "$TMP_HTML" 2>/dev/null && LANDMARKS="${LANDMARKS}main "
    grep -qiE '<nav[> ]|role="navigation"' "$TMP_HTML" 2>/dev/null && LANDMARKS="${LANDMARKS}nav "
    grep -qiE '<header[> ]|role="banner"' "$TMP_HTML" 2>/dev/null && LANDMARKS="${LANDMARKS}header "
    grep -qiE '<footer[> ]|role="contentinfo"' "$TMP_HTML" 2>/dev/null && LANDMARKS="${LANDMARKS}footer "
    if [[ -n "$LANDMARKS" ]]; then
      print_ok "Landmarks: $(echo $LANDMARKS | sed 's/ $//')"
    else
      print_warn "Landmarks: none detected"
    fi
    for lm in $LANDMARKS; do echo "accessibility.landmarks+=$lm" >> "$TMP_DATA"; done
    
    # Skip nav
    if grep -qiE '<a[^>]*href="#(main|content|skip)"' "$TMP_HTML" 2>/dev/null; then
      print_ok "Skip nav: detected"
      echo "accessibility.skip_nav=true" >> "$TMP_DATA"
    else
      print_warn "Skip nav: not detected"
      echo "accessibility.skip_nav=false" >> "$TMP_DATA"
    fi
    
    # Focus suppression
    if grep -qiE 'outline:[[:space:]]*none|outline:[[:space:]]*0[^.]' "$TMP_HTML" 2>/dev/null; then
      print_warn "Focus: outline suppressed in CSS"
      echo "accessibility.focus_suppressed=true" >> "$TMP_DATA"
    else
      echo "accessibility.focus_suppressed=false" >> "$TMP_DATA"
    fi
    
    print_text "  Note: Color contrast not checked (requires rendering)"
  fi
fi

# --- SECTION: SUBDOMAINS (deep) ---
if should_run "subdomains"; then
  print_header "Subdomain Discovery (crt.sh)"
  
  CRT_RAW=$(curl -s "https://crt.sh/?q=%25.${DOMAIN}&output=json" --max-time 30 2>/dev/null | head -c 500000 || true)
  
  # Verify it's JSON (starts with [)
  CRT_FIRST=$(echo "$CRT_RAW" | head -c 1)
  if [[ "$CRT_FIRST" == "[" ]] && [[ -n "$CRT_RAW" ]]; then
    SUBDOMAINS=$(echo "$CRT_RAW" | python3 -c '
import sys, json
try:
    data = json.load(sys.stdin)
    subs = set()
    for entry in data:
        for name in entry.get("name_value", "").split("\n"):
            name = name.strip().lstrip("*.")
            if name: subs.add(name)
    for s in sorted(subs)[:50]:
        print(s)
except: pass
' 2>/dev/null || true)
    
    SUB_CT=$(echo "$SUBDOMAINS" | grep -c "." || echo "0")
    print_kv "Source" "crt.sh (Certificate Transparency)"
    print_kv "Found" "${SUB_CT} unique subdomains"
    
    echo "$SUBDOMAINS" | head -50 | while read -r sub; do
      [[ -n "$sub" ]] && print_indent "$sub" && echo "subdomains.list+=$sub" >> "$TMP_DATA"
    done
    echo "subdomains.count=$SUB_CT" >> "$TMP_DATA"
    echo "subdomains.source=crt.sh" >> "$TMP_DATA"
  else
    print_text "  crt.sh unavailable or returned error"
  fi
fi

# --- SECTION: JS VERSIONS (deep) ---
if should_run "js-versions"; then
  print_header "JavaScript Version Detection"
  
  VER_FOUND=0
  
  # Check generator meta tag for versions
  if [[ -n "$P_GEN" ]]; then
    print_ok "Generator: $P_GEN"
    echo "versions.generator=$P_GEN" >> "$TMP_DATA"
    VER_FOUND=1
  fi
  
  # Check CDN URLs for version patterns (vue@3.4.21, bootstrap@5.3.2, jquery-3.7.1)
  if [[ -f /tmp/sp-scripts-$$ ]] || [[ -f "$TMP_HTML" ]]; then
    grep -ioE '(jquery|vue|react|angular|bootstrap|lodash|moment)[-@][0-9]+\.[0-9]+[^/"]*' "$TMP_HTML" 2>/dev/null | sort -u | head -10 | while read -r ver_match; do
      lib=$(echo "$ver_match" | sed -E 's/[-@].*//')
      version=$(echo "$ver_match" | sed -E 's/^[^-@]*[-@]//')
      print_ok "$lib: $version (from URL)"
      echo "versions.${lib}=${version}" >> "$TMP_DATA"
      VER_FOUND=1
    done
    
    # Download first 2000 bytes of up to 5 external JS files
    grep -ioE '<script [^>]*src="[^"]*"' "$TMP_HTML" 2>/dev/null | sed -E 's/.*src="([^"]*)".*/\1/' | head -5 | while read -r js_url; do
      [[ -z "$js_url" ]] && continue
      # Make absolute
      case "$js_url" in
        http*) ;; # already absolute
        //*) js_url="https:${js_url}" ;;
        /*) js_url="${URL}${js_url}" ;;
        *) continue ;; # skip relative
      esac
      JS_HEAD=$(curl -sL "$js_url" --max-time 5 2>/dev/null | head -c 2000 || true)
      # Look for version comments
      JS_VER=$(echo "$JS_HEAD" | grep -ioE '(React|Vue|jQuery|Angular|Svelte|Next) v?[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)
      if [[ -n "$JS_VER" ]]; then
        print_ok "$JS_VER (from JS file)"
        lib=$(echo "$JS_VER" | awk '{print $1}')
        ver=$(echo "$JS_VER" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')
        echo "versions.${lib}=${ver}" >> "$TMP_DATA"
      fi
    done
  fi
  
  [[ $VER_FOUND -eq 0 ]] && print_text "  No version info detected"
fi

# --- SECTION: API DISCOVERY (deep) ---
if should_run "api-discovery"; then
  print_header "API Endpoint Discovery"
  
  API_PATHS="/api /api/v1 /api/v2 /graphql /swagger.json /swagger-ui.html /openapi.json /openapi.yaml /api-docs /docs/api /_api /v1 /v2"
  
  for api_path in $API_PATHS; do
    resp=$(curl -sI --max-time 5 -A "$USER_AGENT" "${URL}${api_path}" 2>/dev/null || true)
    code=$(echo "$resp" | grep -iE '^HTTP/' | tail -1 | awk '{print $2}')
    ctype=$(echo "$resp" | grep -i '^content-type:' | tail -1 | sed 's/^[^:]*: *//i' | tr -d '\r' | cut -d';' -f1 | tr -d ' ')
    
    if [[ "$code" == "200" ]]; then
      # Soft-404 check
      if echo "$ctype" | grep -qi "text/html"; then
        continue # skip soft-404
      fi
      
      api_type="rest"
      [[ "$api_path" == *graphql* ]] && api_type="graphql"
      [[ "$api_path" == *swagger* ]] || [[ "$api_path" == *openapi* ]] && api_type="openapi"
      
      print_ok "${api_path}: accessible (${api_type})"
      echo "api_discovery.endpoints+={\"path\": \"${api_path}\", \"status\": ${code}, \"type\": \"${api_type}\"}" >> "$TMP_DATA"
      
      # GraphQL introspection check
      if [[ "$api_type" == "graphql" ]]; then
        gql_resp=$(curl -s -X POST "${URL}${api_path}" -H "Content-Type: application/json" -d '{"query":"{__typename}"}' --max-time 5 2>/dev/null || true)
        if echo "$gql_resp" | grep -q "__typename"; then
          print_warn "${api_path}: introspection enabled"
        fi
      fi
    fi
  done
fi

# --- SECTION: MULTI-PAGE CRAWL (deep) ---
if should_run "crawl"; then
  print_header "Multi-Page Crawl"
  
  # Get index page tech list for comparison
  INDEX_TECHS=$(grep "^technologies+=" "$TMP_DATA" | sed 's/^technologies+=//' | sort -u)
  
  # Extract internal links
  INTERNAL_LINKS=$(grep -ioE '<a[^>]*href="(/[^"#]*|https?://'"$DOMAIN"'[^"#]*)"' "$TMP_HTML" 2>/dev/null | \
    sed -E 's/.*href="([^"]*)".*/\1/' | \
    grep -vE '\.(js|css|png|jpg|jpeg|svg|gif|webp|pdf|zip|tar|gz|ico|woff|woff2|ttf|eot)$' | \
    sed -E "s|^https?://${DOMAIN}||" | \
    grep '^/' | \
    sort -u | \
    head -n "$CRAWL_MAX")
  
  CRAWL_CT=0
  ALL_SCRIPTS=0
  ALL_EXT_DOMAINS=""
  
  echo "$INTERNAL_LINKS" | while read -r link; do
    [[ -z "$link" ]] && continue
    [[ $CRAWL_CT -ge $CRAWL_MAX ]] && break
    CRAWL_CT=$((CRAWL_CT + 1))
    
    CRAWL_FILE="/tmp/sp-crawl-$$-${CRAWL_CT}.html"
    sleep 1  # Rate limiting
    curl -sL --max-time "$TIMEOUT" -A "$USER_AGENT" "${URL}${link}" > "$CRAWL_FILE" 2>/dev/null || true
    
    if [[ -s "$CRAWL_FILE" ]]; then
      # Run tech detection in crawl mode
      > "$TMP_CRAWL_TECHS"  # clear
      run_all_tech_checks "crawl" "$CRAWL_FILE"
      
      # Find NEW techs
      if [[ -s "$TMP_CRAWL_TECHS" ]]; then
        NEW_TECHS=""
        while read -r tech; do
          if ! echo "$INDEX_TECHS" | grep -qx "$tech"; then
            NEW_TECHS="${NEW_TECHS}${tech},"
          fi
        done < "$TMP_CRAWL_TECHS"
        
        if [[ -n "$NEW_TECHS" ]]; then
          NEW_TECHS=$(echo "$NEW_TECHS" | sed 's/,$//')
          print_ok "${link} → ${NEW_TECHS}"
          echo "crawl_new_techs+={\"path\": \"${link}\", \"techs\": [\"$(echo "$NEW_TECHS" | sed 's/,/", "/g')\"]}" >> "$TMP_DATA"
        fi
      fi
      
      # Count scripts
      PG_SCRIPTS=$(grep -ioE '<script[[:space:]]' "$CRAWL_FILE" 2>/dev/null | wc -l | tr -d ' ')
      ALL_SCRIPTS=$((ALL_SCRIPTS + PG_SCRIPTS))
      
      rm -f "$CRAWL_FILE"
    fi
  done
  
  LINK_CT=$(echo "$INTERNAL_LINKS" | grep -c "." || echo "0")
  print_kv "Pages crawled" "${LINK_CT} / ${CRAWL_MAX} max"
  echo "crawl.pages_crawled=$LINK_CT" >> "$TMP_DATA"
fi

# --- SECTION: SUMMARY ---
# Always prints to terminal, even with --quiet
{
  END_TIME=$(date +%s)
  ELAPSED=$((END_TIME - START_TIME))
  
  # Determine level name for display
  case "$LEVEL" in
    quick|q) LEVEL_DISPLAY="quick" ;;
    standard|s) LEVEL_DISPLAY="standard" ;;
    deep|d) LEVEL_DISPLAY="deep" ;;
    *) LEVEL_DISPLAY="$LEVEL" ;;
  esac
  
  printf "\n%s━━━ Summary (%s scan) ━━━%s\n" "$BOLD" "$LEVEL_DISPLAY" "$NC"
  printf "\n━━━ Summary (%s scan) ━━━\n" "$LEVEL_DISPLAY" >> "$REPORT"
  
  # Domain & IP
  printf "  %sDomain:%s        %s\n" "$BOLD" "$NC" "$DOMAIN"
  printf "  Domain:        %s\n" "$DOMAIN" >> "$REPORT"
  
  if [[ -n "$IP" ]]; then
    printf "  %sIP:%s            %s\n" "$BOLD" "$NC" "$IP"
    printf "  IP:            %s\n" "$IP" >> "$REPORT"
  fi
  
  # Server
  if [[ -n "$SERVER" ]]; then
    printf "  %sServer:%s        %s\n" "$BOLD" "$NC" "$SERVER"
    printf "  Server:        %s\n" "$SERVER" >> "$REPORT"
  fi
  
  # TLS
  if [[ -n "$TLS_VER" ]]; then
    printf "  %sTLS:%s           %s\n" "$BOLD" "$NC" "$TLS_VER"
    printf "  TLS:           %s\n" "$TLS_VER" >> "$REPORT"
  fi
  
  # HTTP Versions
  HTTP_VER_LIST="1.1"
  [[ "${H2:-}" == "true" ]] && HTTP_VER_LIST="${HTTP_VER_LIST}, 2"
  [[ "${H3:-}" == "true" ]] && HTTP_VER_LIST="${HTTP_VER_LIST}, 3"
  printf "  %sHTTP:%s          %s\n" "$BOLD" "$NC" "$HTTP_VER_LIST"
  printf "  HTTP:          %s\n" "$HTTP_VER_LIST" >> "$REPORT"
  
  # Technologies
  TECH_LIST=$(grep "^technologies+=" "$TMP_DATA" 2>/dev/null | sed 's/^technologies+=//' | tr '\n' ',' | sed 's/,$//')
  if [[ -n "$TECH_LIST" ]]; then
    printf "  %sTech:%s          %s\n" "$BOLD" "$NC" "$TECH_LIST"
    printf "  Tech:          %s\n" "$TECH_LIST" >> "$REPORT"
  fi
  
  # TTFB
  if [[ -n "${TTFB_MS:-}" ]]; then
    printf "  %sTTFB:%s          %sms\n" "$BOLD" "$NC" "$TTFB_MS"
    printf "  TTFB:          %sms\n" "$TTFB_MS" >> "$REPORT"
  fi
  
  # Files
  printf "\n  %sReport:%s %s\n" "$BOLD" "$NC" "$REPORT"
  printf "\n  Report: %s\n" "$REPORT" >> "$REPORT"
  if [[ $JSON_OUTPUT -eq 1 ]]; then
    printf "  %sJSON:%s   %s\n" "$BOLD" "$NC" "$JSON_FILE"
    printf "  JSON:   %s\n" "$JSON_FILE" >> "$REPORT"
  fi
  printf "  %sTime:%s   %ss\n" "$BOLD" "$NC" "$ELAPSED"
  printf "  Time:   %ss\n" "$ELAPSED" >> "$REPORT"
}

echo "scan_level=$LEVEL_DISPLAY" >> "$TMP_DATA"
echo "scan_time_seconds=$ELAPSED" >> "$TMP_DATA"

# --- JSON GENERATION ---
if [[ $JSON_OUTPUT -eq 1 ]]; then
  python3 -c '
import sys, json

data = {
    "dns": {"a": [], "aaaa": [], "cname": [], "mx": [], "txt": [], "ns": []},
    "whois": {"nameservers": []},
    "http": {"headers": {}},
    "security_headers": {},
    "tls": {"san": []},
    "redirect_chain": [],
    "page": {},
    "scripts": [],
    "stylesheets": [],
    "technologies": [],
    "external_domains": [],
    "inline_markers": [],
    "hosting": {},
    "robots_txt": {},
    "cookies": [],
    "http_versions": {},
    "performance": {},
    "waf": [],
    "dns_security": {},
    "well_known": {},
    "cdn_analysis": {},
    "accessibility": {"landmarks": []},
    "subdomains": {"list": []},
    "versions": {},
    "api_discovery": {"endpoints": []},
    "crawl_new_techs": []
}

redirects_temp = {"url": [], "status": []}

try:
    with open(sys.argv[1], "r") as f:
        for line in f:
            line = line.strip()
            if not line: continue
            
            is_append = "+=" in line
            if is_append:
                key, val = line.split("+=", 1)
            else:
                if "=" not in line: continue
                key, val = line.split("=", 1)
                
            parts = key.split(".")
            
            if key.startswith("redirect_chain.url"):
                redirects_temp["url"].append(val)
                continue
            if key.startswith("redirect_chain.status"):
                redirects_temp["status"].append(val)
                continue
                
            curr = data
            for i, part in enumerate(parts[:-1]):
                if part not in curr:
                    curr[part] = {}
                curr = curr[part]
                
            last_key = parts[-1]
            if is_append:
                if last_key not in curr:
                    curr[last_key] = []
                if isinstance(curr[last_key], list):
                    # Try to parse JSON objects
                    if val.startswith("{"):
                        try:
                            curr[last_key].append(json.loads(val))
                        except:
                            curr[last_key].append(val)
                    else:
                        curr[last_key].append(val)
            else:
                if val.lower() == "true": val = True
                elif val.lower() == "false": val = False
                else:
                    try: val = int(val)
                    except ValueError:
                        try: val = float(val)
                        except ValueError: pass
                curr[last_key] = val

    for u, s in zip(redirects_temp["url"], redirects_temp["status"]):
        try: s = int(s)
        except: pass
        data["redirect_chain"].append({"url": u, "status": s})
    
    # Build crawl.new_technologies from flat array
    if data.get("crawl_new_techs"):
        nt = {}
        for entry in data["crawl_new_techs"]:
            if isinstance(entry, dict):
                nt[entry.get("path", "")] = entry.get("techs", [])
        data["crawl"] = data.get("crawl", {})
        data["crawl"]["new_technologies"] = nt
        del data["crawl_new_techs"]
    else:
        del data["crawl_new_techs"]
    
    # Remove empty sections
    to_remove = [k for k, v in data.items() if v in ([], {}, "", None)]
    for k in to_remove:
        del data[k]
        
    with open(sys.argv[2], "w") as f:
        json.dump(data, f, indent=2)
except Exception as e:
    print(f"Error generating JSON: {e}", file=sys.stderr)
' "$TMP_DATA" "$JSON_FILE"
fi

# Cleanup
rm -f "$TMP_DATA" "$TMP_HTML" "$TMP_HEADERS" "$TMP_COOKIES" "$TMP_CRAWL_TECHS"
rm -f /tmp/sp-crawl-$$-*.html /tmp/sp-scripts-$$ /tmp/sp-styles-$$
