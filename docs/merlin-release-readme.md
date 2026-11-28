# Merlin installation package

This package is the router-side half of Mihomo Merlin Gateway. It must be used with the Debian container or native Debian installation from the same project version.

## Install

```sh
env \
  GATEWAY_IP=192.168.50.2 \
  WEB_AUTH_USER=admin \
  WEB_AUTH_PASSWORD='same-password-as-the-gateway' \
  ROUTE_TABLE=178 \
  LAN_BRIDGE=br0 \
  ./scripts/install-merlin.sh
```

Check `/tmp/bypass-pbr.state`, then select one non-critical device in the gateway Web UI for the first test.

## Remove

```sh
./scripts/uninstall-merlin.sh
```

The installer and uninstaller manage only the project's JFFS files, hooks, cron entry, ipset, mangle chain, and policy-routing table.
