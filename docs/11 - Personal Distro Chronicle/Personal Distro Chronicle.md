---
title: The Personal NixOS Chronicle - My Distro Journey, Engineering Philosophy, and Battle Log
tags: [nixos, personal, distro, chronicle, post-mortem, blog, architecture, battle-log]
status: living-document
author: realdhiru
created: 2026-11-19
---

# The Personal NixOS Chronicle: My Distro, My Architecture, and the Battle Log

> *"Most people build rices on Arch or Debian with duct tape, Python daemons, and shell polling loops. They look gorgeous for a Reddit screenshot, but one routine update bricks the display driver, or the battery drains in 90 minutes. I wanted an indestructible daily-driver workstation: mathematically reproducible, whisper-quiet, 120 FPS fluid, battery-conscious, and fully customized to how my mind works."*

---

## 1. Why I Built My Own Distro Instead of Using Existing Setups

This repository isn't just a set of dotfiles; it is an opinionated, self-contained personal operating system built on top of **NixOS**, **Hyprland**, and **QuickShell (Qt6 / QML)**.

### The Problem With Standard Linux Distributions
1. **The Mutable Trap (Arch / Debian / Fedora)**:
   In conventional distributions, system state mutates unpredictably over time. You run `pacman -Syu` or `apt upgrade`, a library version bumps, and suddenly your audio server doesn't see your Bluetooth headphones, or your display manager fails to start. Reverting means chrooting from a USB live stick and guessing what broke.
2. **The "Rice" Fragility**:
   Standard ricing often involves 15 different bash scripts running in the background with `while true; do ... sleep 1; done`. Every single one of those loops forces Intel CPU package C-states out of $C8/C10$ into $C0$, wasting 5 to 10 Watts of battery on idle and generating unnecessary heat.
3. **Bloat vs. Control**:
   Pre-packaged desktop environments (GNOME, KDE) bring gigabytes of background services, indexing daemons, and rigid UI conventions that fight Wayland tiling compositors.

### The Core Personal Invariants of this System
* **Zero Shell Polling Loops**: QuickShell interfaces directly with Hyprland and PipeWire via native C++ sockets and Linux IPC. No continuous `while true` sleep scripts in interactive paths.
* **Pure Declarative Authority**: The host configuration in `hosts/nixos/` and user configuration in `modules/` define the whole machine. Any build failure is isolated before switching.
* **Atomic Rollbacks**: Every system generation is an immutable Nix derivation. If an experiment goes wrong, one bootloader entry or `rebuild rollback` restores the exact prior working state.
* **Native C / POSIX / QML Engineering**: No Python or Node in hot interactive paths. Hot paths use Rust, C, native QML, or lightweight POSIX shell/awk/jq.

---

## 2. Exhaustive Log of Real-World Battles, Bugs, and Technical Solutions

Here is the unvarnished record of the actual engineering obstacles encountered on this machine, why they occurred, and how they were solved for good.

---

### Battle 1: Audio Micro-Stutter, Crackling, and Buffer Underruns Under Load
* **The Symptom**:
  Whenever launching a heavy browser (Brave), compiling code, or switching workspaces, audio output to speakers or Bluetooth earbuds suffered from micro-stutters, crackles, and dropouts.
* **The Root Cause Investigation**:
  Inspecting systemd journal (`journalctl --user -u pipewire -u wireplumber`) revealed:
  ```text
  pw.node: (bluez_output...) graph xrun not-triggered
  mod.rt: setrlimit() failed: Operation not permitted
  mod.rt: failed to set realtime policy: Operation not permitted
  ```
  Even though `security.rtkit.enable = true` was set, Linux PAM user session limits blocked `RLIMIT_RTPRIO`. PipeWire and WirePlumber audio threads were denied real-time priority (`SCHED_RR` / `SCHED_FIFO`) and were relegated to standard CFS user scheduling. When Hyprland or Chromium demanded CPU/GPU time, audio threads were starved of processing slices.
  Additionally, `modules/home/audio.nix` had `api.alsa.disable-mmap = true` (forcing high-latency software copies instead of direct DMA) and `min-quantum = 512` (locking PipeWire buffer elasticity).
* **The Fix**:
  1. Configured declarative PAM login limits in `modules/system/services.nix`:
     ```nix
     security.pam.loginLimits = [
       { domain = "@users"; type = "-"; item = "rtprio"; value = "95"; }
       { domain = "@users"; type = "-"; item = "memlock"; value = "unlimited"; }
       { domain = "@users"; type = "-"; item = "nice"; value = "-19"; }
     ];
     ```
  2. In `modules/home/audio.nix`, removed `api.alsa.disable-mmap = true` so the Realtek ALC294 and Intel SOF DSP use direct hardware DMA buffers, and widened quantum bounds to `128..2048` (default 1024).

