#!/usr/bin/env bash
set -Eeuo pipefail

readonly CONF="/etc/amnezia/amneziawg/awg0.conf"
readonly IFACE="awg0"
readonly SOCKS_PORT="1080"
readonly RETURN_CIDRS="${RETURN_CIDRS:-10.0.0.0/8,172.16.0.0/12,192.168.0.0/16}"

log() { printf '[GATEWAY] %s\n' "$*"; }
die() { printf '[GATEWAY][ERROR] %s\n' "$*" >&2; exit 1; }

[[ "$(id -u)" -eq 0 ]] || die "Container entrypoint must run as root."
[[ -r "$CONF" ]] || die "AWG config is missing: $CONF"
command -v awg >/dev/null 2>&1 || die "awg tool is missing."
command -v awg-quick >/dev/null 2>&1 || die "awg-quick is missing."
command -v ip >/dev/null 2>&1 || die "iproute2 is missing."
command -v nft >/dev/null 2>&1 || die "nftables is missing."
command -v python3 >/dev/null 2>&1 || die "python3 is missing."
command -v 3proxy >/dev/null 2>&1 || die "3proxy is missing."
command -v setpriv >/dev/null 2>&1 || die "setpriv is missing."

[[ -n "${PROXY_LOGIN:-}" && -n "${PROXY_PASSWORD:-}" ]] || die "SOCKS5 credentials are missing."
[[ "$PROXY_LOGIN" =~ ^[A-Za-z0-9_.-]+$ ]] || die "PROXY_LOGIN contains unsupported characters."
[[ "$PROXY_PASSWORD" =~ ^[A-Za-z0-9_-]+$ ]] || die "PROXY_PASSWORD contains unsupported characters."

# Parse only non-secret routing fields. Require a numeric IPv4 endpoint so
# tunnel bootstrap never needs to send a DNS query outside the tunnel.
mapfile -t PROFILE_FIELDS < <(python3 - "$CONF" <<'PY'
import ipaddress
import pathlib
import re
import sys

text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
section = None
peer_count = 0
endpoint = None
interface_address = None
allowed = []
for raw in text.splitlines():
    line = raw.strip()
    if not line or line.startswith(("#", ";")):
        continue
    match = re.fullmatch(r"\[([^]]+)\]", line)
    if match:
        section = match.group(1).strip().lower()
        if section == "peer":
            peer_count += 1
        continue
    if "=" not in line:
        continue
    key, value = (part.strip() for part in line.split("=", 1))
    if section == "interface" and key.lower() == "address":
        for item in value.split(","):
            try:
                parsed = ipaddress.ip_interface(item.strip())
                if parsed.version == 4 and interface_address is None:
                    interface_address = str(parsed.ip)
            except ValueError:
                continue
    if section == "peer" and key.lower() == "endpoint":
        endpoint = value
    if section == "peer" and key.lower() == "allowedips":
        allowed = [part.strip() for part in value.split(",")]

if peer_count != 1 or not endpoint:
    raise SystemExit("Expected exactly one peer with Endpoint.")
if not interface_address:
    raise SystemExit("The AWG [Interface] must have an IPv4 Address.")
match = re.fullmatch(r"([0-9.]+):([0-9]+)", endpoint)
if not match:
    raise SystemExit("Endpoint must be a numeric IPv4 address and UDP port; hostname/IPv6 endpoints are refused.")
try:
    address = ipaddress.IPv4Address(match.group(1))
    port = int(match.group(2))
except Exception:
    raise SystemExit("Endpoint IPv4 address or port is invalid.")
if not 1 <= port <= 65535:
    raise SystemExit("Endpoint UDP port is out of range.")
if "0.0.0.0/0" not in allowed:
    raise SystemExit("Peer AllowedIPs must include 0.0.0.0/0 for full-tunnel SOCKS egress.")
print(str(address))
print(str(port))
print("yes" if "::/0" in allowed else "no")
print(interface_address)
PY
) || die "Could not safely parse the AWG endpoint and AllowedIPs."

[[ "${#PROFILE_FIELDS[@]}" -eq 4 ]] || die "Unexpected AWG profile parser output."
readonly ENDPOINT_IP="${PROFILE_FIELDS[0]}"
readonly ENDPOINT_PORT="${PROFILE_FIELDS[1]}"
readonly HAS_IPV6_DEFAULT="${PROFILE_FIELDS[2]}"
readonly AWG_IPV4="${PROFILE_FIELDS[3]}"

GATEWAY="$(ip -4 route show default dev eth0 | awk '$1 == "default" && $2 == "via" {print $3; exit}')"
readonly GATEWAY
[[ -n "$GATEWAY" ]] || die "Could not determine the Docker bridge gateway on eth0."

