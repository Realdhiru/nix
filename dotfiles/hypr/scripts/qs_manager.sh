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
    # Launch QuickShell directly without a lingering flock wrapper.
    # Close lock file descriptors (9>&-) so child processes never inherit them.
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
        if shell_is_running && qs_ipc -p "$SHELL_QML_PATH" call main forceReload >/dev/null 2>&1; then
            exit 0
        fi
        stop_shell
        start_shell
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
        _wall_file="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}/wallpaper/current_wallpaper.txt"
        if [ -s "$_wall_file" ]; then
            read -r _cur_src < "$_wall_file" 2>/dev/null || _cur_src=""
            if [ -n "$_cur_src" ]; then
                _base=$(basename "$_cur_src")
                _ext="${_base##*.}"
                [[ "${_ext,,}" =~ ^(mp4|mkv|mov|webm)$ ]] && SUBTARGET="000_$_base" || SUBTARGET="$_base"
            fi
        fi
    fi
    qs_ipc -p "$SHELL_QML_PATH" call main handleCommand "$ACTION" "$TARGET" "$SUBTARGET" >/dev/null 2>&1
    exit 0
fi


if [[ "$ACTION" != "close" && "$ACTION" != "open" && "$ACTION" != "toggle" && "$ACTION" =~ ^[0-9a-zA-Z:-]+$ ]]; then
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

# -----------------------------------------------------------------------------
# SLOW PATH: Everything below only runs for non-workspace actions
# -----------------------------------------------------------------------------

source "$(dirname "${BASH_SOURCE[0]}")/caching.sh"

qs_ensure_cache "workspaces"
qs_ensure_cache "network"
qs_ensure_cache "wallpaper_picker"
qs_ensure_cache "music"

BT_PID_FILE="$QS_RUN_DIR/bt_scan_pid"
BT_SCAN_LOG="$QS_LOG_DIR/bt_scan.log"
SRC_DIR="${WALLPAPER_DIR:-${srcdir:-$HOME/Pictures/Wallpapers}}"
THUMB_DIR="$QS_CACHE_WALLPAPER_PICKER/thumbs"
PREP_LOCK="$QS_RUN_DIR/wallpaper_prep.lock"

export MAGICK_THREAD_LIMIT=1

QS_NETWORK_CACHE="$QS_CACHE_NETWORK"
mkdir -p "$QS_NETWORK_CACHE" "$THUMB_DIR"

NETWORK_MODE_FILE="$QS_NETWORK_CACHE/mode"

MANIFEST="$THUMB_DIR/.manifest"

# -----------------------------------------------------------------------------
# ZOMBIE WATCHDOG
# -----------------------------------------------------------------------------

# Safely catch wrapped NixOS binaries without regex misses, with a lock to prevent race conditions
(
    flock -n 200 || exit 0
    if ! pgrep -f "Shell.qml" >/dev/null; then
        pkill -9 quickshell 2>/dev/null || true
        pkill -9 -f "\.quickshell-wra" 2>/dev/null || true
        "$QS_BIN" -p "$SHELL_QML_PATH" >/dev/null 2>&1 &
        disown
    fi
) 200>"/tmp/qs_watchdog.lock"

# -----------------------------------------------------------------------------
# HELPERS
# -----------------------------------------------------------------------------
build_manifest() {
    find "$THUMB_DIR" -maxdepth 1 -type f ! -name '.source_dir' ! -name '.manifest' \
        -printf "%f\n" | sort > "$MANIFEST"
}

handle_wallpaper_prep() {
    # If the index and thumbnails already exist, avoid running an expensive batch job on toggle
    local index_file="$HOME/.cache/quickshell/wallpaper_index.json"
    if [ -s "$index_file" ] && [ -d "$THUMB_DIR" ] && [ "$(ls -A "$THUMB_DIR" 2>/dev/null)" ]; then
        return 0
    fi

    mkdir -p "$THUMB_DIR"

    (
        if [ -f "$PREP_LOCK" ]; then
            if kill -0 "$(cat "$PREP_LOCK")" 2>/dev/null; then
                exit 0
            fi
        fi
        echo $BASHPID > "$PREP_LOCK"

        if [ -x "$HOME/.config/wallpaper/wallpaper.sh" ]; then
            bash "$HOME/.config/wallpaper/wallpaper.sh" thumb >/dev/null 2>&1
        elif command -v wallpaper >/dev/null 2>&1; then
            wallpaper thumb >/dev/null 2>&1
        fi

        rm -f "$PREP_LOCK"
    ) </dev/null >/dev/null 2>&1 &
}

