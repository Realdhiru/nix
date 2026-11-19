#!/usr/bin/env bash
set -euo pipefail

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/desktop/tracker"
STATUS_FILE="$STATE_DIR/status.json"
KEY_FILE="$STATE_DIR/advertisement.key"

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
    echo "{\"active\":$running,\"timestamp\":$(date +%s)}" > "$STATUS_FILE.tmp"
    mv "$STATUS_FILE.tmp" "$STATUS_FILE"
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
esac
