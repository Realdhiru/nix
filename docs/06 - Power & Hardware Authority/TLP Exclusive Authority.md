---
title: TLP Exclusive Authority
tags: [power, tlp, asus, hardware, battery, governance]
---

# TLP Exclusive Authority: Single Source of Truth for Power

Power management on Linux laptops frequently suffers from daemon conflicts:
- `power-profiles-daemon` attempts to control ACPI platform profiles.
- Manufacturer daemons (like `asusd`) attempt to throttle CPU clocks and adjust fan profiles.
- Desktop environments attempt to manage sleep and screen dimming timers.

In `modules/system/power.nix`, we established **TLP 1.10.2 as the sole, authoritative hardware power governor**.

---

## 1. Deconflicting the Power Architecture

To eliminate conflicting hardware instructions, competing daemons are either disabled or strictly constrained:

- **`power-profiles-daemon`**: Completely masked and disabled.
- **`asusd`**: Stripped of power profile switching authority. In `asusd.ron`, `change_platform_profile_on_battery` and `change_platform_profile_on_ac` are locked to `false`. `asusd.service` is enabled strictly to enforce the **80% battery charge ceiling** (`charge_control_end_threshold = 80`).
- **TLP 1.10.2**: Exclusively manages CPU scaling governors, Energy Performance Preferences (EPP), Intel Turbo Boost, and PCIe Active State Power Management (ASPM).

---

## 2. Profiles (TLP: performance = _ON_AC, balanced = _ON_BAT, power-saver = _ON_SAV)

On AC the desktop always selects Performance; unplugging switches to Balanced.

| Setting | Performance (AC) | Balanced (battery) | Power Saver |
| :--- | :--- | :--- | :--- |
| Platform profile | `performance` | `balanced` | `quiet` |
| EPP | `performance` | `balance_power` | `power` |
| Turbo / HWP dyn boost | 1 / 1 | 1 / 0 | 0 / 0 |
| Max perf | 100% | 100% | 60% |
| iGPU (MHz) | stock | 300–1100 | stock |
| PCIe ASPM | `default` | `powersupersave` | `powersupersave` |
| Wi-Fi power save | off | on | on |

### Rationale
Balanced keeps Turbo (race-to-sleep: finish bursts fast, return to deep C-states) but biases the hardware toward efficiency with `balance_power`, no I/O-wait boosting, and a capped iGPU. Power Saver adds the firmware `quiet` profile (lower package power limits) and drops Turbo. Set `user.power.balancedBatteryFirst = false` to return Balanced to the older `balance_performance` tuning if 2.8K compositing stutters on battery.

## Related Nodes
- [[Race-to-Sleep Strategy]]
- [[ASUS Hardware Quirks]]
- [[Coffee Mode]]
