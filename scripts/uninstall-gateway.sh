#!/bin/sh
set -eu

[ "$(id -u)" -eq 0 ] || { echo "run as root" >&2; exit 1; }

systemctl disable --now \
  mihomo-traffic.service \
  smartdns.service mihomo-gateway-lists.timer mihomo-gateway-rps.service \
  mihomo-gateway-backup.timer \
  mihomo-discovery.timer \
  mihomo-monitor.timer \
  mihomo-gateway-web.service \
  mihomo-gateway-firewall.service \
  mihomo.service 2>/dev/null || true
nft delete table inet mihomo_gateway 2>/dev/null || true
while ip rule del fwmark 0x1 table 100 2>/dev/null; do :; done
ip route flush table 100 2>/dev/null || true

rm -f \
  /etc/systemd/system/mihomo-traffic.service \
  /etc/systemd/system/mihomo-gateway-lists.service \
  /etc/systemd/system/mihomo-gateway-lists.timer \
  /etc/systemd/system/mihomo-gateway-rps.service \
  /usr/local/sbin/mihomo-gateway-update-lists \
  /etc/systemd/system/mihomo.service \
  /etc/systemd/system/mihomo-gateway-firewall.service \
  /etc/systemd/system/mihomo-gateway-web.service \
  /etc/systemd/system/mihomo-monitor.service \
  /etc/systemd/system/mihomo-monitor.timer \
  /etc/systemd/system/mihomo-discovery.service \
  /etc/systemd/system/mihomo-discovery.timer \
  /etc/systemd/system/mihomo-gateway-backup.service \
  /etc/systemd/system/mihomo-gateway-backup.timer \
  /etc/logrotate.d/mihomo-gateway \
  /etc/systemd/journald.conf.d/mihomo-gateway.conf \
  /etc/sysctl.d/99-mihomo-gateway.conf \
  /usr/local/sbin/mihomo-gateway-firewall \
  /usr/local/sbin/mihomo-gateway-backup
rm -rf /opt/mihomo-gateway
systemctl daemon-reload

echo "Runtime removed. Configuration and backups were kept in /etc/mihomo-gateway and /var/backups/mihomo-gateway."
