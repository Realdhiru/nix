#!/usr/bin/env bash
# QuickShell Sunset / Night Light Instant Toggle Utility
hyprctl() { timeout 3 env hyprctl "$@"; }
DESKTOP_STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
STATE_DIR="$DESKTOP_STATE_DIR/quickshell"
STATE_FILE="$STATE_DIR/state.json"
SAVED_FILE="$STATE_DIR/sunset_saved.json"
SHADER_FILE="$HOME/.cache/screen_shader.frag"

mkdir -p "$STATE_DIR"

IS_RUNNING=0
if [ -f "$STATE_FILE" ]; then
    ACTIVE=$(jq -r '.sunset.active // false' "$STATE_FILE" 2>/dev/null)
    if [ "$ACTIVE" = "true" ]; then
        IS_RUNNING=1
    fi
elif [ -f "$SHADER_FILE" ]; then
    IS_RUNNING=1
fi

if [ "$IS_RUNNING" -eq 1 ]; then
    # Currently ON -> Save state and turn OFF
    if [ -f "$STATE_FILE" ]; then
        jq '.sunset // {} | if (.temp != 6500 or .gamma != 100 or .sat != 100) then . else empty end' "$STATE_FILE" > "$SAVED_FILE.tmp" 2>/dev/null && \
        mv "$SAVED_FILE.tmp" "$SAVED_FILE" 2>/dev/null || true
    fi

    # Disable hyprsunset via identity matrix (keeps daemon alive for instant re-apply)
    hyprctl hyprsunset identity >/dev/null 2>&1 || true
    hyprctl hyprsunset gamma 100 >/dev/null 2>&1 || true

    # Disable shaders
    hyprctl eval "hl.config({ decoration = { screen_shader = '' } })" >/dev/null 2>&1 || true
    rm -f "$SHADER_FILE" "$HOME/.cache/screen_saturation.frag"

    # Update state.json: temp=6500, gamma=100, sat=100, grain=0, crt=0, active=false
    bash "$HOME/.config/hypr/scripts/quickshell/state_ctl.sh" sunset 6500 100 100 0 0 false

    notify-send -a "Night Light" -u low "OFF"
else
    # Currently OFF -> Restore state and turn ON
    RESTORED=0
    if [ -s "$SAVED_FILE" ] && [ -f "$STATE_FILE" ]; then
        exec 201>"$STATE_DIR/.state.lock"
        if flock -w 5 201; then
            if jq --slurpfile s "$SAVED_FILE" '.sunset = ($s[0] + {active: true})' "$STATE_FILE" > "$STATE_FILE.tmp.$$" 2>/dev/null && jq empty "$STATE_FILE.tmp.$$" 2>/dev/null; then
                mv -f "$STATE_FILE.tmp.$$" "$STATE_FILE"
                RESTORED=1
            else
                rm -f "$STATE_FILE.tmp.$$"
            fi
            flock -u 201 2>/dev/null || true
        fi
        exec 201>&- 2>/dev/null || true
    fi

    if [ "$RESTORED" -eq 0 ]; then
        # Default warm sunset (4500K)
        bash "$HOME/.config/hypr/scripts/quickshell/state_ctl.sh" sunset 4500 100 100 0 0 true
    fi

    bash "$HOME/.config/hypr/scripts/quickshell/restore_state.sh" --sunset-only
    notify-send -a "Night Light" -u low "ON"
fi
