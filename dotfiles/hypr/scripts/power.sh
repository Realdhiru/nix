#!/usr/bin/env bash
#
# power.sh -- Unified Power, Session, Lock & Lid CLI
#
# Commands:
#   lock           Fast GPU lockscreen via Hyprlock with single-flight safeguards
#   suspend        Lock and suspend system
#   resume         Post-wake handler (restores display/profile/lock state)
#   lid close|open Laptop lid switch event handler
#   inhibit        Toggle idle inhibition (Coffee mode)
#   display        Control display power state (off|on|toggle) via DPMS
#   profile        Hardware power profile switcher (TLP + ACPI platform_profile)
#

set -uo pipefail

CMD="${1:-lock}"
shift || true

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DESKTOP_STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
# Bound all compositor IPC paths, including lid/display handlers.
hyprctl() { timeout 3 env hyprctl "$@"; }

refresh_script_path() {
    local s="${NIX_CONFIG_DIR:-$HOME/nix}/dotfiles/hypr/scripts/refresh_monitor.sh"
    [ -x "$s" ] || s="$HOME/.config/hypr/scripts/refresh_monitor.sh"
    printf '%s\n' "$s"
}

# Lock background. Must run while the panel is on; a DPMS-off panel captures black.
take_lock_snapshot() {
    command -v grim >/dev/null 2>&1 || return 0
    mkdir -p "$HOME/.cache"
    local tmp="$HOME/.cache/lock_snap.$$.tmp.jpg"
    if ( umask 077 && timeout 3 grim -t jpeg -q 65 "$tmp" ) 2>/dev/null; then
        mv -f "$tmp" "$HOME/.cache/lock_snap.jpg"
    else
        rm -f "$tmp"
    fi
}

# Blocking. Runs before the panel is turned on, so the modeset happens while it is still off.
apply_refresh() {
    timeout 5 "$(refresh_script_path)" >/dev/null 2>&1 || true
}

keyboard_backlight_device() {
    local path
    for path in /sys/class/leds/*kbd_backlight/brightness; do
        [ -e "$path" ] || continue
        path="${path%/brightness}"
        printf '%s\n' "${path##*/}"
        return 0
    done
    return 1
}

cmd_keyboard_backlight() {
    local action="${1:-off}" device
    device=$(keyboard_backlight_device) || return 0
    case "$action" in
        off) brightnessctl --device="$device" -s set 0 >/dev/null 2>&1 || true ;;
        restore) brightnessctl --device="$device" -r >/dev/null 2>&1 || true ;;
        up) brightnessctl --device="$device" set +1 >/dev/null 2>&1 || true ;;
        down) brightnessctl --device="$device" set 1- >/dev/null 2>&1 || true ;;
        *) echo "Usage: power.sh keyboard-backlight {off|restore|up|down}" >&2; return 2 ;;
    esac
}

is_locked() {
    pgrep -x hyprlock >/dev/null 2>&1 && return 0
    return 1
}

# Reap definitionally-stray lock processes: a legitimate lock ALWAYS holds
# the session lock (LockedHint=yes), so a hyprlock older than 30s with the
# session unlocked can only be a failed acquisition left idling (it blocks
# PAM-lessly forever and poisons is_locked). Kill only those; young
# processes may still be acquiring, live ones are untouched.
reap_stray_locks() {
    # Fast exit: if no lock process exists, skip loginctl session queries entirely
    pgrep -x hyprlock >/dev/null 2>&1 || return 0

    local sess hint now start age pid
    sess="${XDG_SESSION_ID:-}"
    if [ -z "$sess" ]; then
        sess=$(loginctl list-sessions --no-legend 2>/dev/null | awk -v u="$(id -un 2>/dev/null)" '$3==u && $4=="seat0" {print $1; exit}' || true)
        [ -n "$sess" ] || sess=$(loginctl list-sessions --no-legend 2>/dev/null | awk -v u="$(id -un 2>/dev/null)" '$3==u {print $1; exit}' || true)
    fi
    [ -n "$sess" ] || return 0
    hint=$(loginctl show-session "$sess" -p LockedHint 2>/dev/null | cut -d= -f2 || true)
    [ "$hint" = "no" ] || return 0
    now=$(date +%s)
    for pid in $(pgrep -x hyprlock 2>/dev/null || true); do
        [ "$pid" != "$$" ] && [ "$pid" != "$PPID" ] || continue
        start=$(stat -c %Y "/proc/$pid" 2>/dev/null || echo "$now")
        age=$((now - start))
        if [ "$age" -gt 30 ]; then
            kill -9 "$pid" 2>/dev/null || true
        fi
    done
}

