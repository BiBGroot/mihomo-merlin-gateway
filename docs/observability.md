# Device traffic and incident timeline

The operations console defaults to Observability. Navigation switches between dedicated workspaces rather than scrolling a single long configuration page. Device traffic and its incident timeline follow the summary telemetry. Additional packet counters, DNS history and fail-open history remain below. Configuration controls stay mounted when switching workspaces, and observation does not show the configuration save bar. The UI supports English and Chinese and uses local system fonts.

The management UI reads `/api/device-traffic` on initial load and when Refresh is selected. No packet-processing rules or kernel accounting settings are changed.

Each device row shows upload and download bytes belonging to its currently active Mihomo connections, separated by DIRECT and proxy chains. Closed connections disappear. These values are snapshots, not lifetime, daily or billing totals. Unknown chains are counted as active connections but are not attributed to direct or proxy bytes. Devices not observed by the core have no measured core traffic; this does not mean they transferred no data.

Chinese fast-path forwarding bypasses the core and is excluded. Its existing aggregate nftables counter remains available in Observability. Per-device bidirectional cumulative fast-path accounting is not implemented: the reference host currently has conntrack accounting disabled. Enabling accounting or adding passive nftables meters requires a separate validated deployment. Do not infer per-device DIRECT bytes by subtracting core bytes from packet counters: they measure different layers and lifetimes.

The incident/change timeline merges recorded fail-open events, configuration/egress audit entries and failed DNS monitor samples, newest first, capped at 50 entries. It does not yet ingest systemd restart events or routing-list service failures. Events retain their existing source timestamps and retention policies.

Deployment updates management code and static HTML only, followed by a graceful Gunicorn HUP. Mihomo and SmartDNS remain running. Validation used the live read-only endpoint and a local browser fixture; browser fixture data is not production evidence.
