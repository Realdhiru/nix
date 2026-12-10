#!/usr/bin/env bash
export LC_ALL=C
SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
source "$SCRIPT_DIR/../../caching.sh"
qs_ensure_cache "network"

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

# All BlueZ access goes over D-Bus. Each bluetoothctl launch registers an advertisement
# monitor, which makes bluetoothd emit signals and delays connects.
bz_objects() {
    busctl --system call org.bluez / org.freedesktop.DBus.ObjectManager GetManagedObjects --json=short 2>/dev/null
}

adapter_path() {
    local d n
    for d in /sys/class/bluetooth/hci*; do
        n=${d##*/}
        [[ $n =~ ^hci[0-9]+$ ]] && { echo "/org/bluez/$n"; return 0; }
    done
    return 1
}

dev_path() { echo "$(adapter_path)/dev_${1//:/_}"; }

is_powered() {
    local ap
    ap=$(adapter_path) || return 1
    [ "$(busctl --system get-property org.bluez "$ap" org.bluez.Adapter1 Powered 2>/dev/null)" = "b true" ]
}

set_powered() {
    local ap
    ap=$(adapter_path) || return 1
    busctl --system set-property org.bluez "$ap" org.bluez.Adapter1 Powered b "$1" 2>/dev/null
}

stop_scan() {
    if [ -f "$PID_FILE" ]; then
        local old_pid
        old_pid=$(cat "$PID_FILE" 2>/dev/null || true)
        if [ -n "$old_pid" ]; then
            kill -- "-$old_pid" 2>/dev/null || kill "$old_pid" 2>/dev/null || true
        fi
        rm -f "$PID_FILE"
    fi
    pkill -f "bluetoothctl.*scan" 2>/dev/null || true
}

get_status() {
    if ! ls -1d /sys/class/bluetooth/hci* &>/dev/null; then
        echo "{\"present\":false,\"power\":\"off\",\"connected\":[],\"devices\":[]}"
        return
    fi

    local objs power
    objs=$(bz_objects)
    power=$(jq -r '[.data[0][] | .["org.bluez.Adapter1"] // empty][0].Powered.data // false | if . then "on" else "off" end' <<<"$objs" 2>/dev/null)
    [ -z "$power" ] && power="off"

    connected_json="[]"
    devices_json="[]"

    if [ "$power" == "on" ]; then
        connected_macs=""
        connected_list_objs=()
        devices_list_objs=()

        # 1. Connected devices
        while IFS=$'\t' read -r mac name icon_type bat trusted dpath; do
            [ -z "$mac" ] && continue
            connected_macs+="$mac "
            icon=$(get_icon "$icon_type" "$name")
            profile=$(get_audio_profile "$mac")
            connected_list_objs+=("$(jq -nc --arg mac "$mac" --arg name "$name" --arg icon "$icon" --arg bat "$bat" --arg prof "$profile" --arg trusted "$trusted" --arg dpath "$dpath" '{id:$mac, name:$name, mac:$mac, icon:$icon, battery:$bat, profile:$prof, trusted:($trusted == "true"), path:$dpath}')")
        done < <(jq -r '
            .data[0]
            | to_entries[]
            | .key as $path
            | .value
            | select(.["org.bluez.Device1"] != null)
            | .["org.bluez.Device1"] as $d
            | select($d.Connected.data == true)
            | [ $d.Address.data,
                ($d.Alias.data // $d.Name.data // $d.Address.data),
                ($d.Icon.data // "unknown"),
                ((.["org.bluez.Battery1"].Percentage.data // 0) | tostring),
                (($d.Trusted.data // false) | tostring),
                $path ]
            | @tsv' <<<"$objs" 2>/dev/null)

        if [ ${#connected_list_objs[@]} -gt 0 ]; then
            connected_json=$(printf '%s\n' "${connected_list_objs[@]}" | jq -sc '.')
        fi

        # 2. In-range devices only: BlueZ sets RSSI while a device is seen in the current scan.
        while IFS=$'\t' read -r mac name icon_type action paired rssi; do
            [ -z "$mac" ] && continue
            [[ "$connected_macs" == *"$mac"* ]] && continue

            mac_hyphens="${mac//:/-}"
            if [[ "$name" == "$mac" || "$name" == "$mac_hyphens" || -z "$name" ]]; then
                continue
            fi

            icon=$(get_icon "$icon_type" "$name")
            devices_list_objs+=("$(jq -nc --arg mac "$mac" --arg name "$name" --arg icon "$icon" --arg act "$action" --argjson saved "$paired" --argjson rssi "$rssi" '{id:$mac, name:$name, mac:$mac, icon:$icon, action:$act, saved:$saved, rssi:$rssi}')")
        done < <(jq -r '
            .data[0]
            | to_entries[]
            | select(.value["org.bluez.Device1"] != null)
            | .value["org.bluez.Device1"] as $d
            | select($d.Connected.data != true)
            | select($d.RSSI.data != null and $d.RSSI.data >= -88)
            | select($d.Name.data != null and $d.Name.data != "")
            | select((($d.Name.data // $d.Alias.data) | test("^[0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}[:-][0-9A-Fa-f]{2}$")) | not)
            | [
                $d.Address.data,
                ($d.Name.data // $d.Alias.data),
                ($d.Icon.data // "unknown"),
                (if $d.Paired.data == true then "Connect" else "Pair & Connect" end),
                ($d.Paired.data == true),
                $d.RSSI.data
              ]
            | @tsv
        ' <<<"$objs" 2>/dev/null)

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

    if is_powered; then
        set_powered false
        echo "off" > "$bt_state_dir/power.tmp.$$" && mv -f "$bt_state_dir/power.tmp.$$" "$bt_state_dir/power"
        [ -x "$state_ctl" ] && bash "$state_ctl" set bluetooth.powered false 2>/dev/null || true
    else
        rfkill unblock bluetooth 2>/dev/null
        set_powered true
        echo "on" > "$bt_state_dir/power.tmp.$$" && mv -f "$bt_state_dir/power.tmp.$$" "$bt_state_dir/power"
        [ -x "$state_ctl" ] && bash "$state_ctl" set bluetooth.powered true 2>/dev/null || true
    fi
}

dev_prop() {
    busctl --system get-property org.bluez "$1" org.bluez.Device1 "$2" 2>/dev/null
}

connect_dev() {
    local mac="$1" dp
    dp=$(dev_path "$mac")
    # Inquiry/LE scan competes with paging; stop it so the connect gets the radio.
    stop_scan
    is_powered || set_powered true || true
    [ "$(dev_prop "$dp" Trusted)" = "b true" ] || \
        busctl --system set-property org.bluez "$dp" org.bluez.Device1 Trusted b true 2>/dev/null || true
    if [ "$(dev_prop "$dp" Paired)" != "b true" ]; then
        busctl --system --timeout=30 call org.bluez "$dp" org.bluez.Device1 Pair >/dev/null 2>&1 || true
    fi
    if [ "$(dev_prop "$dp" Connected)" != "b true" ]; then
        busctl --system --timeout=15 call org.bluez "$dp" org.bluez.Device1 Connect >/dev/null 2>&1 || true
    fi

    [ "$(dev_prop "$dp" Connected)" = "b true" ]
}

disconnect_dev() {
    local mac="$1"
    busctl --system --timeout=5 call org.bluez "$(dev_path "$mac")" org.bluez.Device1 Disconnect >/dev/null 2>&1
}

cmd="$1"
case $cmd in
    --status|status) get_status ;;
    --toggle|toggle) toggle_power ;;
    --connect|connect) connect_dev "$2" ;;
    --disconnect|disconnect) disconnect_dev "$2" ;;
    --scan-start|scan-start)
        is_powered || { rfkill unblock bluetooth 2>/dev/null; set_powered true; }
        stop_scan
        # Bounded scan: BlueZ stops discovery when this client exits (long discovery starves A2DP).
        setsid bluetoothctl --timeout 20 scan on > /dev/null 2>&1 &
        echo $! > "$PID_FILE"
        ;;
    --scan-stop|scan-stop) stop_scan ;;
esac
