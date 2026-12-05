#!/usr/bin/env bash
set -Eeuo pipefail
APP_DIR="/opt/telegram-socks5-gateway"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run with sudo: sudo bash update.sh" >&2
  exit 1
fi
if [[ ! -d "${APP_DIR}/.git" ]]; then
  echo "Git checkout not found at ${APP_DIR}" >&2
  exit 1
fi
echo "Update is not enabled until a tested release and rollback procedure are published." >&2
exit 2
