#!/bin/sh
set -eu

VERSION=${1:?usage: build-pve-vm.sh VERSION LXC_TEMPLATE PACKAGE_BUNDLE OUTPUT_QCOW2}
TEMPLATE=${2:?set LXC_TEMPLATE}
PACKAGES=${3:?set PACKAGE_BUNDLE}
OUTPUT=${4:?set OUTPUT_QCOW2}
ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
BASE_URL=https://cloud.debian.org/images/cloud/trixie/latest
BASE=debian-13-genericcloud-amd64.qcow2

curl -fL --connect-timeout 15 --max-time 300 "$BASE_URL/$BASE" -o "$WORK/$BASE"
curl -fL --connect-timeout 15 --max-time 60 "$BASE_URL/SHA512SUMS" -o "$WORK/SHA512SUMS"
awk -v name="$BASE" '$2 == name || $2 == "*" name { print }' "$WORK/SHA512SUMS" > "$WORK/base.sha512"
[ -s "$WORK/base.sha512" ] || { echo 'Debian image checksum missing' >&2; exit 1; }
(cd "$WORK" && sha512sum -c base.sha512)

mkdir "$WORK/payload"
cat > "$WORK/files" <<'EOF'
./opt/mihomo-gateway
./etc/mihomo-gateway
./usr/local/bin/mihomo
./usr/local/sbin/mihomo-gateway-setup
./usr/local/sbin/mihomo-gateway-firewall
./usr/local/sbin/mihomo-gateway-backup
./usr/local/sbin/mihomo-gateway-update-lists
./usr/share/mihomo-gateway
./etc/smartdns/smartdns.conf
./etc/logrotate.d/mihomo-gateway
./etc/sysctl.d/99-mihomo-gateway.conf
./etc/systemd/journald.conf.d/mihomo-gateway.conf
EOF
for unit in "$ROOT"/gateway/systemd/*; do
  printf './etc/systemd/system/%s\n' "$(basename "$unit")" >> "$WORK/files"
done
tar --zstd -xf "$TEMPLATE" -C "$WORK/payload" -T "$WORK/files"
tar -cf "$WORK/payload.tar" -C "$WORK/payload" .

cat > "$WORK/install.sh" <<'EOF'
#!/bin/sh
set -eu
mkdir /tmp/gateway-install
for file in /tmp/gateway-debs/*.deb; do
  package=$(dpkg-deb -f "$file" Package)
  version=$(dpkg-deb -f "$file" Version)
  installed=$(dpkg-query -W -f='${Version}' "$package" 2>/dev/null || true)
  # Keep newer security updates already present in the official cloud image.
  if [ -n "$installed" ] && dpkg --compare-versions "$installed" ge "$version"; then
    continue
  fi
  ln -s "$file" "/tmp/gateway-install/$(basename "$file")"
done
DEBIAN_FRONTEND=noninteractive apt-get -y --no-download --no-install-recommends \
  -o Dpkg::Options::=--force-confnew install /tmp/gateway-install/*.deb
EOF

cat > "$WORK/prepare.sh" <<'EOF'
#!/bin/sh
set -eu
systemctl disable smartdns.service
systemctl enable qemu-guest-agent.service
python3 -m py_compile /opt/mihomo-gateway/gateway.py /opt/mihomo-gateway/monitor.py /opt/mihomo-gateway/discover.py /opt/mihomo-gateway/traffic.py
sh -n /usr/local/sbin/mihomo-gateway-setup
/usr/local/bin/mihomo -v
rm -f /usr/sbin/policy-rc.d
apt-get clean
rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*
cloud-init clean --logs --machine-id
rm -f /etc/ssh/ssh_host_*
rm -rf /tmp/gateway-debs /tmp/gateway-install
EOF

export LIBGUESTFS_BACKEND=direct
qemu-img resize "$WORK/$BASE" 16G
virt-customize --format qcow2 -a "$WORK/$BASE" --memsize 2048 --smp 2 --no-network \
  --hostname mihomo-gateway \
  --write '/usr/sbin/policy-rc.d:#!/bin/sh
exit 101
' --chmod 0755:/usr/sbin/policy-rc.d \
  --mkdir /tmp/gateway-debs --tar-in "$PACKAGES:/tmp/gateway-debs" \
  --run "$WORK/install.sh" \
  --tar-in "$WORK/payload.tar:/" --run "$WORK/prepare.sh" --no-logfile

mkdir -p "$(dirname "$OUTPUT")"
qemu-img convert -c -O qcow2 "$WORK/$BASE" "$OUTPUT"
qemu-img check "$OUTPUT"
mkdir "$WORK/verify"
virt-copy-out -a "$OUTPUT" /opt/mihomo-gateway "$WORK/verify"
for file in gateway.py monitor.py traffic.py web/index.html; do
  expected=$(sha256sum "$ROOT/gateway/app/$file" | cut -d ' ' -f 1)
  actual=$(sha256sum "$WORK/verify/mihomo-gateway/$file" | cut -d ' ' -f 1)
  [ "$actual" = "$expected" ] || { echo "VM source mismatch: $file" >&2; exit 1; }
done
echo "Built Debian 13 PVE VM image $VERSION: $OUTPUT"
