# Tacit Knowledge

Non-obvious preferences, traps and rejected approaches. Full pre-2026-12 text: `git show ac71bf1:docs/tacit_knowledge.md`.

## 1. Preferences

### UI
- Continuous sliders over preset buttons; ranges clamped to valid hardware values.
- Controls own their daemon lifecycle (sunset slider starts `hyprsunset`; reset to default stops it).
- Widgets support arrow-key navigation.
- No dead space: cards fill their area; symmetric padding and aligned rows.
- Widget widths derive from content (e.g. TopBar music column ≥ `timeText.implicitWidth`).
- No added borders, shadows, pills or rotating masks (`borderWidth = 0`, `borderOpacity = 0` in `settings.json`).
- Solid/black mode is the exception: a 1 px hairline from `Theme` keeps cards from vanishing on `#000000`.
- Popups keep a solid base layer (`root.base` + popup opacity) under translucent parts so wallpaper detail can't bleed through; compositor blur on `quickshell|qs-*` layers with `ignore_alpha = 0.05`.
- Battery popup stays minimal: no notification history, tray, DND or extra pills.
- Network list shows only in-range Wi-Fi/Bluetooth, saved/paired first.
- Hold-to-confirm (liquid fill) guards destructive actions in Battery and Network popups; agents never bypass it.
- In Sidebar mode notifications appear as a top toast (`NotifToast.qml`, opacity floor `Config.toastOpacity` 0.70). QuickShell is the only notification server.

### Color
- All colors come from the wallpaper via Wallust; leftover Catppuccin fallbacks in widgets are bugs.
- `wallust/roles.awk` post-processes every palette: accent and text tiers meet 4.5:1, red/green/yellow/peach keep their hues, mauve/primary/lavender = accent. Widgets use those names directly; no per-widget brightening or tinting.
- Theme mode (light/dark) is manual (`settings.json` `themeMode`), never flipped by wallpaper changes.
- Dark or monochrome wallpapers go through Wallust `--neutral`; otherwise compression noise produces olive/blue accents.
- Terminal: transparent background, ANSI slots from `lchansi` + `ansidark16`; red/green keep their meaning.
- OLED: Hyprland root background is `0x000000`.
- Use semantic tokens (`root.primary`, `Theme.colors.*`), not `mocha.*` or literals. Each popup mirrors the full palette it uses from `Theme` (a missing `subtext1` binds `undefined`).
- Visual and behavioral parameters live in `settings.json` (documented in `quickshell-settings.md`).

### Notifications
- 1–3 words, always `notify-send -a "<App>"`, no explanatory body.

### Workflow (agents)
- Root cause with evidence before editing; propose, then apply.
- Exit code 0 is not proof; read live state (sysfs, `tlp-stat`, `wpctl`, logs).
- Test the first open after a fresh reload; cached geometry hides cold-start bugs.
- Check schemas and existing usages before using a Hyprland/Lua option (an invented `no_border` once broke reloads).
- After editing `lib/motion-gen.nix`, regenerate and check `hyprctl configerrors`: unknown bezier names only show as a runtime banner.
- No unrequested scope: keybinds, styling and animations stay as they are unless asked.
- Commits only via `rebuild "message"`; never push.

## 2. Rejected Approaches
- Matugen: one seed color can't fill 16 distinct ANSI slots. Wallust gives 19 fixed slots, so QML roles are mapped from those.
- Niri: missing keybind parity and layer-shell features QuickShell needs.
- Rofi: slow and poor HiDPI; Fuzzel is used.
- Flatpak and Distrobox: daemons, container breakage, duplicate desktop entries; use flakes and native packages.
- Periodic shell polling from QML (`Process`/`Timer` running `hyprctl`, `wpctl`, `pgrep`, sysfs reads): caused fork storms and idle draw of 14–18 W instead of ~6 W. Use `Quickshell.Hyprland`, `Pipewire`, `FileView`, D-Bus.
- Pausing video wallpapers automatically: the user controls wallpaper processes manually.
- Popup-driven Wi-Fi/Bluetooth auto-connect: retried a failing saved network every poll. NetworkManager autoconnect plus the failover dispatcher handle it.