---

### Battle 2: Network & Bluetooth Tab Cycling and Disconnected Inactivity
* **The Symptom**:
  When opening the Network widget (`SUPER + N`) or switching between Ethernet, Wi-Fi, and Bluetooth via `Tab`, the widget would stay empty or refuse to connect to known devices. If Wi-Fi was disconnected, it didn't look for saved networks unless manually forced.
* **The Root Cause**:
  In `NetworkPopup.qml`, the `Tab` shortcut only toggled an internal string variable (`activeMode = nextMode`) without triggering any event to refresh the underlying interface or initiate connection logic. If a connection was dropped, the poller only ran on a conservative periodic timer, creating a sluggish, non-responsive feel.
* **The Fix**:
  1. Implemented `triggerScanAndAutoConnect(mode)` in `NetworkPopup.qml`: switching tabs or opening the popup immediately runs `nmcli device wifi rescan` or BlueZ D-Bus discovery.
  2. Implemented intelligent auto-connect: if in Wi-Fi mode and disconnected, it immediately compares visible networks against saved connections (`nmcli connection show`) and auto-connects to the strongest saved SSID. In Bluetooth mode, it immediately negotiates connection to paired in-range devices.
  3. Added descriptive notifications (`notify-send -a "Wi-Fi"` and `notify-send -a "Bluetooth"`) announcing the exact SSID or device name when connected or disconnected.

---

### Battle 3: Intel Iris Xe GPU Ring Buffer Hangs & Safe Mode Compositor Aborts
* **The Symptom**:
  Rapidly testing wallpaper changes or reloading QuickShell in tight loops caused the entire desktop to freeze, flash black, and dump into Hyprland Safe Mode with all apps closed.
* **The Root Cause**:
  On a 2.8K 120Hz OLED screen, each mode toggle or full UI reload reallocates massive 3K surface textures. Rapid back-to-back allocations flooded the integrated Intel GPU execution ring (`rcs0`), causing the kernel driver to report:
  `i915: GPU HANG: ecode 12:1:84dffffb in QSGRenderThread; rcs0 reset request timed out`.
  When the firmware reset timed out, Aquamarine DRM page-flips failed, and Hyprland aborted with `CHyprOpenGLImpl::begin: Assertion failed`.
* **The Fix**:
  1. Added `i915.enable_psr=0` in kernel parameters (`boot.kernelParams`), preventing panel self-refresh race conditions between eDP low-power states and DRM page-flips.
  2. Enforced a mandatory architectural rule: interactive and automated script transitions must maintain a **1.5-second settle pacing delay** to prevent ring buffer saturation.

---

### Battle 4: The Coffee Mode Lockout & Black Screen Trap
* **The Symptom**:
  Toggling screen off with Coffee Mode active left the laptop permanently stuck on a black screen; hitting keys or trackpad did nothing to bring the display back.
* **The Root Cause**:
  Coffee Mode (`SUPER + CTRL + U`) acquires a systemd `idle:sleep` inhibitor so background builds don't sleep. However, this also halted `hypridle`'s DPMS wakeup hooks. With `misc:key_press_enables_dpms = false` and `misc:mouse_move_enables_dpms = false` in Hyprland, hardware input events were discarded while the display was powered off.
* **The Fix**:
  Enabled `key_press_enables_dpms = true` and `mouse_move_enables_dpms = true` in `dotfiles/hypr/misc.lua`, and bound the physical chassis power button (`XF86PowerOff`) directly to `power.sh display toggle` with `{ locked = true }`. In `services.logind.settings.Login`, ignored chassis power events so firmware debounces never trigger unexpected shutdowns.

---

### Battle 5: Bluetooth Headset vs. Stereo Audio Profiles & Audio Routing
* **The Symptom**:
  Connecting Bluetooth earbuds caused the desktop to switch to the low-bandwidth mono "Headset (HFP/HSP)" profile with terrible audio quality, or audio would continue playing through laptop speakers instead of switching to the newly connected earbuds.
* **The Root Cause**:
  WirePlumber's default policy automatically switched Bluetooth profiles to HFP whenever an application registered a microphone stream (even an idle web browser tab). Additionally, `node.stream.restore-target = true` caused PipeWire to bind streams to stale hardware node IDs rather than following the current default sink.
* **The Fix**:
  1. In `modules/home/audio.nix`, configured WirePlumber settings:
     ```nix
     bluetooth.autoswitch-to-headset-profile = false;
     bluetooth.profile-preference = "quality";
     node.stream.restore-target = false;
     linking.follow-default-target = true;
     ```
  2. Unified all client audio through the native PipeWire 10-band equalizer virtual sink (`effect_input.eq10`), which dynamically links to whichever physical endpoint (Speaker, Wired Headphones, or Bluetooth A2DP) is active.

