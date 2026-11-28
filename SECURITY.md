# Security Policy

## Scope and intended use

This project is for technical research, interoperability testing, and lawful administration of networks you are authorized to manage. Illegal use is prohibited. Do not use it to evade Internet-access controls, telecommunications rules, sanctions, service agreements, or other applicable laws.

The Web UI is an administrative service for a trusted LAN. It is not designed to be exposed directly to the Internet.

## Never publish these files or values

- Proxy share links or subscription URLs and tokens.
- VLESS UUIDs, Hysteria2 passwords, REALITY keys, or controller secrets.
- SSH private keys, `known_hosts`, router passwords, or API credentials.
- `/etc/mihomo-gateway/settings.json`.
- `/etc/mihomo-gateway/web.env`.
- `/jffs/configs/mihomo-gateway.auth`.
- TLS private keys, monitor databases, runtime logs, or backup archives.
- Unredacted screenshots containing host names, private/public addresses, MAC addresses, node names, audit sources, or subscription metadata.

`.gitignore` excludes common runtime-secret paths, and `scripts/check.sh` rejects several high-risk patterns. These controls reduce risk but do not replace review. Inspect every staged change before pushing.

## Deployment guidance

- Bind and firewall TCP 9091 to the trusted LAN only; never create a WAN port forward for it.
- Use a unique, long Web password and keep `web.env` and `mihomo-gateway.auth` at mode `0600`.
- The generated self-signed certificate provides encryption, not public identity assurance. Verify its fingerprint or replace it with a certificate issued by a trusted private CA.
- Keep the Mihomo controller on `127.0.0.1:9090`.
- Retain fail-open behavior so clients return to the normal direct route when the gateway becomes unhealthy.
- Protect PVE, Debian, and Merlin administrative interfaces independently. This repository does not configure PVE authentication or its management firewall.
- Treat backups as production secrets: they contain the full proxy configuration and credentials.
- Review third-party subscription and rule-provider URLs before use. They receive network requests from the gateway and may reveal its public address.

## PVE LXC release

The released Debian template must run as a dedicated privileged PVE LXC because TPROXY, nftables, packet marks, policy routing, and sysctls require network-administration capabilities in the container's network namespace. A privileged LXC has a materially larger host-security impact than an unprivileged application container.

- Run the template only on a trusted PVE host and a dedicated gateway container.
- Do not add unrelated services, credentials, mounts, or device passthrough to that container.
- Verify `SHA256SUMS` from the matching GitHub Release before restoring the template or installing the Merlin package.
- Keep PVE console access and a recoverable snapshot before upgrades.
- Load only the required TPROXY kernel modules on the PVE host.
- Do not expose the management service or SSH port to the Internet.
- Install the paired Merlin package only after the Debian health checks pass; remove Merlin policy routing before destroying or rebuilding the container.

## OCI image

The OCI image is an explicit LAN proxy, not a transparent gateway. Run it without privileged mode or `NET_ADMIN`. Restrict TCP 9091 and TCP/UDP 7890-7891 to trusted LAN source ranges in the container host's effective firewall path. Docker operators should account for the `DOCKER-USER` chain because published ports may not follow higher-level firewall defaults.

Never expose the proxy or management ports through WAN port forwarding. The generated certificate is self-signed; verify its fingerprint or replace it with a certificate issued by a trusted private CA.

## Screenshot and log redaction

Before publishing a screenshot or log:

1. Replace all real IP addresses with documentation ranges such as `192.0.2.0/24`, `198.51.100.0/24`, or `203.0.113.0/24`.
2. Replace real host, device, node, subscription, and provider names with examples.
3. Remove MAC addresses, UUIDs, tokens, passwords, certificate fingerprints, audit source addresses, and request headers.
4. Check the entire image, including browser address bars, tabs, tooltips, lower-page tables, and background windows.
5. Export a new sanitized artifact; do not rely on reversible annotations layered over the original.

The screenshot committed under `docs/assets/dashboard-sanitized.png` contains documentation-only sample data.

## Reporting a vulnerability

Do not include live credentials, complete configurations, subscription responses, share links, private keys, or unredacted logs in a public Issue.

Provide the minimum reproduction necessary. Replace identifiers and addresses with documented examples and describe the affected component, version, expected behavior, and impact. Rotate any credential that may have been disclosed before reporting it.

## AI-assisted maintenance

This repository is primarily developed and maintained through user-directed ChatGPT/Codex sessions. Treat AI-generated code, commands, diagnosis, and documentation as reviewable engineering output rather than a security authority. Before deployment, inspect the exact diff, run `./scripts/check.sh`, verify that examples contain no live values, and validate the result on a non-critical client. Never provide a live secret to an Issue, pull request, screenshot, or public AI conversation. Rotate any secret that may have entered a public or third-party system.

## No warranty

This software is provided without warranty. Transparent proxying and policy routing can interrupt network access or expose traffic when configured incorrectly. Maintain console access and recoverable backups while testing.
