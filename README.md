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
| **Knowledge Base** | [Obsidian](https://obsidian.md) | Native Wayland markdown second-brain vault with interactive graph view |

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
| | `SUPER + L` | Toggle Light / Dark quickshell theme mode |
| **Secondary Widgets** | `SUPER + SHIFT + W` / `SUPER + SHIFT + N` / `SUPER + SHIFT + M` / `SUPER + SHIFT + A` | Toggle Wallpaper Picker / Calendar / Display Manager / Sunset Tint |
| | `SUPER + SHIFT + X` | Fast offline OCR region capture to clipboard |
| | `\` (in Wallpaper Picker) | Toggle favorite wallpaper |
| **Web Applications** | `SUPER + ALT + W` / `Y` / `C` / `A` / `N` / `D` | Launch WhatsApp / YouTube / ChatGPT / Claude / Notion / To-Do |
| **Hardware & System** | `SUPER + F6` | Toggle Multi-Sink Audio Broadcast |
| | `SUPER + F7` | Recover PipeWire Audio Subsystem |
| | `SUPER + F8` | Toggle QuickShell Desktop Shell |
| | `SUPER + R` | Reload Compositor, QuickShell, and Theme |

---

## 🚀 Installation & Setup

### What you need
- A 64-bit Intel or AMD PC (x86_64) that boots with UEFI. Laptops work best; desktops work too.
- An internet connection. The first build downloads and compiles a lot and takes a long time.
- A USB stick with the NixOS graphical installer (https://nixos.org/download). Choose the **Graphical ISO**.

### Step 1: Install stock NixOS
1. Boot the installer and run the graphical installer.
2. Create your user. Remember its login name and password.
3. At the desktop-environment step choose **No desktop**.
4. Enable "allow unfree software" if asked. Finish the install and reboot into it.
5. Log in on the text console and connect to the network (`nmtui` for Wi-Fi).

### Step 2: Install this desktop
```bash
nix-shell -p git
git clone https://github.com/Realdhiru/nix.git ~/nix
cd ~/nix
./scripts/install.sh
```
The clone must be in `~/nix` (the dotfiles are linked from there).

The script:
- detects your GPU, time zone and keyboard layout (you never type a GPU name);
- asks for a host name, login name, full name, time zone, locale and keyboard layout, showing a detected default for each (press Enter to accept);
- detects Windows (keeps the hardware clock in local time) and ASUS hardware (enables `asusd`) without asking;
- writes `hosts/<host>/` with your hardware configuration and settings, and stages it in git;
- checks that it evaluates, then offers to build and switch.

Options: `--host --user --name --gpu --timezone --locale --layout --refresh-ac --refresh-battery --windows --asus --yes --no-switch`. `--yes` accepts every default. Refresh rates are not asked (default 60 Hz); pass `--refresh-ac` and `--refresh-battery` to change them.

### Step 3: First login
1. Reboot. A text login (tuigreet) appears; log in and the Hyprland session starts.
2. Press `SUPER + SHIFT + W` to open the wallpaper picker and pick a wallpaper. The colours of the whole desktop follow it.
3. Press `SUPER + T` for a terminal, `SUPER + A` for the app launcher.

Put your wallpapers in `~/Pictures/Wallpapers/`. Images, GIFs and videos work. A default wallpaper is used until you add some.

### Hardware support

Nothing in `modules/` or `dotfiles/` names a device. The internal panel, battery, keyboard backlight and sound card are found at run time. Machine facts (refresh rates, platform profiles, audio buffer sizes, vendor daemons) live in `hosts/<host>/system.nix`.

| Hardware | Status |
| :--- | :--- |
| Intel graphics | Supported (author's machine) |
| AMD graphics | Supported, untested on real hardware |
| NVIDIA graphics | Experimental |
| Hybrid laptops | The integrated GPU is used |
| BIOS (non-UEFI) boot | Not supported |
| ARM (aarch64) | Not supported |

---

## 📖 Using It

### Everyday
- `SUPER + N` network (Wi-Fi, Bluetooth, hotspot), `SUPER + U` battery and power profiles, `SUPER + V` clipboard history, `SUPER + M` music, `SUPER + L` light/dark theme.
- Screenshots: `SUPER + SHIFT + Z` region, `Print` whole screen, `SUPER + SHIFT + X` text from a region (OCR) to the clipboard.
- `SUPER + R` reloads the compositor, the shell and the theme after you edit a dotfile.
- The full key list is the table above.

### Games
- Lutris, Bottles, Proton and Wine tools are installed. No games are included. Install games from Lutris and keep them under `~/Games`.
- Windows games run in a sandbox: they see a private fake home and `~/Games` only.
- Windows programs (`.exe`) have **no network access**. This blocks miners and trackers in cracked games. To allow one, add its name to your host file:
  ```nix
  desktop.networkSandbox.allowedWindowsPrograms = [ "osu!.exe" ];
  ```
  then run `rebuild "allow osu"`.
- Scan a download before running it: `virus-scan <file-or-folder>`.
- `gameclean` finds leftover Wine, Proton and Lutris files.

### Hotspot
- Open the network panel (`SUPER + N`), choose the hotspot, set the name and password, and start it.
- It shares your current Wi-Fi connection. It needs a Wi-Fi card that supports access-point mode.
- It only runs when you start it.

### Power and battery
- Three profiles: Performance (on AC), Balanced (default on battery), Power Saver. Switch them in the battery panel.
- The battery charge limit is 80% to protect the battery.
- Unplugging AC always returns to Balanced.

### Updating
- `update` updates the flake inputs and rebuilds.
- `rebuild "message"` builds, switches, health-checks and commits your changes after a successful check.
- `gens` lists generations, `clean` removes old ones, `pin-stable` keeps the current one from garbage collection.

### Changing settings
- Nix settings: edit `hosts/<host>/system.nix`, then `rebuild "message"`.
- Per-machine values go under `desktop.settings` (defaults in [`lib/defaults.nix`](lib/defaults.nix)): `username`, `timeZone`, `keyboard`, `desktop.terminal`, `desktop.browser`, `desktop.editor`, `desktop.refreshRate`, `power.platformProfiles`.
- GPU: `desktop.gpu` (`none`, `intel`, `amd`, `nvidia`). The script detects and sets it; `none` uses plain Mesa.
- Audio buffers: `audio.quantum`, `audio.minQuantum`, `audio.maxQuantum`, `audio.headroom`. `null` keeps stock PipeWire values. Set them only after measuring crackle with `pw-top` (ERR column).
- Files in `~/.config/pipewire` and `~/.config/wireplumber` must come from nix. The health check warns about any other file.
- Dotfiles (`dotfiles/`) are linked live. Edit, then `SUPER + R`. No rebuild is needed.

### If something breaks
- A bad build never activates. A bad switch is rolled back by the health check.
- Pick an older generation in the boot menu, or run `sudo nixos-rebuild switch --rollback --flake ~/nix#<host>`.
- Recovery steps: [`docs/flow.md`](docs/flow.md).

### Using it as a module
`nixosModules.default` installs the desktop in another flake. Set `desktop.settings`, `desktop.gpu` and the feature options. Clone this repository to `~/nix`; the dotfiles are linked from there.

---

### 📁 Where Data & Customizations Live

- **Settings**: `hosts/<host>/system.nix` over [`lib/defaults.nix`](lib/defaults.nix).
- **Hardware Profile**: `hosts/<host>/` holds the generated `hardware-configuration.nix` and machine facts. [`hosts/nixos`](hosts/nixos/system.nix) is the author's ASUS laptop; [`hosts/default`](hosts/default/system.nix) is the template.
- **System Fonts**: Governed strictly by [`modules/system/fonts.nix`](modules/system/fonts.nix). Fontconfig provides OS-level aliases and fallbacks for monospace, sans-serif, and symbols; QuickShell components inherit fonts via [`Theme.qml`](dotfiles/hypr/scripts/quickshell/Theme.qml) tokens (`Theme.fontMono`, `Theme.fontUi`, `Theme.fontIcon`).
- **Wallpapers**: Stored in `~/Pictures/Wallpapers/` (default fallback in `dotfiles/wallpaper/default.jpg`).
- **Runtime State**: Desktop state (wallpapers, modes, screen time) lives in `~/.local/state/desktop/` and persists across rebuilds.

---

## 🧭 System Commands

| Command | Description |
| :--- | :--- |
| `rebuild "msg"` | Builds, switches, health-checks (auto-rollback on failure), then commits with your message |
| `update` | Updates flake inputs (`nixos-unstable`) and rebuilds |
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

> **Note**: Commits and releases prior to November 2026 were licensed under the MIT License.
