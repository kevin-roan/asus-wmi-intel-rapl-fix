# RAPL Fix for ASUS Vivobook K3502ZA (i5-12500H)

## Notice;

This implemenation triggers EC register writes, i am not responsible if something happens to your motherboard, after flashing this.
The processor supports overclocking it till 80W ( 45W is the cassiss limit by OEM ), i was able to get 67W on this machine for 20Seconds.

## TL;DR

**Bug**: Booting the laptop on battery leaves the CPU hard-capped at **15 W sustained** forever. Plugging AC in later does NOT lift the cap — the firmware never rewrites the MMIO RAPL register. Result: clocks pinned at ~1.7 GHz, package temps stuck under 60 °C even under full stress.

**Fix**: A small systemd service + udev rule that rewrites MMIO RAPL to the values ASUS firmware itself uses on a fresh AC-boot (PL1=45 W, PL2=80 W) whenever the laptop is on AC. On battery, it does nothing — TLP's battery profile is preserved.

## System

- **Laptop**: ASUS Vivobook K3502ZA
- **CPU**: 12th Gen Intel Core i5-12500H (Alder Lake, 4 P-cores + 8 E-cores, 16 threads)
- **OS**: Arch Linux, kernel `linux-zen`
- **Power daemon**: TLP 1.10.0 (no power-profiles-daemon, no thermald, no asusctl)

## Intel i5-12500H official spec