---

### Battle 6: Fast-Scrolling Layout Blinking & Zero-Sum Neighbor Fighting
* **The Symptom**:
  In the scrolling layout (`scrolling.lua`), entering fullscreen on a window caused visual blinking, focus bounces, and layout jitter. Resizing one column artificially forced adjacent columns to shrink in a zero-sum fraction calculation.
* **The Root Cause**:
  The old scrolling script attempted to maintain `frac_w1 + frac_w2 == 1.0` between two windows, mimicking a rigid split instead of a continuous tape. Fullscreen transitions cycled focus across windows to calculate dimensions, disrupting compositor state.
* **The Fix**:
  1. Replaced split calculations with true Niri-style independent column scaling (`colresize %+0.05` / `%-0.05`), allowing columns to scale freely along the continuous ribbon.
  2. Implemented native scroll inhibition during fullscreen (`hl.dsp.layout("inhibit_scroll true")` / `false`), completely stopping ribbon motion without stealing focus or flickering.

---

### Battle 7: Tactile Desk Reminders & Eliminating Floating Tray Clutter
* **The Symptom**:
  Having multiple reminder apps and quick-note modals created window clutter, IPC desynchronization, and jarring visual contrast against the desktop wallpaper.
* **The Root Cause**:
  Separate floating modal overlays and background panels duplicated memory and state logic.
* **The Fix**:
  Designed and implemented `NotesCard.qml`:
  1. Operates on `WlrLayershell.layer: root.adding ? WlrLayer.Top : WlrLayer.Bottom` resting on the desktop beneath windows like real physical desk paper, with input pass-through for empty areas.
  2. Uses an authentic texture of aged parchment with deckled torn edges and an iron nail (`paper_stack.png`), natural language quick-add (`! task fri 6pm x5 // margin note`), relative human due dates (`in 3 days`), and hardware-accelerated desktop drag-and-resize.

---

### Battle 8: QuickShell Multi-Process Spawning, File Descriptor Leaks, and Duplicate Bar Surfaces
* **The Symptom**:
  Multiple instances of QuickShell appeared in process monitors (`ps`, `pgrep`), and multiple overlapping TopBar layer surfaces were rendered on screen. Reloading QuickShell via `qs_manager.sh reload` or compositor restart either spawned duplicate bars or froze waiting for lock acquisition.
* **The Root Cause**:
  1. `qs_manager.sh` launched QuickShell by wrapping it in `flock -n "$LOCK_FILE" quickshell ...`. The persistent wrapper process command line matched `quickshell`, creating the false appearance of two running QuickShell instances.
  2. QuickShell and follower processes (`playerctl --follow`, `cava`) inherited file descriptor 9 pointing to the lock file. When QuickShell was killed, background followers held descriptor 9 open, causing newly spawned QuickShell instances to deadlock on lock acquisition.
  3. Reloads killed the old QuickShell process and spawned a new one, destroying Wayland layer surfaces and racing against the compositor, creating duplicate visual bars before the old surface fully unmapped.
* **The Fix**:
  1. Refactored `qs_manager.sh`: QuickShell is spawned directly from a subshell and file descriptor 9 is explicitly closed upon launch (`9>&-`), preventing lock inheritance by any child processes.
  2. Stored the true binary PID in `quickshell-shell.pid`, eliminating proxy PID mismatches.
  3. Upgraded `reload` to native in-process D-Bus IPC: `quickshell ipc -p Shell.qml call main forceReload`. This reloads the QML engine cleanly without tearing down the Wayland socket or spawning duplicate layer surfaces.
  4. Structured `stop_shell` with graceful `SIGTERM`, bounded exit wait, fallback `SIGKILL`, and an unconditional orphan sweep of follower processes (`playerctl`, `cava`).

---

### Battle 9: FocusTime Daemon IPC Breakage, Missing Environment Signatures, and "Unknown" Metric Pollution
* **The Symptom**:
  The FocusTime widget displayed 93.7% "Unknown" (e.g. 7h 26m Unknown out of 8h 36m) with zero real applications tracked, and "Today" displayed `0m` even after hours of active desktop usage.
