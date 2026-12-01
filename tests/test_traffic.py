import importlib.util
import ipaddress
import pathlib
import os
import struct
import tempfile
import unittest
import io
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('traffic', pathlib.Path(__file__).parents[1] / 'gateway/app/traffic.py')
traffic = importlib.util.module_from_spec(spec)
spec.loader.exec_module(traffic)


def packet(src, dst, sport, dport, length=100):
    ip = bytearray(24)
    ip[0] = 0x45
    ip[2:4] = struct.pack('!H', length)
    ip[9] = 6
    ip[12:16] = ipaddress.IPv4Address(src).packed
    ip[16:20] = ipaddress.IPv4Address(dst).packed
    ip[20:24] = struct.pack('!HH', sport, dport)
    return bytes(12) + b'\x08\x00' + ip


class TrafficTests(unittest.TestCase):
    def test_cold_start_with_null_connections(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            traffic.DB = str(root / 'traffic.db')
            os.environ['LAN_CIDR'] = '192.168.77.0/24'
            (root / 'settings.json').write_text('{"devices":{"rule":[],"global":[]},"controller_secret":"fixture"}')
            (root / 'clients.json').write_text('[]')
            cn = root / 'cn_ipv4.txt'
            cn.write_text('1.1.1.0/24\n')
            collector = traffic.Collector()
            try:
                with patch.object(traffic, 'ROOT', root), patch.object(traffic, 'Path', return_value=cn), patch.object(traffic.urllib.request, 'urlopen', return_value=io.StringIO('{"connections":null}')):
                    collector.refresh()
                self.assertEqual(collector.exact, {})
            finally:
                collector.db.close()

    def test_packet_parser(self):
        self.assertIsNone(traffic.packet_tuple(b''))
        self.assertEqual(traffic.packet_tuple(packet('192.0.2.1', '8.8.8.8', 1234, 443)), ('tcp', '192.0.2.1', 1234, '8.8.8.8', 443, 100))

    def test_cumulative_direction_classification_and_restart(self):
        with tempfile.TemporaryDirectory() as directory:
            traffic.DB = str(pathlib.Path(directory) / 'traffic.db')
            os.environ['LAN_CIDR'] = '192.168.77.0/24'
            collector = traffic.Collector()
            collector.lan = ipaddress.IPv4Network('192.168.77.0/24')
            collector.devices = {'192.168.77.6': ('AA:BB:CC:DD:EE:FF', 'rule')}
            collector.cn = [(int(ipaddress.IPv4Address('1.1.1.0')), int(ipaddress.IPv4Address('1.1.1.255')))]
            collector.accept(packet('192.168.77.6', '1.1.1.1', 1234, 443))
            collector.accept(packet('1.1.1.1', '192.168.77.6', 443, 1234, 200))
            collector.accept(packet('192.168.77.178', '1.1.1.1', 1234, 443))
            collector.accept(packet('192.168.77.6', '8.8.8.8', 5678, 443, 300))
            collector.exact[('tcp', '192.168.77.6', 5678, '8.8.8.8', 443)] = ('proxy', 0)
            collector.accept(packet('192.168.77.6', '9.9.9.9', 7890, 443, 400))
            collector.flush(force=True)
            self.assertEqual(collector.db.execute('SELECT kind,upload,download FROM totals ORDER BY kind').fetchall(), [('direct', 100, 200), ('proxy', 300, 0), ('unknown', 400, 0)])
            collector.db.close()
            restarted = traffic.Collector()
            self.assertEqual(restarted.db.execute('SELECT sum(upload),sum(download) FROM totals').fetchone(), (800, 200))
            restarted.db.close()


if __name__ == '__main__':
    unittest.main()
