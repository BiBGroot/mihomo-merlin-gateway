# Architecture

## Data plane

1. Merlin's `BYPASS_PBR` chain marks traffic only from source devices selected in the management interface.
2. An `ip rule` sends marked traffic to a dedicated routing table whose next hop is the Debian gateway.
3. On Debian, nftables directs traffic to Mihomo's port `7895` or `7896` TPROXY listener according to the rule-mode and global-mode device sets.
4. Private, multicast, and link-local destinations return early on both systems and never enter the proxy path.
5. Return traffic from established inbound DNAT connections returns early on Merlin, preserving the original NAT and conntrack path.
6. Merlin's `BYPASS_DNS` chain DNATs ordinary TCP and UDP port 53 queries from selected devices to Debian port `1053`. MASQUERADE ensures that DNS replies return through Merlin for reverse NAT.

## Control plane

- The Flask/Gunicorn management service manages Mihomo only through the local Controller endpoint.
- A generated configuration must pass `mihomo -t` validation before it is replaced atomically; a failed application restores the previous configuration.
- Merlin uses HTTP Basic authentication to retrieve device policies and report health state.
- nmap performs ARP-based host discovery and does not scan ports.
- SQLite stores line-quality and DNS-quality history. nftables and the Controller provide real-time per-device traffic, DNS packet counts, current egress distribution, encrypted-DNS observations, and UDP 443 observations. Audit and fail-open events use JSONL.

## Fail-open

Merlin removes policy routing and restores normal direct routing through the primary table when:

- credentials are missing;
- the gateway health check fails;
- device policy retrieval fails;
- an iptables or ipset update fails;
- a DNS redirection rule update fails; or
- policy-route installation fails.

If the gateway is unreachable when a failure occurs, Merlin records the reason in the router state file and reports it after connectivity is restored.
