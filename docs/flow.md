# Execution Flows

End-to-end flows for system execution and recovery.

---

## 1. Boot → Hyprland

```text
BIOS → systemd-boot → NixOS (systemd)
  ├─ services.tlp starts (charger state switches AC/BAT via udev rule)
  └─ getty@tty1 → zsh (shell.nix initContent, XDG_VTNR=1) → exec start-hyprland
      └─ Hyprland reads ~/.config/hypr/hyprland.lua (symlinked: ~/nix/dotfiles/hypr)
          ├─ require("env", "startup", "keybinds", "rules", "input", "appearance", "motion", "misc", "scrolling")
          ├─ monitors: `refresh_monitor.sh` reads active outputs and advertised modes; monitor intent lives under `$DESKTOP_STATE_DIR/monitors/intent.json`
          └─ shaders: persisted screen shader (`~/.cache/screen_shader.frag`)
  └─ systemd user services start (`graphical-session.target` / `hyprland-session.target`):
      focustime-daemon, playerctld, hypridle, battery-audit, weather-refresh, bt-agent, awww-daemon, hyprsunset, cliphist-text-watcher, cliphist-image-watcher
```

## 2. Startup (`dotfiles/hypr/startup.lua`, sequential)

1. `dbus-update-activation-environment` and `systemctl --user import-environment` (synchronizes `WAYLAND_DISPLAY`, `XDG_CURRENT_DESKTOP`, and `HYPRLAND_INSTANCE_SIGNATURE` for user systemd units)
2. `systemctl --user start hyprland-session.target`
3. `power.sh auto` applies the detected AC/battery profile before UI startup.
4. `qs_manager.sh start` owns the single `Shell.qml` process, closes lock file descriptor 9 upon spawn, tracks exact binary PID in `quickshell-shell.pid`, and enables in-process D-Bus IPC reload (`quickshell ipc -p Shell.qml call main forceReload`).
5. `hyprctl setcursor Bibata-Modern-Ice 32`
6. `wallpaper.sh boot` and `wallpaper.sh watch` start the wallpaper backend and event watcher.

The equalizer config (`99-equalizer-sink.conf`) is rendered on Home Manager activation by `equalizer.sh render` (`modules/home/audio.nix`).

`hypridle` and the battery-audit sampler are Home Manager user services
(`modules/home/quickshell.nix`) bound to `graphical-session.target`, so systemd
restarts them if they exit.

Clipboard recording is started separately by Home Manager user services
`cliphist-text-watcher` and `cliphist-image-watcher`, attached to
`graphical-session.target` and restarted by systemd if either watcher exits.

## 3. QuickShell Shell

```text
Shell.qml (loader)
  ├─ Main.qml (StackView: cache-then-push)
  │   └─ Subsystems: battery, audio, music, network, wallpaper, focustime, monitors, calendar, clipboard, sunset
  ├─ AudioRouter.qml (sink routing)
  ├─ TopBar.qml / SideBar.qml (native Hyprland workspace IPC, aliases MusicState)
  ├─ Floating.qml (popup roots: layoutWidth / layoutHeight bound)
  ├─ NotifToast.qml (Dynamic Island / toast pill)
  └─ Singletons: Config.qml, Design.qml, Motion.qml, MusicState.qml, NotifTicker.qml, SysData.qml, Theme.qml (reads ~/.cache/theme/theme.json), Typography.qml
```

- **Popup toggle:** `qs_manager.sh toggle <name>` (IPC into Main.qml; respawns shell if dead).
- **Reload:** `reload.sh` (non-destructive; reloads Hyprland and refreshes QuickShell without unmapping surfaces).

## 4. Emergency Recovery

| Condition | Recovery Path |
| :--- | :--- |
| Bad system generation | Run `sudo nixos-rebuild switch --rollback --flake ~/user.<username>#<host>` or select previous generation at bootloader. |
| Terminal unavailable | Switch TTY (`Ctrl + Alt + F2..F6`), login as user. |
| QuickShell crashed | Press `SUPER + F3` to toggle/respawn QuickShell, or run `~/.config/hypr/scripts/qs_manager.sh start`. |
| Audio hung | Run `~/.config/hypr/scripts/fix_audio.sh` (non-destructive routing/unmute repair when PipeWire daemons are healthy). |

## 5. Safe NixOS Rebuild

Use the `rebuild` shell function from `modules/home/shell.nix` for system
changes. It targets `${NIX_PERSONAL_DIR:-$NIX_CONFIG_DIR}` via a `git+file`
flake reference, syncs the `distro` input when running from a personal flake,
stages all files (`git add -A`), records the current generation, builds,
switches, then runs `$NIX_CONFIG_DIR/scripts/health-check.sh`. It commits with
your message only after the switch passes health checks; a build failure or
rolled-back switch leaves changes staged and uncommitted. The previous
generation remains available for rollback and from the boot menu; garbage
collection retains generations for 14 days.

## 6. Post-Switch Health Gate

The health check verifies Hyprland, launches an isolated Alacritty probe, and
checks critical user services. Critical failures trigger automatic rollback;
warnings are reported without rollback. The report is written under
`~/.cache/nix_health_*.log`.

## 7. Manual Recovery

If an activated generation is unusable, select the previous generation from
the boot menu or run:

```bash
sudo nixos-rebuild switch --rollback --flake ~/user.<username>#<host>
```

The failed generation remains available for diagnosis and boot during the
14-day retention window. See
[`system.md`](system.md) for architecture and subsystem invariants.
