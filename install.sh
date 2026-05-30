#!/bin/sh
# Install the raise-rapl fix. Run as root.
set -e

DIR="$(cd "$(dirname "$0")" && pwd)"

install -m 755 "$DIR/raise-rapl.sh"        /usr/local/sbin/raise-rapl.sh
install -m 644 "$DIR/raise-rapl.service"   /etc/systemd/system/raise-rapl.service
install -m 644 "$DIR/99-raise-rapl.rules"  /etc/udev/rules.d/99-raise-rapl.rules

systemctl daemon-reload
udevadm control --reload-rules
systemctl enable --now raise-rapl.service

echo
echo "Installed. Verify with:"
echo "  systemctl status raise-rapl.service --no-pager"
echo "  grep . /sys/class/powercap/intel-rapl-mmio/intel-rapl-mmio:0/constraint_{0,1}_power_limit_uw"
