#!/usr/bin/env bash
# tracker_toggle.sh -- QuickShell BatteryPopup FindMy Tracker Lifecycle Controller
# Single domain owner: battery widget action row & FindMy beacon state
set -euo pipefail

STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}/tracker"
STATUS_FILE="$STATE_DIR/status.json"
KEY_FILE="$STATE_DIR/advertisement.key"
LOCK_FILE="$STATE_DIR/.tracker.lock"

mkdir -p "$STATE_DIR"

# Seed default key if not present
if [ ! -f "$KEY_FILE" ]; then
    if [ -f "/tmp/mykeys/advertisement.key" ]; then
        cp "/tmp/mykeys/advertisement.key" "$KEY_FILE"
    else
        echo "V0zPPVqQA++laCGI4ujaeMvJ+lUiQVq57AIQ1Q==" > "$KEY_FILE"
    fi
fi

is_active() {
    if pgrep -x "findmy-beacon" >/dev/null 2>&1; then
        return 0
    else
        return 1
    fi
}

sync_state() {
    local running=false
    if is_active; then
        running=true
    fi
    exec 202>"$LOCK_FILE"
    if flock -w 5 202; then
        local tmp="$STATUS_FILE.tmp.$$"
        jq -n -c --argjson active "$running" --argjson ts "$(date +%s)" '{"active": $active, "timestamp": $ts}' > "$tmp"
        mv -f "$tmp" "$STATUS_FILE"
        flock -u 202 2>/dev/null || true
    fi
    exec 202>&- 2>/dev/null || true
    echo "$running"
}

ACTION="${1:-toggle}"

case "$ACTION" in
    status)
        sync_state >/dev/null
        if is_active; then
            echo "active"
        else
            echo "inactive"
        fi
        ;;
    start)
        if ! is_active; then
            # Spawn daemon detached via setsid (no sudo prompt hang, uses kernel capabilities)
            BEACON_BIN="$(command -v findmy-beacon 2>/dev/null || echo "$HOME/Projects/findmy-linux/findmy-beacon")"
            if [ -x "$BEACON_BIN" ]; then
                setsid "$BEACON_BIN" -f "$KEY_FILE" -t 2000 -d >/dev/null 2>&1 || true
            fi
        fi
        sync_state >/dev/null
        if is_active; then
            notify-send -a "FindMy" "Tracker Active" -t 1500
        else
            notify-send -a "FindMy" "Tracker Error" -t 1500
        fi
        ;;
    stop)
        pkill -x "findmy-beacon" 2>/dev/null || true
        sync_state >/dev/null
        notify-send -a "FindMy" "Tracker Inactive" -t 1500
        ;;
    toggle)
        if is_active; then
            "$0" stop
        else
            "$0" start
        fi
        ;;
    *)
        echo "Usage: tracker_toggle.sh [status|start|stop|toggle]" >&2
        exit 1
        ;;
esac
