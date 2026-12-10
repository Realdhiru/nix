# Settings App Plan

Status: plan. No code yet.

## Goals
- One place to configure the system, for any user of this distro.
- Centered window, Quickshell-based, same theme tokens as the shell.
- Reuse existing widgets. Do not duplicate their controls.

## Inspiration
- macOS: sidebar of categories, search field, one pane per category.
- Windows 11: category list, "Related settings" links, status line per item.
- KDE Plasma: category pages, search, per-page apply-on-change.
- GNOME: short list of pages, each row one setting, row opens detail.
- iOS: rows with status on the right, grouped lists.

## Window
- Floating, centered, ~960x640, uses Wallust surface tokens.
- Left: sidebar with category list and search.
- Right: page for the selected category.
- Escape closes. Opens from a keybind and the top bar.

## Routing rule
- If a widget already owns a control, the settings row opens that widget.
- The settings app never reimplements a control that a widget already has.

| Settings row | Opens existing widget |
|---|---|
| Sound | `audio/AudioPopup.qml` |
| Wi-Fi, Ethernet | `network/NetworkPopup.qml` |
| Bluetooth | `network/NetworkPopup.qml` (bluetooth panel) |
| Battery and power | `battery/BatteryPopup.qml` |
| Displays | `monitors/MonitorPopup.qml` |
| Wallpaper | `wallpaper/WallpaperPicker.qml` |
| Clipboard | `clipboard/ClipboardManager.qml` |
| Night light | `sunset/SunsetPopup.qml` |
| Focus time | `focustime/FocusTimePopup.qml` |
| Weather and calendar | `calendar/CalendarPopup.qml`, `WeatherSetupPopup.qml` |
| Music | `music/MusicPopup.qml` |

## Categories and what the app owns
Owned by the settings app (no existing widget):
- Account and security: password change, lock behaviour, biometric status.
- Keyboard: layout and options (source: `desktop.settings.keyboard`, `hyprctl`).
- Shortcuts: read-only list parsed from `dotfiles/hypr/keybinds.lua`.
- Date and time: timezone and clock format (`timedatectl`).
- Notifications: do-not-disturb state and per-app toggles.
- Appearance: theme mode and shell appearance keys (`docs/quickshell-settings.md`).
- Updates: current generation and the `rebuild` command. It never runs rebuild.
- About: hostname, NixOS version, CPU, GPU, memory from `/sys` and `/proc`.

## Biometrics (universal)
- Fingerprint: a page shows reader status from `fprintd`.
  - No reader or no libfprint driver: show "not supported on this hardware".
  - Supported reader: show enrolled fingers and an Enroll action (`fprintd-enroll`).
- Face: not shipped. Only IR cameras are secure. The page is hidden unless an IR device is detected and a supported stack exists.
- Enabling fingerprint for PAM stays a host option, not a settings toggle, until the page can verify it works.

## Architecture
- `dotfiles/settings/shell.qml`: window and routing.
- `dotfiles/settings/Sidebar.qml`: categories and search.
- `dotfiles/settings/pages/*.qml`: one file per category.
- `dotfiles/settings/components/*.qml`: rows, toggles, status chips.
- `dotfiles/settings/backends/*.sh`: one script per data source.
- Data is event-driven: `Process` output, Hyprland socket2, D-Bus, inotify. No polling loops.
- Colors from Wallust tokens. Motion from `Motion.qml` tokens. No overshoot easings.

## Phases
1. Scaffold: window, sidebar, routing to existing widgets, Escape to close.
2. Account and security: biometric status, password change, lock behaviour.
3. Keyboard, shortcuts, date and time.
4. Notifications, appearance link, About.
5. Updates page and search across all categories.

## Acceptance per phase
- Open the window and check each row.
- Compare each value with its live source (`hyprctl`, `timedatectl`, `fprintd-list`).
- Commit each phase with a one-line message.

## Open decisions
- Build path: `qs` with a separate config directory, or a window inside the main shell.
- Keybind for opening the app.
