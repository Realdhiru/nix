#!/usr/bin/env bash
export LC_ALL=C
SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
source "$SCRIPT_DIR/../../caching.sh"
qs_ensure_cache "network"

CACHE_DIR="$QS_CACHE_NETWORK"
PID_FILE="$QS_RUN_DIR/bt_scan_pid"

get_icon() {
    local type="${1,,}"
    local name="${2,,}"
    if [[ "$type" == *"headset"* || "$type" == *"headphone"* || "$name" == *"headphone"* || "$name" == *"buds"* || "$name" == *"pods"* ]]; then echo "🎧"
    elif [[ "$type" == *"audio"* || "$type" == *"speaker"* || "$type" == *"card"* || "$name" == *"speaker"* ]]; then echo "蓼"
    elif [[ "$type" == *"phone"* || "$name" == *"phone"* || "$name" == *"iphone"* || "$name" == *"android"* ]]; then echo ""
    elif [[ "$type" == *"mouse"* || "$name" == *"mouse"* ]]; then echo ""
    elif [[ "$type" == *"keyboard"* || "$name" == *"keyboard"* ]]; then echo ""
    elif [[ "$type" == *"controller"* || "$name" == *"controller"* ]]; then echo ""
    else echo ""
    fi
}

get_audio_profile() {
    local mac="$1"
    local active
    active=$(pw-dump Device 2>/dev/null | jq -r --arg mac "$mac" '.[] | select(.info.props["api.bluez5.address"] == $mac) | .info.params.Profile[]?.name // empty' 2>/dev/null | head -n 1 || echo "")
    
    if [[ "$active" == *"a2dp"* ]]; then echo "Hi-Fi (A2DP)"; return; fi
    if [[ "$active" == *"headset"* || "$active" == *"hfp"* ]]; then echo "Headset (HFP)"; return; fi
    if [[ -z "$active" || "$active" == "off" ]]; then echo "Connected"; return; fi
    
    echo "Connected"
}