## 3. Power & Hardware
- TLP is the only profile/EPP/ASPM writer; `asusd` only holds the 80% charge limit (`change_platform_profile_*` off).
- Profiles: Performance = `_ON_AC`, Balanced = `_ON_BAT`, Power Saver = `_ON_SAV` (platform `quiet`).
- Balanced on battery: EPP `balance_power`, turbo on, HWP dynamic boost off, iGPU ≤ 1100 MHz, ASPM `powersupersave`.
- EPP writes return `EBUSY` while the governor is `performance`; TLP keeps `powersave` (intel_pstate HWP) on all profiles.
- Lid close never suspends (`HandleLidSwitch = "ignore"`); suspend is manual. One lock config: `hyprlock`.
- Power key: logind ignores it; Hyprland binds `XF86PowerOff` to `power.sh display toggle`.
- Wake invariant: keep `misc.mouse_move_enables_dpms = true` and the power-key bind; with Coffee mode on, they are the only way out of manual DPMS-off.
- DPMS from scripts: `hyprctl eval "hl.dispatch(hl.dsp.dpms({action='off'}))"` (plain `dispatch dpms off` fails under Lua).
- Thunderbolt controllers `00:0d.0 00:0d.3` are in TLP `RUNTIME_PM_DENYLIST`; otherwise Type-C drops after D3cold (`xHC error in resume`).
- `i915.enable_psr=0`: PSR caused `rcs0` GPU hangs that crashed Hyprland.
- Keep `debug.damage_tracking = 2`; full-monitor redraws at 2880×1620@120 Hz cause stutter.
- Wi-Fi card has one radio (`#channels <= 1`): no simultaneous station + 5 GHz DFS hotspot.
- Webcam (USB 3277:0022) disconnects the moment streaming starts: hinge-cable fault, not software.

## 4. Audio
- Mic1 (`hw:0,6`, DMIC) is the built-in mic; its mute drives the mic LED (`audio-micmute` trigger). Mic2 is the headset jack (`available=no` when unplugged).
- Echo-cancel captures `user.audio.echoCancelInput` (Mic1). `osd.sh mic-mute` toggles all physical inputs and the default source together.
- Measure mic levels with `pw-record --target <node> out.wav` + `ffmpeg -af astats`; raw stdout piping gives bogus readings.
- WirePlumber `bluetooth.autoswitch-to-headset-profile = false`: autoswitch to HFP silenced earbuds. A2DP only.
- EQ sink `effect_input.eq10` priority 2500 > physical sinks 2150, or apps bypass the EQ when devices connect.
- A2DP sinks report 200–340 ms latency vs < 1 ms wired; multi-output needs a delay loopback (`pw-broadcast`).
- WirePlumber debug topics: `WIREPLUMBER_DEBUG = "I,s-linking:D,s-default-nodes:D"` (`services.nix`).

## 5. Hyprland (0.57 Lua)
- `hl.get_monitors()` omits mirrored outputs. Un-mirror with `mirror = ""`; disable with `disabled = true` (`mode = "disable"` errors).
- Scrolling layout:
  - `layoutmsg move col 0` moves the window, not the camera; scroll the camera with `move %+d`.
  - `fit tobeg` squashes columns; don't use it for alignment.
  - `colresize` takes absolute fractions (0.1–1.0) or `+conf`; `colresize default` is invalid.
  - Group windows into columns by X (±15 px); count columns, not windows.
  - Left margin is 57 px with the sidebar (12 px gap + bar), 5 px tolerance.
  - With 2 windows, don't derive widths from a single full-width window.
