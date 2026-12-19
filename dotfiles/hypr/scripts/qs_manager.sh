#!/usr/bin/env bash

# Strict execution environment
set -uo pipefail

# -----------------------------------------------------------------------------
# GLOBAL VARS
# -----------------------------------------------------------------------------
SCRIPTS_DIR="$HOME/.config/hypr/scripts/quickshell"
SHELL_QML_PATH="$SCRIPTS_DIR/Shell.qml"

hyprctl() { timeout 3 env hyprctl "$@"; }

# Resolve the correct NixOS binary dynamically
QS_BIN=""
if command -v quickshell >/dev/null 2>&1; then
    QS_BIN="quickshell"
elif command -v qs >/dev/null 2>&1; then
    QS_BIN="qs"
else
    # Failsafe abort if the binary isn't in PATH
    exit 1
fi

# -----------------------------------------------------------------------------
# FAST PATH: WORKSPACE SWITCHING
# Must be first — before any sourcing, caching, or pgrep.
# -----------------------------------------------------------------------------
ACTION="${1:-}"
TARGET="${2:-}"
SUBTARGET="${3:-}"

# -----------------------------------------------------------------------------
# ORPHAN REAPER: Clean up stateless follower processes spawned by QuickShell.
# -----------------------------------------------------------------------------
reap_qs_orphans() {
    pkill -9 -f "playerctl -a --follow" 2>/dev/null || true
    pkill -9 -f "cava -p .*cava_topbar.conf" 2>/dev/null || true
    pkill -9 -f "udevadm monitor --subsystem-match" 2>/dev/null || true
}

QS_LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/desktop/quickshell"
QS_LOG_FILE="$QS_LOG_DIR/quickshell.log"
QS_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
QS_INSTANCE_LOCK="$QS_RUNTIME_DIR/quickshell-shell.lock"
QS_PID_FILE="$QS_RUNTIME_DIR/quickshell-shell.pid"

qs_ipc() {
    timeout 5 "$QS_BIN" ipc "$@"
}

shell_is_running() {
    local pid
    if [ -r "$QS_PID_FILE" ]; then
        read -r pid < "$QS_PID_FILE" 2>/dev/null || true
        if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
            local cmd
            cmd=$(ps -o args= -p "$pid" 2>/dev/null || true)
            if echo "$cmd" | grep -Fq -- "$SHELL_QML_PATH"; then
                return 0
            fi
        fi
    fi
    pgrep -f -- "$SHELL_QML_PATH" >/dev/null 2>&1
}

start_shell() {
    mkdir -p "$QS_LOG_DIR"
    # Launch QuickShell in its own transient user service so it survives if the
    # caller's process group is reaped (e.g. non-interactive/agent shells).
    if command -v systemd-run >/dev/null 2>&1 && \
       systemd-run --user --collect --quiet \
           -p "StandardOutput=file:$QS_LOG_FILE" \
           -p "StandardError=file:$QS_LOG_FILE" \
           "$QS_BIN" -p "$SHELL_QML_PATH" >/dev/null 2>&1; then
        local qs_pid
        qs_pid=$(pgrep -n -f -- "$SHELL_QML_PATH" 2>/dev/null || true)
        if [[ "$qs_pid" =~ ^[0-9]+$ ]]; then
            printf '%s\n' "$qs_pid" > "$QS_PID_FILE.tmp"
            mv -f "$QS_PID_FILE.tmp" "$QS_PID_FILE"
        fi
        return 0
    fi
    # Fallback when systemd user session is unavailable
    nohup "$QS_BIN" -p "$SHELL_QML_PATH" > "$QS_LOG_FILE" 2>&1 </dev/null 9>&- &
    local qs_pid=$!
    printf '%s\n' "$qs_pid" > "$QS_PID_FILE.tmp"
    mv -f "$QS_PID_FILE.tmp" "$QS_PID_FILE"
    disown "$qs_pid" 2>/dev/null || true
}

stop_shell() {
    local pid
    if [ -r "$QS_PID_FILE" ]; then
        read -r pid < "$QS_PID_FILE" 2>/dev/null || true
        if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
            kill -15 "$pid" 2>/dev/null || true
            local i
            for (( i=0; i<10; i++ )); do
                kill -0 "$pid" 2>/dev/null || break
                read -t 0.05 -N 0 2>/dev/null || true
            done
            if kill -0 "$pid" 2>/dev/null; then
                kill -9 "$pid" 2>/dev/null || true
            fi
        fi
    fi
    pkill -9 -f -- "$SHELL_QML_PATH" 2>/dev/null || true
    rm -f "$QS_PID_FILE"
    reap_qs_orphans
}

