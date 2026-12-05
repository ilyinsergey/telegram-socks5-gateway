#!/usr/bin/env bash
set -Eeuo pipefail

readonly APP_DIR="/opt/telegram-socks5-gateway"
readonly SECRET_DIR="/etc/telegram-socks5-gateway/secrets"
readonly PROXY_ENV="$SECRET_DIR/proxy.env"
readonly COMPOSE_ENV="$APP_DIR/.env"
readonly DEFAULT_RETURN_CIDRS="10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"

log() { printf '[INFO] %s\n' "$*"; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || die "Run with sudo: sudo bash configure-proxy.sh"
[[ -d "$APP_DIR/.git" ]] || die "Repository not found at $APP_DIR"
[[ -s /etc/amnezia/amneziawg/awg0.conf ]] || die "Prepared AWG config is missing."
command -v docker >/dev/null 2>&1 || die "Docker is not installed."
docker compose version >/dev/null 2>&1 || die "Docker Compose v2 is required."
command -v openssl >/dev/null 2>&1 || die "openssl is required."
command -v ip >/dev/null 2>&1 || die "iproute2 is required."

install -d -o root -g root -m 0700 "$SECRET_DIR"

mapfile -t ETH0_IPV4 < <(ip -4 -o addr show dev eth0 scope global | awk '{split($4,a,"/"); print a[1]}')
[[ "${#ETH0_IPV4[@]}" -eq 1 ]] || die "Expected exactly one global IPv4 address on eth0."
BIND_IP="${ETH0_IPV4[0]}"
python3 - "$BIND_IP" <<'PY'
import ipaddress, sys
address = ipaddress.ip_address(sys.argv[1])
private_networks = [
    ipaddress.ip_network("10.0.0.0/8"),
    ipaddress.ip_network("172.16.0.0/12"),
    ipaddress.ip_network("192.168.0.0/16"),
]
if address.version != 4 or not any(address in network for network in private_networks):
    raise SystemExit("eth0 must have an RFC1918 IPv4 address; refusing to publish SOCKS5 on a public interface.")
PY


if [[ -L "$PROXY_ENV" ]]; then
  die "Proxy credential path must not be a symbolic link."
fi
if [[ ! -e "$PROXY_ENV" ]]; then
  PASSWORD="$(openssl rand -hex 24)"
  umask 077
  cat > "$PROXY_ENV" <<EOF
PROXY_LOGIN=telegram-bot
PROXY_PASSWORD=$PASSWORD
EOF
  chown root:root "$PROXY_ENV"
  chmod 600 "$PROXY_ENV"
  NEW_CREDENTIALS=1
else
  [[ -f "$PROXY_ENV" && ! -L "$PROXY_ENV" ]] || die "Proxy credential file is not a regular file."
  [[ "$(stat -c '%U' "$PROXY_ENV")" == "root" ]] || die "Proxy credential file must be owned by root."
  [[ "$(stat -c '%a' "$PROXY_ENV")" == "600" ]] || die "Proxy credential file must have mode 600."
  grep -Eq '^PROXY_LOGIN=[^[:space:]]+
fi

if [[ -L "$COMPOSE_ENV" ]]; then
  die "Compose environment path must not be a symbolic link."
fi
if [[ ! -e "$COMPOSE_ENV" ]]; then
  umask 077
  cat > "$COMPOSE_ENV" <<EOF
SOCKS5_BIND_IP=$BIND_IP
SOCKS5_PORT=1080
RETURN_CIDRS=$DEFAULT_RETURN_CIDRS
PROXY_ENV_FILE=$PROXY_ENV
EOF
  chown root:root "$COMPOSE_ENV"
  chmod 600 "$COMPOSE_ENV"
else
  [[ -f "$COMPOSE_ENV" && ! -L "$COMPOSE_ENV" ]] || die "Compose environment file is not a regular file."
  [[ "$(stat -c '%U' "$COMPOSE_ENV")" == "root" ]] || die "Compose environment file must be owned by root."
  [[ "$(stat -c '%a' "$COMPOSE_ENV")" == "600" ]] || die "Compose environment file must have mode 600."
  # Keep existing administrator-selected bind address, port and return routes.
  CONFIG_BIND_IP="$(awk -F= '$1 == "SOCKS5_BIND_IP" {print $2}' "$COMPOSE_ENV" | tail -n 1)"
  [[ "$CONFIG_BIND_IP" == "$BIND_IP" ]] || die "SOCKS5_BIND_IP in .env does not match the current eth0 IPv4 address. Review .env before deployment."
fi

log "Local SOCKS5 configuration prepared."
log "Host bind address: $BIND_IP"
log "SOCKS5 port: 1080/tcp"
log "Private-network return routes are stored in $COMPOSE_ENV."
log "Credentials file: $PROXY_ENV (root:root, 600)."
if [[ "$NEW_CREDENTIALS" -eq 1 ]]; then
  printf '\nSOCKS5 login: telegram-bot\n'
  printf 'SOCKS5 password (save it now): %s\n' "$PASSWORD"
else
  log "Existing SOCKS5 credentials were preserved and not displayed."
fi
log "No containers were started; no host routes, firewall rules, DNS or SSH settings were changed."
 "$PROXY_ENV" || die "Proxy credential file has no valid PROXY_LOGIN."
  grep -Eq '^PROXY_PASSWORD=[^[:space:]]+
fi

if [[ -L "$COMPOSE_ENV" ]]; then
  die "Compose environment path must not be a symbolic link."
fi
if [[ ! -e "$COMPOSE_ENV" ]]; then
  umask 077
  cat > "$COMPOSE_ENV" <<EOF
SOCKS5_BIND_IP=$BIND_IP
SOCKS5_PORT=1080
RETURN_CIDRS=$DEFAULT_RETURN_CIDRS
EOF
  chown root:root "$COMPOSE_ENV"
  chmod 600 "$COMPOSE_ENV"
else
  [[ -f "$COMPOSE_ENV" && ! -L "$COMPOSE_ENV" ]] || die "Compose environment file is not a regular file."
  [[ "$(stat -c '%U' "$COMPOSE_ENV")" == "root" ]] || die "Compose environment file must be owned by root."
  [[ "$(stat -c '%a' "$COMPOSE_ENV")" == "600" ]] || die "Compose environment file must have mode 600."
  # Keep existing administrator-selected bind address, port and CIDRs.
fi

log "Local SOCKS5 configuration prepared."
log "Host bind address: $BIND_IP"
log "SOCKS5 port: 1080/tcp"
log "Private-network return routes are stored in $COMPOSE_ENV."
log "Credentials file: $PROXY_ENV (root:root, 600)."
if [[ "$NEW_CREDENTIALS" -eq 1 ]]; then
  printf '\nSOCKS5 login: telegram-bot\n'
  printf 'SOCKS5 password (save it now): %s\n' "$PASSWORD"
else
  log "Existing SOCKS5 credentials were preserved and not displayed."
fi
log "No containers were started; no host routes, firewall rules, DNS or SSH settings were changed."
 "$PROXY_ENV" || die "Proxy credential file has no valid PROXY_PASSWORD."
  NEW_CREDENTIALS=0
fi

if [[ -L "$COMPOSE_ENV" ]]; then
  die "Compose environment path must not be a symbolic link."
fi
if [[ ! -e "$COMPOSE_ENV" ]]; then
  umask 077
  cat > "$COMPOSE_ENV" <<EOF
SOCKS5_BIND_IP=$BIND_IP
SOCKS5_PORT=1080
RETURN_CIDRS=$DEFAULT_RETURN_CIDRS
EOF
  chown root:root "$COMPOSE_ENV"
  chmod 600 "$COMPOSE_ENV"
else
  [[ -f "$COMPOSE_ENV" && ! -L "$COMPOSE_ENV" ]] || die "Compose environment file is not a regular file."
  [[ "$(stat -c '%U' "$COMPOSE_ENV")" == "root" ]] || die "Compose environment file must be owned by root."
  [[ "$(stat -c '%a' "$COMPOSE_ENV")" == "600" ]] || die "Compose environment file must have mode 600."
  # Keep existing administrator-selected bind address, port and CIDRs.
fi

log "Local SOCKS5 configuration prepared."
log "Host bind address: $BIND_IP"
log "SOCKS5 port: 1080/tcp"
log "Private-network return routes are stored in $COMPOSE_ENV."
log "Credentials file: $PROXY_ENV (root:root, 600)."
if [[ "$NEW_CREDENTIALS" -eq 1 ]]; then
  printf '\nSOCKS5 login: telegram-bot\n'
  printf 'SOCKS5 password (save it now): %s\n' "$PASSWORD"
else
  log "Existing SOCKS5 credentials were preserved and not displayed."
fi
log "No containers were started; no host routes, firewall rules, DNS or SSH settings were changed."