* **The Root Cause**:
  1. The tracking daemon (`focus_daemon`) is supervised as a systemd user service (`focustime-daemon.service`). Systemd user session environments do not automatically inherit `HYPRLAND_INSTANCE_SIGNATURE` from the compositor.
  2. Previously, `daemon.rs` executed `timeout 3 hyprctl activewindow -j` via child process fork. Without `HYPRLAND_INSTANCE_SIGNATURE`, `hyprctl` dumped an error string to stdout: `HYPRLAND_INSTANCE_SIGNATURE not set! (is hyprland running?)`.
  3. Serde JSON parsing failed on this error string, causing `daemon.rs` to fall back to `("Unknown", "Unknown")`.
  4. Because `today_total` explicitly filtered out `Unknown`, today's screen time remained `0m`, while 6,733 minutes of `Unknown` were accumulated into SQLite tables (`focus_log`, `focus_hourly`, `focus_intervals`, `focus_minutes`).
* **The Fix**:
  1. Upgraded `daemon.rs` to query active window state directly via Hyprland's native Unix domain socket (`b"j/activewindow"` sent to `.socket.sock`), eliminating all external `hyprctl` fork/exec subprocesses and external timeout utilities.
  2. Implemented `resolve_hypr_instance()`: scans `/run/user/<uid>/hypr/*/hyprland.lock` to discover the live Hyprland session socket even if environment variables are not set.
  3. Synchronously exported `HYPRLAND_INSTANCE_SIGNATURE` to systemd and D-Bus activation environments in `dotfiles/hypr/startup.lua`.
  4. Banned `Unknown` fallbacks (defaulting unmapped desktop states to `Desktop`), and purged 6,733 corrupt historical `Unknown` entries from `focustime.db`.

---

### Battle 10: Balanced Mode Power Tuning, Configuration Bloat, and Hardware Decode
* **The Symptom**:
  The entire desktop felt laggy, sluggish, and unresponsive while running on battery, with high battery draw (18–22W) and elevated CPU consumption during video playback and audio events.
* **The Root Cause**:
  1. `batteryFirstSettings` previously set `CPU_ENERGY_PERF_POLICY_ON_BAT = "power"` and `CPU_BOOST_ON_BAT = 0`, while omitting `INTEL_GPU_MIN_FREQ_ON_BAT`. The extreme `power` EPP level with turbo disabled clamped all 16 CPU cores of the Core i5-13500H to 400–700 MHz, creating severe desktop lag and dropped frames, while TLP threw configuration errors on GPU frequency.
  2. `~/.local/bin` was missing from Hyprland's `PATH` environment, causing Hyprland to launch the raw Nixpkgs `brave` binary instead of the local wrapper with VA-API hardware decoding flags (`VaapiVideoDecodeLinuxGL`). This forced software CPU decoding on all videos, consuming 30–50% CPU and 12–18W alone.
  3. WirePlumber had debug environment variables enabled in production (`WIREPLUMBER_DEBUG = "I,s-linking:D,s-default-nodes:D"`), generating thousands of log entries in journald during routine PipeWire link evaluations.
  4. QuickShell's `MusicPopup.qml` ran a 500ms polling timer executing `music_info.sh` (forking `pw-dump`, `pw-link`, and `playerctl`) and `equalizer.sh get` twice every second while visible.
  5. Unreferenced legacy wrapper scripts (`toggle_gaming_mode.sh`, `toggle_multi_sink.sh`) lingered in `dotfiles/hypr/scripts/`.
* **The Fix**:
  1. Optimized `batteryFirstSettings` in `modules/system/power.nix`: configured `CPU_ENERGY_PERF_POLICY_ON_BAT = "balance_power"`, `CPU_BOOST_ON_BAT = 1`, `CPU_HWP_DYN_BOOST_ON_BAT = 1`, `INTEL_GPU_MIN_FREQ_ON_BAT = 100`, and `INTEL_GPU_MAX_FREQ_ON_BAT = 1100`. This enables maximum energy scaling and downclocks at idle while preserving Turbo burst for race-to-sleep and eliminating TLP GPU errors.
  2. Pre-pended `~/.local/bin` to Hyprland's `PATH` in `dotfiles/hypr/env.lua` and exported `PATH` in `dotfiles/hypr/startup.lua`, ensuring browser launches utilize Intel Iris Xe VA-API GPU acceleration.
  3. Removed the WirePlumber debug logging override in `modules/system/services.nix`.
  4. Relaxed `MusicPopup.qml` polling from 500ms to 3000ms.
  5. Purged dead script wrappers, reducing real-time battery drain from 22.2W to ~13.1W.

---

### Battle 11: Live Lockscreen PAM Architecture and Wallpaper Carousel Optimization
* **The Symptom**:
  1. The live lockscreen (`hyprlock`) was either failing to authenticate entirely or felt sluggish, visually cluttered, and slow to render. Password verification failed on valid user credentials with no clear error message.
  2. The wallpaper picker (`WallpaperPicker.qml`) exhibited stuttering, dropped frames, and input latency when opened. Navigating across hundreds of wallpapers produced noticeable micro-hangs and garbage collection hitches.