Source: [Intel ARK](https://www.intel.com/content/www/us/en/products/sku/96141/) / Notebookcheck

| Metric                     | Value       |
| -------------------------- | ----------- |
| Processor Base Power (PBP) | **45 W**    |
| Maximum Turbo Power (MTP)  | **95 W**    |
| Minimum Assured Power      | 35 W        |
| P-cores (max turbo)        | 4 × 4.5 GHz |
| E-cores (max turbo)        | 8 × 3.3 GHz |
| Tjmax                      | 100 °C      |

## Diagnosis

### Symptom

User reported: "boot laptop on battery, plug AC later → max performance reduced, temps cap at 60 °C even under stress --cpu 12". Booting _with_ AC plugged in works correctly.

### Investigation summary

| Check                       | Finding                                | Interpretation                  |
| --------------------------- | -------------------------------------- | ------------------------------- |
| `/etc/tlp.conf`             | AC settings already set to performance | TLP is not the cause            |
| `intel_pstate/no_turbo`     | 0                                      | Turbo allowed                   |
| `intel_pstate/max_perf_pct` | 100                                    | Not throttling at pstate level  |
| `platform_profile`          | `performance`                          | ACPI profile correct            |
| `scaling_governor`          | `performance`                          | OK                              |
| MSR RAPL PL1/PL2            | 45 W / 80 W                            | Looked correct                  |
| **MMIO RAPL PL1/PL2**       | **15 W / 20 W**                        | **← root cause**                |
| `package_throttle_count`    | 941 and rising under load              | Active package-power throttling |
| `sensors` under stress      | 62 °C, 1.7 GHz                         | Consistent with 15 W cap        |

### Root cause

On 12th-gen Intel (Alder Lake), there are **two RAPL control planes**:

1. **MSR RAPL** — the "polite" plane the OS reads/writes (`/sys/class/powercap/intel-rapl`).
2. **MMIO RAPL** — a memory-mapped plane the silicon actually enforces (`/sys/class/powercap/intel-rapl-mmio`). Takes precedence over MSR RAPL.

The ASUS embedded controller (EC) writes MMIO RAPL **once at boot**, based on the power source detected at that moment:

- Boot with AC → EC writes MMIO PL1 = 45 W (correct).
- Boot on battery → EC writes MMIO PL1 = **15 W** (battery-safe).

When AC is plugged in _after_ boot, the EC updates MSR RAPL and `platform_profile`, but **does not rewrite MMIO RAPL**. So MMIO stays at the 15 W value forever, and the chip is hard-capped regardless of governor, EPP, or any OS setting.

`asus_armoury` kernel driver logs `No matching power limits found for this system` — meaning the ASUS WMI driver has no PL profile entry for the K3502ZA, so there's no userspace path (e.g., asusctl) that can fix this without manual MMIO writes.

## Fix

A oneshot systemd service that writes the proper PL1/PL2 to **both** RAPL planes (MMIO is what matters; MSR is set too for completeness). A udev rule re-fires the service whenever the AC power_supply state changes.

| Component             | Path                                     | Role                                                              |
| --------------------- | ---------------------------------------- | ----------------------------------------------------------------- |
| `raise-rapl.sh`       | `/usr/local/sbin/raise-rapl.sh`          | Writes 45 W / 80 W to MSR + MMIO RAPL if on AC. No-op on battery. |
| `raise-rapl.service`  | `/etc/systemd/system/raise-rapl.service` | Oneshot, ExecStart runs the script. Enabled at boot.              |
| `99-raise-rapl.rules` | `/etc/udev/rules.d/99-raise-rapl.rules`  | Re-runs the service on AC plug/unplug.                            |

### Why these values

|                                         | PL1 sustained | PL2 burst  |
| --------------------------------------- | ------------- | ---------- |
| Intel chip spec                         | 45 W (PBP)    | 95 W (MTP) |
| ASUS K3502ZA firmware default on AC     | **45 W**      | **80 W**   |
| What this fix writes                    | **45 W**      | **80 W**   |
| Broken state (boot-on-battery, plug AC) | 15 W          | 20 W       |

These mirror ASUS's own fresh-AC-boot values exactly. No overclocking, no untested numbers.

## Install

```sh
sudo /home/xtan/Lxarn-xw/python/face-recognitions/rapl-fix/install.sh
```

Or manually:

```sh
sudo install -m 755 raise-rapl.sh       /usr/local/sbin/raise-rapl.sh
sudo install -m 644 raise-rapl.service  /etc/systemd/system/raise-rapl.service
sudo install -m 644 99-raise-rapl.rules /etc/udev/rules.d/99-raise-rapl.rules
sudo systemctl daemon-reload
sudo udevadm control --reload-rules
sudo systemctl enable --now raise-rapl.service
```

## Verify

```sh
systemctl status raise-rapl.service --no-pager
grep . /sys/class/powercap/intel-rapl-mmio/intel-rapl-mmio:0/constraint_{0,1}_power_limit_uw
```

Expected: PL1 = `45000000`, PL2 = `80000000`.

## Test (reproduce original bug to confirm fix)

1. Shut down fully (`sudo poweroff`).
2. Unplug AC.
3. Power on, boot to desktop on battery.
4. Plug AC in.
5. Wait ~2 seconds.
6. Run `./pl2-test.sh`.

Expected PkgWatt: **~67 W peak in first 2–4 s** (PL2 burst, thermal-limited from 80 W), settling to **~44 W after 25 s** (PL1 sustained).

If broken: PkgWatt stays under 20 W. If fixed: matches above.

## Verified behavior (post-fix, on test hardware)

### All-core load (`stress --cpu 12`)

| Phase          | Time     | PkgWatt   | PkgTmp | P-core MHz | E-core MHz |
| -------------- | -------- | --------- | ------ | ---------- | ---------- |
| Idle           | t<1 s    | ~4 W      | 70 °C  | —          | —          |
| PL2 burst peak | t=2–3 s  | **~67 W** | 92 °C  | ~3.7 GHz   | ~2.9 GHz   |
| Decay          | t=4–10 s | 57 → 51 W | 92 °C  | ~3.5 GHz   | ~2.7 GHz   |
| PL1 sustained  | t=25 s+  | **~44 W** | 92 °C  | ~3.1 GHz   | ~2.5 GHz   |

Why peak is 67 W and not 80 W: package hits 92 °C in ~2 seconds and the chassis cooling can't dissipate 80 W, so thermal management collapses draw. The 80 W PL2 setting is honored by the OS; the chassis is the actual ceiling. Improving cooling (repaste, cooling pad) could let it reach a true 80 W peak; PL1 = 45 W sustained is hard-set by EC.

### Single-thread load (`taskset -c 0 stress --cpu 1`)

P-core 0 hits **~4.3 GHz** (Intel spec max single-core: 4.5 GHz; the 200 MHz gap is thermal — 92 °C package depresses the V/F curve slightly).

## Uninstall

```sh
sudo /home/xtan/Lxarn-xw/python/face-recognitions/rapl-fix/uninstall.sh
```

After uninstall + reboot, MMIO RAPL returns to firmware defaults (i.e., the buggy behavior on boot-on-battery returns).

## Files in this folder

| File                  | Purpose                                           |
| --------------------- | ------------------------------------------------- |
| `README.md`           | This document                                     |
| `raise-rapl.sh`       | The fix script                                    |
| `raise-rapl.service`  | Systemd unit                                      |
| `99-raise-rapl.rules` | Udev rule for AC plug/unplug                      |
| `install.sh`          | One-shot installer                                |
| `uninstall.sh`        | Remove everything                                 |
| `pl2-test.sh`         | All-core stress + turbostat (verifies PL1/PL2)    |
| `single-core-test.sh` | Single P-core stress (verifies turbo to 4.3+ GHz) |

## Useful commands cheat-sheet

```sh
# Live PkgWatt
sudo turbostat --quiet --show PkgWatt,CorWatt,PkgTmp,Bzy_MHz --interval 1

# Live RAPL energy (no root, manual)
while :; do E1=$(cat /sys/class/powercap/intel-rapl/intel-rapl:0/energy_uj); sleep 1; \
            E2=$(cat /sys/class/powercap/intel-rapl/intel-rapl:0/energy_uj); \
            echo "$(echo "scale=2; ($E2-$E1)/1000000" | bc) W"; done

# Current power limits (both planes)
grep . /sys/class/powercap/intel-rapl/intel-rapl:0/constraint_{0,1}_power_limit_uw
grep . /sys/class/powercap/intel-rapl-mmio/intel-rapl-mmio:0/constraint_{0,1}_power_limit_uw

# AC connected?
cat /sys/class/power_supply/A*/online

# Throttle counters (rising = active throttling)
cat /sys/devices/system/cpu/cpu0/thermal_throttle/package_throttle_count

# TLP status
tlp-stat -s
tlp-stat -p
```

## Notes

- TLP's `/etc/tlp.conf` is **unchanged**. Battery throttle (CPU_MAX_PERF_ON_BAT=75, CPU_BOOST_ON_BAT=0, etc.) is preserved deliberately — user wanted battery to remain power-saving.
- The fix does not touch MSR RAPL on battery, so TLP's battery EPP/governor changes still apply.
- If you ever install `asusctl` from AUR later, test that it doesn't fight this service. `asus_armoury` says no PL profile exists for K3502ZA, so likely safe.
- Kernel updates that change RAPL sysfs layout could break the script. Re-test after major kernel changes.
