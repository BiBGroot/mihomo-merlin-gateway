#!/usr/bin/python3
"""Passive IPv4 Internet accounting; never changes forwarding or core policy."""
import asyncio
import bisect
import ipaddress
import json
import os
import re
import signal
import sqlite3
import struct
import time
import urllib.request
from pathlib import Path

ROOT = Path('/etc/mihomo-gateway')
DB = '/var/lib/mihomo-gateway/traffic.db'


def packet_tuple(packet):
    if len(packet) < 34:
        return None
    offset = 14
    ether = struct.unpack('!H', packet[12:14])[0]
    if ether == 0x8100:
        offset += 4
        ether = struct.unpack('!H', packet[16:18])[0]
    if ether != 0x0800 or len(packet) < offset + 20:
        return None
    ip = packet[offset:]
    ihl = (ip[0] & 15) * 4
    if ip[0] >> 4 != 4 or ihl < 20 or len(ip) < ihl + 4:
        return None
    protocol = {6: 'tcp', 17: 'udp'}.get(ip[9])
    if not protocol:
        return None
    src, dst = str(ipaddress.IPv4Address(ip[12:16])), str(ipaddress.IPv4Address(ip[16:20]))
    length = struct.unpack('!H', ip[2:4])[0]
    fragment = struct.unpack('!H', ip[6:8])[0] & 0x1fff
    sport, dport = (0, 0) if fragment else struct.unpack('!HH', ip[ihl:ihl + 4])
    return protocol, src, sport, dst, dport, length


