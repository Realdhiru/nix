#!/usr/bin/env bash
# Toggle the settings window. A second press closes it.
set -u

dir="$(cd "$(dirname "$0")" && pwd)"
pidfile="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/qs-settings.pid"

running_pid() {
    local pid
    [ -r "$pidfile" ] || return 1
    pid=$(cat "$pidfile" 2>/dev/null) || return 1
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && printf '%s\n' "$pid"
}

case "${1:-toggle}" in
    toggle)
        if pid=$(running_pid); then
            kill "$pid" 2>/dev/null || true
            rm -f "$pidfile"
        else
            qs_bin="quickshell"
            command -v "$qs_bin" >/dev/null 2>&1 || qs_bin="qs"
            "$qs_bin" -p "$dir/shell.qml" >/dev/null 2>&1 &
            printf '%s\n' "$!" > "$pidfile"
        fi
        ;;
    *)
        echo "Usage: settings.sh [toggle]" >&2
        exit 1
        ;;
esac
