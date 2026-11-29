# Reliability behavior

Selected clients use SmartDNS on port 1053. Chinese domains resolve through the local upstream group; other domains use Mihomo DNS on loopback port 1054. Mihomo now uses `redir-host`, so new DNS answers contain real addresses instead of Fake-IP addresses. Clear the SmartDNS persistent cache when migrating from Fake-IP; existing client caches expire independently.

Rule-mode devices bypass Mihomo for destinations in the validated Chinese IPv4 set. Global-mode devices retain their explicit global policy. List downloads are validated before installation; a coverage change greater than 20 percent requires operator review.

Merlin removes policy routing, DNS redirection, and the IPv6 guard when gateway health fails. Recovery requires three successful checks. The regular reconciliation interval is one minute; this is automatic recovery, not uninterrupted high availability. Gateway shutdown and startup were exercised in the reference VM deployment. The latest real-IP migration and recovery gate were checked separately without another shutdown exercise.

Health checks cover services, DNS replies, TPROXY rules, listeners, and policy routing. They do not prove every application or external destination is reachable. WAN, router, power, and upstream failures remain outside this mechanism.

Configuration saves validate the candidate and retain rollback copies. Routing-list installation and all disk-full/interrupted-update paths have not yet received exhaustive fault-injection testing. Do not describe this release as guaranteeing uninterrupted connectivity.