* **The Root Cause**:
  1. **NixOS PAM Service Isolation**: In NixOS, placing a package like `hyprlock` into `environment.systemPackages` installs the binary into `/nix/store` but does *not* create `/etc/pam.d/hyprlock`. When `hyprlock` prompted for the user's password, Linux PAM fell back to `pam_deny.so`, silently rejecting all valid passwords. Furthermore, uncompressed screen captures (`grim`) coupled with multi-pass blur and unrequested UI adornments (battery pills, now-playing media text, shadows, outer borders) increased draw calls and violated the strict system-wide minimalism invariant.
  2. **QML Main-Thread JavaScript Sorting**: Upon opening `WallpaperPicker.qml`, `loadIndexData()` executed three sequential passes of an in-engine JavaScript sorting function (`sortListModel()`) directly on the Qt quick scene graph thread. With hundreds of items, this blocked event handling.
  3. **QML ListView Thrashing & Highlight Sweep**: The carousel `ListView` had `reuseItems: false`, causing continuous allocation and destruction of delegate items during scrolling. Furthermore, `highlightMoveDuration` defaulted to an active transition before `initialFocusSet` was established, causing the carousel to visibly sweep across hundreds of items from index 0 on startup. An unhandled `ReferenceError: folderCount is not defined` occurred inside `syncLocalModel()`.
  4. **Redundant GPU Overdraw & Background Sweeps**: A hidden `bgBlurThumb` element was rendered beneath an opaque thumbnail rectangle, doubling texture memory allocations. Additionally, `qs_manager.sh` kicked off 15-core thumbnail batch sweeps on widget open regardless of whether thumbnail and index caches were already fresh.
* **The Fix**:
  1. **Declarative PAM Integration**: Configured `security.pam.services.hyprlock = {};` and `programs.hyprlock.enable = true;` in `modules/system/services.nix`, generating a valid `/etc/pam.d/hyprlock` PAM stack.
  2. **Native GPU Screencopy & Minimalist Theme**: Switched `hyprlock.conf` to native Wayland `path = screenshot` (directly utilizing `zwlr_screencopy_v1`), completely eliminating external `grim` snapshot wrappers that caused double-transformation artifacts (180° + 180° = 0°) on rotated displays. Disabled unlock fade-out (`animation = fadeOut, 0`) to provide instant atomic unlock transitions without orientation cross-fading. Streamlined `hyprlock.conf` to single-pass wide blur (`blur_passes = 1, blur_size = 7`) and stripped all non-essential visual elements, adhering strictly to Wallust dynamic palette tokens (`$text`, `$subtext`, `$surface`, `$accent`, `$fail`, `$check`) without drop shadows, borders, or pills.
  3. **Native Awk Pre-Sorting (`indexer.sh`)**: Replaced main-thread JavaScript sorting with native GNU awk `asort` in `dotfiles/hypr/scripts/quickshell/wallpaper/indexer.sh` (completing in 0.079s for 400+ wallpapers). Items are deterministically pre-sorted into categorized buckets (GIFs $\rightarrow$ static images $\rightarrow$ videos; chromatic hue $0^\circ-360^\circ \rightarrow$ achromatic lightness) before QuickShell ever parses the index.
  4. **Delegate Pooling & Zero-Duration Initial Snapping**:
     - Enabled `reuseItems: true` and quadrupled `cacheBuffer` in `WallpaperPicker.qml` to pool item allocations.
     - Clamped `highlightMoveDuration` to 0 ms when `!initialFocusSet`, snapping directly to the active wallpaper on open without dragging across the list.
     - Declared missing `let folderCount = localFolderModel.count;` in `syncLocalModel()`.
     - Removed the hidden `bgBlurThumb` layer, cutting texture memory and decoding bandwidth in half.
     - Added mtime guards in `qs_manager.sh` (`handle_wallpaper_prep`) to bypass redundant CPU sweeps when cache files exist.

### Battle 12: Compositor Layout Routing, KDE Frameworks Theming Coherence, and Pro Photo Pipeline
* **The Symptom**:
  1. A yellow Hyprland toast error `Runtime error in lua: =[C]:-1: Unknown dwindle layoutmsg: move -5` appeared whenever special workspaces (`special:magic`) were active or when windows were opened/closed/destroyed.
  2. In scrolling layout, window sizing was poorly proportioned: multiple windows did not split 50/50 across usable screen space, causing opened windows to sit off-screen or overflow, and manual user resizes were prone to being overridden.
  3. KDE Connect and KIO file picker dialogs opened with jarring aesthetic dissonance: bright white navigation bars with black breadcrumbs (`KUrlNavigator`) and bright white "Open" and "Cancel" buttons on top of dark file lists.
  4. Clicking on `.dng` (Adobe Digital Negative) and camera RAW files in PCManFM-Qt failed to open or threw unsupported format errors; Gnome Loupe could not decode RAW images.
