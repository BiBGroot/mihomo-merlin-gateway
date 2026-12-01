# Reference maintenance validation

## Completed on 2026-12-01

The reference ASUS RT-AX86U Pro was manually upgraded from Asuswrt-Merlin 3006.102.6 to 3006.102.9. A PVE snapshot-mode VM backup and consistent gateway configuration/database backups were created before the Debian gateway was rebooted. Backup artifacts contain private configuration and are not distributed with this repository. The VM backup completed successfully; a restore was not exercised.

A site-local maintenance gate held selected clients on ordinary router routing while the gateway restarted. Existing gateway-bound UDP DNS conntrack entries were removed selectively. No global conntrack flush was performed. The gate was removed after gateway validation, followed by the normal three-success recovery sequence. The site-local maintenance helper is not part of the generic installer.

Cold startup exposed a Controller response with `connections: null`. Management and collection code now treats this as an empty connection list. The focused regression check covers that response. The deployed ARP discovery unit was also synchronized with the repository's `EnvironmentFile` configuration so discovery uses the configured LAN rather than the example subnet.

## Observed results

- No failed systemd units after maintenance and the subsequent review.
- SmartDNS returned real addresses for the domestic and international probe domains.
- Proxy probing succeeded, and selected-client proxy connections resumed.
- Persistent traffic totals survived the collector restart and VM reboot.
- An additional phone was enabled in Rule mode without changing or restarting the core configuration. Its DNS queries reached the gateway; both direct and proxy upload/download counters increased. Active proxy connections showed bidirectional application data. The reviewed device log contained no connection error matches in the observation window.
- Router and gateway source sets were inspected. Later operator device-policy changes were preserved rather than overwritten with the test selection.

This was a bounded reference-deployment check, not a guarantee for every endpoint. It did not verify every phone application, external RDP, all subscription nodes, global-mode behavior on the additional phone, firmware rollback, backup restoration, or an upstream outage. Switching policy affects new flows; existing DNS sessions and application connections can retain their earlier path until they expire or reconnect. Do not flush all client sessions merely to make counters change immediately.

## Screenshot

The README screenshot uses the current English frontend and documentation-only fixture data. Device identities and counters are synthetic. Collector warning examples demonstrate incomplete coverage and are not production incident evidence. No credentials or live LAN inventory are included.
