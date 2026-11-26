#!/usr/bin/env bash
#
# gotify.sh - Send notifications to a Gotify server using per-app tokens.
#
# Token resolution order:
#   1. --token <token> / GOTIFY_TOKEN env var
#   2. ~/.config/gotify/tokens/<appname> (default appname: "default", or specified via --app <name> / GOTIFY_APP env var)
#
# URL resolution order:
#   1. --url <url> / GOTIFY_URL env var
#   2. ~/.config/gotify/url
#   3. ~/.config/gotify/server
#   4. ~/.config/gotify/config.json ("url" or "server" key)
#   5. ~/.config/gotify/config.yaml / ~/.config/gotify/config.yml ("url" or "server" key)
#

set -euo pipefail

usage() {
    cat <<'EOF'
Usage:
  gotify.sh [options] "<message>"
  gotify.sh [options] -m "<message>"
  echo "<message>" | gotify.sh [options]

Options:
  -m, --message <text>     Notification message content (required, or passed via stdin / argument).
  -t, --title <title>      Notification title (default: Gotify Notification).
  -p, --priority <0-10>    Priority level from 0 to 10 (default: 5).
                           0-3: min/low (quiet)
                           4-7: normal (default sound/vibrate)
                           8-10: high/urgent (persistent, high alert)
  -a, --app <name>         App name to load token from ~/.config/gotify/tokens/<name> (default: "default", or GOTIFY_APP).
      --token <token>      Explicit Gotify app token (overrides token file and GOTIFY_TOKEN).
  -u, --url <url>          Gotify server URL (overrides config file and GOTIFY_URL).
      --click-url <url>    URL to open when clicking notification (extras.client::notification.click.url).
      --markdown           Enable markdown rendering in client (extras.client::display.contentType = text/markdown).
  -h, --help               Show this help message.

Environment Variables:
  GOTIFY_URL               Server URL (e.g. https://gotify.example.com).
  GOTIFY_TOKEN             Gotify application token.
  GOTIFY_APP               Default app name for token lookup if --app is not provided.
  GOTIFY_CONFIG_DIR        Custom config directory (default: ~/.config/gotify).

Examples:
  # Notify using token from ~/.config/gotify/tokens/antigravity
  gotify.sh -a antigravity -t "Task Completed" -m "Build and tests finished successfully."

  # High priority alert with click URL and markdown
  gotify.sh -a alerts -p 8 --markdown -t "Needs Approval" \
    --click-url "https://example.com/pr/42" \
    -m "**PR #42** requires your confirmation to proceed."
EOF
}

CONFIG_DIR="${GOTIFY_CONFIG_DIR:-${HOME}/.config/gotify}"
APP_NAME="${GOTIFY_APP:-default}"
GOTIFY_SERVER_URL="${GOTIFY_URL:-}"
TOKEN="${GOTIFY_TOKEN:-}"
TITLE=""
MESSAGE=""
PRIORITY=5
CLICK_URL=""
IS_MARKDOWN=0

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        -m|--message)
            MESSAGE="$2"
            shift 2
            ;;
        -t|--title)
            TITLE="$2"
            shift 2
            ;;
        -p|--priority)
            PRIORITY="$2"
            shift 2
            ;;
        -a|--app)
            APP_NAME="$2"
            shift 2
            ;;
        --token)
            TOKEN="$2"
            shift 2
            ;;
        -u|--url)
            GOTIFY_SERVER_URL="$2"
            shift 2
            ;;
        --click-url)
            CLICK_URL="$2"
            shift 2
            ;;
        --markdown)
            IS_MARKDOWN=1
            shift
            ;;
        -*)
            echo "Error: Unknown option '$1'" >&2
            usage >&2
            exit 1
            ;;
        *)
            if [[ -z "$MESSAGE" ]]; then
                MESSAGE="$1"
            else
                echo "Error: Unexpected argument '$1'" >&2
                exit 1
            fi
            shift
            ;;
    esac
done

# If message is still empty, read from stdin if available
if [[ -z "$MESSAGE" ]]; then
    if [[ ! -t 0 ]]; then
        MESSAGE="$(cat)"
    fi
fi

if [[ -z "$MESSAGE" ]]; then
    echo "Error: Message is required." >&2
    exit 1
fi