* **The Root Cause**:
  1. **Compositor Context Routing Trap**: Hyprland's `layoutmsg` dispatcher possesses no target workspace parameter—it unconditionally dispatches commands to the *currently active workspace on the focused monitor*. Special workspaces run `dwindle` layout by rule (`rules.lua`). When `sync_workspace_layout()` ran on window lifecycle events from background scrolling workspaces, Hyprland delivered `layout("move -5")` directly to `dwindle` on the special workspace, which crashed with `Unknown dwindle layoutmsg`. Furthermore, `scroll_ribbon_left/right` had residual `move -col` / `move +col` dispatches on special workspaces.
  2. **Imbalanced Ribbon Column Sizing**: When a workspace had 1 window, `sync_workspace_layout()` expanded it to 1.0 (`colresize 1.0`). When a 2nd window opened, window 1 remained locked at 1.0 while window 2 opened at 0.5 off-screen.
  3. **KDE Frameworks 6 KColorScheme Incomplete Tables**: In `theme.nix`, `kdeglobals` was configured with only `[General] ColorScheme=BreezeDark` and `[KDE] colorScheme=BreezeDark`. Because it lacked the actual color tables (`[Colors:Header]`, `[Colors:Button]`, `[Colors:View]`), `KColorScheme` fell back to Qt's default light palette for toolbars and buttons.
  4. **Glycin Decoder Limitations**: Loupe uses `glycin-loaders`, which has no backend for Bayer RAW sensor arrays.
* **The Fix**:
  1. **Context-Aware Scrolling Layout Guard**: Implemented `is_active_context_scrolling()` in `scrolling.lua` to inspect `mon.specialWorkspace` and active window workspace. Never dispatch `layoutmsg` if any special workspace is open, and ensure events from background workspaces never execute layout messages into the active monitor context. Removed illegal `move -col`/`move +col` dispatches from special workspaces.
  2. **Usable Space Half-Width Sizing & Resize Memory**: Updated `sync_workspace_layout()` to default multiple windows to half (0.5) usable screen space (accounting for 52px left sidebar margin vs 12px topbar margin) so two tiled windows cleanly share the screen side-by-side. Implemented `user_resized_windows` tracking to ensure manual user resizes (via SUPER+SHIFT+Arrows, mouse wheel tandem resize, or border dragging) are strictly respected.
  3. **Complete BreezeDark Declarative Link & QSS Hardening**: Linked the full `${pkgs.kdePackages.breeze}/share/color-schemes/BreezeDark.colors` into `~/.config/kdeglobals`, providing complete dark definitions for `[Colors:Header]` and `[Colors:Button]`. Extended `qt-style.qss` with explicit styling for `QToolBar`, `QToolButton`, `QDialogButtonBox`, and `QFileDialog`.
  4. **Native Gwenview RAW Engine & Fast Header Extractor**: Added `kdePackages.gwenview` and `kdePackages.kimageformats` to `modules/system/packages.nix` for full LibRaw bayer processing; created an immediate high-speed thumbnail extraction runner (`raw-viewer` via ImageMagick `<5ms`) and associated `image/x-adobe-dng`, `image/dng`, and `image/x-raw` in `mimeapps.list`.

### Battle 13: Scrolling Layout Left-Edge Border Dragging Under Sidebar & Dual-Window Reciprocal Resizing
* **Date**: November 2026
* **The Symptom**:
  1. In scrolling layout, dragging the left border of a window with the mouse (or resizing an adjacent window to the left) caused the leftmost window to slide into negative coordinates past the 52px left margin, cropping out underneath the QuickShell sidebar.
  2. Resizing from an adjacent window never adjusted sibling windows proportionally, pushing columns off-screen and leaving void gaps instead of behaving like a cohesive split.
* **The Root Cause**:
  1. **Unclamped Tape Offset in Hyprland C++ Core**: Upstream Hyprland's `CScrollingAlgorithm::resizeTarget` adjusts the tape offset on left-edge resizing (`CScrollTapeController::adjustOffset(dx)`) to anchor the right edge on screen. However, `CScrollTapeController::setOffset` has zero boundary clamping against negative values. Previous Lua attempts to restore alignment called `hl.dispatch(hl.dsp.layout("move " .. (left_margin - cur_x)))`, which Hyprland rejected silently because `scrolling:layoutmsg move` only accepts `+col`, `-col`, or `col <idx>`.
  2. **One-Way Independent Resizing vs Dual-Window Expectation**: While Niri ribbons treat each column as an independent tape strip, a 2-window workspace requires zero-sum reciprocal resizing ($W_1 + W_2 = \text{usable\_width}$) to prevent off-screen drift. Resizing one column without balancing the neighbor left the layout unbalanced.
