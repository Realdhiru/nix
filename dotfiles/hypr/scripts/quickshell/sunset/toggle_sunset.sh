#!/usr/bin/env bash
# QuickShell Sunset / Night Light Instant Toggle Utility
DESKTOP_STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_DIR="$DESKTOP_STATE_DIR/quickshell"
STATE_FILE="$STATE_DIR/state.json"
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
    # Currently ON -> Bypass all effects while preserving slider values in state.json
    bash "$SCRIPTS_DIR/state_ctl.sh" set sunset.active false
    bash "$SCRIPTS_DIR/restore_state.sh" --sunset-only

    notify-send -a "Night Light" -u low "OFF"
else
    # Currently OFF -> Re-enable saved state (or default 4500K if everything is neutral)
    HAS_MOD=0
    if [ -f "$STATE_FILE" ]; then
        if jq -e '.sunset // {} | (.temp != 6500 or .gamma != 100 or .sat != 100 or (.shadows // 0) != 0 or (.midtones // 0) != 0 or (.highlights // 0) != 0 or .grain != 0 or .crt != 0 or (.scanlines // 0) != 0 or (.chroma // 0) != 0 or (.grille // 0) != 0 or (.vignette // 0) != 0 or (.stereo3d // 0) != 0)' "$STATE_FILE" >/dev/null 2>&1; then
            HAS_MOD=1
        fi
    fi

    if [ "$HAS_MOD" -eq 1 ]; then
        bash "$SCRIPTS_DIR/state_ctl.sh" set sunset.active true
    else
        # Default warm sunset (4500K)
        bash "$SCRIPTS_DIR/state_ctl.sh" sunset 4500 100 100 0 0 true 0 0 0 0 0 0 0 0
    fi

    bash "$SCRIPTS_DIR/restore_state.sh" --sunset-only
    notify-send -a "Night Light" -u low "ON"
fi
