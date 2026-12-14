#!/usr/bin/env bash
# Install prometheus-pve-exporter as a native systemd service (no Docker),
# on the same host as Prometheus. Tested on Ubuntu 22.04 / 24.04 and Debian 12.
#
# Usage:  sudo ./scripts/install-pve-exporter.sh [version]
#   version  optional pip version pin, e.g. 3.12.0 (default: latest)

set -euo pipefail

VERSION="${1:-}"
PREFIX=/opt/prometheus-pve-exporter
CONF=/etc/prometheus/pve.yml
SVC_USER=pve-exporter
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ $EUID -ne 0 ]]; then
  echo "Run as root (sudo)." >&2
  exit 1
fi

echo "==> Installing Python venv support"
apt-get update -qq
apt-get install -y -qq python3-venv >/dev/null

echo "==> Creating service user '${SVC_USER}'"
if ! id "${SVC_USER}" >/dev/null 2>&1; then
  useradd --system --no-create-home --shell /usr/sbin/nologin "${SVC_USER}"
fi

echo "==> Installing exporter into ${PREFIX}"
python3 -m venv "${PREFIX}"
"${PREFIX}/bin/pip" install --quiet --upgrade pip
if [[ -n "${VERSION}" ]]; then
  "${PREFIX}/bin/pip" install --quiet "prometheus-pve-exporter==${VERSION}"
else
  "${PREFIX}/bin/pip" install --quiet prometheus-pve-exporter
fi

echo "==> Installing config"
install -d -m 0755 /etc/prometheus
if [[ ! -f "${CONF}" ]]; then
  install -m 0640 -o root -g "${SVC_USER}" "${REPO_DIR}/exporter/pve.yml.example" "${CONF}"
  echo "    Created ${CONF}: edit it and add your API token before starting."
  NEEDS_TOKEN=1
else
  chown root:"${SVC_USER}" "${CONF}"
  chmod 0640 "${CONF}"
  echo "    Kept existing ${CONF}"
  NEEDS_TOKEN=0
fi

echo "==> Installing systemd unit"
install -m 0644 "${REPO_DIR}/exporter/prometheus-pve-exporter.service" \
  /etc/systemd/system/prometheus-pve-exporter.service
systemctl daemon-reload
systemctl enable prometheus-pve-exporter.service >/dev/null

if [[ "${NEEDS_TOKEN}" -eq 1 ]]; then
  cat <<EOF

Next steps:
  1. Edit ${CONF} and set token_value.
  2. sudo systemctl start prometheus-pve-exporter
  3. curl -s "http://127.0.0.1:9221/pve?target=<node>&cluster=1&node=0" | head
EOF
else
  systemctl restart prometheus-pve-exporter.service
  sleep 2
  systemctl --no-pager --lines=5 status prometheus-pve-exporter.service || true
fi
