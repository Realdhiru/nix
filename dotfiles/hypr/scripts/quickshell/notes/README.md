# Torn Paper Scrapbook (Quickshell Desk Notes)

> A lightweight, authentic torn paper note pinned to your desktop wall with collected page bundles, full system theme synchronization, free dragging/resizing, fluid animations, and floating quick-capture for Wayland compositors (Hyprland, Sway, River), powered natively by [Quickshell](https://github.com/outfoxxed/quickshell).

```
        ▲ [Forged Iron Nail]
  /\/\/\/\/\/\/\/\/\/\/\/\/\/\ [Torn Ragged Edge]
 ┌───────────────────────────────┐
 │ 📝 Desk Scrapbook     ◀ 1/3 ▶ │
 │ ───────────────────────────── │
 │ • Thought inscribed here      │
 │ • Another collected note      │
 │                               │
 │                           ◢ [Resize Dog-Ear]
 └───────────────────────────────┘
```

## ✨ Highlights

- **Authentic Torn Page & Collected Bundles**:
  - Ragged, torn perforated top edge mimicking paper ripped straight out of a spiral or stitched book.
  - Bundles of collected torn pages underneath, visible as angled sheets stacked behind the active note.
  - Hand-forged rustic iron nail hammered at the top center with realistic chisel facets and soft directional shadow.
  - Curled dog-ear bottom-right corner acting as an interactive resize grip.
- **Pure Notes — No Unwanted Checkboxes**:
  - Clean, unencumbered note rows with fountain-pen bullet points (`•`).
  - Double-click any note to edit text inline.
  - Hover reveals a tiny delete `×` button.
- **Full System Theme Synchronization**:
  - Dynamically binds to `Theme.qml` (Wallust dynamic palette tokens):
    - **Light Mode**: Warm aged parchment (`#FBF6EA`), dark walnut charcoal ink (`#24170F`, contrast > 10:1), and forged iron tack.
    - **Dark Mode**: Soft frosted slate card, crisp high-contrast white/cream ink, and dynamic primary accents.
- **Movable & Resizable Without Lag**:
  - **Drag Anywhere**: Click and drag the top header bar to position the note anywhere on your wallpaper.
  - **Strict Bar Clearance Clamping**: Boundary limits automatically respect TopBar and SideBar positions, preventing overlap.
  - **Resize on the Fly**: Drag the curled bottom-right dog-ear corner to smoothly resize width and height.
  - **Persistent Geometry**: Position (`x`, `y`) and size (`w`, `h`) are saved atomically into `notes.json` and restored automatically across reboots/reloads.
- **Native Wayland Layer-Shell Architecture**:
  - **Desk Note (`WlrLayer.Bottom`)**: Rests on your wallpaper beneath application windows with `mask: Region` so clicks outside pass directly through to the wallpaper.
  - **Quick-Spawn Modal (`WlrLayer.Overlay`)**: Press `SUPER + I` anywhere to summon a floating torn slip card, type your thought, hit `Enter`, and it instantly pins into the desk note.
  - **Hide & Show Controls**: Click the `✕` button on the note header to hide it; press `SUPER + SHIFT + I` to toggle it back anytime.

---

## 🚀 Quick Start & Standalone Usage

### Dependencies
- [Quickshell](https://github.com/outfoxxed/quickshell)
- `jq`
- `bash`

### Running Standalone
```bash
quickshell -p standalone.qml
```

### IPC Controls
```bash
# Toggle floating quick-capture card (bind to SUPER + I)
quickshell ipc -p /path/to/Shell.qml call quicknote toggle

# Toggle desktop note visibility (bind to SUPER + SHIFT + I)
quickshell ipc -p /path/to/Shell.qml call desktopnotes toggle

# Flip to next page
quickshell ipc -p /path/to/Shell.qml call desktopnotes next

# Flip to previous page
quickshell ipc -p /path/to/Shell.qml call desktopnotes prev
```

---

## 📜 License
GPL-3.0-or-later