* **The Fix**:
  1. **Strict Left-Boundary Snapping**: Replaced illegal `layoutmsg move <pixels>` with native `hl.dispatch(hl.dsp.layout("move col 0"))` triggered on resize release, mouse move release (`SUPER + mouse:272`), and `window.active` whenever `wins[1].at.x < left_margin`.
  2. **Reciprocal Tandem Resizing**: Updated `smart_resize` and `sync_workspace_layout`: when 2 windows are present, resizing either window automatically balances the adjacent window so both windows cleanly fill 100% of usable width without clipping or off-screen drift.

### Battle 14: Scrolling Tape Camera Desync vs Window Relocation & Solid Black Mode Hairline Borders
* **Date**: November 2026
* **The Symptom**:
  1. In scrolling layout with 3+ windows, scrolling down the ribbon frequently caused windows to get stuck or violently shoved to the far left/right edges with half of a window cut off, completely blocking mouse wheel or keyboard ribbon navigation.
  2. In Wallpaper Kill / Solid Black Mode (`isSolidMode`), widgets and popups had no borders against the pure `#000000` OLED background, causing cards to visually dissolve into the void.
* **The Root Cause**:
  1. **Semantic Confusion Between Camera Viewport vs Window Movement**: In Hyprland's scrolling layout, `move col 0` is NOT a camera scrolling dispatcher—it is a window relocation command that moves the currently focused window into column index 0 on the tape. In a multi-window continuous ribbon, `first_x < left_margin` is the completely normal position of window 1 when scrolled right! An overzealous check on `window.active` and mouse release saw `first_x < left_margin` and repeatedly dispatched `move col 0` on the active window, displacing windows across the tape and desynchronizing the camera.
  2. **Zero Border Definition on OLED Black**: On an ASUS 2.8K OLED display with wallpaper killed, the root background is true `#000000`. QuickShell's default `borderWidth = 0` left popups and panel cards with zero visual boundary against the pure black desktop.
* **The Fix**:
  1. **Native Viewport Alignment (`fit tobeg`)**: Replaced destructive `move col 0` calls with native camera viewport commands (`layoutmsg fit tobeg`, `fit toend`, `fit active`). Origin snapping is now strictly restricted to 2-window workspaces or when 3+ windows drift into the rightward void (`first_x > left_margin`). Added focused window fallback for mouse wheel events and emergency recovery shortcuts (`SUPER + Home`, `SUPER + End`, `SUPER + BackSpace`).
  2. **Dynamic Subtle Hairline Borders**: Implemented `Config.effectiveBorderWidth` (1px in solid mode) and `Config.effectiveBorderColor` (`Theme.surface1` @ 0.40 alpha in solid mode) in `Config.qml` and wired them across `Floating.qml`, `SideBar.qml`, `TopBar.qml`, and all 8 main popup delegate cards.

### Battle 15: CEF Wayland Display Protocols, Steam Container Locale Compilations, and Zero-Stall Gaming Architecture
* **Date**: November 2026
* **The Symptom**:
  1. Spotify took 20–30 seconds to open, freezing desktop startup and frequently dumping core before falling back.
  2. Wine games launched via Lutris (such as GTA:SA, NFS:MW, Silksong, Wispr Flow) stalled for 30–70 seconds on launch during the "Launching" state, and new prefixes froze for over a minute.
