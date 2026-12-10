# Historical Debugging & Troubleshooting Knowledge Base

A chronological, categorized index of all system and rice issues resolved in this repository, their root causes, and exact architectural solutions.

---

## 1. Display, Monitors & Compositor

> [!TIP]
> For active diagnosis and runbooks covering external displays, docks, mirroring, and per-output wallpapers, consult [`docs/monitors_troubleshooting.md`](file:///home/realdhiru/nix/docs/monitors_troubleshooting.md).


### ASUS OLED Brightness Fn Keys Unresponsive Post-Hibernate
- **Symptom:** After critical-battery hybrid-sleep or resume, Fn brightness keys stop delivering ACPI events to Hyprland.
- **Root Cause:** Kernel auxiliary video bus driver (`acpi.video_bus.0`) stalls ACPI notifications across low-power transitions.
- **Solution:** Rebind the driver via systemd hook in [`hosts/nixos/system.nix`](file:///home/realdhiru/nix/hosts/nixos/system.nix):
  `echo acpi.video_bus.0 > /sys/bus/auxiliary/drivers/video/unbind` followed by `bind`.

### Intel Iris Xe KMS Mode-Switch Delay & OEM Splash Double-Flash
- **Symptom:** Flickering mode-switch delay between UEFI boot and login manager; ASUS OEM splash renders twice.
- **Root Cause:** Late modesetting inside stage 2 userspace, and kernel re-rendering ACPI BGRT bitmap during handover.
- **Solution:** In [`hosts/nixos/system.nix`](file:///home/realdhiru/nix/hosts/nixos/system.nix) & [`modules/system/boot.nix`](file:///home/realdhiru/nix/modules/system/boot.nix):
  - Add `i915` to `boot.initrd.kernelModules` for early KMS in stage 1 initrd.
  - Pass `bgrt_disable`, `video=efifb:nobgrt`, and `fbcon=nodefer` to suppress double splash rendering.

### Ly Display Manager Crash & Stale Session Logs
- **Symptom:** Display manager held by network units; unmanaged `~/ly-session.log` created in `$HOME`.
- **Root Cause:** Default `display-manager.service` was serialized behind `network.target`; legacy Ly session log setting defaulted to creating a local file.
- **Solution:** In [`modules/system/services.nix`](file:///home/realdhiru/nix/modules/system/services.nix):
  - Decoupled `systemd-user-sessions` to only wait on `remote-fs.target` and `nss-user-lookup.target`.
  - Set `services.displayManager.ly.settings.session_log = null;` to defer all logging to `journalctl`.

---

## 2. Audio & Media

### MPV Local Media MPRIS Signals Missing
- **Symptom:** Local media played in `mpv` failed to appear in TopBar and Music popup.
- **Root Cause:** `mpv` requires `mpvScripts.mpris` plugin; static out-of-store symlinks in `~/.config/mpv/scripts/` break when old Nix store paths are garbage-collected.
- **Solution:** Added declarative symlink in [`home.nix`](file:///home/realdhiru/nix/home.nix):
  `xdg.configFile."mpv/scripts/mpris.so".source = "${pkgs.mpvScripts.mpris}/share/mpv/scripts/mpris.so";`.

### EasyEffects Daemon Lifecycle & Preset Handoff
- **Symptom:** Spawning EasyEffects inside scripts caused daemon exits or duplicated processes.
- **Root Cause:** EasyEffects presets live in `~/.local/share/easyeffects/output` (not `~/.config`); daemon must be single-instance.
- **Solution:** Managed via Home Manager `services.easyeffects.enable = true;`. Scripts only trigger `easyeffects --load-preset <preset>` via D-Bus handoff.

---

## 3. Power, Battery & Thermals

### High Battery Power Draw (~18W) & CPU Frequency Spikes
- **Symptom:** Excessive battery drain and fan noise during light idle workloads.
- **Root Cause:** ASUS platform profile and energy performance preference (EPP) were fighting; CPU governor was pinned to performance.
- **Solution:** In [`modules/system/power.nix`](file:///home/realdhiru/nix/modules/system/power.nix):
  - TLP 1.10.2 established as sole hardware authority; `asusd` restricted to 80% charge threshold.
  - Locked Balanced profile: `CPU_ENERGY_PERF_POLICY_ON_BAT = "balance_power"`, `CPU_BOOST_ON_BAT = 0`, `PLATFORM_PROFILE_ON_BAT = "balanced"`, `PCIE_ASPM_ON_BAT = "powersupersave"`.
  - Enabled Intel framebuffer compression: `boot.kernelParams = [ "i915.enable_fbc=1" ]` (saves ~2.2 GB/s memory bandwidth on 2.8K 120Hz OLED).

### EPP Writes Refused (EBUSY)
- **Symptom:** Manual writes to `/sys/devices/system/cpu/cpu*/power/energy_perf_bias` failed with `Device or resource busy`.
- **Root Cause:** Intel P-State driver refuses EPP adjustments while CPU governor is set to `performance`.
- **Solution:** TLP owns EPP and keeps `scaling_governor = powersave` (intel_pstate HWP) on every profile, so EPP writes always succeed.

### Focus Daemon Battery Wakeups
- **Symptom:** Battery discharge interrupted every second.
- **Root Cause:** `focus_daemon.py` was calling `pgrep -x hyprlock` inside its 1-second main loop (3,600 fork/exec calls per hour).
- **Solution:** Replaced external shell call with direct zero-fork in-process IPC query against hyprland socket.

---

## 4. Hardware Quirks & WebCam

### Internal Camera (Disabled)
- **Observed issue:** The internal camera (`3277:0022`) does not work. PERSONAL.md records the fault as physical (hinge ribbon cable).
- **Current configuration:** a udev rule in `hosts/nixos/system.nix` sets `authorized=0`, so the camera is unpowered instead of drawing power all the time. `modules/home/audio.nix` also disables WirePlumber's `libcamera` monitor.
- **To use it again:** remove the udev rule, then `echo 1 > /sys/bus/usb/devices/<port>/authorized`.

### Wi-Fi Hotspot Beside the Wi-Fi Client
- **Limit:** `iw list` allows one channel for managed + AP (`#channels <= 1`). The AP must use the client's channel. A client on a DFS or no-IR channel cannot host an AP.
- **Setup:** `modules/system/hotspot.nix` runs hostapd on a virtual `ap0` on the same phy. It uses a normal AP when the client's channel is usable, otherwise a P2P-GO (managed + P2P-GO allows two channels).
- **Wi-Fi drop:** the nixpkgs wpa_supplicant udev rule restarted wpa_supplicant whenever a wlan netdev was added or removed, which dropped `wlo1` when `ap0` was created. `99-zz-hotspot-ap0.rules` replaces the pending action for `ap0` only.
- **Channel check:** `iw` prints `5745.0 MHz [149]`. The usable-channel check must accept the `.0`. Without it every start fell back to channel 6 and hostapd failed with `Failed to set beacon parameters`.
- **Settings folder:** `/var/lib/wifi-hotspot` is `root:wifi-hotspot 0770`, owned by tmpfiles. `StateDirectory=` resets it to `root:root`, so the unit does not use it. The start script repairs owner and mode.
- **NetworkManager shared mode** (Ethernet or USB sharing) is separate and still uses the global DNS/DHCP firewall rules.

---

## 5. QuickShell & Desktop Widgets

### Double-Scaling Clipping in Popups
- **Symptom:** Popups clipped content off-screen on HiDPI displays.
- **Root Cause:** Passing `Config.masterWidth` to popup `Scaler` caused multiplication (`1.33x * 1.33x = 1.77x`).
- **Solution:** All popup `Scaler` instances must bind `currentWidth: Screen.width` (single-pass reference).

### Ghost Workspaces Visible After Windows Closed
- **Symptom:** TopBar workspaces remained rendered after windows were moved or killed.
- **Root Cause:** Cached JSON snapshot contained `windows > 0` before QuickShell C++ ObjectModel settled.
- **Solution:** Switched to live `Hyprland.toplevels` and `ws.toplevels.count` evaluation wrapped in `Qt.callLater`.

### Screen Blinking During Hyprland Config Reload
- **Symptom:** Running `reload.sh` killed QuickShell processes and caused desktop black flash.
- **Root Cause:** Destructive `pkill -f Shell.qml` unmapped Wayland surfaces.
- **Solution:** Removed destructive pkill from standard reloads; QuickShell remains resident across `hyprctl reload`.

---

## 6. System Safety & Packaging

### i915 GPU Hang Rollback Architecture
- **Symptom:** Bad system updates could cause silent compositor GPU hangs, stranding the session.
- **Solution:** All rebuilds route through [`modules/home/shell.nix`](file:///home/realdhiru/nix/modules/home/shell.nix) `rebuild()`:
  - Automates git commit and records previous known-good generation.
  - Gated switch: executes [`scripts/health-check.sh`](file:///home/realdhiru/nix/scripts/health-check.sh) (checks Hyprland alive + isolated foot GPU-hang probe).
  - Auto-rolls back to prior generation on failure, keeping failed generation in bootloader for debugging.

### Standalone AppImage Execution on NixOS
- **Symptom:** Running `.AppImage` files failed with `No such file or directory` (hardcoded `/lib64/ld-linux-x86-64.so.2`).
- **Solution:** Enabled `programs.appimage.enable = true;` and `programs.appimage.binfmt = true;` in [`modules/system/packages.nix`](file:///home/realdhiru/nix/modules/system/packages.nix).
