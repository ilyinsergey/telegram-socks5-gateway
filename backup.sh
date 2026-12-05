#!/usr/bin/env bash
set -Eeuo pipefail
APP_DIR="/opt/telegram-socks5-gateway"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run with sudo." >&2
  exit 1
fi
if [[ ! -d "${APP_DIR}" ]]; then
  echo "Project directory not found: ${APP_DIR}" >&2
  exit 1
fi
echo "Backup routine is not yet approved. Use a separately encrypted backup procedure for VPN profiles and credentials." >&2
exit 2
