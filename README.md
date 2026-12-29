# ❄️ NixOS + Hyprland Desktop

<div align="center">

[![NixOS](https://img.shields.io/badge/NixOS-Unstable-blue?style=for-the-badge&logo=nixos&logoColor=white)](https://nixos.org)
[![Hyprland](https://img.shields.io/badge/Hyprland-Wayland-00B4D8?style=for-the-badge&logo=hyprland&logoColor=white)](https://hyprland.org)
[![QuickShell](https://img.shields.io/badge/UI-QuickShell_(QML)-8338EC?style=for-the-badge)](https://git.outfoxxed.me/outfoxxed/quickshell)
[![Theming](https://img.shields.io/badge/Theme-Wallust-FF006E?style=for-the-badge)](https://codeberg.org/explosion-mental/wallust)
[![Flakes](https://img.shields.io/badge/Config-Nix_Flakes-52B788?style=for-the-badge&logo=nixos)](https://wiki.nixos.org/wiki/Flakes)
[![License: GPL-3.0-or-later](https://img.shields.io/badge/License-GPL--3.0--or--later-blue.svg?style=for-the-badge)](LICENSE)

<p align="center">
  A declarative Wayland desktop for NixOS, Hyprland, and custom QuickShell widgets. Hardware facts are isolated per host; the current flake targets x86_64-linux.
</p>

</div>

---

## 🌟 QuickShell Desktop Widgets & Features

Custom QML widgets built natively on [QuickShell](https://git.outfoxxed.me/outfoxxed/quickshell), driven by Wayland events with bounded sampling for live statistics:

Demo recordings are being re-made and will be added here.

- **Wallpaper Picker & Downloader**: 3D parallax carousel with wallpaper browsing, favorites tracking (`\`), online search and download, and instant switching.
- **Network Manager**: radial interface for Wi-Fi, Ethernet, Bluetooth, and hotspot management.
- **Media Player & Equalizer**: vinyl playback animation, MPRIS controls, and a native 10-band PipeWire DSP equalizer.
- **Monitor Control**: resolution, scaling, rotation, and refresh rate controls.
- **Calendar & Weather**: TopBar clock expansion with weather, forecast, calendar, and fastfetch.
- **Screen Time**: per-app usage tracking, daily screen time charts, and focus timer.
- **Clipboard Manager**: clipboard history with image previews, text snippets, and search.
- **App Launcher**: Fuzzel launcher with fuzzy matching and custom icon theme.
- **Instant File Search**: Fuzzel-powered file search with directory navigation.
- **Included Starter Apps** (`modules/system/apps.nix`): Chromium, OnlyOffice, OpenCode, Gram, Loupe, Okular, and mpv (core plumbing stays in `modules/system/packages.nix`; personal apps go in `~/user.<username>/user.nix`).

<sub>Wallpapers available in [Realdhiru/wallps](https://github.com/Realdhiru/wallps). Base widgets adapted from [ilyamiro/serpantinum](https://github.com/ilyamiro/serpantinum). System idles at <b>~2 GB RAM</b> with compositor, blur shaders, wallpaper engine, and QuickShell running.</sub>

---

## 🛠️ Software Stack

| Component | Software | Description |
| :--- | :--- | :--- |
| **OS & Packages** | [NixOS](https://nixos.org) (Unstable) + [Flakes](https://wiki.nixos.org/wiki/Flakes) | Atomic, fully declarative system configuration with automated rollback gates |
| **Compositor** | [Hyprland](https://hyprland.org) | Wayland dynamic compositor with continuous scrolling ribbon (`scrolling.lua`) & Dwindle mode (`SUPER + F10`); `SUPER + SHIFT + arrows` resize columns, `SUPER + Home/End/BackSpace` move the view |
| **Desktop Shell** | [QuickShell](https://git.outfoxxed.me/outfoxxed/quickshell) (Qt6 / QML) | Event-driven UI with exclusive focus grab (`WlrKeyboardFocus`); FocusTime and battery audit use bounded sampling |
| **Theming** | [Wallust](https://codeberg.org/explosion-mental/wallust) | Sub-millisecond wallpaper-derived color extraction across UI, terminals & GTK |
| **Audio Engine** | [PipeWire](https://pipewire.org) (`filter-chain`) | Low-latency audio routing with 10-band C DSP equalizer, spectral vocal subtraction LADSPA plugin, & smart volume ceilings |
| **Power Engine** | [TLP 1.10.2](https://linrunner.de/tlp/) | Firmware battery threshold (80%), TLP-owned profiles, deep C-states, & 802.11 Wi-Fi power-save |
| **Launchers** | [Fuzzel](https://codeberg.org/dnkl/fuzzel) | Frosted glass app launcher, instant file search & emoji/glyph picker |

---

## ⌨️ Desktop Keybindings

Standardized keybind conventions organized into distinct functional tiers:

| Tier | Keybinding | Action |
| :--- | :--- | :--- |
| **Daily Core** | `SUPER + A` / `SUPER + SPACE` | App Launcher / Instant File Search |
| | `SUPER + T` / `SUPER + B` / `SUPER + E` / `SUPER + C` | Terminal (Alacritty) / Browser / File Manager / Editor |
| | `SUPER + Q` | Close focused window gracefully (`Actions::closeWindow`) |
| | `SUPER + F10` | Toggle dual layout (Dwindle $\leftrightarrow$ Continuous Scrolling Ribbon) |
| **Daily Widgets** | `SUPER + N` / `SUPER + U` / `SUPER + V` / `SUPER + M` / `SUPER + F` | Toggle Network / Battery / Clipboard / Music / Focus Timer |
| | `SUPER + L` | Cycle theme mode (`auto` ↔ `light` / `glass`) |
| **Secondary Widgets** | `SUPER + SHIFT + W` / `SUPER + SHIFT + N` / `SUPER + SHIFT + M` / `SUPER + SHIFT + A` | Toggle Wallpaper Picker / Calendar / Display Manager / Sunset Tint |
| | `SUPER + SHIFT + X` | Fast offline OCR region capture to clipboard |
| | `\` (in Wallpaper Picker) | Toggle favorite wallpaper |
| **Hardware & System** | `SUPER + F1` / `F2` / `F3` | Toggle Solid / Coffee Mode / QuickShell |
| | `SUPER + R` | Reload Compositor, QuickShell, and Theme |

---

## Installation

### Requirements
- NixOS (`nixos-unstable`, flakes enabled). The default flake output targets `x86_64-linux` with UEFI (`systemd-boot` in `modules/system/boot.nix`); other architectures or bootloaders can import `nixosModules.default` and override `boot.loader`.
- Existing desktops (KDE Plasma, GNOME, etc.) can stay installed alongside this config — `tuigreet` replaces the display manager and lets you choose any installed session at login.

### Fresh install or migration
```bash
git clone https://github.com/Realdhiru/nix.git ~/nix
cd ~/nix
./scripts/install.sh
```
`~/nix` stays untouched. `install.sh` creates `~/user.<username>/` (`flake.nix`, `hardware-configuration.nix`, `hardware.nix`, `user.nix`, `hypr.lua`), or restores an existing one with `./scripts/install.sh --from ~/user.<username>`.

Flags: `--from DIR --dir DIR --host --user --name --gpu --timezone --locale --layout --refresh-ac --refresh-battery --windows --asus --yes --no-switch`. Defaults are auto-detected (GPU, timezone, keyboard layout, Windows dual boot, ASUS hardware); refresh rates default to `60 Hz`.

Reboot after switching, pick your session in `tuigreet`, then press `SUPER + SHIFT + W` to select a wallpaper from `~/Pictures/Wallpapers/`.

### Hardware support

`modules/` and `dotfiles/` contain no hardcoded device names. Internal panel, battery, keyboard backlight, and audio devices are discovered at runtime; machine overrides live in `~/user.<username>/hardware.nix`.

| Target | Status |
| :--- | :--- |
| Intel | Tested daily |
| AMD | Supported, untested on hardware |
| NVIDIA | Experimental |
| Hybrid laptops | Uses integrated GPU |
| Non-`x86_64` / BIOS | Not configured by default (`boot.nix` uses `systemd-boot`) |

---

## Customization & Multi-User

- **Personal config**: edit `~/user.<username>/user.nix` (apps/accounts), `hardware.nix` (machine quirks), and `hypr.lua` (`~/.config/hypr-personal/init.lua`). Defaults live in [`lib/defaults.nix`](lib/defaults.nix).
- **Multi-user**: add accounts under `desktop.users.<name>` (per-user `admin`, `settings`, `homeModules`); `tuigreet` presents a user menu at login.
- **Settings**: `desktop.gpu` (`none`, `intel`, `amd`, `nvidia`), `desktop.refreshRate`, `power.platformProfiles` (AC Performance, battery Balanced, Power Saver; 80% charge threshold), and `audio.{quantum,minQuantum,maxQuantum,headroom}` (`null` keeps stock PipeWire; keep `~/.config/{pipewire,wireplumber}` Nix-managed).
- **As a NixOS module**: import `nixosModules.default` and set `desktop.users` / `desktop.settings`, `desktop.gpu`, and `desktop.personalDir`.
- **Fonts, wallpapers & state**: fonts come from [`modules/system/fonts.nix`](modules/system/fonts.nix) (`Theme.fontMono`, `Theme.fontIcon`), wallpapers live in `~/Pictures/Wallpapers/`, and persistent runtime state (`settings.json`, modes, screen time) lives in `~/.local/state/desktop/`.
- **How wallpapers work** (`SUPER + SHIFT + W`):
  - `~/Pictures/Wallpapers/db/` is the sorted library: ordered Videos → GIFs → static images, then 8 Oklab colour tags (`Red`, `Amber`, `Green`, `Teal`, `Blue`, `Purple`, `White`, `Black`), then hue (greys last) or lightness. Press `\` to favorite.
  - Drop any file into `~/Pictures/Wallpapers/` (outside `downloads/`) to add it: `watcher.sh` + `ingest.sh` detect its colour, rename it `<theme>-<name>.<ext>`, move it into `db/`, and index it automatically (duplicate bytes are trashed, favorites stay linked).
  - Picker **Search** pulls Wallhaven (`1920x1080+` Photos), DeviantArt RSS (animated landscape GIFs), and DesktopHut (1080p/4K MP4 Videos), saving downloads untouched in `~/Pictures/Wallpapers/downloads/` with `<query>-<id>.<ext>` names (`Delete` in Search removes them). Move a file from `downloads/` into `~/Pictures/Wallpapers/` to auto-sort it into `db/`.
- **Recovery**: bad builds do not activate; failed health checks auto-rollback. Manual rollback: `sudo nixos-rebuild switch --rollback --flake ~/user.<username>#<host>` (details: [`docs/flow.md`](docs/flow.md)).

---

## 🧭 System Commands

| Command | Description |
| :--- | :--- |
| `rebuild "msg"` | Builds, switches, health-checks (auto-rollback on failure), then commits with your message |
| `update` | Pulls `~/nix`, updates flake inputs in your personal flake (inheriting `distro/nixpkgs`), and rebuilds |
| `clean` | Safely removes unpinned system store paths older than 14 days |
| `gens` | Lists system boot generations with active markers |
| `pin-stable` | Pins the current generation so garbage collection never deletes it |
| `af` / `ff` | Terminal fetchers (`anifetch` / `fastfetch`) |

---

## 📚 System Documentation

Architecture, hardware notes, and recovery specs documented in [`docs/`](docs/):

| Area | Document | Focus |
| :--- | :--- | :--- |
| 🏛️ **Architecture** | [`docs/system.md`](docs/system.md) | Flake topology, QuickShell, Wallust, PipeWire, TLP, Hyprland |
| 🚀 **Installation** | [`docs/installation.md`](docs/installation.md) | Stock NixOS setup, `install.sh` options, first login |
| 🛡️ **Recovery** | [`docs/flow.md`](docs/flow.md) | Rebuild gate, automatic rollback, emergency recovery |

---

## 📜 License

Licensed under the [GNU General Public License v3.0 or later](LICENSE) (`GPL-3.0-or-later`).
