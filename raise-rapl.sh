#!/bin/sh
# Lift Intel RAPL power limits on AC for ASUS Vivobook K3502ZA (i5-12500H).
#
# Bug being fixed: when the laptop is booted on battery, the EC writes a
# 15 W / 20 W MMIO RAPL limit. Plugging AC in later does NOT trigger the EC
# to rewrite it, so the CPU stays hard-capped at 15 W sustained.
#
# MMIO RAPL takes precedence over MSR RAPL on Alder Lake. We rewrite both
# planes to the values ASUS firmware itself uses on a fresh-AC-boot:
#   PL1 (long_term)  = 45 W   — matches Intel i5-12500H PBP
#   PL2 (short_term) = 80 W   — ASUS chassis default (Intel MTP ceiling is 95 W)
#
# On battery: this script is a no-op so TLP's battery profile is preserved.

set -e

ON_AC=0
for f in /sys/class/power_supply/A*/online; do
    [ -f "$f" ] && [ "$(cat "$f")" = "1" ] && ON_AC=1
done
[ "$ON_AC" = "1" ] || exit 0

PL1_UW=45000000
PL2_UW=80000000

for plane in /sys/class/powercap/intel-rapl/intel-rapl:0 \
             /sys/class/powercap/intel-rapl-mmio/intel-rapl-mmio:0; do
    [ -d "$plane" ] || continue
    [ -w "$plane/constraint_0_power_limit_uw" ] && echo "$PL1_UW" > "$plane/constraint_0_power_limit_uw" || true
    [ -w "$plane/constraint_1_power_limit_uw" ] && echo "$PL2_UW" > "$plane/constraint_1_power_limit_uw" || true
done
