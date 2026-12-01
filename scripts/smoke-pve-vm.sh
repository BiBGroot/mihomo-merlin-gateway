#!/bin/sh
set -eu
IMAGE=$(realpath "${1:?usage: smoke-pve-vm.sh IMAGE_QCOW2}")
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
cat > "$WORK/user-data" <<'EOF'
#cloud-config
users: []
ssh_pwauth: false
disable_root: true
runcmd:
  - [sh, -c, 'python3 -m py_compile /opt/mihomo-gateway/gateway.py /opt/mihomo-gateway/traffic.py && test -x /usr/local/sbin/mihomo-gateway-setup && /usr/local/bin/mihomo -v && printf "GATEWAY_VM_SMOKE_OK\n" > /root/vm-smoke-ok']
power_state:
  mode: poweroff
  timeout: 30
  condition: true
EOF
printf 'instance-id: gateway-smoke\nlocal-hostname: gateway-smoke\n' > "$WORK/meta-data"
cloud-localds "$WORK/seed.img" "$WORK/user-data" "$WORK/meta-data"
qemu-img create -f qcow2 -F qcow2 -b "$IMAGE" "$WORK/overlay.qcow2"
result=0
timeout 300 qemu-system-x86_64 -accel tcg -m 1536 -smp 2 -nographic -no-reboot \
  -nic none -drive "file=$WORK/overlay.qcow2,format=qcow2,if=virtio" \
  -drive "file=$WORK/seed.img,format=raw,if=virtio,readonly=on" > "$WORK/boot.log" 2>&1 || result=$?
cat "$WORK/boot.log"
[ "$result" -eq 0 ] || { echo "VM boot failed or timed out: $result" >&2; exit 1; }
LIBGUESTFS_BACKEND=direct virt-cat --format=qcow2 -a "$WORK/overlay.qcow2" /root/vm-smoke-ok | grep -qx 'GATEWAY_VM_SMOKE_OK'
