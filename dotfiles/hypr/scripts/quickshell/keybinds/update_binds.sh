#!/usr/bin/env bash
# =============================================================================
# update_binds.sh — Generates atomic keybinds state from live Hyprland IPC
# Single domain owner: QuickShell Keybinds Popup
# Output: ${XDG_STATE_HOME:-$HOME/.local/state}/desktop/keybinds/binds.json
# =============================================================================
set -euo pipefail

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/desktop/keybinds"
mkdir -p "$STATE_DIR"
STATE_FILE="$STATE_DIR/binds.json"
TMP_FILE="$STATE_DIR/binds.json.tmp.$$"

# Guard against missing hyprctl (e.g. outside wayland session)
if ! command -v hyprctl >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
    exit 0
fi

# Acquire flock to prevent overlapping writes
exec 200>"$STATE_DIR/.lock"
flock -n 200 || exit 0

raw_binds="$(hyprctl binds -j 2>/dev/null || echo "[]")"
if [ -z "$raw_binds" ] || [ "$raw_binds" = "[]" ]; then
    exit 0
fi

jq -n --argjson raw "$raw_binds" '
  ($raw | [.[] | select(.has_description == true and .description != "") | {
    mods: (
      (if (.modmask | (. / 64 % 2 | floor) == 1) then "SUPER" else "" end) +
      (if (.modmask | (. / 4 % 2 | floor) == 1) then (if (.modmask | (. / 64 % 2 | floor) == 1) then " + CTRL" else "CTRL" end) else "" end) +
      (if (.modmask | (. / 8 % 2 | floor) == 1) then (if ((.modmask | (. / 64 % 2 | floor) == 1) or (.modmask | (. / 4 % 2 | floor) == 1)) then " + ALT" else "ALT" end) else "" end) +
      (if (.modmask | (. / 1 % 2 | floor) == 1) then (if ((.modmask | (. / 64 % 2 | floor) == 1) or (.modmask | (. / 4 % 2 | floor) == 1) or (.modmask | (. / 8 % 2 | floor) == 1)) then " + SHIFT" else "SHIFT" end) else "" end)
    ),
    key: .key,
    desc: .description,
    category: (
      if (.description | test("scroll|ribbon|resize window|shrink window|expand window|dwindle and scrolling"; "i")) then "Scrolling"
      elif (.description | test("widget|topbar|bar|wallpaper|calendar|monitors|sunset|notes|keybind|cheatsheet|quick add"; "i")) then "Widgets"
      elif (.description | test("volume|brightness|media|audio|mute|sink|broadcast|mic"; "i")) then "Media"
      elif (.description | test("mode|gaming|coffee|power|battery|display orientation|suspend|screenshot|ocr|recording|kde connect|quickshell|reload compositor"; "i")) then "System"
      elif (.description | test("app|web app|whatsapp|youtube|github|chatgpt"; "i")) then "Apps"
      elif (.description | test("terminal|browser|launcher|finder|emoji|editor|file manager|close focused|lock|bluetooth"; "i")) then "Core"
      elif (.description | test("focus|move|swap|fullscreen|split|floating|center|workspace|magic|music|pin active|pseudo|drag window"; "i")) then "Window"
      else "Other"
      end
    )
  }] | unique_by(.mods + "+" + .key) | sort_by(.category, .mods, .key)) as $items |
  {
    updated_at: (now | floor),
    total: ($items | length),
    categories: ["All", "Core", "Window", "Scrolling", "Widgets", "Media", "System", "Apps"],
    binds: $items
  }
' > "$TMP_FILE"

mv -f "$TMP_FILE" "$STATE_FILE"
chmod 644 "$STATE_FILE"
