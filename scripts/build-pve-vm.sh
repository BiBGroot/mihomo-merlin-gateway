#!/bin/sh
set -eu

VERSION=${1:?usage: build-pve-vm.sh VERSION LXC_TEMPLATE OUTPUT_QCOW2}
TEMPLATE=${2:?set LXC_TEMPLATE}
OUTPUT=${3:?set OUTPUT_QCOW2}
ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
BASE_URL=https://cloud.debian.org/images/cloud/trixie/latest
BASE=debian-13-genericcloud-amd64.qcow2
MIRROR_IP=$(getent ahostsv4 deb.debian.org | awk 'NR == 1 { print $1 }')
SECURITY_IP=$(getent ahostsv4 security.debian.org | awk 'NR == 1 { print $1 }')
if [ -z "$MIRROR_IP" ] || [ -z "$SECURITY_IP" ]; then
  echo 'Cannot resolve Debian mirrors on build host' >&2
  exit 1
fi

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
sed -i '/# mihomo-image-build$/d' /etc/hosts
EOF

export LIBGUESTFS_BACKEND=direct
qemu-img resize "$WORK/$BASE" 16G
virt-customize --format qcow2 -a "$WORK/$BASE" --memsize 2048 --smp 2 \
  --hostname mihomo-gateway \
  --append-line "/etc/hosts:$MIRROR_IP deb.debian.org # mihomo-image-build" \
  --append-line "/etc/hosts:$SECURITY_IP security.debian.org # mihomo-image-build" \
  --write '/usr/sbin/policy-rc.d:#!/bin/sh
exit 101
' --chmod 0755:/usr/sbin/policy-rc.d \
  --install ca-certificates,curl,dnsutils,gunicorn,iproute2,iptables,logrotate,nmap,nftables,openssh-server,openssl,procps,python3,python3-flask,python3-yaml,smartdns,tcpdump,qemu-guest-agent \
  --tar-in "$WORK/payload.tar:/" --run "$WORK/prepare.sh" --no-logfile

mkdir -p "$(dirname "$OUTPUT")"
qemu-img convert -c -O qcow2 "$WORK/$BASE" "$OUTPUT"
qemu-img check "$OUTPUT"
for file in gateway.py monitor.py traffic.py web/index.html; do
  expected=$(sha256sum "$ROOT/gateway/app/$file" | cut -d ' ' -f 1)
  actual=$(virt-cat --format qcow2 -a "$OUTPUT" "/opt/mihomo-gateway/$file" | sha256sum | cut -d ' ' -f 1)
  [ "$actual" = "$expected" ] || { echo "VM source mismatch: $file" >&2; exit 1; }
done
echo "Built Debian 13 PVE VM image $VERSION: $OUTPUT"
