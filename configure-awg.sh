#!/usr/bin/env bash
set -Eeuo pipefail

# Stage 2 preparation only:
# - reads the client profile locally from the root-only secrets directory
# - creates /etc/amnezia/amneziawg/awg0.conf with Table = off
# - removes DNS from the generated config to avoid changing host DNS
# - validates syntax without bringing the tunnel up
# - never prints or uploads profile contents

readonly SOURCE="/etc/telegram-socks5-gateway/secrets/amnezia-awg0.conf"
readonly CONFIG_DIR="/etc/amnezia/amneziawg"
readonly DEST="$CONFIG_DIR/awg0.conf"

log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[[ "${EUID}" -eq 0 ]] || die "Run with sudo: sudo bash configure-awg.sh"
[[ -f "$SOURCE" && ! -L "$SOURCE" ]] || die "Source profile is missing or is a symbolic link: $SOURCE"
[[ "$(stat -c '%U' "$SOURCE")" == "root" ]] || die "Source profile must be owned by root."
[[ "$(stat -c '%a' "$SOURCE")" == "600" ]] || die "Source profile permissions must be exactly 600."
[[ ! -e "$DEST" ]] || die "Destination already exists; refusing to overwrite $DEST."
command -v awg >/dev/null 2>&1 || die "AmneziaWG tools are not installed."
command -v awg-quick >/dev/null 2>&1 || die "awg-quick is not installed."
command -v python3 >/dev/null 2>&1 || die "python3 is required."
command -v ip >/dev/null 2>&1 || die "iproute2 is required."

if ip link show dev awg0 >/dev/null 2>&1; then
  die "Interface awg0 already exists; refusing to replace its configuration."
fi

install -d -o root -g root -m 0700 "$CONFIG_DIR"

log "Validating local profile and preparing awg0 configuration."
python3 - "$SOURCE" "$DEST" <<'PY'
import os
import pathlib
import re
import sys
import tempfile

source = pathlib.Path(sys.argv[1])
destination = pathlib.Path(sys.argv[2])

try:
    raw_text = source.read_text(encoding="utf-8")
except Exception:
    print("[ERROR] Cannot read source profile as UTF-8.", file=sys.stderr)
    sys.exit(1)

lines = raw_text.splitlines()
sections = []
current = None
section_counts = {}
section_keys = {}
for line in lines:
    stripped = line.strip()
    if not stripped or stripped.startswith(("#", ";")):
        continue
    match = re.fullmatch(r"\[([^]]+)\]", stripped)
    if match:
        current = match.group(1).strip().lower()
        sections.append(current)
        section_counts[current] = section_counts.get(current, 0) + 1
        section_keys.setdefault(current, set())
        continue
    if "=" in stripped and current is not None:
        key, value = stripped.split("=", 1)
        key = key.strip().lower()
        section_keys[current].add(key)
        if key in {"preup", "postup", "predown", "postdown", "saveconfig"}:
            print("[ERROR] Profile contains a command hook or SaveConfig directive; refusing it.", file=sys.stderr)
            sys.exit(1)

if section_counts.get("interface") != 1 or section_counts.get("peer") != 1:
    print("[ERROR] Expected exactly one [Interface] and one [Peer] section.", file=sys.stderr)
    sys.exit(1)

required = {
    "interface": {"privatekey", "address"},
    "peer": {"publickey", "endpoint", "allowedips"},
}
for section, keys in required.items():
    missing = sorted(keys - section_keys.get(section, set()))
    if missing:
        print("[ERROR] Required fields missing from [" + section.title() + "]: " + ", ".join(missing), file=sys.stderr)
        sys.exit(1)

output = []
inside_interface = False
for line in lines:
    stripped = line.strip()
    match = re.fullmatch(r"\[([^]]+)\]", stripped)
    if match:
        inside_interface = match.group(1).strip().lower() == "interface"
        output.append(line)
        if inside_interface:
            output.append("Table = off")
        continue
    if inside_interface and re.match(r"^\s*(dns|table)\s*=", line, re.IGNORECASE):
        continue
    output.append(line)

payload = "\n".join(output).rstrip() + "\n"
fd, temp_name = tempfile.mkstemp(prefix=".awg0.conf.", dir=str(destination.parent))
try:
    os.fchmod(fd, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(payload)
        handle.flush()
        os.fsync(handle.fileno())
    os.replace(temp_name, destination)
    os.chown(destination, 0, 0)
    os.chmod(destination, 0o600)
except Exception:
    try:
        os.unlink(temp_name)
    except OSError:
        pass
    print("[ERROR] Could not safely write generated AWG configuration.", file=sys.stderr)
    sys.exit(1)
PY

if ! awg-quick strip awg0 >/dev/null 2>&1; then
  rm -f "$DEST"
  die "awg-quick rejected the generated configuration. Generated file was removed; source profile was preserved."
fi

chown root:root "$DEST"
chmod 600 "$DEST"

printf '\n'
log "Configuration created and syntax-checked: $DEST"
log "Owner: root; permissions: 600."
log "Table = off is set; DNS directives are omitted to avoid changing host DNS."
warn "The source profile remains unchanged at $SOURCE."
warn "The VPN interface was NOT started; no routes, firewall rules, DNS settings, or SSH settings were changed."
warn "Do not copy this configuration or its source profile into the Git repository."