- `layoutmsg` has no workspace argument and goes to the active workspace; skip it when a special workspace is open (dwindle errors).
- Never dispatch layout messages from `window.active`/`window.fullscreen` handlers.
- XWayland modal dialogs need `float = true, center = true` rules or they open at (0,0).
- Integer scale 2: set toolkit scale env so GTK/Qt popups don't land off-screen.
- ONLYOFFICE runs with `--system-title-bar`; its CEF titlebar loses damage under XWayland.

## 6. QuickShell
- `FileView { watchChanges: true }` watches by path and survives atomic `mv`. Raw `inotifywait` on a file path does not: watch the directory.
- Write state files as tmp + `mv -f` in the same directory; guard against empty writes.
- `Main.qml:executeSwitch` is the only caller of `showWidget()`; popups must not also call it from `onVisibleChanged`.
- Reload: `qs_manager.sh reload` (stop + start). Bars release their exclusive zone (`isUnmappingForReload`) before reload or surfaces collide.
- Preloaded hidden popups still instantiate `Shortcut`s: gate them on `visible && isPopupActive`.
- Don't `clear()` then synchronously `append()` a Repeater model (crash in `stackBefore`); reconcile in place (`syncModel`).
- Check `item && item.id !== undefined` when reading `ListModel` items during fast updates.
- Popup `Scaler` binds `currentWidth: Screen.width`; device-pixel widths double-scale.
- Workspace widgets: coalesce bursts of Hyprland events with `Qt.callLater`; read live `Hyprland.toplevels`.
- `wl-copy` without `-f`; `-f` blocks the pipeline and freezes the clipboard widget.
- Session daemons query the Hyprland socket directly; systemd user units don't inherit `HYPRLAND_INSTANCE_SIGNATURE`.

## 7. Wallpaper
- Videos/GIFs: `mpvpaper` with `--hwdec=auto-safe`; GIFs convert to MP4 in the background.
- `awww img`: always pass `--outputs` (otherwise it scans disconnected caches) and `--filter Nearest` for GIFs (Lanczos stalls 30–40 s).
- Parse `awww query --json` with `jq`, never scrape text.
- systemd templates use `%i`, not `%I` (`eDP-1` would become `eDP/1`).
- `cycle_wallpaper.sh` and `WallpaperPicker.qml` must sort identically (no deadbands in the picker).
- `cycle_wallpaper.sh` drops `target_wallpaper.txt` when older than 2 s or older than `current_wallpaper.txt`.
- `cmd_kill` must not `exec` `set.sh`; that skips state cleanup.
- Un-kill re-enables blur/shadow via `hl.config`, not `hyprctl reload`.

## 8. Apps & Games
- Electron/CEF on Wayland need explicit Ozone flags; Nixpkgs `NIXOS_OZONE_WL` unsets `DISPLAY`, so Spotify started slowly without them.
- `buildFHSEnv` defaults `dieWithParent = true`, which killed apps opened from the file manager; the overlay sets it to false.
- KDE apps need full color tables in `kdeglobals` (sourced from `BreezeDark.colors`); app-local `ColorScheme=BreezeLight` gives black icons.
- `qt-style.qss`: style `QToolBar QToolButton` only, not every `QToolButton`. Install `breeze-icons`.
- RAW/DNG: Loupe can't open them; use Gwenview + `kimageformats`.
- Lutris: pin the Proton version (`GE-Proton11-12`) so UMU doesn't download on launch; `LANG=C.UTF-8`, `UMU_RUNTIME_UPDATE=0`, `winemenubuilder` disabled; `vulkan-tools` inside the FHS env.
- Repacks: FitGirl post-install checks (`QuickSFV`, `dxwebsetup`) fail under Wine; stub them after files are installed.
- Windows Electron apps under Wine:
  - Unpack Squirrel installers with `7z` instead of running them.
  - Stage native `.node` modules in both expected paths.
  - `touch ~/.Xdefaults ~/.Xdefaults-NixOS` stops an Xlib stat storm.
