#!/usr/bin/env bash
# Create a read-only Proxmox user and API token for pve-exporter.
# Run once, as root, on ANY node of the cluster (users and ACLs are cluster-wide).
#
# Usage:  ./create-pve-api-token.sh [user] [token-name]
#   defaults: prometheus@pve  monitoring
#
# The token secret is printed ONCE. Copy it straight into /etc/prometheus/pve.yml
# on the Prometheus host. Do not paste it into tickets, chat or git.

set -euo pipefail

PVE_USER="${1:-prometheus@pve}"
TOKEN_NAME="${2:-monitoring}"

command -v pveum >/dev/null || { echo "pveum not found: run this on a Proxmox VE node." >&2; exit 1; }

user_exists() {
  pveum user list --output-format json | python3 -c \
    'import json, sys; sys.exit(0 if any(u.get("userid") == sys.argv[1] for u in json.load(sys.stdin)) else 1)' "$1"
}

if ! user_exists "${PVE_USER}"; then
  echo "==> Creating user ${PVE_USER} (no password: token-only)"
  pveum user add "${PVE_USER}" --comment "Prometheus monitoring (read-only)"
fi

echo "==> Granting PVEAuditor on / (read-only)"
pveum acl modify / --users "${PVE_USER}" --roles PVEAuditor

echo "==> Creating API token ${PVE_USER}!${TOKEN_NAME}"
# --privsep 0: the token inherits the user's (read-only) permissions.
pveum user token add "${PVE_USER}" "${TOKEN_NAME}" --privsep 0 \
  --comment "pve-exporter"

echo
echo "Done. Put the 'value' shown above into token_value in /etc/prometheus/pve.yml."
