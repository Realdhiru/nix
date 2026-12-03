#!/usr/bin/env bash
# tracker_toggle.sh -- QuickShell BatteryPopup FindMy Systemd Lifecycle Controller
# Single domain owner: systemd anti-theft units & atomic tracker status.json
set -euo pipefail

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/desktop/tracker"
STATUS_FILE="$STATE_DIR/status.json"
LOCK_FILE="$STATE_DIR/.tracker.lock"
FLAG_DIR="/var/lib/findmy-flags"
ENABLED_FLAG="$FLAG_DIR/enabled"
INHIBIT_FLAG="$FLAG_DIR/inhibit-enabled"
MODE_FLAG="$FLAG_DIR/mode"

mkdir -p "$STATE_DIR"

unit_active() {
    systemctl is-active --quiet "$1" 2>/dev/null
}

detect_mode() {
    local exec_line mode="generic"
    if [ -f "$MODE_FLAG" ]; then
        local mf
        mf=$(head -n1 "$MODE_FLAG" 2>/dev/null | tr -d ' \r\n' || true)
        case "$mf" in
            generic|fmdn|apple) echo "$mf"; return 0 ;;
        esac
    fi
    exec_line=$(systemctl show -p ExecStart --value findmy-beacon.service 2>/dev/null || true)
    if [[ "$exec_line" =~ --mode[[:space:]]+([a-z]+) ]]; then
        mode="${BASH_REMATCH[1]}"
    fi
    echo "$mode"
}

check_adapter() {
    [ -e /sys/class/bluetooth/hci0 ] || return 1
    local rf
    for rf in /sys/class/bluetooth/hci0/rfkill*/soft /sys/class/bluetooth/hci0/rfkill*/hard; do
        [ -f "$rf" ] || continue
        if [ "$(cat "$rf" 2>/dev/null || echo 0)" != "0" ]; then
            return 1
        fi
    done
    return 0
}

read_last_error() {
    local res status_msg=""
    res=$(systemctl show -p Result --value findmy-beacon.service 2>/dev/null || echo "success")
    if [ "$res" != "success" ] && [ -n "$res" ]; then
        status_msg="beacon:$res"
    elif ! check_adapter; then
        status_msg="hci0 unavailable"
    fi
    if [ -f "$STATE_DIR/upkeep_error" ]; then
        local up_err
        up_err=$(head -n1 "$STATE_DIR/upkeep_error" 2>/dev/null || true)
        [ -n "$up_err" ] && status_msg="${status_msg:+$status_msg; }$up_err"
    fi
    echo "$status_msg"
}

sync_state() {
    local active=false adapter_ok=false inhibit=false
    local mode last_error last_report="" fmdn_ready=false fmdn_watch="" fmdn_ts=""
    unit_active findmy-beacon.service && active=true
    check_adapter && adapter_ok=true
    unit_active findmy-inhibit.service && inhibit=true
    mode=$(detect_mode)
    last_error=$(read_last_error)

    exec 202>"$LOCK_FILE"
    if flock -w 5 202; then
        if [ -f "$STATUS_FILE" ]; then
            last_report=$(jq -r '.last_report_time // ""' "$STATUS_FILE" 2>/dev/null || echo "")
            fmdn_ready=$(jq -r 'if .fmdn_ready == true then "true" else "false" end' "$STATUS_FILE" 2>/dev/null || echo "false")
            fmdn_watch=$(jq -r '.fmdn_watch_status // ""' "$STATUS_FILE" 2>/dev/null || echo "")
            fmdn_ts=$(jq -r '.fmdn_last_check // ""' "$STATUS_FILE" 2>/dev/null || echo "")
        fi
        local tmp="$STATUS_FILE.tmp.$$"
        jq -n -c \
            --argjson active "$active" \
            --arg mode "$mode" \
            --argjson adapter_ok "$adapter_ok" \
            --argjson suspend_inhibit "$inhibit" \
            --arg last_error "$last_error" \
            --arg last_report_time "$last_report" \
            --argjson fmdn_ready "$fmdn_ready" \
            --arg fmdn_watch_status "$fmdn_watch" \
            --arg fmdn_last_check "$fmdn_ts" \
            --argjson ts "$(date +%s)" \
            '{
                active: $active,
                mode: $mode,
                adapter_ok: $adapter_ok,
                suspend_inhibit: $suspend_inhibit,
                last_error: $last_error,
                last_report_time: $last_report_time,
                fmdn_ready: $fmdn_ready,
                fmdn_watch_status: $fmdn_watch_status,
                fmdn_last_check: $fmdn_last_check,
                timestamp: $ts
            }' > "$tmp"
        mv -f "$tmp" "$STATUS_FILE"
        flock -u 202 2>/dev/null || true
    fi
    exec 202>&- 2>/dev/null || true
    echo "$active"
}

start_units() {
    [ -d "$FLAG_DIR" ] && touch "$ENABLED_FLAG" 2>/dev/null || true
    if systemctl start findmy-beacon.service 2>/dev/null; then
        systemctl start --no-block findmy-locate.timer 2>/dev/null || true
        systemctl start --no-block findmy-locate.service 2>/dev/null || true
        sync_state >/dev/null
        notify-send -a "FindMy" "Tracker Active" -t 1500
    else
        rm -f "$ENABLED_FLAG" 2>/dev/null || true
        sync_state >/dev/null
        notify-send -a "FindMy" "Tracker Error" -t 2000
    fi
}

stop_units() {
    rm -f "$ENABLED_FLAG" "$INHIBIT_FLAG" 2>/dev/null || true
    systemctl stop findmy-beacon.service findmy-locate.timer findmy-inhibit.service 2>/dev/null || true
    sync_state >/dev/null
    notify-send -a "FindMy" "Tracker Inactive" -t 1500
}

toggle_inhibit() {
    if unit_active findmy-inhibit.service; then
        rm -f "$INHIBIT_FLAG" 2>/dev/null || true
        systemctl stop findmy-inhibit.service 2>/dev/null || true
        sync_state >/dev/null
        notify-send -a "FindMy" "Inhibit Off" -t 1500
    else
        [ -d "$FLAG_DIR" ] && touch "$INHIBIT_FLAG" 2>/dev/null || true
        if systemctl start findmy-inhibit.service 2>/dev/null; then
            sync_state >/dev/null
            notify-send -a "FindMy" "Inhibit On" -t 1500
        else
            rm -f "$INHIBIT_FLAG" 2>/dev/null || true
            sync_state >/dev/null
            notify-send -a "FindMy" "Inhibit Error" -t 1500
        fi
    fi
}

ACTION="${1:-toggle}"

case "$ACTION" in
    status|sync)
        sync_state >/dev/null
        unit_active findmy-beacon.service && echo "active" || echo "inactive"
        ;;
    start)
        start_units
        ;;
    stop)
        stop_units
        ;;
    toggle)
        if unit_active findmy-beacon.service; then
            stop_units
        else
            start_units
        fi
        ;;
    inhibit-toggle)
        toggle_inhibit
        ;;
    *)
        echo "Usage: tracker_toggle.sh [status|sync|start|stop|toggle|inhibit-toggle]" >&2
        exit 1
        ;;
esac