* **The Root Cause**:
  1. **Nixpkgs Wayland DISPLAY Unset & Missing CEF Ozone Flags**: In Nixpkgs, setting `NIXOS_OZONE_WL=1` unsets `DISPLAY` in the Spotify launcher. Spotify's CEF engine requires explicit Ozone flags (`--enable-features=UseOzonePlatform --ozone-platform=wayland`) to bind to Wayland. When missing, CEF hangs attempting to discover an X11 display. A hasty initial workaround disabled the GPU sandbox, but first-principles investigation proved that disabling the sandbox was completely unnecessary: with native Ozone flags alone, Spotify maps in 0.61s with full Chromium seccomp GPU sandbox isolation intact.
  2. **UMU Floating-Tag Download Trap**: In upstream Lutris, games without an explicit `wine.version` default to `GE_PROTON_LATEST`, which sets `PROTONPATH="GE-Proton"`. In UMU (`umu_run.py` & `umu_proton.py`), floating keywords trigger `do_download = True`, causing UMU to query GitHub releases on every game launch, acquire an exclusive lock (`~/.local/share/umu/compatibilitytools.d.lock`), and download a 500MB Proton tarball into `~/.cache/umu/` before starting the game.
  3. **Dynamic Locale Generation in Valve's Pressure-Vessel**: When Proton is invoked via `umu-run`, Valve's `pressure-vessel` container runtime checks for host locales. Because `LANG=en_US.UTF-8` was passed in from the host, but the minimal container rootfs only includes `C.UTF-8`, `pv-adverb` invoked `pressure-vessel-locale-gen` / `localedef` dynamically on every single launch, burning CPU and freezing startup for 10–20 seconds.
  4. **Windows Menu Builder & Remote Polling**: Wine default prefix boots ran `winemenubuilder.exe`, traversing file associations and writing desktop shortcuts to host directories. Concurrently, `umu-run` polled remote GitHub/Steam APIs on startup for runtime updates.
  5. **Missing Vulkan Probe in FHS**: Upstream Lutris 0.5.22 hardcodes `/usr/bin/vulkaninfo --summary` in `gpu.py`. Without `vulkan-tools` inside Lutris's bubblewrap FHS environment, the probe threw `ENOENT`, forcing slow fallbacks to `lspci` and sysfs.
* **The Fix**:
  1. **Native Wayland CEF Injection with Full Sandbox Security**: In `modules/home/spicetify.nix`, wrapped Spotify execution and sync scripts with `--enable-features=UseOzonePlatform --ozone-platform=wayland "$@"`. Spotify maps cleanly in 0.61s natively under Wayland with full GPU sandbox security.
  2. **Runner Version Pinning**: Declaratively deployed `xdg.dataFile."lutris/runners/wine.yml"` with `wine.version: GE-Proton11-12-x86_64` and pinned installed Proton versions across all game YAMLs, ensuring UMU resolves local compatibility directories in `STEAM_COMPAT` directly without network calls or foreground downloads.
  3. **Declarative Universal System Configuration**: In `modules/home/desktop.nix`, declaratively deployed `xdg.dataFile."lutris/system.yml"` containing `LANG=C.UTF-8` (bypassing container locale compilation), `UMU_RUNTIME_UPDATE=0` (disabling network checks), `WINEDLLOVERRIDES=winemenubuilder.exe=d` (disabling menu builder), `DXVK_ASYNC=1` (asynchronous shader compiling), and `WINE_LARGE_ADDRESS_AWARE=1` (4GB space for 32-bit titles).
  4. **FHS Vulkan Tooling**: Overrode `lutris` with `extraPkgs = pkgs: [ pkgs.vulkan-tools ];` in `modules/system/gaming.nix`, providing `/usr/bin/vulkaninfo` for instant hardware detection.

---

## 3. The Power Strategy: Race-to-Sleep vs. Artificial Throttling

A common misconception in laptop battery optimization is that capping CPU clock frequency to low values saves battery. In modern Intel silicon (e.g. 13th Gen Raptor Lake-P):
* **Static Package Power**: Running the SoC and RAM at active voltage costs significant baseline power.
* **Race-to-Sleep**: It is far more battery-efficient to let CPU cores burst quickly at high frequencies (3.5 – 4.7 GHz) to finish the workload in 50 milliseconds and immediately return the package to deep sleep ($C8/C10$ states consuming <0.8W), rather than crawling at 400–700 MHz for seconds in active $C0$ state.
* **The Balance-Power Sweet Spot**: For maximum battery life on balanced mode, `balance_power` EPP with Turbo enabled (`CPU_BOOST_ON_BAT = 1`) delivers the optimal balance: aggressive downclocking and deep C-state residency when idle, with instantaneous burst capability when processing UI and compositor events. Combined with capping GPU clocks at 1100 MHz (below the exponential voltage knee) and ensuring VA-API hardware video decode is active, power drain drops significantly without any UI stutter.

---

## 4. Operational Principles for Distro Maintenance
1. **Never guess**: Check raw logs (`journalctl`, `pw-top`, `hyprctl configerrors`, `dmesg`).
2. **Never break reproducibility**: Every hardware quirk and service limit belongs in a declarative Nix module, never in an imperative one-off command.
3. **Keep the changelog lean and the chronicle rich**: `CHANGELOG.md` is for token-friendly commit summaries; this Chronicle is for deep architectural understanding, learnings, and personal engineering growth.
4. **Never leave out or mask errors**: Report every runtime failure, compositor warning banner, and diagnostic trace immediately—transparency is fundamental to system stability.
