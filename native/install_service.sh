#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_SRC="${SCRIPT_DIR}/../bin/overlay_metrics_daemon"
SERVICE_SRC="${SCRIPT_DIR}/overlay-metrics.service"

if [[ $EUID -ne 0 ]]; then
    echo "Ejecuta este instalador con sudo:"
    echo "  sudo ${BASH_SOURCE[0]}"
    exit 1
fi

if [[ ! -x "${BIN_SRC}" ]]; then
    echo "Compilando binarios nativos..."
    make -C "${SCRIPT_DIR}"
fi

install -d -m 0755 /usr/local/libexec
install -m 0755 "${BIN_SRC}" /usr/local/libexec/overlay-metrics-daemon
install -m 0644 "${SERVICE_SRC}" /etc/systemd/system/overlay-metrics.service

systemctl daemon-reload
systemctl enable --now overlay-metrics.service
systemctl status --no-pager overlay-metrics.service | head -n 14
echo ""
echo "Listo: /run/just-another-overlay-window/metrics.sock activo para Just Another Overlay Window (100% offline, sin agregar tu usuario al grupo input)."