# Route private client networks back through the Docker host. This is not an
# inbound source ACL: the SOCKS listener is reachable from any client that can
# reach the internal host bind address.
IFS=',' read -r -a RETURN_ARRAY <<< "$RETURN_CIDRS"
(("${#RETURN_ARRAY[@]}" > 0)) || die "No private return networks configured."
RETURN_ELEMENTS=()
for raw_cidr in "${RETURN_ARRAY[@]}"; do
  cidr="$(python3 - "$raw_cidr" <<'PY'
import ipaddress, sys
network = ipaddress.ip_network(sys.argv[1].strip(), strict=False)
if network.version != 4 or network.prefixlen == 0:
    raise SystemExit("Only specific IPv4 private return networks are allowed.")
print(network.with_prefixlen)
PY
)" || die "Invalid private return route in RETURN_CIDRS."
  RETURN_ELEMENTS+=("$cidr")
  ip route replace "$cidr" via "$GATEWAY" dev eth0
done

# Pin the encrypted AWG transport to the ordinary Docker bridge gateway.
# This is a route inside this container network namespace only.
ip route replace "$ENDPOINT_IP/32" via "$GATEWAY" dev eth0

# Install the namespace-local kill switch BEFORE bringing up AWG or 3proxy.
# No host firewall, host route, SSH, or other Docker network is modified.
RETURN_NFT="$(IFS=', '; printf '%s' "${RETURN_ELEMENTS[*]}")"
nft delete table inet socks5_gateway 2>/dev/null || true
nft -f - <<NFT
table inet socks5_gateway {
  set private_return_v4 {
    type ipv4_addr
    flags interval
    elements = { $RETURN_NFT }
  }

  chain input {
    type filter hook input priority 0; policy drop;
    iifname "lo" accept
    iifname "$IFACE" accept
    iifname "eth0" ct state established,related accept
    iifname "eth0" tcp dport $SOCKS_PORT ct state new accept
  }

  chain output {
    type filter hook output priority 0; policy drop;
    oifname "lo" accept
    oifname "$IFACE" accept
    oifname "eth0" ip daddr $ENDPOINT_IP udp dport $ENDPOINT_PORT accept
    oifname "eth0" ip daddr @private_return_v4 ct state established,related accept
  }

  chain forward {
    type filter hook forward priority 0; policy drop;
  }
}
NFT

PROXY_BIN="$(command -v 3proxy)"
readonly PROXY_BIN
install -d -o nobody -g nogroup -m 0700 /run/3proxy
cat > /run/3proxy/3proxy.cfg <<EOF
nserver 1.1.1.1
nserver 1.0.0.1
nscache 65536
log
external $AWG_IPV4
users $PROXY_LOGIN:CL:$PROXY_PASSWORD
auth strong
allow $PROXY_LOGIN
socks -p$SOCKS_PORT -i0.0.0.0
EOF
chown nobody:nogroup /run/3proxy/3proxy.cfg
chmod 600 /run/3proxy/3proxy.cfg

PROXY_PID=""
cleanup() {
  if [[ -n "$PROXY_PID" ]]; then
    kill "$PROXY_PID" 2>/dev/null || true
    wait "$PROXY_PID" 2>/dev/null || true
  fi
  awg-quick down "$IFACE" >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'exit 0' TERM INT

log "Namespace kill switch installed."
log "Starting AmneziaWG interface; host routing remains untouched."
awg-quick up "$IFACE"

# Force the default route in THIS namespace through AWG. If awg0 disappears,
# the nftables output policy still drops all non-endpoint traffic on eth0.
ip route replace default dev "$IFACE"
if [[ "$HAS_IPV6_DEFAULT" == "yes" ]]; then
  ip -6 route replace default dev "$IFACE"
fi
ip route get "$ENDPOINT_IP" | grep -q 'dev eth0' || die "AWG endpoint route is not pinned to eth0."
ip route get 1.1.1.1 | grep -q "dev $IFACE" || die "Default egress is not routed through AWG."

log "Starting authenticated 3proxy inside the protected AWG namespace."
setpriv --reuid 65534 --regid 65534 --clear-groups "$PROXY_BIN" /run/3proxy/3proxy.cfg &
PROXY_PID=$!
sleep 1
kill -0 "$PROXY_PID" 2>/dev/null || die "3proxy failed to start."

log "AWG namespace and SOCKS5 are running; outbound traffic is fail-closed."
while true; do
  kill -0 "$PROXY_PID" 2>/dev/null || die "3proxy process exited."

  if ! ip link show dev "$IFACE" >/dev/null 2>&1; then
    log "awg0 disappeared; attempting a protected recovery."
    awg-quick up "$IFACE" || true
  fi
  if ! ip route get 1.1.1.1 2>/dev/null | grep -q "dev $IFACE"; then
    ip route replace default dev "$IFACE" 2>/dev/null || true
  fi
  if [[ "$HAS_IPV6_DEFAULT" == "yes" ]] && ! ip -6 route get 2606:4700:4700::1111 2>/dev/null | grep -q "dev $IFACE"; then
    ip -6 route replace default dev "$IFACE" 2>/dev/null || true
  fi
  sleep 15
done
