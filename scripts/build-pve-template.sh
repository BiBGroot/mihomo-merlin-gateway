#!/bin/sh
set -eu

[ "$(id -u)" -eq 0 ] || { echo "run as root" >&2; exit 1; }
command -v debootstrap >/dev/null 2>&1 || { echo "install debootstrap" >&2; exit 1; }
command -v zstd >/dev/null 2>&1 || { echo "install zstd" >&2; exit 1; }

VERSION=${1:?usage: build-pve-template.sh VERSION OUTPUT}
OUTPUT=${2:?usage: build-pve-template.sh VERSION OUTPUT}
MIHOMO_VERSION=${MIHOMO_VERSION:-v1.19.34}
ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
WORK=$(mktemp -d)
ROOTFS=$WORK/rootfs

unmount_rootfs() {
  umount "$ROOTFS/dev/pts" 2>/dev/null || true
  umount "$ROOTFS/dev" 2>/dev/null || true
  umount "$ROOTFS/proc" 2>/dev/null || true
  umount "$ROOTFS/sys" 2>/dev/null || true
}

cleanup() {
  unmount_rootfs
  rm -rf "$WORK"
}

trap cleanup EXIT HUP INT TERM

debootstrap --arch=amd64 --variant=minbase trixie "$ROOTFS" http://deb.debian.org/debian
mount --bind /dev "$ROOTFS/dev"
mount --make-rslave "$ROOTFS/dev"
mount --bind /dev/pts "$ROOTFS/dev/pts"
mount -t proc proc "$ROOTFS/proc"
mount -t sysfs sysfs "$ROOTFS/sys"
printf '#!/bin/sh\nexit 101\n' > "$ROOTFS/usr/sbin/policy-rc.d"
chmod 0755 "$ROOTFS/usr/sbin/policy-rc.d"
cp -L --remove-destination /etc/resolv.conf "$ROOTFS/etc/resolv.conf"

chroot "$ROOTFS" apt-get update
chroot "$ROOTFS" env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  ca-certificates curl dnsutils gunicorn iproute2 iptables logrotate nmap nftables \
  openssh-server openssl procps python3 python3-flask python3-yaml smartdns tcpdump systemd systemd-sysv

curl -fL --connect-timeout 15 --max-time 180 \
  "https://github.com/MetaCubeX/mihomo/releases/download/$MIHOMO_VERSION/mihomo-linux-amd64-v1-$MIHOMO_VERSION.gz" \
  -o "$WORK/mihomo.gz"
gzip -t "$WORK/mihomo.gz"
gzip -dc "$WORK/mihomo.gz" > "$ROOTFS/usr/local/bin/mihomo"
chmod 0755 "$ROOTFS/usr/local/bin/mihomo"
chroot "$ROOTFS" /usr/local/bin/mihomo -v

install -d -m 0755 \
  "$ROOTFS/opt/mihomo-gateway/web" \
  "$ROOTFS/etc/mihomo-gateway/tls" \
  "$ROOTFS/var/lib/mihomo-gateway" \
  "$ROOTFS/var/log/mihomo-gateway" \
  "$ROOTFS/var/backups/mihomo-gateway" \
  "$ROOTFS/usr/share/mihomo-gateway"
install -m 0644 "$ROOT/gateway/app/gateway.py" "$ROOTFS/opt/mihomo-gateway/gateway.py"
install -m 0755 "$ROOT/gateway/app/monitor.py" "$ROOTFS/opt/mihomo-gateway/monitor.py"
install -m 0755 "$ROOT/gateway/app/discover.py" "$ROOTFS/opt/mihomo-gateway/discover.py"
install -m 0755 "$ROOT/gateway/app/traffic.py" "$ROOTFS/opt/mihomo-gateway/traffic.py"
install -m 0644 "$ROOT/gateway/app/web/index.html" "$ROOTFS/opt/mihomo-gateway/web/index.html"
install -m 0755 "$ROOT/gateway/scripts/mihomo-gateway-firewall" "$ROOTFS/usr/local/sbin/mihomo-gateway-firewall"
install -m 0755 "$ROOT/gateway/scripts/mihomo-gateway-backup" "$ROOTFS/usr/local/sbin/mihomo-gateway-backup"
install -m 0755 "$ROOT/gateway/scripts/mihomo-gateway-update-lists" "$ROOTFS/usr/local/sbin/mihomo-gateway-update-lists"
install -D -m 0644 "$ROOT/gateway/config/smartdns-mihomo.conf" "$ROOTFS/etc/smartdns/smartdns.conf"
install -m 0755 "$ROOT/scripts/setup-preinstalled-gateway.sh" "$ROOTFS/usr/local/sbin/mihomo-gateway-setup"
install -m 0644 "$ROOT/examples/settings.example.json" "$ROOTFS/usr/share/mihomo-gateway/settings.example.json"
install -m 0644 "$ROOT/gateway/config/mihomo-gateway-logrotate" "$ROOTFS/etc/logrotate.d/mihomo-gateway"
install -D -m 0644 "$ROOT/gateway/config/mihomo-journald.conf" "$ROOTFS/etc/systemd/journald.conf.d/mihomo-gateway.conf"
install -m 0644 "$ROOT/gateway/config/99-mihomo-gateway.conf" "$ROOTFS/etc/sysctl.d/99-mihomo-gateway.conf"
cp "$ROOT/gateway/systemd/"* "$ROOTFS/etc/systemd/system/"
chroot "$ROOTFS" python3 -m py_compile /opt/mihomo-gateway/gateway.py /opt/mihomo-gateway/monitor.py /opt/mihomo-gateway/discover.py
chroot "$ROOTFS" python3 -m py_compile /opt/mihomo-gateway/traffic.py
chroot "$ROOTFS" sh -n /usr/local/sbin/mihomo-gateway-setup
chroot "$ROOTFS" sh -n /usr/local/sbin/mihomo-gateway-update-lists
printf '%s\n' "$VERSION" > "$ROOTFS/etc/mihomo-gateway/release-version"

# The paired VM is customized offline using packages resolved in this chroot.
if [ -n "${PACKAGE_BUNDLE:-}" ]; then
  chroot "$ROOTFS" dpkg-query -W -f="\${binary:Package}\n" > "$ROOTFS/tmp/gateway-packages"
  chroot "$ROOTFS" sh -c 'xargs apt-get -y --download-only --reinstall install qemu-guest-agent < /tmp/gateway-packages'
  mkdir -p "$(dirname "$PACKAGE_BUNDLE")"
  tar --exclude=lock --exclude=partial -cf "$PACKAGE_BUNDLE" -C "$ROOTFS/var/cache/apt/archives" .
fi

printf 'mihomo-gateway\n' > "$ROOTFS/etc/hostname"
: > "$ROOTFS/etc/machine-id"
rm -f "$ROOTFS/var/lib/dbus/machine-id" "$ROOTFS/etc/ssh/ssh_host_"*
rm -f "$ROOTFS/usr/sbin/policy-rc.d"
chroot "$ROOTFS" apt-get clean
rm -rf "$ROOTFS/var/lib/apt/lists/"* "$ROOTFS/var/cache/apt/archives/"* "$ROOTFS/tmp/"* "$ROOTFS/var/tmp/"*
unmount_rootfs

install -d -m 0755 "$(dirname -- "$OUTPUT")"
tar --numeric-owner --xattrs --acls --one-file-system \
  -I 'zstd -19 -T0' -cpf "$OUTPUT" -C "$ROOTFS" .

echo "Built PVE Debian 13 LXC template $VERSION: $OUTPUT"
