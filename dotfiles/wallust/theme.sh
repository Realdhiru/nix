#!/usr/bin/env bash
# theme.sh -- the only place that decides the shell theme.
#
# Inputs
#   ui.themeMode                  requested mode (light | glass | dark), quickshell/state.json
#   modes.json active flags       wallpaper-kill and power-saver force the dark, solid theme
#   current_wallpaper.txt         palette source
#   settings.json                 popupOpacity and cardOpacity for the dark mode
#
# Output
#   ~/.cache/theme/theme.json     palette tokens + mode + solid flag + surface opacities
#   ~/.cache/theme/colors.json    palette tokens (written by generate.sh)
#
# Usage
#   theme.sh apply    make the palette match the inputs, write theme.json, reload the shell
#   theme.sh write    write theme.json from the current palette (generate.sh calls this)
#   theme.sh cycle    advance the requested mode (light -> glass -> dark -> light) and apply
set -euo pipefail

STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
STATE_JSON="$STATE_DIR/quickshell/state.json"
MODES_JSON="$STATE_DIR/modes/modes.json"
WALL_FILE="$STATE_DIR/wallpaper/current_wallpaper.txt"
SETTINGS_JSON="$HOME/.config/hypr/settings.json"
CACHE="$HOME/.cache/theme"
MODES_CACHE="$CACHE/modes"
SHELL_QML="$HOME/.config/hypr/scripts/quickshell/Shell.qml"

SELF="$(readlink -f "${BASH_SOURCE[0]}")"
GEN="$(dirname "$SELF")/generate.sh"

requested_mode() {
    local m
    m=$(jq -r '.ui.themeMode // "dark"' "$STATE_JSON" 2>/dev/null || true)
    case "$m" in light|glass|dark) printf '%s\n' "$m" ;; *) printf 'dark\n' ;; esac
}

flag() {
    jq -r --arg k "$1" '.active[$k] // false' "$MODES_JSON" 2>/dev/null || printf 'false\n'
}

setting() {
    jq -r --arg k "$1" --argjson d "$2" '.[$k] // $d' "$SETTINGS_JSON" 2>/dev/null || printf '%s\n' "$2"
}

wall_key() {
    local wall
    wall=$(cat "$WALL_FILE" 2>/dev/null || true)
    printf '%s' "$wall" | sha1sum | cut -c1-16
}

write_state_mode() {
    local tmp
    tmp=$(mktemp "$STATE_JSON.XXXX")
    jq --arg m "$1" '.ui.themeMode = $m' "$STATE_JSON" > "$tmp" && mv -f "$tmp" "$STATE_JSON"
}

# Effective mode and solid flag from the inputs. Kill and power-saver win over the requested mode.
resolve() {
    local req
    req=$(requested_mode)
    if [ "$(flag wallpaper-kill)" = true ] || [ "$(flag power-saver)" = true ]; then
        RESOLVED_MODE=dark
        RESOLVED_SOLID=true
    else
        RESOLVED_MODE=$req
        RESOLVED_SOLID=false
    fi
    RESOLVED_REQUESTED=$req
}

# Write theme.json from the palette that is in colors.json right now.
write_theme() {
    resolve
    local panel card backing popup card_default
    popup=$(setting popupOpacity 0.14)
    card_default=$(setting cardOpacity 0.04)
    case "$RESOLVED_MODE" in
        light) panel=0.30; card="$card_default"; backing=0.18 ;;
        glass) panel=0.22; card=0.12; backing=0.06 ;;
        *)     panel="$popup"; card="$card_default"; backing=0.04 ;;
    esac
    if [ "$RESOLVED_SOLID" = true ]; then panel=1.0; card=1.0; backing=0.0; fi

    local tmp="$CACHE/theme.json.tmp"
    jq --arg mode "$RESOLVED_MODE" --arg requested "$RESOLVED_REQUESTED" --argjson solid "$RESOLVED_SOLID" \
       --argjson panel "$panel" --argjson card "$card" --argjson backing "$backing" \
       '. + {mode: $mode, requested: $requested, solid: $solid,
             surfaces: {panel: $panel, card: $card, backing: $backing}}' \
       "$CACHE/colors.json" > "$tmp" && mv -f "$tmp" "$CACHE/theme.json"
}

apply() {
    resolve
    local key wall
    if [ "$RESOLVED_SOLID" = true ]; then
        key=neutral
    else
        key="$(wall_key)-$RESOLVED_MODE"
    fi

    # Palette: reuse the cached palette for this wallpaper and mode; generate it once otherwise.
    mkdir -p "$MODES_CACHE" "$CACHE"
    if [ -f "$MODES_CACHE/$key.json" ]; then
        cp -f "$MODES_CACHE/$key.json" "$CACHE/colors.json"
    elif [ "$RESOLVED_SOLID" = true ]; then
        "$GEN" --neutral >/dev/null 2>&1 || true
        cp -f "$CACHE/colors.json" "$MODES_CACHE/$key.json" 2>/dev/null || true
    else
        wall=$(cat "$WALL_FILE" 2>/dev/null || true)
        if [ -n "$wall" ] && [ -f "$wall" ]; then
            "$GEN" "$wall" "$RESOLVED_MODE" >/dev/null 2>&1 || true
            cp -f "$CACHE/colors.json" "$MODES_CACHE/$key.json" 2>/dev/null || true
        fi
    fi

    write_theme
    timeout 3 quickshell ipc -p "$SHELL_QML" call main reloadTheme >/dev/null 2>&1 || true
}

cycle() {
    local req next label
    req=$(requested_mode)
    case "$req" in
        light) next=glass ;;
        glass) next=dark ;;
        *)     next=light ;;
    esac
    write_state_mode "$next"
    case "$next" in light) label="Light" ;; glass) label="Glass" ;; *) label="Dark" ;; esac
    notify-send -a "Theme" "$label" 2>/dev/null || true
    # Detached: generating a new palette takes seconds; the shell reloads when it is ready.
    nohup "$SELF" apply >/dev/null 2>&1 &
    printf '%s\n' "$next"
}

case "${1:-apply}" in
    # Serialise applies so fast Super+L presses cannot interleave palette writes.
    apply) mkdir -p "$CACHE"; exec 8>"$CACHE/.apply.lock"; flock 8; apply ;;
    write) write_theme ;;
    cycle) cycle ;;
    *) echo "usage: theme.sh {apply|write|cycle}" >&2; exit 1 ;;
esac
