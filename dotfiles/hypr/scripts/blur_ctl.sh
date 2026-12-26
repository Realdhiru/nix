#!/usr/bin/env bash
# Blur strength for every window, widget, terminal and the lockscreen. One level (0-100) drives all of them.
#   blur_ctl.sh get          print the level
#   blur_ctl.sh set <0-100>  save, apply to Hyprland and hyprlock
#   blur_ctl.sh apply        re-apply the saved level (after a mode change)
# Level 0 turns blur off. Solid modes (kill, gaming, power-saver) keep blur off whatever the level.
set -euo pipefail

STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
LEVEL_FILE="$STATE_DIR/blur/level"
MODES_JSON="$STATE_DIR/modes/modes.json"
LOCK_CONF="$HOME/.cache/theme/hyprlock-blur.conf"
DEFAULT_LEVEL=33

level() {
    local v
    v=$(cat "$LEVEL_FILE" 2>/dev/null || true)
    case "$v" in ''|*[!0-9]*) v=$DEFAULT_LEVEL ;; esac
    [ "$v" -gt 100 ] && v=100
    printf '%s\n' "$v"
}

apply() {
    local l size passes on=true
    l=$(level)
    size=$(( 2 + (l * 18 + 50) / 100 ))
    passes=$(( 1 + l / 50 ))
    [ "$l" -eq 0 ] && on=false
    [ "$(jq -r 'if .computed.blur == false then "false" else "true" end' "$MODES_JSON" 2>/dev/null || echo true)" = false ] && on=false

    mkdir -p "$(dirname "$LOCK_CONF")"
    printf '$lock_blur_size = %s\n$lock_blur_passes = %s\n' "$size" "$([ "$l" -eq 0 ] && echo 0 || echo "$passes")" > "$LOCK_CONF.tmp"
    mv -f "$LOCK_CONF.tmp" "$LOCK_CONF"

    if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
        timeout 3 hyprctl eval "hl.config({ decoration = { blur = { enabled = $on, size = $size, passes = $passes } } })" >/dev/null 2>&1 || true
    fi
}

case "${1:-get}" in
    get) level ;;
    set)
        v="${2:?level 0-100}"
        case "$v" in ''|*[!0-9]*) echo "level must be 0-100" >&2; exit 1 ;; esac
        [ "$v" -gt 100 ] && v=100
        mkdir -p "$(dirname "$LEVEL_FILE")"
        printf '%s\n' "$v" > "$LEVEL_FILE.tmp" && mv -f "$LEVEL_FILE.tmp" "$LEVEL_FILE"
        apply
        ;;
    apply) apply ;;
    *) echo "usage: blur_ctl.sh {get|set <0-100>|apply}" >&2; exit 1 ;;
esac