class Collector:
    def __init__(self):
        self.lan = ipaddress.IPv4Network(os.environ['LAN_CIDR'])
        self.db = sqlite3.connect(DB)
        self.db.execute('PRAGMA journal_mode=WAL')
        self.db.execute('CREATE TABLE IF NOT EXISTS totals (mac TEXT, ip TEXT, kind TEXT, upload INTEGER, download INTEGER, PRIMARY KEY(mac,ip,kind))')
        self.db.execute('CREATE TABLE IF NOT EXISTS status (key TEXT PRIMARY KEY, value TEXT)')
        self.db.execute('CREATE TABLE IF NOT EXISTS gaps (ts INTEGER, detail TEXT)')
        self.db.execute('INSERT INTO gaps VALUES (?,?)', (int(time.time()), 'Collector started; traffic during collector downtime is not recoverable'))
        self.db.execute("INSERT OR IGNORE INTO status VALUES ('since',?)", (str(int(time.time())),))
        self.db.commit()
        self.devices = {}
        self.packed_devices = set()
        self.cn = []
        self.cn_stamp = None
        self.exact = {}
        self.logged = {}
        self.pending = {}
        self.dropped = 0
        previous_drops = self.db.execute("SELECT value FROM status WHERE key='dropped'").fetchone()
        self.previous_drops = int(previous_drops[0]) if previous_drops else 0
        self.last_diagnostic = 0
        self.session_since = int(time.time())

    def refresh(self):
        settings = json.loads((ROOT / 'settings.json').read_text())
        clients = json.loads((ROOT / 'clients.json').read_text())
        modes = {mac.upper(): mode for mode in ('rule', 'global') for mac in settings['devices'].get(mode, [])}
        self.devices = {x['ip']: (x['mac'].upper(), modes[x['mac'].upper()]) for x in clients if x.get('mac', '').upper() in modes and x.get('ip')}
        self.packed_devices = {ipaddress.IPv4Address(ip).packed for ip in self.devices}
        path = Path('/var/lib/mihomo-gateway/cn_ipv4.txt')
        stamp = path.stat().st_mtime_ns
        if stamp != self.cn_stamp:
            networks = [ipaddress.IPv4Network(x) for x in path.read_text().splitlines()]
            self.cn = sorted((int(x.network_address), int(x.broadcast_address)) for x in ipaddress.collapse_addresses(networks))
            self.cn_stamp = stamp
        req = urllib.request.Request('http://127.0.0.1:9090/connections', headers={'Authorization': 'Bearer ' + settings['controller_secret']})
        with urllib.request.urlopen(req, timeout=2) as response:
            connections = json.load(response).get('connections') or []
        now = time.monotonic()
        self.exact = {key: value for key, value in self.exact.items() if now - value[1] < 120}
        self.logged = {key: value for key, value in self.logged.items() if now - value[1] < 120}
        for connection in connections:
            m = connection.get('metadata', {})
            if m.get('sourceIP') not in self.devices:
                continue
            chains = connection.get('chains') or []
            kind = 'direct' if chains and all(x == 'DIRECT' for x in chains) else 'proxy' if chains and 'REJECT' not in chains else 'unknown'
            key = (str(m.get('network', '')).lower(), m['sourceIP'], int(m.get('sourcePort', 0)), m.get('destinationIP'), int(m.get('destinationPort', 0)))
            self.exact[key] = kind, now

    def accept(self, packet):
        offset = 18 if packet[12:14] == b'\x81\x00' else 14
        if self.packed_devices and packet[offset + 12:offset + 16] not in self.packed_devices and packet[offset + 16:offset + 20] not in self.packed_devices:
            return
        row = packet_tuple(packet)
        if not row:
            return
        protocol, src, sport, dst, dport, length = row
        if src in self.devices and ipaddress.IPv4Address(dst) not in self.lan:
            ip, remote, up, key = src, dst, True, (protocol, src, sport, dst, dport)
        elif dst in self.devices and ipaddress.IPv4Address(src) not in self.lan:
            ip, remote, up, key = dst, src, False, (protocol, dst, dport, src, sport)
        else:
            return
        address = ipaddress.IPv4Address(remote)
        if not address.is_global:
            return
        mac, mode = self.devices[ip]
        # Queue briefly so the core's connection classification can arrive first.
        pending_key = (mac, ip, mode, key)
        entry = self.pending.setdefault(pending_key, [time.monotonic(), 0, 0])
        entry[1 if up else 2] += length

    def flush(self, force=False):
        now = time.monotonic()
        for identity, values in list(self.pending.items()):
            if not force and now - values[0] < 5:
                continue
            mac, ip, mode, key = identity
            remote = ipaddress.IPv4Address(key[3])
            index = bisect.bisect_right(self.cn, (int(remote), 2**32)) - 1
            cn_direct = index >= 0 and int(remote) <= self.cn[index][1]
            if mode == 'rule' and cn_direct:
                kind = 'direct'
            elif mode == 'global':
                kind = 'proxy'
            else:
                kind = self.exact.get(key, self.logged.get((key[0], ip, key[2], key[4]), ('unknown', 0)))[0]
            self.db.execute('INSERT INTO totals VALUES (?,?,?,?,?) ON CONFLICT(mac,ip,kind) DO UPDATE SET upload=upload+excluded.upload, download=download+excluded.download', (mac, ip, kind, values[1], values[2]))
            del self.pending[identity]
        for key, value in {'heartbeat': int(time.time()), 'dropped': self.previous_drops + self.dropped, 'session_dropped': self.dropped, 'session_since': self.session_since, 'pid': os.getpid()}.items():
            self.db.execute('INSERT OR REPLACE INTO status VALUES (?,?)', (key, str(value)))
        self.db.commit()

    async def capture(self):
        capture_filter = f"ip and (tcp or udp) and not host {os.environ['GATEWAY_IP']} and not host {os.environ['ROUTER_IP']} and ((src net {self.lan} and not dst net {self.lan}) or (dst net {self.lan} and not src net {self.lan}))"
        process = await asyncio.create_subprocess_exec('/usr/bin/tcpdump', '-i', os.environ['LAN_INTERFACE'], '-p', '-n', '-s', '96', '-B', '16384', '-U', '-w', '-', capture_filter, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE)
        self.capture_process = process
        header = await process.stdout.readexactly(24)
        endian = '<' if header[:4] in (b'\xd4\xc3\xb2\xa1', b'\x4d\x3c\xb2\xa1') else '>'
        if struct.unpack(endian + 'I', header[20:24])[0] != 1:
            raise RuntimeError('Ethernet capture required')

        async def diagnostics():
            async for line in process.stderr:
                text = line.decode(errors='replace').strip()
                match = re.search(r'(\d+) packets dropped by kernel', text)
                if match:
                    count = int(match[1])
                    if count > self.dropped:
                        self.db.execute('INSERT INTO gaps VALUES (?,?)', (int(time.time()), text))
                    self.dropped = count
                print(text, flush=True)

        diagnostic = asyncio.create_task(diagnostics())
        try:
            while True:
                record = await process.stdout.readexactly(16)
                size = struct.unpack(endian + 'IIII', record)[2]
                if size > 65536:
                    raise RuntimeError('Invalid capture record size')
                self.accept(await process.stdout.readexactly(size))
        finally:
            if process.returncode is None:
                process.terminate()
            await process.wait()
            await diagnostic

    async def logs(self):
        process = await asyncio.create_subprocess_exec('journalctl', '-f', '-n', '0', '-u', 'mihomo', '-o', 'cat', stdout=asyncio.subprocess.PIPE)
        try:
            async for line in process.stdout:
                match = re.search(r'\[(TCP|UDP)\] ([0-9.]+):(\d+) --> .*:(\d+) match .* using (.*)', line.decode(errors='replace'))
                if match:
                    protocol, ip, sport, dport, chain = match.groups()
                    key = (protocol.lower(), ip, int(sport), int(dport))
                    label = chain.strip('"\n ')
                    kind = 'direct' if label == 'DIRECT' else 'unknown' if label == 'REJECT' else 'proxy'
                    old = self.logged.get(key)
                    if old and old[0] != kind:
                        kind = 'unknown'
                    self.logged[key] = kind, time.monotonic()
            raise RuntimeError('Core journal stream ended')
        finally:
            if process.returncode is None:
                process.terminate()
            await process.wait()

    async def maintain(self):
        while True:
            await asyncio.sleep(2)
            try:
                self.refresh()
            except Exception as error:
                print(f'Classification refresh failed: {error}', flush=True)
            self.flush()
            if hasattr(self, 'capture_process') and self.capture_process.returncode is None and time.monotonic() - self.last_diagnostic >= 30:
                self.capture_process.send_signal(signal.SIGUSR1)
                self.last_diagnostic = time.monotonic()

    async def run(self):
        self.refresh()
        tasks = [asyncio.create_task(job()) for job in (self.capture, self.logs, self.maintain)]
        try:
            done, _ = await asyncio.wait(tasks, return_when=asyncio.FIRST_EXCEPTION)
            for task in done:
                task.result()
        finally:
            for task in tasks:
                task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
            self.flush(force=True)
            self.db.close()


if __name__ == '__main__':
    try:
        asyncio.run(Collector().run())
    except KeyboardInterrupt:
        pass
