#!/usr/bin/env bash
# site-profile.sh - Site Profiler

# Set default values
JSON_OUTPUT=0
OUTPUT_DIR="/tmp"
QUIET=0
SECTIONS="all"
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
    --help|-h)
      echo "Usage: bash site-profile.sh <url> [options]"
      echo "Options:"
      echo "  --json              Also produce JSON output file"
      echo "  --output <dir>      Save reports to this directory (default: /tmp/)"
      echo "  --quiet             Print summary section only to terminal"
      echo "  --sections <list>   Comma-separated list of sections to run"
      echo "  --timeout <sec>     Per-request timeout for curl and dig (default: 15)"
      echo "  --user-agent <str>  Custom User-Agent string"
      exit 0
      ;;
    --version)
      echo "Site Profiler v1.2"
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

# Dependency resolution
if [[ "$SECTIONS" != "all" ]]; then
  # Parse SECTIONS into a newline-separated list
  SEC_LIST=$(echo "$SECTIONS" | tr ',' '\n')
  
  # Resolve dependencies
  # tech -> headers, page, dns
  if echo "$SEC_LIST" | grep -q "^tech$"; then
    SEC_LIST=$(echo -e "${SEC_LIST}\nheaders\npage\ndns")
  fi
  # security -> headers
  if echo "$SEC_LIST" | grep -q "^security$"; then
    SEC_LIST=$(echo -e "${SEC_LIST}\nheaders")
  fi
  # hosting -> dns
  if echo "$SEC_LIST" | grep -q "^hosting$"; then
    SEC_LIST=$(echo -e "${SEC_LIST}\ndns")
  fi
  # assets -> page
  if echo "$SEC_LIST" | grep -q "^assets$"; then
    SEC_LIST=$(echo -e "${SEC_LIST}\npage")
  fi
  # externals -> page
  if echo "$SEC_LIST" | grep -q "^externals$"; then
    SEC_LIST=$(echo -e "${SEC_LIST}\npage")
  fi
  
  # Deduplicate
  SECTIONS_RUN=$(echo "$SEC_LIST" | sort -u)
else
  SECTIONS_RUN="dns headers page security tls redirects whois robots assets tech externals hosting whatweb nmap"
fi

# Global state
IP=""

