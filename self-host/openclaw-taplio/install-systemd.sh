#!/usr/bin/env bash
set -euo pipefail

APP_DIR="/opt/openclaw-taplio"
SERVICE_NAME="openclaw-taplio.service"
SYSTEMD_PATH="/etc/systemd/system/${SERVICE_NAME}"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run as root (sudo)."
  exit 1
fi

if [[ ! -d "${APP_DIR}" ]]; then
  echo "Expected app directory not found: ${APP_DIR}"
  echo "Copy self-host/openclaw-taplio to ${APP_DIR} first."
  exit 1
fi

install -m 0644 "${APP_DIR}/${SERVICE_NAME}" "${SYSTEMD_PATH}"
systemctl daemon-reload
systemctl enable "${SERVICE_NAME}"
systemctl start "${SERVICE_NAME}"

echo "Installed and started ${SERVICE_NAME}"
systemctl status "${SERVICE_NAME}" --no-pager
