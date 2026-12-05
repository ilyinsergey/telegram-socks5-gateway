#!/usr/bin/env bash
set -Eeuo pipefail

# Stage 1 installer:
# - supports only Ubuntu 24.04 amd64
# - installs the official AmneziaWG package and verifies the kernel module
# - does NOT import a VPN profile, create routes, change firewall rules,
#   start a tunnel, or deploy the SOCKS5 service.

readonly REQUIRED_UBUNTU="24.04"
readonly PPA="ppa:amnezia/ppa"

log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[[ "${EUID}" -eq 0 ]] || die "Run with sudo: sudo bash install.sh"

# shellcheck source=/etc/os-release
source /etc/os-release
[[ "${ID:-}" == "ubuntu" && "${VERSION_ID:-}" == "$REQUIRED_UBUNTU" ]] ||
  die "Supported OS: Ubuntu $REQUIRED_UBUNTU only. Detected: ${PRETTY_NAME:-unknown}"

[[ "$(dpkg --print-architecture)" == "amd64" ]] ||
  die "Supported architecture: amd64 only."

command -v systemctl >/dev/null 2>&1 || die "systemd is required."
command -v apt-get >/dev/null 2>&1 || die "APT is required."

KERNEL="$(uname -r)"
HEADERS="linux-headers-$KERNEL"

log "Target: Ubuntu $VERSION_ID / amd64 / kernel $KERNEL"

if [[ ! -e "/lib/modules/$KERNEL/build" ]]; then
  log "Installing headers and build prerequisites for the running kernel."
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y \
    software-properties-common \
    python3-launchpadlib \
    gnupg2 \
    dkms \
    build-essential \
    "$HEADERS"
else
  log "Kernel headers already present."
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y \
    software-properties-common \
    python3-launchpadlib \
    gnupg2 \
    dkms \
    build-essential
fi

# Match both traditional .list and modern deb822 .sources files.
if ! grep -RqsE 'ppa\.launchpad(content)?\.net/amnezia/ppa/ubuntu' \
    /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null; then
  log "Adding official Amnezia PPA."
  add-apt-repository -y "$PPA"
else
  log "Amnezia PPA already configured."
fi

apt-get update

# Do not exit awk early: with pipefail that can SIGPIPE apt-cache and abort
# the installer before the package installation step.
CANDIDATE="$(apt-cache policy amneziawg | awk '/Candidate:/ {print $2}')"
[[ -n "$CANDIDATE" && "$CANDIDATE" != "(none)" ]] ||
  die "Package amneziawg has no install candidate. No VPN configuration was changed."

log "Installing AmneziaWG package version: $CANDIDATE"
DEBIAN_FRONTEND=noninteractive apt-get install -y amneziawg

command -v awg >/dev/null 2>&1 || die "Package installed, but awg command is missing."
command -v awg-quick >/dev/null 2>&1 || die "Package installed, but awg-quick command is missing."
modinfo amneziawg >/dev/null 2>&1 || die "AmneziaWG kernel module is not available for kernel $KERNEL."

log "Loading AmneziaWG kernel module."
modprobe amneziawg

if ! grep -q '^amneziawg ' <<< "$(lsmod)"; then
  die "AmneziaWG module did not appear in lsmod."
fi

install -d -o root -g root -m 0755 /etc/telegram-socks5-gateway
install -d -o root -g root -m 0700 /etc/telegram-socks5-gateway/secrets
install -d -o root -g root -m 0755 /etc/telegram-socks5-gateway/awg

printf '\n'
log "AmneziaWG host components installed and kernel module loaded."
log "Configuration directory: /etc/telegram-socks5-gateway"
warn "No VPN profile was installed or activated."
warn "No routes, firewall rules, Docker services, or SSH settings were changed."
warn "SOCKS5 is NOT installed yet; fail-closed routing will be implemented and tested in a later project stage."
