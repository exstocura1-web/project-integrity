#!/usr/bin/env bash
set -euo pipefail

JSON_FILE="${1:-/opt/openclaw-taplio/openclaw-agent.json}"
ENV_FILE="${2:-/opt/openclaw-taplio/.env}"
ALLOW_PLACEHOLDERS="${ALLOW_PLACEHOLDERS:-0}"

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Missing required command: $1 (install with: apt install -y jq)" >&2
    exit 1
  }
}

need_cmd jq

if [[ ! -f "$JSON_FILE" ]]; then
  echo "Config not found: $JSON_FILE" >&2
  exit 1
fi

req=(
  '.agent.image'
  '.agent.port'
  '.agent.provider'
  '.agent.model'
  '.agent.dryRun'
  '.agent.maxSteps'
  '.agent.timezone'
  '.agent.dailyPostLimit'
  '.telegram.botToken'
  '.telegram.allowedChatIds[0]'
  '.browser.port'
  '.browser.token'
  '.browser.wsEndpoint'
)

for k in "${req[@]}"; do
  v="$(jq -er "$k" "$JSON_FILE" 2>/dev/null || true)"
  if [[ -z "${v:-}" || "$v" == "null" ]]; then
    echo "Missing required key: $k" >&2
    exit 1
  fi
done

openai_k="$(jq -r '.credentials.openaiApiKey // ""' "$JSON_FILE")"
anth_k="$(jq -r '.credentials.anthropicApiKey // ""' "$JSON_FILE")"
goog_k="$(jq -r '.credentials.googleApiKey // ""' "$JSON_FILE")"
if [[ -z "${openai_k}" && -z "${anth_k}" && -z "${goog_k}" ]]; then
  echo "Set at least one of: .credentials.openaiApiKey, .credentials.anthropicApiKey, .credentials.googleApiKey" >&2
  exit 1
fi

if [[ "${ALLOW_PLACEHOLDERS}" != "1" ]]; then
  bad_patterns=('REPLACE_WITH' 'YOUR_' 'CHANGE_THIS' 'example.com')
  for p in "${bad_patterns[@]}"; do
    if jq -er --arg pat "$p" '.. | strings | select(test($pat))' "$JSON_FILE" >/dev/null 2>&1; then
      echo "Config still contains placeholder pattern: ${p}" >&2
      echo "Fix openclaw-agent.json, or rerun with: ALLOW_PLACEHOLDERS=1 $0" >&2
      exit 1
    fi
  done
fi

OPENCLAW_IMAGE="$(jq -r '.agent.image' "$JSON_FILE")"
OPENCLAW_PORT="$(jq -r '.agent.port' "$JSON_FILE")"
OPENCLAW_PROVIDER="$(jq -r '.agent.provider' "$JSON_FILE")"
OPENCLAW_MODEL="$(jq -r '.agent.model' "$JSON_FILE")"
DRY_RUN="$(jq -r '.agent.dryRun' "$JSON_FILE")"
AGENT_MAX_STEPS="$(jq -r '.agent.maxSteps' "$JSON_FILE")"
AGENT_TIMEZONE="$(jq -r '.agent.timezone' "$JSON_FILE")"
DAILY_POST_LIMIT="$(jq -r '.agent.dailyPostLimit' "$JSON_FILE")"

TELEGRAM_BOT_TOKEN="$(jq -r '.telegram.botToken' "$JSON_FILE")"
TELEGRAM_ALLOWED_CHAT_IDS="$(jq -r '.telegram.allowedChatIds | join(",")' "$JSON_FILE")"

BROWSERLESS_PORT="$(jq -r '.browser.port' "$JSON_FILE")"
BROWSERLESS_TOKEN="$(jq -r '.browser.token' "$JSON_FILE")"
BROWSER_WS_ENDPOINT="$(jq -r '.browser.wsEndpoint' "$JSON_FILE")"

OPENAI_API_KEY="$(jq -r '.credentials.openaiApiKey // ""' "$JSON_FILE")"
ANTHROPIC_API_KEY="$(jq -r '.credentials.anthropicApiKey // ""' "$JSON_FILE")"
GOOGLE_API_KEY="$(jq -r '.credentials.googleApiKey // ""' "$JSON_FILE")"

TAPLIO_EMAIL="$(jq -r '.credentials.taplioEmail // ""' "$JSON_FILE")"
TAPLIO_PASSWORD="$(jq -r '.credentials.taplioPassword // ""' "$JSON_FILE")"
LINKEDIN_EMAIL="$(jq -r '.credentials.linkedinEmail // ""' "$JSON_FILE")"
LINKEDIN_PASSWORD="$(jq -r '.credentials.linkedinPassword // ""' "$JSON_FILE")"

tmp="$(mktemp)"
trap 'rm -f "${tmp}"' EXIT

