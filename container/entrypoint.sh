#!/bin/sh
set -eu

: "${WEB_AUTH_USER:?set WEB_AUTH_USER}"
: "${WEB_AUTH_PASSWORD:?set WEB_AUTH_PASSWORD}"
: "${GATEWAY_IP:?set GATEWAY_IP to the container host LAN address}"

ROOT=/etc/mihomo-gateway
mkdir -p "$ROOT/tls" /var/lib/mihomo-gateway /var/log/mihomo-gateway

if [ ! -f "$ROOT/settings.json" ]; then
  secret=$(openssl rand -hex 24)
  sed "s/generated-during-install/$secret/" /usr/share/mihomo-gateway/settings.example.json > "$ROOT/settings.json"
fi

secret=$(python3 -c 'import json; print(json.load(open("/etc/mihomo-gateway/settings.json"))["controller_secret"])')
if [ ! -f "$ROOT/config.yaml" ]; then
  cat > "$ROOT/config.yaml" <<EOF
allow-lan: true
mode: rule
log-level: info
ipv6: false
external-controller: 127.0.0.1:9090
secret: $secret
proxies: []
proxy-groups:
  - name: PROXY
    type: select
    proxies: [DIRECT]
listeners:
  - {name: mixed-rule, type: mixed, listen: 0.0.0.0, port: ${MIXED_PORT}, proxy: DIRECT}
  - {name: mixed-global, type: mixed, listen: 0.0.0.0, port: ${GLOBAL_MIXED_PORT}, proxy: DIRECT}
rules: ["MATCH,DIRECT"]
EOF
fi

[ -f "$ROOT/clients.json" ] || printf '[]\n' > "$ROOT/clients.json"
[ -f "$ROOT/devices.conf" ] || printf "RULE_DEVICES='192.0.2.1'\nGLOBAL_DEVICES='192.0.2.1'\n" > "$ROOT/devices.conf"

if [ ! -f "$ROOT/tls/server.key" ] || [ ! -f "$ROOT/tls/server.crt" ]; then
  openssl req -x509 -newkey rsa:2048 -nodes -days 825 \
    -keyout "$ROOT/tls/server.key" \
    -out "$ROOT/tls/server.crt" \
    -subj "/CN=$GATEWAY_IP/O=Mihomo Gateway" \
    -addext "subjectAltName=DNS:mihomo-gateway,IP:$GATEWAY_IP,IP:127.0.0.1"
fi
chmod 600 "$ROOT/settings.json" "$ROOT/tls/server.key"

/usr/local/bin/mihomo -t -f "$ROOT/config.yaml"
/usr/local/bin/mihomo -d "$ROOT" &
mihomo_pid=$!

terminate() {
  kill -TERM "$mihomo_pid" "$web_pid" 2>/dev/null || true
  wait "$mihomo_pid" "$web_pid" 2>/dev/null || true
}
trap terminate INT TERM

cd /opt/mihomo-gateway
gunicorn --workers 2 --bind 0.0.0.0:9091 \
  --certfile "$ROOT/tls/server.crt" \
  --keyfile "$ROOT/tls/server.key" gateway:app &
web_pid=$!

while kill -0 "$mihomo_pid" 2>/dev/null && kill -0 "$web_pid" 2>/dev/null; do
  sleep 1
done
terminate
exit 1
