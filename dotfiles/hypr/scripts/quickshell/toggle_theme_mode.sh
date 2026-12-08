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
# Cycle: light -> glass -> dark -> light.
case "$CURRENT" in
    light) NEW="glass" ;;
    glass) NEW="dark" ;;
    *) NEW="light" ;;
esac
"$STATE_CTL" set ui.themeMode "$NEW"

WALLPAPER="$(cat "$WALLPAPER_FILE" 2>/dev/null || true)"
# Instant path: a palette for this wallpaper and mode was generated before, so swap it in now.
CACHED="$HOME/.cache/theme/modes/$(printf '%s' "$WALLPAPER" | sha1sum | cut -c1-16)-$NEW.json"
if [ -f "$CACHED" ]; then
    cp -f "$CACHED" "$HOME/.cache/theme/colors.json"
    timeout 3 quickshell ipc -p "$HOME/.config/hypr/scripts/quickshell/Shell.qml" call main reloadTheme >/dev/null 2>&1 || true
fi
if [ -x "$GENERATOR" ] && [ -f "$WALLPAPER" ]; then
    # Detached: refreshes every palette file (terminal, GTK, Hyprland) and reloads them.
    nohup "$GENERATOR" "$WALLPAPER" "$NEW" >/dev/null 2>&1 &
else
    TERMINAL_OPACITY="${NIX_CONFIG_DIR:-$HOME/nix}/dotfiles/wallust/terminal-opacity.sh"
    source "$TERMINAL_OPACITY"
    apply_terminal_opacity --reload
fi

case "$NEW" in
    light) label="Light" ;;
    glass) label="Glass" ;;
    *) label="Dark" ;;
esac
notify-send -a "Theme" "$label" 2>/dev/null || true
echo "theme mode: $NEW"
