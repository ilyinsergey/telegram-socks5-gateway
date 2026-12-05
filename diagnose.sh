#!/usr/bin/env bash
set -Eeuo pipefail

echo "===== OS ====="
grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release || true
echo
echo "===== NETWORK INTERFACES ====="
ip -brief address
echo
echo "===== ROUTES ====="
ip route
echo
echo "===== DOCKER ====="
if command -v docker >/dev/null 2>&1; then
  docker --version
  docker compose version || true
  docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
else
  echo "Docker is not installed."
fi
echo
echo "Do not share unredacted VPN profiles, keys, passwords, or tokens."
