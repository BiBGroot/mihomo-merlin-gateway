#!/bin/sh
set -eu

: "${GATEWAY_IP:?set GATEWAY_IP}"
: "${WEB_AUTH_USER:?set WEB_AUTH_USER}"
: "${WEB_AUTH_PASSWORD:?set WEB_AUTH_PASSWORD}"

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
install -m 755 "$ROOT/merlin/bypass-pbr" /jffs/scripts/bypass-pbr
cat > /jffs/configs/mihomo-gateway.conf.new <<EOF
VM=$GATEWAY_IP
ROUTE_TABLE=${ROUTE_TABLE:-178}
LAN_BRIDGE=${LAN_BRIDGE:-br0}
EOF
mv /jffs/configs/mihomo-gateway.conf.new /jffs/configs/mihomo-gateway.conf
printf '%s:%s\n' "$WEB_AUTH_USER" "$WEB_AUTH_PASSWORD" > /jffs/configs/mihomo-gateway.auth
chmod 600 /jffs/configs/mihomo-gateway.conf /jffs/configs/mihomo-gateway.auth

for hook in /jffs/scripts/services-start /jffs/scripts/firewall-start; do
  touch "$hook"
  chmod 755 "$hook"
done
grep -q '# MIHOMO_GATEWAY' /jffs/scripts/services-start || cat >> /jffs/scripts/services-start <<'EOF'
# MIHOMO_GATEWAY
cru a MihomoGateway '* * * * * /jffs/scripts/bypass-pbr #MIHOMO_GATEWAY#'
/jffs/scripts/bypass-pbr &
EOF
grep -q '# MIHOMO_GATEWAY' /jffs/scripts/firewall-start || cat >> /jffs/scripts/firewall-start <<'EOF'
# MIHOMO_GATEWAY
/jffs/scripts/bypass-pbr &
EOF

/jffs/scripts/bypass-pbr
echo "Merlin policy routing installed. Check: cat /tmp/bypass-pbr.state"
