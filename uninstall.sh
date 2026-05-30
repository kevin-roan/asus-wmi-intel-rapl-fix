#!/bin/sh
# Remove the raise-rapl fix. Run as root.
# After this, MMIO RAPL goes back to whatever the EC sets at boot
# (i.e. the original buggy behavior when booting on battery).
set -e

systemctl disable --now raise-rapl.service 2>/dev/null || true
rm -f /etc/systemd/system/raise-rapl.service \
      /usr/local/sbin/raise-rapl.sh \
      /etc/udev/rules.d/99-raise-rapl.rules

systemctl daemon-reload
udevadm control --reload-rules

echo "Uninstalled. Reboot (or replug AC) to see firmware defaults."