# Controlled scan initialization relying on internal daemons rather than an infinite shell lock
handle_network_prep() {
    echo "" > "$BT_SCAN_LOG"
    if timeout 0.5 bluetoothctl show 2>/dev/null | grep -q "Powered: yes"; then
        timeout 30 bluetoothctl scan on > "$BT_SCAN_LOG" 2>&1 &
        echo $! > "$BT_PID_FILE"
    fi
    nmcli device wifi rescan >/dev/null 2>&1 &
}

# -----------------------------------------------------------------------------
# IPC ROUTING
# -----------------------------------------------------------------------------
if [[ "$ACTION" == "close" ]]; then
    qs_ipc -p "$SHELL_QML_PATH" call main handleCommand "close" "" "" >/dev/null 2>&1

    if [[ "$TARGET" == "network" || "$TARGET" == "all" || -z "$TARGET" ]]; then
        if [ -f "$BT_PID_FILE" ]; then
            kill "$(cat "$BT_PID_FILE")" 2>/dev/null
            rm -f "$BT_PID_FILE"
        fi
    fi
    exit 0
fi

if [[ "$ACTION" == "open" || "$ACTION" == "toggle" ]]; then



    if [[ "$TARGET" == "network" ]]; then
        handle_network_prep
        [[ -n "$SUBTARGET" ]] && { echo "$SUBTARGET" > "$NETWORK_MODE_FILE"; bash "$SCRIPTS_DIR/state_ctl.sh" set ui.networkMode "$SUBTARGET" 2>/dev/null || true; }
        qs_ipc -p "$SHELL_QML_PATH" call main handleCommand "$ACTION" "$TARGET" "$SUBTARGET" >/dev/null 2>&1
        exit 0
    fi

    if [[ "$TARGET" == "wallpaper" ]]; then
        handle_wallpaper_prep
        CURRENT_SRC=""
        # Authoritative source: state file written by set_wallpaper.sh on every
        # apply. Missing/empty file falls through to the process-query fallback.
        STATE_WALL_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}/wallpaper"
        STATE_FILE="$STATE_WALL_DIR/current_wallpaper.txt"
        if [ -s "$STATE_FILE" ]; then
            read -r CURRENT_SRC < "$STATE_FILE" 2>/dev/null || CURRENT_SRC=""
        fi
        if [ -z "$CURRENT_SRC" ]; then
            if pgrep -a "mpvpaper" > /dev/null; then
                CURRENT_SRC=$(pgrep -a mpvpaper | grep -o "$SRC_DIR/[^' ]*" | head -n1)
            elif command -v awww >/dev/null; then
                CURRENT_SRC=$(awww query 2>/dev/null | grep -o "$SRC_DIR/[^ ]*" | head -n1)
            fi
        fi
        # Fallback to last applied wallpaper if wallpaper is disabled/killed
        if [ -z "$CURRENT_SRC" ]; then
            LAST_FILE="$STATE_WALL_DIR/last_wallpaper.txt"
            if [ -s "$LAST_FILE" ]; then
                read -r CURRENT_SRC < "$LAST_FILE" 2>/dev/null || CURRENT_SRC=""
            fi
        fi

        TARGET_THUMB=""
        if [ -n "$CURRENT_SRC" ]; then
            BASE=$(basename "$CURRENT_SRC")
            EXT="${BASE##*.}"
            [[ "${EXT,,}" =~ ^(mp4|mkv|mov|webm)$ ]] && TARGET_THUMB="000_$BASE" || TARGET_THUMB="$BASE"
        fi

        qs_ipc -p "$SHELL_QML_PATH" call main handleCommand "$ACTION" "$TARGET" "$TARGET_THUMB" >/dev/null 2>&1
    else
        qs_ipc -p "$SHELL_QML_PATH" call main handleCommand "$ACTION" "$TARGET" "$SUBTARGET" >/dev/null 2>&1
    fi
    exit 0
fi
