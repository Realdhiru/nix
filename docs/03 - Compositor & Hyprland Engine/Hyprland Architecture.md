---
title: Hyprland Architecture
tags: [compositor, hyprland, wayland, rendering, aquamarine, vrr, zwlr-layer-shell]
---

# Hyprland Architecture

Hyprland serves as the Wayland display server and window compositor for this system. It is implemented in C++ and utilizes the modern **Aquamarine** rendering backend.

This document details the rendering pipeline, input latency characteristics, display server configuration, and Wayland layer-shell protocol hierarchy.

---

## 1. The Rendering Pipeline & Root Canvas Architecture

On traditional X11 window managers (i3, bspwm, AwesomeWM), window composition relies on external compositors (like Picom/Compton), introducing frame latency, visual tearing, and inconsistent multi-monitor refresh rates. Under Wayland, Hyprland directly controls hardware framebuffers, presentation timings, and client surface composition.

### Hardware Framebuffer Composite Hierarchy (Bottom to Top)

Hyprland composes each monitor frame in a strict bottom-to-top hardware pass (`renderWorkspace` in `src/render/OpenGL.cpp`):

```
┌─────────────────────────────────────────────────────────────┐
│ 5. ZWLR Overlay Layer (qs-floating-overlay, Lock, NotifToast)│
├─────────────────────────────────────────────────────────────┤
│ 4. ZWLR Top Layer     (TopBar, status panels)               │
├─────────────────────────────────────────────────────────────┤
│ 3. Toplevel Windows   (Alacritty, Brave, PCManFM-Qt)        │
├─────────────────────────────────────────────────────────────┤
│ 2. ZWLR Bottom Layer  (Desktop widgets, conky)              │
├─────────────────────────────────────────────────────────────┤
│ 1. ZWLR Background    (awww, mpvpaper, hyprpaper surfaces)  │
├─────────────────────────────────────────────────────────────┤
│ 0. Compositor Root Canvas (Hyprland Internal Clear & Splash)│
└─────────────────────────────────────────────────────────────┘
```

#### Layer 0: The Compositor Root Canvas
Before compositing any client window or panel, Hyprland clears the display output buffer with its internal canvas:
1. **Background Clear**: Cleared to `misc:background_color` (`0x000000` for pure OLED shutoff).
2. **Built-in Fallback Mascot**: If `force_default_wallpaper != 0`, Hyprland paints its internal anime mascot texture directly to Layer 0. If `disable_hyprland_logo = true`, the logo rendering is suppressed.
3. **Compositor Splash Rendering**: If `disable_splash_rendering = false`, Hyprland’s internal Cairo/Pango text renderer paints a splash quote onto Layer 0, rendered with `misc:splash_font_family` (`JetBrainsMono Nerd Font`).

#### Why Native Splash Cannot Render Over External Wallpapers
- The `zwlr_layer_shell_v1` protocol dictates that external wallpaper clients (`awww`, `mpvpaper`) run at `ZWLR_LAYER_SHELL_V1_LAYER_BACKGROUND` (Layer 1).
- Hyprland's internal fallback wallpaper is drawn inside Layer 0 *before* the splash text is painted, allowing the quote to appear over the fallback mascot.
- However, when an external wallpaper client runs, its opaque full-screen surface is composited at Layer 1—physically above Layer 0. Compositors do not inject internal Layer 0 decorations above client surfaces without modifying compositor source code.

---

## 2. The `zwlr` Protocol Namespace Explained

In the Wayland ecosystem, protocols follow a standardized governance and naming convention:
- **`wl_` (Core Wayland)**: Base protocols ratified by the core Wayland specification (e.g. `wl_compositor`, `wl_surface`, `wl_seat`).
- **`xdg_` (Cross-Desktop Group)**: Cross-environment desktop standards maintained by freedesktop.org (e.g. `xdg_shell`, `xdg_toplevel` for regular application windows).
- **`ext_` (Staging Extension)**: Community-proposed extensions working toward broad standardization.
- **`zwlr_` (wlroots vendor extension)**:
  - **`z`**: Signifies an experimental or evolving extension (may revise interface versions).
  - **`wlr`**: Originates from the **wlroots** project (the foundational library pioneered by Drew DeVault / Sway, adopted widely across Wayland compositors including Hyprland).
  - **`layer_shell_v1`**: Provides desktop components (panels, notification overlays, wallpapers, lockscreens) declarative layering, exclusive zone reservation, and edge anchoring relative to monitor geometry.

---

## 3. Low-Latency Gaming Pipeline

When running performance-critical workloads or full-screen gaming (e.g., Proton / Lutris titles), desktop composition can be bypassed on demand (`SUPER + SHIFT + G`):

- **Direct Scanout (`render:direct_scanout = 2`)**: Allows full-screen game surfaces to scan out directly to the display controller, bypassing the compositor framebuffer and reducing input latency to zero.
- **Adaptive Sync (VRR)**: Dynamically adjusts display refresh rates to match rendering framerates, eliminating stutter and frame pacing jitter.
- **Asynchronous Tearing**: Selectively allowed on full-screen surfaces for competitive low-latency applications.
- **Automated Blur Bypass**: Compositor blur and transparency passes are suppressed, redirecting 100% of GPU compute to the game engine.

## Related Nodes
- [[Lua Configuration Model]]
- [[Compositor Rules & Opacity]]
- [[Intel GPU Ring Buffer Trap]]
- [[Theme.qml & Semantic Roles]]
