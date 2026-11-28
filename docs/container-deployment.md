# OCI container deployment

The OCI image gives LAN clients an explicit HTTP/SOCKS proxy without changing the router, the host route table, or the clients' default gateway. It is separate from the Merlin plus TPROXY deployment.

Use this option when each participating client or application can be configured with a proxy address. Use the PVE LXC plus Merlin deployment when the router must select devices transparently.

## Network model

The recommended mode is the container engine's normal bridge network with published host ports:

```text
LAN client -> container host LAN address:7890/7891 -> published port -> Mihomo container -> Internet
LAN client -> container host LAN address:9091      -> published port -> management UI
```

The host needs a stable LAN address. Clients connect to the host address, never the container's private bridge address. Docker or Podman performs only destination NAT for the published ports; it does not replace the LAN gateway, add policy routes, or require `NET_ADMIN`.

| Port | Purpose |
| --- | --- |
| TCP/UDP 7890 | Rule-mode HTTP/SOCKS mixed proxy |
| TCP/UDP 7891 | Global HTTP/SOCKS mixed proxy |
| TCP 9091 | HTTPS management UI |

TCP is sufficient for ordinary HTTP proxy clients. UDP works only when the client supports SOCKS5 UDP. An application that ignores the operating-system proxy must be configured separately or use the transparent PVE/Merlin deployment.

Host networking also works, but it exposes the same listeners directly on every host interface and can collide with existing services. It offers no useful routing advantage for this explicit-proxy design, so the supplied Compose file uses bridge networking.

## Host preparation

Install Docker Engine with the Compose plugin or a compatible Podman Compose setup. Give the host a static DHCP lease or static LAN address, and allow only the trusted LAN to reach TCP 9091, TCP/UDP 7890, and TCP/UDP 7891.

Docker-published ports can bypass some host firewall front ends. If the host uses Docker, place LAN source restrictions in the `DOCKER-USER` chain or the host's equivalent packet-filter path. Do not publish these ports through the router to the Internet.

## Install

```sh
git clone https://github.com/BiBGroot/mihomo-merlin-gateway.git
cd mihomo-merlin-gateway
cp .env.example .env
```

Edit `.env` and set `GATEWAY_IP` to the container host's stable LAN address. Set a unique management username and password, then start the service:

```sh
docker compose build --pull
docker compose up -d
docker compose ps
```

Open `https://GATEWAY_IP:9091/`. The first start creates a self-signed certificate containing `GATEWAY_IP` as an IP SAN. Verify the certificate fingerprint before trusting it.

Add a manual server or subscription in the UI and save the configuration. Then configure one client:

- rule proxy: HTTP or SOCKS5 at `GATEWAY_IP:7890`;
- global proxy: HTTP or SOCKS5 at `GATEWAY_IP:7891`.

The device policy section is used only by the transparent Merlin deployment. It does not select clients for the explicit proxy container.

## Data and upgrades

Persistent configuration, generated TLS material, monitoring data, and logs are stored below `./data`. Back up that directory before an upgrade.

```sh
docker compose pull || docker compose build --pull
docker compose up -d
```

The image tag `latest` tracks the latest stable release. Pin a numbered release tag when reproducible deployment is required.

## Remove

```sh
docker compose down
```

This leaves `./data` intact. Remove it manually only when its proxy credentials, subscriptions, controller secret, and TLS key are no longer needed.
