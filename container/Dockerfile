FROM debian:13-slim

ARG MIHOMO_VERSION=v1.19.34
ARG TARGETARCH

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl dnsutils gunicorn iproute2 openssl procps python3-flask python3-yaml \
    && arch="${TARGETARCH:-amd64}" \
    && curl -fsSL "https://github.com/MetaCubeX/mihomo/releases/download/${MIHOMO_VERSION}/mihomo-linux-${arch}-${MIHOMO_VERSION}.gz" -o /tmp/mihomo.gz \
    && gzip -d /tmp/mihomo.gz \
    && install -m 0755 /tmp/mihomo /usr/local/bin/mihomo \
    && rm -rf /var/lib/apt/lists/*

COPY gateway/app/gateway.py gateway/app/monitor.py /opt/mihomo-gateway/
COPY gateway/app/web /opt/mihomo-gateway/web
COPY examples/settings.example.json /usr/share/mihomo-gateway/settings.example.json
COPY container/entrypoint.sh /usr/local/bin/mihomo-gateway-entrypoint

ENV CONTAINER_MODE=1 \
    MIXED_PORT=7890 \
    GLOBAL_MIXED_PORT=7891

VOLUME ["/etc/mihomo-gateway", "/var/lib/mihomo-gateway", "/var/log/mihomo-gateway"]
EXPOSE 7890/tcp 7890/udp 7891/tcp 7891/udp 9091/tcp

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
    CMD curl -fk -u "$WEB_AUTH_USER:$WEB_AUTH_PASSWORD" https://127.0.0.1:9091/health || exit 1

ENTRYPOINT ["/usr/local/bin/mihomo-gateway-entrypoint"]