# ----------------------------------------------------------------------------
# SUBCOMMAND: lock
# -----------------------------------------------------------------------------
cmd_lock() {
    # Single-flight: two near-simultaneous triggers (keybind + hypridle,
    # double-press) used to both pass is_locked, spawn twice, and leave the
    # loser invisibly stuck with no session lock — poisoning every later
    # attempt. Non-blocking: a contender in flight means lock is imminent.
    LOCK_GUARD="$HOME/.cache/quickshell/lock_guard.lock"
    mkdir -p "$(dirname "$LOCK_GUARD")"
    exec 9>"$LOCK_GUARD" 2>/dev/null || true
    if ! flock -n 9 2>/dev/null; then
        exit 0
    fi

    reap_stray_locks

    if is_locked; then
        flock -u 9 2>/dev/null || true
        exec 9>&- 2>/dev/null || true
        exit 0
    fi

    command -v hyprlock >/dev/null 2>&1 || { echo "power.sh: hyprlock not installed" >&2; exit 1; }
    local lock_snap="$HOME/.cache/lock_snap.jpg"
    if [ "${LOCK_SNAP_READY:-0}" != 1 ]; then
        take_lock_snapshot
    fi

    flock -u 9 2>/dev/null || true
    exec 9>&- 2>/dev/null || true
    hyprlock "$@" || true
    rm -f "$lock_snap" 2>/dev/null || true
}

# -----------------------------------------------------------------------------
# SUBCOMMAND: suspend & resume
# -----------------------------------------------------------------------------
cmd_suspend() {
    if ! is_locked; then
        take_lock_snapshot
        LOCK_SNAP_READY=1 cmd_lock >/dev/null 2>&1 &
    fi
    systemctl suspend
}

