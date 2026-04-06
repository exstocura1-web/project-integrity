#!/usr/bin/env bash
set -euo pipefail

# Hostinger VPS bootstrap for OpenClaw Taplio stack.
# Steps:
# 1) install Docker + Compose + UFW
# 2) apply firewall rules (22/80/443)
# 3) deploy stack files
# 4) enable systemd service
# 5) run health checks

APP_DIR="/opt/openclaw-taplio"
SRC_DIR="${PWD}"
SERVICE_NAME="openclaw-taplio.service"

step() {
  echo
  echo "==> $1"
}

fail() {
  echo "ERROR: $1" >&2
  exit 1
}

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    fail "Run as root (sudo)."
  fi
}

require_file() {
  local file="$1"
  [[ -f "${file}" ]] || fail "Missing required file: ${file}"
}

install_docker_compose_ufw() {
  step "1/5 Install Docker, Compose plugin, and UFW"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y
  apt-get install -y ca-certificates curl gnupg lsb-release ufw rsync

  install -m 0755 -d /etc/apt/keyrings
  if [[ ! -f /etc/apt/keyrings/docker.gpg ]]; then
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg
  fi

  if [[ ! -f /etc/apt/sources.list.d/docker.list ]]; then
    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
      $(. /etc/os-release && echo "${VERSION_CODENAME}") stable" \
      > /etc/apt/sources.list.d/docker.list
  fi

  apt-get update -y
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  systemctl enable docker
  systemctl start docker
}

configure_firewall() {
  step "2/5 Configure UFW rules for 22, 80, 443"
  ufw --force reset
  ufw default deny incoming
  ufw default allow outgoing
  ufw allow 22/tcp
  ufw allow 80/tcp
  ufw allow 443/tcp
  ufw allow 443/udp
  ufw --force enable
  ufw status verbose
}

deploy_stack_files() {
  step "3/5 Deploy stack to ${APP_DIR}"
  require_file "${SRC_DIR}/docker-compose.yml"
  require_file "${SRC_DIR}/docker-compose.proxy.yml"
  require_file "${SRC_DIR}/Caddyfile"
  require_file "${SRC_DIR}/openclaw-taplio.service"
  require_file "${SRC_DIR}/install-systemd.sh"
  require_file "${SRC_DIR}/update-stack.sh"
  require_file "${SRC_DIR}/.env.example"

  install -d -m 0755 "${APP_DIR}"
  rsync -av --delete \
    --exclude ".git" \
    --exclude ".env" \
    "${SRC_DIR}/" "${APP_DIR}/"

  if [[ ! -f "${APP_DIR}/.env" ]]; then
    cp "${APP_DIR}/.env.example" "${APP_DIR}/.env"
    echo "Created ${APP_DIR}/.env from template. Fill in secrets before first start."
  fi

  chmod +x "${APP_DIR}/install-systemd.sh" "${APP_DIR}/update-stack.sh"
}

enable_systemd_service() {
  step "4/5 Install and enable systemd service"
  install -m 0644 "${APP_DIR}/${SERVICE_NAME}" "/etc/systemd/system/${SERVICE_NAME}"
  systemctl daemon-reload
  systemctl enable "${SERVICE_NAME}"
  # Start even if .env still has placeholder values; operator will see logs immediately.
  systemctl restart "${SERVICE_NAME}" || true
}

health_checks() {
  step "5/5 Run health checks"
  systemctl status "${SERVICE_NAME}" --no-pager || true

  cd "${APP_DIR}"
  docker compose -f docker-compose.yml -f docker-compose.proxy.yml ps || true

  if grep -q "replace-with-long-random-secret" "${APP_DIR}/.env"; then
    echo "WARNING: .env still has placeholder BROWSERLESS_TOKEN"
  fi
  if grep -q "^TELEGRAM_BOT_TOKEN=$" "${APP_DIR}/.env"; then
    echo "WARNING: TELEGRAM_BOT_TOKEN is empty"
  fi
  if grep -q "^OPENAI_API_KEY=$" "${APP_DIR}/.env"; then
    echo "WARNING: OPENAI_API_KEY is empty (or use another provider key)"
  fi

  echo
  echo "Bootstrap complete."
  echo "Next:"
  echo "  1) Edit ${APP_DIR}/.env with real secrets and domain values"
  echo "  2) Run: systemctl restart ${SERVICE_NAME}"
  echo "  3) Tail logs: journalctl -u ${SERVICE_NAME} -f"
}

main() {
  require_root
  install_docker_compose_ufw
  configure_firewall
  deploy_stack_files
  enable_systemd_service
  health_checks
}

main "$@"