{
  echo "OPENCLAW_IMAGE=${OPENCLAW_IMAGE}"
  echo "OPENCLAW_PORT=${OPENCLAW_PORT}"
  echo ""
  echo "OPENCLAW_PROVIDER=${OPENCLAW_PROVIDER}"
  echo "OPENCLAW_MODEL=${OPENCLAW_MODEL}"
  echo "OPENAI_API_KEY=${OPENAI_API_KEY}"
  echo "ANTHROPIC_API_KEY=${ANTHROPIC_API_KEY}"
  echo "GOOGLE_API_KEY=${GOOGLE_API_KEY}"
  echo ""
  echo "TELEGRAM_BOT_TOKEN=${TELEGRAM_BOT_TOKEN}"
  echo "TELEGRAM_ALLOWED_CHAT_IDS=${TELEGRAM_ALLOWED_CHAT_IDS}"
  echo ""
  echo "BROWSERLESS_PORT=${BROWSERLESS_PORT}"
  echo "BROWSERLESS_TOKEN=${BROWSERLESS_TOKEN}"
  echo "BROWSER_WS_ENDPOINT=${BROWSER_WS_ENDPOINT}"
  echo ""
  echo "TAPLIO_EMAIL=${TAPLIO_EMAIL}"
  echo "TAPLIO_PASSWORD=${TAPLIO_PASSWORD}"
  echo "LINKEDIN_EMAIL=${LINKEDIN_EMAIL}"
  echo "LINKEDIN_PASSWORD=${LINKEDIN_PASSWORD}"
  echo ""
  echo "AGENT_MAX_STEPS=${AGENT_MAX_STEPS}"
  echo "AGENT_TIMEZONE=${AGENT_TIMEZONE}"
  echo "DAILY_POST_LIMIT=${DAILY_POST_LIMIT}"
  echo "DRY_RUN=${DRY_RUN}"
} >"${tmp}"

ops_enabled="$(jq -r '.opsAgent.enabled // false' "$JSON_FILE")"
if [[ "${ops_enabled}" == "true" ]]; then
  for k in '.opsAgent.port' '.opsAgent.model' '.opsAgent.dryRun' '.opsAgent.maxSteps' '.opsAgent.dailyPostLimit' '.opsAgent.telegram.botToken' '.opsAgent.telegram.allowedChatIds[0]'; do
    v="$(jq -er "$k" "$JSON_FILE" 2>/dev/null || true)"
    if [[ -z "${v:-}" || "$v" == "null" ]]; then
      echo "opsAgent.enabled is true but missing required key: $k" >&2
      exit 1
    fi
  done
  OPENCLAW_OPS_PORT="$(jq -r '.opsAgent.port' "$JSON_FILE")"
  OPENCLAW_OPS_DOMAIN="$(jq -r '.opsAgent.publicDomain // ""' "$JSON_FILE")"
  OPENCLAW_MODEL_OPS="$(jq -r '.opsAgent.model' "$JSON_FILE")"
  DRY_RUN_OPS="$(jq -r '.opsAgent.dryRun' "$JSON_FILE")"
  AGENT_MAX_STEPS_OPS="$(jq -r '.opsAgent.maxSteps' "$JSON_FILE")"
  DAILY_POST_LIMIT_OPS="$(jq -r '.opsAgent.dailyPostLimit' "$JSON_FILE")"
  TELEGRAM_OPS_BOT_TOKEN="$(jq -r '.opsAgent.telegram.botToken' "$JSON_FILE")"
  TELEGRAM_OPS_ALLOWED_CHAT_IDS="$(jq -r '.opsAgent.telegram.allowedChatIds | join(",")' "$JSON_FILE")"
  {
    echo ""
    echo "# opsAgent (compose profile: ops)"
    echo "OPENCLAW_OPS_PORT=${OPENCLAW_OPS_PORT}"
    echo "OPENCLAW_OPS_DOMAIN=${OPENCLAW_OPS_DOMAIN}"
    echo "OPENCLAW_MODEL_OPS=${OPENCLAW_MODEL_OPS}"
    echo "DRY_RUN_OPS=${DRY_RUN_OPS}"
    echo "AGENT_MAX_STEPS_OPS=${AGENT_MAX_STEPS_OPS}"
    echo "DAILY_POST_LIMIT_OPS=${DAILY_POST_LIMIT_OPS}"
    echo "TELEGRAM_OPS_BOT_TOKEN=${TELEGRAM_OPS_BOT_TOKEN}"
    echo "TELEGRAM_OPS_ALLOWED_CHAT_IDS=${TELEGRAM_OPS_ALLOWED_CHAT_IDS}"
  } >>"${tmp}"
fi

install -m 600 "${tmp}" "${ENV_FILE}"
echo "Wrote ${ENV_FILE}"