cmd_resume() {
    if ! is_locked; then
        cmd_lock >/dev/null 2>&1 &
    fi

    timeout 2 quickshell ipc -p "$HOME/.config/hypr/scripts/quickshell/Shell.qml" call main wake >/dev/null 2>&1 &

    if grep -iq "closed" /proc/acpi/button/lid/*/state 2>/dev/null; then
        cmd_lid close
    else
        cmd_lid open
    fi
}

# -----------------------------------------------------------------------------
# SUBCOMMAND: lid
# -----------------------------------------------------------------------------
cmd_lid() {
    local action="${1:-close}"
    local runtime_dir="${XDG_RUNTIME_DIR:-/run/user/${UID:-1000}}"
    local lid_marker="$runtime_dir/lid_internal_disabled"
    local mons_json="" internal_name="" internal_disabled="false" ext_count=0

    mons_json=$(hyprctl monitors all -j 2>/dev/null || true)
    if [ -n "$mons_json" ]; then
        IFS=$'\t' read -r internal_name internal_disabled ext_count < <(
            jq -r '
                ([.[] | select(.name | test("^(eDP|LVDS|DSI|MIPI)"))][0]) as $int
                | ([.[] | select((.disabled // false) != true and (.name | test("^(eDP|LVDS|DSI|MIPI|FALLBACK|NOOP|HEADLESS-|WAYLAND-)") | not))]) as $ext
                | [($int.name // "-"), (if ($int.disabled // false) then "true" else "false" end), ($ext | length)] | @tsv
            ' <<< "$mons_json" 2>/dev/null || true
        )
        [ "$internal_name" = "-" ] && internal_name=""
    fi

    case "$action" in
        close)
            if [ "${ext_count:-0}" -gt 0 ]; then
                # Docked with an enabled external monitor/projector: keep working and unlocked.
                # Unmirror any external output mirroring the internal panel before disabling it.
                if [ -n "$internal_name" ] && [ "$internal_disabled" != "true" ]; then
                    local lua_cmds=""
                    lua_cmds=$(
                        jq -r --arg int "$internal_name" '
                            [.[] | select((.disabled // false) != true
                                and (.name | test("^(eDP|LVDS|DSI|MIPI|FALLBACK|NOOP|HEADLESS-|WAYLAND-)") | not)
                                and (.mirrorOf == $int))]
                            | to_entries
                            | map("hl.monitor({ output = \(.value.name | tojson), mode = \"preferred\", position = \"\(if .key == 0 then "0x0" else "auto" end)\", scale = \(.value.scale // "auto" | if type == "number" then tostring else tojson end), transform = \(.value.transform // 0), mirror = \"\", disabled = false, bitdepth = 10, cm = \"srgb\" })")
                            | join("; ")
                        ' <<< "$mons_json" 2>/dev/null || true
                    )
                    [ -n "$lua_cmds" ] && lua_cmds="${lua_cmds}; "
                    lua_cmds="${lua_cmds}hl.monitor({ output = $(jq -Rnr --arg s "$internal_name" '$s | tojson'), disabled = true })"
                    hyprctl eval "$lua_cmds" >/dev/null 2>&1 || true
                fi
                touch "$lid_marker" 2>/dev/null || true
                cmd_keyboard_backlight off
                return 0
            fi

            rm -f "$lid_marker" 2>/dev/null || true
            # Capture the lock background while the panel is still lit; after DPMS off grim captures black.
            if ! is_locked; then
                take_lock_snapshot
                LOCK_SNAP_READY=1 cmd_lock >/dev/null 2>&1 &
            fi
            cmd_keyboard_backlight off
            if [ -n "$internal_name" ]; then
                hyprctl eval "hl.dispatch(hl.dsp.dpms({action='off', monitor=$(jq -Rnr --arg s "$internal_name" '$s | tojson')}))" >/dev/null 2>&1 || true
            else
                hyprctl eval "hl.dispatch(hl.dsp.dpms({action='off'}))" >/dev/null 2>&1 || true
            fi
            ;;
        open)
            if [ -f "$lid_marker" ]; then
                rm -f "$lid_marker" 2>/dev/null || true
                if [ -n "$internal_name" ]; then
                    hyprctl eval "if type(apply_layout) == 'function' then apply_layout() else hl.monitor({ output = $(jq -Rnr --arg s "$internal_name" '$s | tojson'), disabled = false }) end" >/dev/null 2>&1 || true
                else
                    hyprctl eval "if type(apply_layout) == 'function' then apply_layout() end" >/dev/null 2>&1 || true
                fi
                apply_refresh
            else
                # Apply refresh rate before waking so the modeset happens while the panel is still off.
                apply_refresh
                if [ -n "$internal_name" ]; then
                    hyprctl eval "hl.dispatch(hl.dsp.dpms({action='on', monitor=$(jq -Rnr --arg s "$internal_name" '$s | tojson')}))" >/dev/null 2>&1 || true
                else
                    hyprctl eval "hl.dispatch(hl.dsp.dpms({action='on'}))" >/dev/null 2>&1 || true
                fi
            fi
            cmd_keyboard_backlight restore >/dev/null 2>&1 &
            ;;
        *)
            echo "Usage: power.sh lid {close|open}" >&2
            exit 1
            ;;
    esac
}

# -----------------------------------------------------------------------------
# SUBCOMMAND: inhibit (Coffee mode)
# -----------------------------------------------------------------------------
cmd_inhibit() {
    local target="${1:-toggle}"
    local mode_ctl="$SCRIPT_DIR/mode_ctl.sh"
    [ -f "$mode_ctl" ] || mode_ctl="$HOME/.config/hypr/scripts/mode_ctl.sh"

    local modes_json="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}/modes/modes.json"
    local is_running="false"
    if [ -s "$modes_json" ]; then
        is_running=$(jq -r '.active.coffee // false' "$modes_json" 2>/dev/null || echo "false")
    fi

    local do_enable=false
    case "$target" in
        on|enable|start)
            do_enable=true
            ;;
        off|disable|stop)
            do_enable=false
            ;;
        status)
            if [ "$is_running" = "true" ]; then
                echo "active"
                exit 0
            else
                echo "inactive"
                exit 1
            fi
            ;;
        toggle|*)
            if [ "$is_running" = "true" ]; then
                do_enable=false
            else
                do_enable=true
            fi
            ;;
    esac

    if bash "$mode_ctl" set coffee "$do_enable"; then
        if [ "$do_enable" = true ]; then
            notify-send -a "Power" -r 9991 -t 1200 -u low -i "appointment-soon" "Coffee ON"
        else
            notify-send -a "Power" -r 9991 -t 1200 -u low -i "appointment-missed" "Coffee OFF"
        fi
    else
        notify-send -a "Power" -u critical "Failed"
        return 1
    fi
}

cmd_profile() {
    local prof="${1:-balanced}"
    local tlp_cmd="balanced"

    case "$prof" in
        performance)
            tlp_cmd="performance"
            ;;
        power-saver|quiet)
            prof="power-saver"
            tlp_cmd="power-saver"
            ;;
        balanced|*)
            prof="balanced"
            tlp_cmd="balanced"
            ;;
    esac

    mkdir -p "$DESKTOP_STATE_DIR/power"
    exec 7>"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/desktop-power.lock"
    if ! flock -w 10 7; then
        echo "power.sh: another profile change held the lock for 10 seconds" >&2
        return 1
    fi

    local applied
    applied="$(cat "$DESKTOP_STATE_DIR/power/applied" 2>/dev/null || true)"

    # 1. Hardware TLP profile (invisible modeset), skip if already applied
    local has_battery=false type_path supply_type
    for type_path in /sys/class/power_supply/*/type; do
        [ -r "$type_path" ] || continue
        read -r supply_type < "$type_path"
        if [ "$supply_type" = "Battery" ]; then
            has_battery=true
            break
        fi
    done

    # Video wallpaper frame cap follows the power source.
    "$HOME/.config/wallpaper/backend/video_fps.sh" apply >/dev/null 2>&1 &

    # Dispatch monitor refresh rate modeset immediately so hardware link retraining
    # runs concurrently with background TLP and mode state operations.
    local refresh_script refresh_pid=""
    refresh_script="$(refresh_script_path)"
    # A modeset lights a sleeping panel. When the display is off the resume hook applies the rate before it turns on.
    local panel_on
    panel_on=$(timeout 2 hyprctl monitors all -j 2>/dev/null | jq -r '([.[] | select((.disabled // false) != true and (.name | test("^(eDP|LVDS|DSI|MIPI)")))][0] // [.[] | select((.disabled // false) != true)][0]) | if .dpmsStatus == false then "false" else "true" end' 2>/dev/null || echo true)
    if [ -x "$refresh_script" ] && [ "$panel_on" != "false" ]; then
        "$refresh_script" &
        refresh_pid=$!
    fi

    if [ "$has_battery" = "true" ] && [ "$applied" != "$prof" ]; then
        if ! command -v tlp >/dev/null 2>&1 || ! timeout 15 sudo tlp "$tlp_cmd" 7>&-; then
            notify-send -a "Power" -u critical "Profile Failed" 2>/dev/null || true
            return 1
        fi
        printf '%s\n' "$prof" > "$DESKTOP_STATE_DIR/power/applied"
    elif [ "$has_battery" = "false" ]; then
        echo "power.sh: no battery detected; skipping the optional TLP hardware profile" >&2
    fi

    # 2. Atomic state sync
    printf '%s\n' "$prof" > "$DESKTOP_STATE_DIR/power/profile.tmp" && \
        mv -f "$DESKTOP_STATE_DIR/power/profile.tmp" "$DESKTOP_STATE_DIR/power/profile"
    local state_ctl="$HOME/.config/hypr/scripts/quickshell/state_ctl.sh"
    [ ! -x "$state_ctl" ] && state_ctl="${NIX_CONFIG_DIR:-$HOME/nix}/dotfiles/hypr/scripts/quickshell/state_ctl.sh"
    if [ -x "$state_ctl" ]; then
        bash "$state_ctl" set power.profile "$prof" 7>&- || {
            echo "power.sh: failed to persist power profile state" >&2
            return 1
        }
    fi

    # Never hold desktop-power.lock while acquiring mode_ctl's .modes.lock.
    # mode_ctl may call back here while holding .modes.lock, so nested locks
    # in the opposite order deadlock during concurrent profile/mode changes.
    flock -u 7
    exec 7>&-

    # 3. Appearance + Modes Engine SSOT sync (skip profile recursion, suppress wallpaper transition)
    if [ "${CALLER_IS_MODE_CTL:-false}" != "true" ]; then
        local mode_ctl="$SCRIPT_DIR/mode_ctl.sh"
        [ -f "$mode_ctl" ] || mode_ctl="$HOME/.config/hypr/scripts/mode_ctl.sh"
        local want=false
        [ "$prof" = "power-saver" ] && want=true
        if [ -x "$mode_ctl" ]; then
            MODE_CTL_NO_PROFILE=1 WALL_TRANSITION=none \
                timeout 10 bash "$mode_ctl" set power-saver "$want" >/dev/null 2>&1 || {
                    echo "power.sh: failed to synchronize power-saver mode" >&2
                    return 1
                }
        fi
    fi

    # Wait for monitor refresh script if still running
    if [ -n "$refresh_pid" ]; then
        wait "$refresh_pid" 2>/dev/null || true
    fi
}

