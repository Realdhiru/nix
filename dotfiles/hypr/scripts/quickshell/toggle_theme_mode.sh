#!/usr/bin/env bash
# Super+L: switch the light/dark mode. state.json is the only source of the mode.
# The wallpaper palette is unchanged; generate.sh re-maps the roles for the new mode.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_CTL="${SCRIPT_DIR}/state_ctl.sh"
[ -f "$STATE_CTL" ] || STATE_CTL="$HOME/.config/hypr/scripts/quickshell/state_ctl.sh"

DESKTOP_STATE="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
WALLPAPER_FILE="$DESKTOP_STATE/wallpaper/current_wallpaper.txt"
GENERATOR="${NIX_CONFIG_DIR:-$HOME/nix}/dotfiles/wallust/generate.sh"
[ -x "$GENERATOR" ] || GENERATOR="$HOME/.config/wallust/generate.sh"

CURRENT=$("$STATE_CTL" get ui.themeMode)
if [ "$CURRENT" = "light" ]; then NEW="dark"; else NEW="light"; fi
"$STATE_CTL" set ui.themeMode "$NEW"

WALLPAPER="$(cat "$WALLPAPER_FILE" 2>/dev/null || true)"
if [ -x "$GENERATOR" ] && [ -f "$WALLPAPER" ]; then
    # Detached: the generator reloads Quickshell and the terminal when it finishes.
    nohup "$GENERATOR" "$WALLPAPER" "$NEW" >/dev/null 2>&1 &
else
    TERMINAL_OPACITY="${NIX_CONFIG_DIR:-$HOME/nix}/dotfiles/wallust/terminal-opacity.sh"
    source "$TERMINAL_OPACITY"
    apply_terminal_opacity --reload
fi

notify-send -a "Theme" "$( [ "$NEW" = "light" ] && echo "Light Mode" || echo "Dark Mode")" 2>/dev/null || true
echo "theme mode: $NEW"