# Resolve Gotify Server URL if not provided
if [[ -z "$GOTIFY_SERVER_URL" ]]; then
    if [[ -f "${CONFIG_DIR}/url" ]]; then
        GOTIFY_SERVER_URL="$(head -n 1 "${CONFIG_DIR}/url" | tr -d '\r\n')"
    elif [[ -f "${CONFIG_DIR}/server" ]]; then
        GOTIFY_SERVER_URL="$(head -n 1 "${CONFIG_DIR}/server" | tr -d '\r\n')"
    elif [[ -f "${CONFIG_DIR}/config.json" ]] && command -v jq >/dev/null 2>&1; then
        GOTIFY_SERVER_URL="$(jq -r '.url // .server // empty' "${CONFIG_DIR}/config.json" 2>/dev/null || true)"
    elif [[ -f "${CONFIG_DIR}/config.yaml" || -f "${CONFIG_DIR}/config.yml" ]]; then
        CFG_YAML="${CONFIG_DIR}/config.yaml"
        [[ -f "$CFG_YAML" ]] || CFG_YAML="${CONFIG_DIR}/config.yml"
        GOTIFY_SERVER_URL="$(grep -E '^(url|server):' "$CFG_YAML" | head -n 1 | awk '{print $2}' | tr -d '"'\''\r\n' || true)"
    fi
fi

# Trim trailing slash from server URL
GOTIFY_SERVER_URL="${GOTIFY_SERVER_URL%/}"

if [[ -z "$GOTIFY_SERVER_URL" ]]; then
    echo "Error: Gotify server URL is not configured." >&2
    echo "Provide via --url, GOTIFY_URL env, or write to ${CONFIG_DIR}/url" >&2
    exit 1
fi

# Resolve Token if not provided
if [[ -z "$TOKEN" ]]; then
    TOKEN_FILE="${CONFIG_DIR}/tokens/${APP_NAME}"
    if [[ -f "$TOKEN_FILE" ]]; then
        TOKEN="$(head -n 1 "$TOKEN_FILE" | tr -d '\r\n[:space:]')"
    fi
fi

if [[ -z "$TOKEN" ]]; then
    echo "Error: Gotify token not found for app '${APP_NAME}'." >&2
    echo "Provide via --token, GOTIFY_TOKEN env, or store in ${CONFIG_DIR}/tokens/${APP_NAME}" >&2
    exit 1
fi

# Build JSON payload using jq or python
PAYLOAD=""
if command -v jq >/dev/null 2>&1; then
    PAYLOAD=$(jq -n \
        --arg msg "$MESSAGE" \
        --arg title "$TITLE" \
        --argjson priority "$PRIORITY" \
        --arg click "$CLICK_URL" \
        --argjson markdown "$IS_MARKDOWN" \
        '{
            message: $msg,
            priority: $priority
        }
        + (if $title != "" then {title: $title} else {} end)
        + (
            if $markdown == 1 or $click != "" then
                {
                    extras: (
                        {}
                        + (if $markdown == 1 then {"client::display": {"contentType": "text/markdown"}} else {} end)
                        + (if $click != "" then {"client::notification": {"click": {"url": $click}}} else {} end)
                    )
                }
            else {} end
        )')
elif command -v python3 >/dev/null 2>&1; then
    PAYLOAD=$(python3 -c "
import sys, json

data = {
    'message': sys.argv[1],
    'priority': int(sys.argv[3])
}
if sys.argv[2]:
    data['title'] = sys.argv[2]

extras = {}
if sys.argv[5] == '1':
    extras['client::display'] = {'contentType': 'text/markdown'}
if sys.argv[4]:
    extras['client::notification'] = {'click': {'url': sys.argv[4]}}
if extras:
    data['extras'] = extras

print(json.dumps(data))
" "$MESSAGE" "$TITLE" "$PRIORITY" "$CLICK_URL" "$IS_MARKDOWN")
else
    echo "Error: Either jq or python3 is required to construct the JSON payload." >&2
    exit 1
fi

# Send HTTP request
RESPONSE=$(curl -s -S -w "\n%{http_code}" -X POST "${GOTIFY_SERVER_URL}/message" \
    -H "X-Gotify-Key: ${TOKEN}" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD" 2>&1)

HTTP_CODE=$(echo "$RESPONSE" | tail -n 1)
BODY=$(echo "$RESPONSE" | sed '$d')

if [[ "$HTTP_CODE" -ge 200 && "$HTTP_CODE" -lt 300 ]]; then
    echo "$BODY"
    exit 0
else
    echo "Error: Gotify request failed with HTTP status ${HTTP_CODE}." >&2
    if [[ -n "$BODY" ]]; then
        echo "$BODY" >&2
    fi
    exit 1
fi