# Prints "<limit percent> <1 if asusctl can change it>", or "0 0" when the battery has no charge limit.
cmd_charge_limit() {
    local f
    for f in /sys/class/power_supply/BAT*/charge_control_end_threshold; do
        if [ -r "$f" ]; then
            printf '%s %s' "$(cat "$f")" "$(command -v asusctl >/dev/null 2>&1 && echo 1 || echo 0)"
            return 0
        fi
    done
    printf '0 0'
}

# charge-protect <percent>: set the charge limit. asusd owns it on ASUS hosts.
cmd_charge_protect() {
    local pct="${1:-}"
    [[ "$pct" =~ ^[0-9]+$ ]] && [ "$pct" -ge 20 ] && [ "$pct" -le 100 ] || { echo "usage: power.sh charge-protect <20-100>" >&2; return 1; }
    command -v asusctl >/dev/null 2>&1 || { echo "asusctl not found" >&2; return 1; }
    asusctl battery limit "$pct"
}

cmd_auto() {
    local on_ac=0 p cur
    for p in /sys/class/power_supply/*/online; do
        if [ -f "$p" ] && [ "$(cat "$p" 2>/dev/null)" = "1" ]; then
            on_ac=1
            break
        fi
    done

    cur="$(cat "$DESKTOP_STATE_DIR/power/profile" 2>/dev/null || echo balanced)"
    if [ "$on_ac" -eq 1 ]; then
        cmd_profile performance
    elif [ "$cur" = "performance" ]; then
        cmd_profile balanced
    else
        # On battery, keep power-saver or balanced as set by user
        cmd_profile "$cur"
    fi
}

# -----------------------------------------------------------------------------
# SUBCOMMAND: display (DPMS display power control)
# -----------------------------------------------------------------------------
cmd_display() {
    local action="${1:-toggle}"
    local marker="/run/user/${UID:-1000}/display_dpms_off"

    case "$action" in
        off)
            touch "$marker" 2>/dev/null || true
            cmd_keyboard_backlight off
            hyprctl eval "hl.dispatch(hl.dsp.dpms({action='off'}))" >/dev/null 2>&1 || true
            ;;
        on)
            rm -f "$marker" 2>/dev/null || true
            apply_refresh
            hyprctl eval "hl.dispatch(hl.dsp.dpms({action='on'}))" >/dev/null 2>&1 || true
            cmd_keyboard_backlight restore
            ;;
        toggle)
            local status
            status=$(hyprctl monitors -j 2>/dev/null | jq -r 'if any(.[]; (.disabled // false) != true and .dpmsStatus != false) then "true" else "false" end')
            if [ "$status" = "false" ] || [ -f "$marker" ]; then
                cmd_display on
            else
                cmd_display off
            fi
            ;;
        status)
            hyprctl monitors -j 2>/dev/null | jq -r 'if any(.[]; (.disabled // false) != true and .dpmsStatus != false) then "true" else "false" end'
            ;;
        *)
            echo "Usage: power.sh display {toggle|off|on|status}" >&2
            exit 1
            ;;
    esac
}

cmd_battery_audit() {
    local audit_script="$SCRIPT_DIR/battery_audit.sh"
    [ -x "$audit_script" ] || audit_script="$HOME/.config/hypr/scripts/battery_audit.sh"
    exec bash "$audit_script" "${1:-report}"
}

cmd_exit() {
    systemctl --user stop graphical-session.target graphical-session-pre.target 2>/dev/null || true
    if ! hyprctl dispatch exit 2>/dev/null; then
        pkill -u "$(id -u)" -f '([H]yprland|\.Hyprland-wrapp)' 2>/dev/null || true
    fi
}

# -----------------------------------------------------------------------------
# ROUTER
# -----------------------------------------------------------------------------
case "$CMD" in
    lock)     cmd_lock "$@" ;;
    suspend)  cmd_suspend "$@" ;;
    resume)   cmd_resume "$@" ;;
    lid)      cmd_lid "$@" ;;
    inhibit)  cmd_inhibit "$@" ;;
    display)  cmd_display "$@" ;;
    refresh) apply_refresh ;;
    charge-limit) cmd_charge_limit ;;
    charge-protect) cmd_charge_protect "$@" ;;
    keyboard-backlight) cmd_keyboard_backlight "$@" ;;
    dpms)     cmd_display "$@" ;;
    profile)  cmd_profile "$@" ;;
    auto)     cmd_auto "$@" ;;
    battery-audit|audit) cmd_battery_audit "$@" ;;
    exit|logout) cmd_exit "$@" ;;
    *)
        echo "Usage: power.sh [charge-limit|charge-protect <20-100>|lock|suspend|resume|lid close|lid open|inhibit|display <off|on|toggle>|keyboard-backlight <off|restore|up|down>|profile <performance|balanced|power-saver>|auto|battery-audit [report|status|start|stop|reset]|exit]" >&2
        exit 1
        ;;
esac
