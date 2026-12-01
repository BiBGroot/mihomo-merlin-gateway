#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
python3 -m py_compile \
  "$ROOT/gateway/app/gateway.py" \
  "$ROOT/gateway/app/monitor.py" \
  "$ROOT/gateway/app/traffic.py" \
  "$ROOT/gateway/app/discover.py"
python3 -m unittest discover -s "$ROOT/tests" -p test_traffic.py

if command -v shellcheck >/dev/null 2>&1; then
  shellcheck -s sh \
    "$ROOT/scripts/install-gateway.sh" \
    "$ROOT/scripts/install-merlin.sh" \
    "$ROOT/scripts/setup-preinstalled-gateway.sh" \
    "$ROOT/scripts/build-pve-template.sh" \
    "$ROOT/scripts/build-pve-vm.sh" \
    "$ROOT/scripts/smoke-pve-vm.sh" \
    "$ROOT/scripts/uninstall-merlin.sh" \
    "$ROOT/scripts/uninstall-gateway.sh" \
    "$ROOT/gateway/scripts/mihomo-gateway-firewall" \
    "$ROOT/gateway/scripts/mihomo-gateway-backup" \
    "$ROOT/merlin/bypass-pbr"
else
  for file in \
    "$ROOT/scripts/install-gateway.sh" \
    "$ROOT/scripts/install-merlin.sh" \
    "$ROOT/scripts/setup-preinstalled-gateway.sh" \
    "$ROOT/scripts/build-pve-template.sh" \
    "$ROOT/scripts/build-pve-vm.sh" \
    "$ROOT/scripts/smoke-pve-vm.sh" \
    "$ROOT/scripts/uninstall-merlin.sh" \
    "$ROOT/scripts/uninstall-gateway.sh" \
    "$ROOT/gateway/scripts/mihomo-gateway-firewall" \
    "$ROOT/gateway/scripts/mihomo-gateway-backup" \
    "$ROOT/merlin/bypass-pbr"; do
    sh -n "$file"
  done
fi

if grep -RInE --exclude-dir=.git --exclude=check.sh \
  'BEGIN (OPENSSH|RSA|EC) PRIVATE KEY|token=[A-Za-z0-9_-]{16,}|hysteria2://[^[:space:]]+@|vless://[^[:space:]]+@' "$ROOT"; then
  echo "possible secret found" >&2
  exit 1
fi