if [[ "$ACTION" == "start" || "$ACTION" == "reload" || ( "$ACTION" == "toggle" && "$TARGET" == "quickshell" ) ]]; then
    exec 9>"$QS_INSTANCE_LOCK"
    flock -w 10 9 || { echo "qs_manager.sh: shell-operation lock timed out" >&2; exit 1; }

    if [[ "$ACTION" == "reload" ]]; then
        # Remember the open widget so the new shell can reopen it.
        reopen_file="$QS_RUNTIME_DIR/quickshell-reopen"
        if qs_ipc -p "$SHELL_QML_PATH" call main openState > "$reopen_file.tmp" 2>/dev/null && [ -s "$reopen_file.tmp" ]; then
            mv -f "$reopen_file.tmp" "$reopen_file"
        else
            rm -f "$reopen_file.tmp"
        fi
        stop_shell
        start_shell
        exit 0
    elif [[ "$ACTION" == "start" ]]; then
        if ! shell_is_running; then start_shell; fi
    elif shell_is_running; then
        stop_shell
        notify-send -a "QuickShell" -u low "QuickShell OFF" 2>/dev/null || true
    else
        start_shell
        notify-send -a "QuickShell" -u low "QuickShell ON" 2>/dev/null || true
    fi
    exit 0
fi

if [[ "$ACTION" == "toggle" && ("$TARGET" == "topbar" || "$TARGET" == "bar") ]]; then
    qs_ipc -p "$SHELL_QML_PATH" call main handleCommand "toggle" "topbar" "" >/dev/null 2>&1 || qs_ipc -p "$SHELL_QML_PATH" call topbar toggle >/dev/null 2>&1
    exit 0
fi

if [[ "$ACTION" == "position" && ("$TARGET" == "topbar" || "$TARGET" == "bar") ]]; then
    qs_ipc -p "$SHELL_QML_PATH" call main handleCommand "position" "topbar" "$SUBTARGET" >/dev/null 2>&1 || qs_ipc -p "$SHELL_QML_PATH" call topbar setPosition "$SUBTARGET" >/dev/null 2>&1
    exit 0
fi

if [[ "$ACTION" == "open" || "$ACTION" == "toggle" || "$ACTION" == "close" ]]; then
    if [[ "$TARGET" == "wallpaper" && -z "$SUBTARGET" ]]; then
        _wall_state_dir="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}/wallpaper"
        _wall_file="$_wall_state_dir/current_wallpaper.txt"
        _last_file="$_wall_state_dir/last_wallpaper.txt"
        _cur_src=""
        if [ -s "$_wall_file" ]; then
            read -r _cur_src < "$_wall_file" 2>/dev/null || _cur_src=""
        elif [ -s "$_last_file" ]; then
            read -r _cur_src < "$_last_file" 2>/dev/null || _cur_src=""
        fi
        if [ -n "$_cur_src" ]; then
            _base=$(basename "$_cur_src")
            _ext="${_base##*.}"
            [[ "${_ext,,}" =~ ^(mp4|mkv|mov|webm)$ ]] && SUBTARGET="000_$_base" || SUBTARGET="$_base"
        fi
    fi
    qs_ipc -p "$SHELL_QML_PATH" call main handleCommand "$ACTION" "$TARGET" "$SUBTARGET" >/dev/null 2>&1
    exit 0
fi

if [[ -n "$ACTION" && "$ACTION" != "close" && "$ACTION" != "open" && "$ACTION" != "toggle" && "$ACTION" =~ ^[0-9a-zA-Z:-]+$ ]]; then
    # Send IPC command directly to Main.qml via Quickshell's native IPC handler
    qs_ipc -p "$SHELL_QML_PATH" call main handleCommand "close" "" "" >/dev/null 2>&1

    if [[ "$ACTION" =~ ^[0-9]+$ ]]; then
        WS_ARG="$ACTION"
    else
        WS_ARG="'$ACTION'"
    fi

    if [[ "$TARGET" == "move" ]]; then
        hyprctl eval "hl.dispatch(hl.dsp.window.move({ workspace = $WS_ARG }))" >/dev/null 2>&1
    else
        hyprctl eval "hl.dispatch(hl.dsp.focus({ workspace = $WS_ARG }))" >/dev/null 2>&1
    fi
    exit 0
fi

echo "Usage: $0 {start|stop|toggle|reload|open|close|position|<workspace>} [target] [subtarget]" >&2
exit 1
