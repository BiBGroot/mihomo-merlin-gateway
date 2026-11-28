#!/usr/bin/python3
import fcntl
import json
import os
import re
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ET

ROOT = "/etc/mihomo-gateway"
CLIENTS = f"{ROOT}/clients.json"
LOCK = f"{ROOT}/clients.lock"
NETWORK = os.environ.get("LAN_CIDR", "192.168.50.0/24")
EXCLUDED = {
    os.environ.get("ROUTER_IP", "192.168.50.1"),
    os.environ.get("GATEWAY_IP", "192.168.50.2"),
}


def main():
    output = subprocess.run(
        ["nmap", "-sn", "-n", "-PR", NETWORK, "-oX", "-"],
        capture_output=True, check=True, timeout=45,
    ).stdout
    rows = []
    for host in ET.fromstring(output).findall("host"):
        if host.find("status").get("state") != "up":
            continue
        addresses = {x.get("addrtype"): x.get("addr") for x in host.findall("address")}
        ip, mac = addresses.get("ipv4"), addresses.get("mac", "").upper()
        if ip in EXCLUDED or not ip or not re.fullmatch(r"(?:[0-9A-F]{2}:){5}[0-9A-F]{2}", mac):
            continue
        hostname = host.find("hostnames/hostname")
        rows.append({"mac": mac, "ip": ip, "name": hostname.get("name") if hostname is not None else "Unknown device"})

    now = int(time.time())
    with open(LOCK, "w", encoding="utf-8") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            current_rows = json.load(open(CLIENTS, encoding="utf-8"))
        except Exception:
            current_rows = []
        current = {x.get("mac", "").upper(): x for x in current_rows if x.get("mac")}
        for row in rows:
            old = current.get(row["mac"], {})
            sources = sorted(set(old.get("sources", [])) | {"nmap"})
            current[row["mac"]] = {
                "mac": row["mac"],
                "ip": row["ip"],
                "name": old.get("name") if old.get("name") not in (None, "Unknown device") else row["name"],
                "last_seen": now,
                "sources": sources,
            }
        with tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=ROOT, delete=False) as handle:
            json.dump(list(current.values()), handle, ensure_ascii=False)
            candidate = handle.name
        os.replace(candidate, CLIENTS)


if __name__ == "__main__":
    main()
