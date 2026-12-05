#!/usr/bin/env bash
set -Eeuo pipefail

cat >&2 <<'EOF'
Telegram SOCKS5 Gateway installer is not production-ready yet.

The AmneziaWG profile format, container mount layout, SOCKS5 config,
routing isolation, DNS path, and fail-closed behavior must be validated
together before this script can make system changes.

No changes have been made to this server.
EOF
exit 2
