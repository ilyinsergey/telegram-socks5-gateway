#!/usr/bin/env bash
set -Eeuo pipefail

readonly APP_DIR="/opt/telegram-socks5-gateway"
log() { printf '[INFO] %s\n' "$*"; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || die "Run with sudo: sudo bash deploy.sh"
cd "$APP_DIR"
[[ -s /etc/amnezia/amneziawg/awg0.conf ]] || die "Prepared AWG config is missing."
[[ -s "$APP_DIR/config/proxy.env" ]] || die "Run configure-proxy.sh first."
[[ -s "$APP_DIR/.env" ]] || die "Compose .env is missing; run configure-proxy.sh first."
[[ -c /dev/net/tun ]] || log "Note: /dev/net/tun is absent; kernel AWG mode may still work, but userspace fallback is unavailable."

docker compose config --quiet
log "Building the isolated AmneziaWG network-namespace image."
docker compose build --pull awg
log "Starting the AWG namespace and authenticated SOCKS5 service."
docker compose up -d --wait --wait-timeout 240
log "Compose reports all services healthy."
log "The SOCKS5 listener is bound only to the configured eth0 IPv4 address."
log "The Ubuntu host default route and host firewall were not changed."
