#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_SRC="${SCRIPT_DIR}/../bin/overlay_metrics_daemon"
SERVICE_SRC="${SCRIPT_DIR}/overlay-metrics.service"

if [[ $EUID -ne 0 ]]; then
    echo "Run this installer with sudo:"
    echo "  sudo ${BASH_SOURCE[0]}"
    exit 1
fi

if [[ ! -x "${BIN_SRC}" ]]; then
    echo "Building native binaries..."
    make -C "${SCRIPT_DIR}"
fi

install -d -m 0755 /usr/local/libexec
install -m 0755 "${BIN_SRC}" /usr/local/libexec/overlay-metrics-daemon
install -m 0644 "${SERVICE_SRC}" /etc/systemd/system/overlay-metrics.service

systemctl daemon-reload
systemctl enable --now overlay-metrics.service
systemctl status --no-pager overlay-metrics.service | head -n 14
echo ""
echo "Ready. Just Another Overlay Window uses /run/just-another-overlay-window/metrics.sock offline, without adding your account to the input group."
