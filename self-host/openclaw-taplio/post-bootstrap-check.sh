#!/usr/bin/env bash
set -euo pipefail

APP_DIR="/opt/openclaw-taplio"
SERVICE_NAME="openclaw-taplio.service"
ENV_FILE="${APP_DIR}/.env"
STRICT_DNS_MATCH="${STRICT_DNS_MATCH:-true}"

ok() { echo "[OK] $1"; }
warn() { echo "[WARN] $1"; }
fail() { echo "[FAIL] $1"; exit 1; }

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || fail "Missing command: $1"
}

get_env_value() {
  local key="$1"
  awk -F= -v k="$key" '$1==k{print substr($0, index($0,$2))}' "${ENV_FILE}" | tail -n 1
}

main() {
  require_cmd systemctl
  require_cmd docker
  require_cmd getent
  require_cmd curl
  require_cmd openssl

  [[ -f "${ENV_FILE}" ]] || fail "Missing env file: ${ENV_FILE}"

  local domain
  domain="$(get_env_value OPENCLAW_DOMAIN)"
  [[ -n "${domain}" ]] || fail "OPENCLAW_DOMAIN is empty in ${ENV_FILE}"
  local expected_public_ip
  expected_public_ip="$(get_env_value VPS_PUBLIC_IP)"

  echo "Checking service and stack status..."
  if systemctl is-active --quiet "${SERVICE_NAME}"; then
    ok "systemd service is active"
  else
    warn "systemd service is not active"
    systemctl status "${SERVICE_NAME}" --no-pager || true
  fi

  if docker compose -f "${APP_DIR}/docker-compose.yml" -f "${APP_DIR}/docker-compose.proxy.yml" ps >/dev/null 2>&1; then
    ok "docker compose command succeeded"
  else
    warn "docker compose ps failed"
  fi

  echo
  echo "Checking DNS for ${domain}..."
  local ips
  ips="$(getent ahostsv4 "${domain}" | awk '{print $1}' | sort -u || true)"
  if [[ -n "${ips}" ]]; then
    ok "Domain resolves: ${ips//$'\n'/, }"
  else
    warn "No A record resolution found for ${domain}"
  fi

  echo
  echo "Checking DNS matches VPS public IP..."
  if [[ -z "${expected_public_ip}" ]]; then
    warn "VPS_PUBLIC_IP not set in ${ENV_FILE}; skipping strict DNS/IP comparison"
  else
    local dns_match="false"
    while IFS= read -r ip; do
      if [[ "${ip}" == "${expected_public_ip}" ]]; then
        dns_match="true"
        break
      fi
    done <<< "${ips}"

    if [[ "${dns_match}" == "true" ]]; then
      ok "DNS includes VPS_PUBLIC_IP (${expected_public_ip})"
    else
      if [[ "${STRICT_DNS_MATCH}" == "true" ]]; then
        fail "DNS for ${domain} does not include VPS_PUBLIC_IP=${expected_public_ip}"
      else
        warn "DNS mismatch (expected ${expected_public_ip}); continuing because STRICT_DNS_MATCH=${STRICT_DNS_MATCH}"
      fi
    fi
  fi

  echo
  echo "Checking HTTPS endpoint..."
  local http_code
  http_code="$(curl -sS -o /dev/null -w "%{http_code}" --max-time 15 "https://${domain}" || true)"
  if [[ "${http_code}" =~ ^2|3|4 ]]; then
    ok "HTTPS reachable (status ${http_code})"
  else
    warn "HTTPS request did not return expected status (got: ${http_code:-none})"
  fi

  echo
  echo "Checking TLS certificate details..."
  local cert_info
  cert_info="$(echo | openssl s_client -connect "${domain}:443" -servername "${domain}" 2>/dev/null | openssl x509 -noout -issuer -subject -dates 2>/dev/null || true)"
  if [[ -n "${cert_info}" ]]; then
    ok "TLS certificate present"
    echo "${cert_info}"
  else
    warn "TLS certificate not available yet (ACME may still be provisioning)"
  fi

  echo
  echo "Post-bootstrap check complete."
}

main "$@"
