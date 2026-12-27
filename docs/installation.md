# Installation & Deployment Guide

This repository contains a declarative NixOS workstation configuration featuring Hyprland, QuickShell, dynamic Wallust color palette generation, and TLP hardware power management.

Shared desktop behavior is separated from machine facts and personal preferences. The current flake targets x86_64-linux; hardware support is selected through each host's generated facts and hardware configuration.

---

## 1. Quick Start (Fresh Machine)

### Step 1: Clone the Repository
Clone this repository to `~/nix`:
```bash
git clone https://github.com/<your-username>/nix.git ~/nix
cd ~/nix
```

### Step 2: Install
Run as your normal user (on a fresh NixOS install or alongside an existing desktop like KDE/GNOME via `tuigreet`):
```bash
./scripts/install.sh
```
Detected defaults are pre-filled (host, login, timezone, locale, keyboard, GPU, Windows dual boot, ASUS). `install.sh`:
- creates `~/user.<username>/` (`flake.nix`, `hardware-configuration.nix`, `hardware.nix`, `user.nix`, `hypr.lua`) without modifying `~/nix` (or restores an existing one via `--from ~/user.<username>`);
- evaluates the flake and offers to run `sudo nixos-rebuild switch --flake git+file://$HOME/user.<username>#<host>`.

Options: `--from DIR --dir DIR --host --user --name --gpu --timezone --locale --layout --refresh-ac --refresh-battery --windows --asus --yes --no-switch`.

Per-machine facts (`desktop.refreshRate`, `power.platformProfiles`, `audio.*` buffer sizes) go in `~/user.<username>/hardware.nix` (and personal apps/users in `user.nix`); defaults are in `lib/defaults.nix`.

### Step 3: Later Changes
Use the `rebuild "message"` shell function. It stages everything, builds, switches, runs the health check, rolls back on a critical failure, and commits only after the check passes.

Once the switch completes, reboot your machine:
```bash
systemctl reboot
```

---

## 2. System Architecture & CLI Multi-Tools

All desktop scripts follow a **domain multi-tool pattern** rather than scattered single-use scripts:

### Wallpaper System (`dotfiles/wallpaper/wallpaper.sh`)
Unified CLI managing all wallpaper lifecycle events:
```bash
~/.config/wallpaper/wallpaper.sh set <path>      # Set image, GIF, or video wallpaper
~/.config/wallpaper/wallpaper.sh boot            # Initialize wallpaper at session start
~/.config/wallpaper/wallpaper.sh kill            # Toggle wallpaper-kill mode
~/.config/wallpaper/wallpaper.sh ensure          # Ensure the wallpaper backend is ready
~/.config/wallpaper/wallpaper.sh thumb           # Generate picker previews and links
~/.config/wallpaper/wallpaper.sh watch           # Watch the configured wallpaper directory
~/.config/wallpaper/wallpaper.sh clean           # Remove orphaned cache entries and links
```

### Power & Session System (`dotfiles/hypr/scripts/power.sh`)
Unified CLI for session locking, sleep, lid switch, idle inhibition, and power profiles:
```bash
power.sh lock                # Fast GPU lockscreen via Hyprlock (ext-session-lock-v1) with single-flight mutex
power.sh profile <profile>   # Switch hardware profile: performance, balanced, or power-saver
power.sh suspend             # Suspend system with automated pre-lock
power.sh resume              # Post-hardware-wake state restoration
power.sh lid close|open      # Laptop lid switch event handler
power.sh inhibit             # Toggle idle inhibition (Coffee mode)
```

### QuickShell Manager (`dotfiles/hypr/scripts/qs_manager.sh`)
Unified widget toggler and state manager:
```bash
qs_manager.sh toggle music
qs_manager.sh toggle battery
qs_manager.sh toggle network
qs_manager.sh toggle clipboard
qs_manager.sh toggle monitors
qs_manager.sh toggle calendar
qs_manager.sh toggle focustime
qs_manager.sh toggle wallpaper
```

### Unified Launcher (`dotfiles/hypr/scripts/fuzzel_menu.sh`)
Interactive application menu and file search:
```bash
fuzzel_menu.sh app           # Application launcher
fuzzel_menu.sh file          # Fast visual file and document finder
```

---

## 3. UI & Appearance Customization

You can customize the desktop shell without modifying `~/nix` via QuickShell or `~/.local/state/desktop/settings.json` (seeded from [`dotfiles/hypr/settings.json`](../dotfiles/hypr/settings.json)):
```json
{
  "uiScale": 1.0,
  "popupOpacity": 0.2,
  "cardOpacity": 0.0,
  "borderWidth": 0,
  "wallpaperDir": "~/Pictures/Wallpapers",
  "workspaceCount": 8
}
```

Monitor modes and layout are discovered from the live outputs and stored in `${XDG_STATE_HOME:-$HOME/.local/state}/desktop/monitors/intent.json`; do not add a connector or resolution list to `settings.json`.

- **Wallust**: Colors automatically derive from the active wallpaper and propagate to QuickShell, Alacritty, GTK 3/4, and Qt apps in real time.

---

## 4. Customizing & Backing Up Your Personal Config (`~/user.<username>`)

Everything personal lives outside `~/nix` in `~/user.<username>/`, so pulling distro updates never overwrites your apps, hardware tweaks, or keybinds:
- `user.nix` — personal packages, overlays, accounts (`desktop.users.<name>`), and Home Manager modules.
- `hardware.nix` — hostname, GPU, refresh rates, power profile overrides, and device udev rules.
- `hypr.lua` — loaded last from `~/.config/hypr-personal/init.lua`; add or override binds/rules here.

Back it up to a **private** GitHub repo so you can recover on a fresh machine (do not make it public if `hardware.nix` or `hypr.lua` hold UUIDs or private URLs):
```bash
cd ~/user.<username>
gh auth login && gh auth setup-git
gh repo create user.<username> --private --source=. --push
```
On a new machine, clone `~/nix` and `~/user.<username>`, then run `./scripts/install.sh --from ~/user.<username>`. After edits, commit and run `git push` inside `~/user.<username>`.