get_status() {
    # Idempotent (checks its own PID file) -- cheap to call every poll
    # cycle, and this is the one place guaranteed to run continuously,
    # so it also catches Bluetooth already being on at login, not just
    # a manual toggle.
    "$SCRIPT_DIR/bt_agent.sh" 2>/dev/null

    if ! ls -1d /sys/class/bluetooth/hci* &>/dev/null; then
        echo "{\"present\":false,\"power\":\"off\",\"connected\":[],\"devices\":[]}"
        return
    fi

    if ! command -v bluetoothctl &> /dev/null; then
        echo "{\"present\":false,\"power\":\"off\",\"connected\":[],\"devices\":[]}"
        return
    fi

    power="off"
    if timeout 0.5 bluetoothctl show 2>/dev/null | grep -q "Powered: yes"; then power="on"; fi

    connected_json="[]"
    devices_json="[]"

    if [ "$power" == "on" ]; then
        mapfile -t connected_info_lines < <(timeout 1 bluetoothctl devices Connected 2>/dev/null | sed -r 's/\x1B\[([0-9]{1,3}(;[0-9]{1,2})?)?[mGK]//g')
        connected_macs=""
        connected_list_objs=()
        devices_list_objs=()

        # 1. PROCESS CONNECTED DEVICES
        for c_line in "${connected_info_lines[@]}"; do
            [ -z "$c_line" ] && continue
            rest="${c_line#Device }"
            mac="${rest%% *}"
            name="${rest#* }"
            connected_macs+="$mac "
            
            CACHE_FILE="$CACHE_DIR/bt_stat_${mac//:/_}"

            if [ -f "$CACHE_FILE" ]; then
                source "$CACHE_FILE"
            else
                info=$(timeout 0.5 bluetoothctl info "$mac" 2>/dev/null | sed -r 's/\x1B\[([0-9]{1,3}(;[0-9]{1,2})?)?[mGK]//g')
                icon_type=$(echo "$info" | awk -F': ' '/Icon:/ {print $2}')
                icon=$(get_icon "$icon_type" "$name")
                
                CACHE_NAME="$name"
                CACHE_ICON="$icon"
                declare -p CACHE_NAME CACHE_ICON > "${CACHE_FILE}.tmp.$$" && mv -f "${CACHE_FILE}.tmp.$$" "$CACHE_FILE"
            fi
            
            profile=$(get_audio_profile "$mac")
            bat=$(timeout 0.5 bluetoothctl info "$mac" 2>/dev/null | sed -r 's/\x1B\[([0-9]{1,3}(;[0-9]{1,2})?)?[mGK]//g' | awk -F'[(|)]' '/Battery Percentage:/ {print $2}')
            [ -z "$bat" ] && bat="0"

            connected_list_objs+=("$(jq -nc --arg mac "$mac" --arg name "$CACHE_NAME" --arg icon "$CACHE_ICON" --arg bat "$bat" --arg prof "$profile" '{id:$mac, name:$name, mac:$mac, icon:$icon, battery:$bat, profile:$prof}')")
        done

        if [ ${#connected_list_objs[@]} -gt 0 ]; then
            connected_json=$(printf '%s\n' "${connected_list_objs[@]}" | jq -sc '.')
        fi

        # 2. PROCESS IN-RANGE PAIRED & SCANNED DEVICES INSTANTLY (Batched D-Bus in <15ms)
        while IFS=$'\t' read -r mac name icon_type action; do
            [ -z "$mac" ] && continue
            [[ "$connected_macs" == *"$mac"* ]] && continue
            
            mac_hyphens="${mac//:/-}"
            if [[ "$name" == "$mac" || "$name" == "$mac_hyphens" || -z "$name" ]]; then
                continue
            fi

            icon=$(get_icon "$icon_type" "$name")
            devices_list_objs+=("$(jq -nc --arg mac "$mac" --arg name "$name" --arg icon "$icon" --arg act "$action" '{id:$mac, name:$name, mac:$mac, icon:$icon, action:$act}')")
        done < <(busctl --system call org.bluez / org.freedesktop.DBus.ObjectManager GetManagedObjects --json=short 2>/dev/null | jq -r '
            .data[0] 
            | to_entries[] 
            | select(.value["org.bluez.Device1"] != null) 
            | .value["org.bluez.Device1"] as $d 
            | select($d.Connected.data != true)
            | select($d.Paired.data == true or ($d.RSSI.data != null and $d.RSSI.data >= -88))
            | select($d.Name.data != null and $d.Name.data != "")
            | select((($d.Name.data // $d.Alias.data) | test("^[0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}$")) | not)
            | [
                $d.Address.data,
                ($d.Name.data // $d.Alias.data),
                ($d.Icon.data // "unknown"),
                (if $d.Paired.data == true then "Connect" else "Pair & Connect" end)
              ]
            | @tsv
        ' 2>/dev/null)

        if [ ${#devices_list_objs[@]} -gt 0 ]; then
            devices_json=$(printf '%s\n' "${devices_list_objs[@]}" | jq -sc '.')
        fi
    fi

    local final_bt_out
    final_bt_out=$(jq -nc --arg power "$power" --argjson connected "$connected_json" --argjson devices "$devices_json" '{present: true, power: $power, connected: $connected, devices: $devices}')
    printf '%s\n' "$final_bt_out" > "$QS_CACHE_NETWORK/last_bt.json.tmp.$$" && mv -f "$QS_CACHE_NETWORK/last_bt.json.tmp.$$" "$QS_CACHE_NETWORK/last_bt.json"
    printf '%s\n' "$final_bt_out"
}

toggle_power() {
    local desktop_state="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
    local bt_state_dir="$desktop_state/bluetooth"
    mkdir -p "$bt_state_dir"
    local state_ctl="$HOME/.config/hypr/scripts/quickshell/state_ctl.sh"
    [ ! -x "$state_ctl" ] && state_ctl="${NIX_CONFIG_DIR:-$HOME/nix}/dotfiles/hypr/scripts/quickshell/state_ctl.sh"

    if timeout 0.5 bluetoothctl show 2>/dev/null | grep -q "Powered: yes"; then
        timeout 0.5 bluetoothctl power off 2>/dev/null
        echo "off" > "$bt_state_dir/power.tmp.$$" && mv -f "$bt_state_dir/power.tmp.$$" "$bt_state_dir/power"
        [ -x "$state_ctl" ] && bash "$state_ctl" set bluetooth.powered false 2>/dev/null || true
        sleep 0.2
    else
        rfkill unblock bluetooth 2>/dev/null
        timeout 0.5 bluetoothctl power on 2>/dev/null
        echo "on" > "$bt_state_dir/power.tmp.$$" && mv -f "$bt_state_dir/power.tmp.$$" "$bt_state_dir/power"
        [ -x "$state_ctl" ] && bash "$state_ctl" set bluetooth.powered true 2>/dev/null || true
        sleep 0.2
    fi
}

connect_dev() {
    local mac="$1"
    rfkill unblock bluetooth 2>/dev/null || true
    timeout 2 bluetoothctl power on > /dev/null 2>&1 || true
    timeout 2 bluetoothctl trust "$mac" > /dev/null 2>&1 || true
    if ! timeout 1 bluetoothctl info "$mac" 2>/dev/null | grep -q "Paired: yes"; then
        timeout 10 bluetoothctl pair "$mac" > /dev/null 2>&1 || true
    fi
    timeout 10 bluetoothctl connect "$mac" > /dev/null 2>&1 || true

    # Verify backend connection state directly from BlueZ D-Bus/bluetoothctl
    if timeout 1 bluetoothctl info "$mac" 2>/dev/null | grep -q "Connected: yes"; then
        return 0
    else
        return 1
    fi
}

disconnect_dev() {
    local mac="$1"
    rm -f "$CACHE_DIR/bt_stat_${mac//:/_}" 2>/dev/null
    timeout 2 bluetoothctl disconnect "$mac" > /dev/null 2>&1
}

cmd="$1"
case $cmd in
    --status|status) get_status ;;
    --toggle|toggle) toggle_power ;;
    --connect|connect) connect_dev "$2" ;;
    --disconnect|disconnect) disconnect_dev "$2" ;;
    --scan-start|scan-start)
        rfkill unblock bluetooth 2>/dev/null
        timeout 0.5 bluetoothctl power on > /dev/null 2>&1
        if [ -f "$PID_FILE" ]; then
            old_pid=$(cat "$PID_FILE" 2>/dev/null || true)
            if [ -n "$old_pid" ]; then
                kill -- "-$old_pid" 2>/dev/null || kill "$old_pid" 2>/dev/null || true
            fi
            rm -f "$PID_FILE"
        fi
        pkill -f "bluetoothctl.*scan" 2>/dev/null || true
        # Run a bounded scan (max 20 seconds) so discovery never runs into infinity and starves audio streams
        (
            echo "scan on"
            sleep 20
            echo "scan off"
        ) | bluetoothctl > /dev/null 2>&1 &
        echo $! > "$PID_FILE"
        ;;
    --scan-stop|scan-stop)
        if [ -f "$PID_FILE" ]; then
            old_pid=$(cat "$PID_FILE" 2>/dev/null || true)
            if [ -n "$old_pid" ]; then
                kill -- "-$old_pid" 2>/dev/null || kill "$old_pid" 2>/dev/null || true
            fi
            rm -f "$PID_FILE"
        fi
        pkill -f "bluetoothctl.*scan" 2>/dev/null || true
        timeout 1 bluetoothctl scan off > /dev/null 2>&1 || true
        ;;
esac
