#!/usr/bin/env bash
set -Eeuo pipefail

readonly APP_DIR="/opt/telegram-socks5-gateway"
log() { printf '[INFO] %s\n' "$*"; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || die "Run with sudo: sudo bash deploy.sh"
cd "$APP_DIR"
[[ -s /etc/amnezia/amneziawg/awg0.conf ]] || die "Prepared AWG config is missing."
log "Preparing or validating local SOCKS5 credentials and Compose settings."
bash "$APP_DIR/configure-proxy.sh"
[[ -s /etc/telegram-socks5-gateway/secrets/proxy.env ]] || die "SOCKS5 credentials were not created."
[[ -s "$APP_DIR/.env" ]] || die "Compose .env was not created."

SOCKS5_PORT="$(awk -F= '$1 == "SOCKS5_PORT" {print $2}' "$APP_DIR/.env" | tail -n 1)"
[[ "$SOCKS5_PORT" =~ ^[0-9]{1,5}$ ]] || die "SOCKS5_PORT in .env is invalid."
(( SOCKS5_PORT >= 1 && SOCKS5_PORT <= 65535 )) || die "SOCKS5_PORT is out of range."
OWN_GATEWAY_RUNNING=0
while IFS= read -r name; do
  if [[ "$name" == "telegram-socks5-awg-netns" ]]; then
    OWN_GATEWAY_RUNNING=1
  else
    die "Host port $SOCKS5_PORT is already published by container $name; no existing container was stopped."
  fi
done < <(docker ps --filter "publish=$SOCKS5_PORT" --format '{{.Names}}')
if [[ "$OWN_GATEWAY_RUNNING" -eq 0 ]] && ss -H -ltn "sport = :$SOCKS5_PORT" | awk 'END {exit NR == 0}'; then
  die "A host process is already listening on TCP/$SOCKS5_PORT; no existing service was stopped."
fi

docker compose config --quiet
log "Building the isolated AmneziaWG network-namespace image."
docker compose build --pull awg
log "Starting the AWG namespace and authenticated SOCKS5 service."
docker compose up -d --wait --wait-timeout 240
if ! docker compose exec -T awg bash -c 'for _ in {1..20}; do if (echo > /dev/tcp/127.0.0.1/1080) 2>/dev/null; then exit 0; fi; sleep 1; done; exit 1'; then
  docker compose logs --tail=80 awg >&2 || true
  die "SOCKS5 TCP listener did not become ready."
fi
log "AWG tunnel healthcheck passed and the SOCKS5 TCP listener is ready."
log "The SOCKS5 listener is bound only to the configured private eth0 IPv4 address."
log "The Ubuntu host default route and host firewall were not changed."
