#!/usr/bin/env bash
# Terminal background opacity. Matches the Quickshell popup opacity for the current mode:
# solid (kill, gaming, power-saver) = 1.0, else the shell panel opacity theme.sh computed for this wallpaper.

apply_terminal_opacity() {
    local desktop_state="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
    local state_file="$desktop_state/quickshell/state.json"
    local settings_file="$HOME/.config/hypr/settings.json"
    local alacritty_colors="$HOME/.cache/theme/alacritty-colors.toml"
    local modes_json="$desktop_state/modes/modes.json"
    local power_profile opacity mode popup

    power_profile="$(cat "$desktop_state/power/profile" 2>/dev/null || echo "")"
    mode="${THEME_UI_MODE:-$(jq -r ".mode // \"glass\"" "$HOME/.cache/theme/theme.json" 2>/dev/null || echo glass)}"
    popup="$(jq -r '.popupOpacity // 0.14' "$settings_file" 2>/dev/null || echo "0.14")"

    if [ "$(jq -r '.computed.opacity_solid // false' "$modes_json" 2>/dev/null || echo false)" = "true" ]; then
        opacity="1.0"
    elif [ -f "$desktop_state/modes/wallpaper_killed" ] || [ -f "$desktop_state/modes/gaming_mode" ] || [ "$power_profile" = "power-saver" ] \
        || [ "$(jq -r '.modes.wallpaperKilled // false' "$state_file" 2>/dev/null || echo false)" = "true" ] \
        || [ "$(jq -r '.modes.gaming // false' "$state_file" 2>/dev/null || echo false)" = "true" ]; then
        opacity="1.0"
    elif [ -n "${THEME_PANEL_OPACITY:-}" ]; then
        opacity="$THEME_PANEL_OPACITY"
    elif [ "$mode" = "light" ]; then
        opacity="0.30"
    else
        opacity="$popup"
    fi

    if [ -f "$alacritty_colors" ]; then
        sed -i -E "s/^opacity = [0-9.]+$/opacity = ${opacity}/" "$alacritty_colors"
    fi

    if [ "${1:-}" = "--reload" ]; then
        alacritty msg config "window.opacity = ${opacity}" >/dev/null 2>&1 || alacritty msg config -r >/dev/null 2>&1 &
    fi
}

# If executed directly as a script (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    apply_terminal_opacity "$@"
fi