should_run() {
  local sec="$1"
  if [[ "$SECTIONS" == "all" ]]; then
    return 0
  fi
  if echo "$SECTIONS_RUN" | grep -q "^${sec}$"; then
    return 0
  fi
  return 1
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
  curl -sL --max-time "$TIMEOUT" -A "$USER_AGENT" "$URL" > "$TMP_HTML" || true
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
  
  check_tech() {
    local name="$1"
    local pattern="$2"
    local source="$3" # html, headers, mx
    local found=0
    
    if [[ "$source" == "html" || "$source" == "both" ]]; then
      grep -qiE "$pattern" "$TMP_HTML" && found=1
    fi
    if [[ "$source" == "headers" || "$source" == "both" ]]; then
      grep -qiE "$pattern" "$TMP_HEADERS" && found=1
    fi
    if [[ "$source" == "mx" ]]; then
      echo "$MX_REC" | grep -qiE "$pattern" && found=1
    fi
    
    if [[ $found -eq 1 ]]; then
      print_ok "$name"
      echo "technologies+=$name" >> "$TMP_DATA"
    fi
  }
  
  # Frontend Frameworks
  check_tech "React" "react(\.production)?\.min\.js|_reactRoot|data-reactroot" "html"
  check_tech "Next.js" "_next/static|__NEXT_DATA__" "html"
  check_tech "Vue.js" "data-v-|vue\.min\.js|__VUE__" "html"
  check_tech "Nuxt" "_nuxt/|__NUXT__" "html"
  check_tech "Angular" "ng-version|ng-app" "html"
  check_tech "Svelte" "svelte/|__svelte|\.svelte-" "html"
  check_tech "Astro" "astro-island" "html"
  check_tech "jQuery" "jquery.*\.js" "html"
  check_tech "htmx" "htmx\.org|htmx\.min\.js" "html"
  check_tech "Alpine.js" "alpinejs|x-data=" "html"
  
  # CSS
  check_tech "Tailwind CSS" "tailwindcss|tailwind\.css" "html"
  check_tech "Bootstrap" "bootstrap\.min\.css|bootstrap\.css" "html"
  
  # CMS / Site Builders
  check_tech "WordPress" "wp-content/|wp-includes/" "html"
  check_tech "Shopify" "cdn\.shopify\.com|Shopify\.theme" "both"
  check_tech "Wix" "wix\.com|X-Wix-" "both"
  check_tech "Squarespace" "squarespace\.com" "both"
  check_tech "Webflow" "webflow\.[a-z0-9]+\.css|data-wf-site" "html"
  check_tech "Ghost" "ghost\.org|content/themes/" "html"
  check_tech "Hugo" "gohugo\.io|hugo-version|hugo_gen" "html"
  
  # Analytics
  check_tech "Google Analytics" "google-analytics\.com/analytics\.js|gtag/js" "html"
  check_tech "Google Tag Manager" "googletagmanager\.com/gtm\.js" "html"
  check_tech "Facebook Pixel" "connect\.facebook\.net/.*/fbevents\.js" "html"
  check_tech "Plausible" "plausible\.io/js" "html"
  
  # CDN / Hosting
  check_tech "Cloudflare" "cf-ray|cloudflare" "headers"
  check_tech "Vercel" "x-vercel-" "headers"
  check_tech "Netlify" "x-nf-request-id" "headers"
  check_tech "AWS CloudFront" "cloudfront\.net" "both"
  check_tech "AWS S3" "s3\.amazonaws\.com|x-amz-" "both"
  check_tech "GitHub Pages" "x-github-request-id|github\.io" "both"
  
  # Build Tools
  check_tech "Vite" "/@vite/|vite/modulepreload|vite-plugin" "html"
  check_tech "Webpack" "webpack-" "html"
  check_tech "Parcel" "parcelRequire|parcel-bundler" "html"
  
  # Services
  check_tech "Google Fonts" "fonts\.googleapis\.com" "html"
  check_tech "Font Awesome" "fontawesome" "html"
  check_tech "reCAPTCHA" "google\.com/recaptcha" "html"
  check_tech "Stripe" "js\.stripe\.com" "html"
  check_tech "Intercom" "widget\.intercom\.io" "html"
  check_tech "Sentry" "browser\.sentry-cdn\.com" "html"
  check_tech "Datadog" "browser-logs-us\.datadoghq\.com" "html"
  
  # Email
  check_tech "Google Workspace Email" "aspmx\.l\.google\.com" "mx"
  check_tech "Microsoft 365 Email" "mail\.protection\.outlook\.com" "mx"
  check_tech "ProtonMail" "protonmail\.ch" "mx"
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
    "robots_txt": {}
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
                    curr[last_key].append(val)
            else:
                if val.lower() == "true": val = True
                elif val.lower() == "false": val = False
                elif val.isdigit(): val = int(val)
                curr[last_key] = val

    for u, s in zip(redirects_temp["url"], redirects_temp["status"]):
        data["redirect_chain"].append({"url": u, "status": int(s)})
        
    with open(sys.argv[2], "w") as f:
        json.dump(data, f, indent=2)
except Exception as e:
    print(f"Error generating JSON: {e}", file=sys.stderr)
' "$TMP_DATA" "$JSON_FILE"
fi

# Cleanup
rm -f "$TMP_DATA" "$TMP_HTML" "$TMP_HEADERS"

if [[ $QUIET -eq 0 ]]; then
  echo -e "\n${BOLD}Report saved to:${NC} $REPORT"
  if [[ $JSON_OUTPUT -eq 1 ]]; then
    echo -e "${BOLD}JSON saved to:${NC} $JSON_FILE"
  fi
fi
