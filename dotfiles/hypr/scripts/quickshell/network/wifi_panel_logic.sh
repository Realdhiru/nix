#!/usr/bin/env bash

SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
source "$SCRIPT_DIR/../../caching.sh"
qs_ensure_cache "network"

# Zero-latency hardware presence check via sysfs (Instant, no nmcli hang)
if ! ls -1d /sys/class/net/*/wireless &>/dev/null; then
    echo '{ "present": false, "power": "off", "connected": null, "networks": [] }'
    exit 0
fi

POWER=$(LC_ALL=C nmcli radio wifi)

if [[ "$POWER" == "disabled" ]]; then
    echo '{ "present": true, "power": "off", "connected": null, "networks": [] }'
    exit 0
fi

get_icon() {
    local signal=$1
    if [[ $signal -ge 80 ]]; then echo "󰤨";
    elif [[ $signal -ge 60 ]]; then echo "󰤥";
    elif [[ $signal -ge 40 ]]; then echo "󰤢";
    elif [[ $signal -ge 20 ]]; then echo "󰤟";
    else echo "󰤯"; fi
}

CACHE_DIR="$QS_CACHE_NETWORK"
mkdir -p "$CACHE_DIR"

# Detect active Hotspot SSID so it is never presented as an external Wi-Fi network
HOTSPOT_SSID=$(nmcli -t -f NAME,TYPE connection show --active 2>/dev/null | awk -F: '$2=="802-11-wireless"{print $1}' | while read -r n; do
    if [ "$(nmcli -s -g 802-11-wireless.mode connection show "$n" 2>/dev/null)" = "ap" ]; then
        nmcli -s -g 802-11-wireless.ssid connection show "$n" 2>/dev/null
        break
    fi
done)

RESCAN_MODE="no"
if [ "${1:-}" = "--rescan" ]; then
    RESCAN_MODE="yes"
fi

# nmcli -t escapes ":" inside fields as "\:"; turn it into \x1f before splitting on
# ":" so SSIDs containing colons survive, and turn it back when emitting.
US=$'\x1f'
NETWORKS_RAW=$(LC_ALL=C nmcli -t -f active,mode,ssid,signal,security device wifi list --rescan "$RESCAN_MODE" 2>/dev/null | sed 's/\\:/\x1f/g')
CURRENT_RAW=$(printf '%s\n' "$NETWORKS_RAW" | awk -F: -v hs="$HOTSPOT_SSID" '{ s = $3; gsub(/\x1f/, ":", s) } $1=="yes" && $2=="Infra" && (hs == "" || s != hs){print s"\t"$4"\t"$5; exit}')

if [[ -n "$CURRENT_RAW" ]]; then
    IFS=$'\t' read -r ssid signal security <<< "$CURRENT_RAW"
    security=${security//$US/:}
    icon=$(get_icon "$signal")
    
    IFACE=$(LC_ALL=C nmcli -t -f DEVICE,TYPE,STATE d 2>/dev/null | awk -F: '$2=="wifi" && $3=="connected"{print $1;exit}')
    [ -z "$IFACE" ] && IFACE=$(LC_ALL=C nmcli -t -f DEVICE,TYPE d 2>/dev/null | awk -F: '$2=="wifi"{print $1;exit}')
    IP=$(ip -4 addr show dev "$IFACE" 2>/dev/null | grep -oP '(?<=inet\s)\d+(\.\d+){3}' | head -n1)
    [ -z "$IP" ] && IP="No IP"
    
    FREQ=$(iw dev "$IFACE" link 2>/dev/null | awk '/freq:/ {print $2}')
    [ -n "$FREQ" ] && FREQ="${FREQ} MHz" || FREQ="Unknown"

    PROFILE=$(LC_ALL=C nmcli -t -f NAME,DEVICE connection show --active 2>/dev/null | awk -F: -v d="$IFACE" '$2==d{print $1; exit}')
    AUTOCONNECT=""
    [ -n "$PROFILE" ] && AUTOCONNECT=$(LC_ALL=C nmcli -g connection.autoconnect connection show id "$PROFILE" 2>/dev/null)

    CONNECTED_JSON=$(jq -nc \
        --arg profile "$PROFILE" \
        --arg auto "$AUTOCONNECT" \
        --arg ssid "$ssid" \
        --arg icon "$icon" \
        --arg signal "$signal" \
        --arg sec "$security" \
        --arg ip "$IP" \
        --arg freq "$FREQ" \
        --arg iface "$IFACE" \
        '{id: $ssid, ssid: $ssid, icon: $icon, signal: $signal, security: $sec, ip: $ip, freq: $freq, iface: $iface, profile: $profile, autoconnect: $auto}')
else
    ssid=""
    CONNECTED_JSON="null"
fi

# Visible networks only; saved-but-absent profiles are not listed.
# Match on the profiles' SSIDs, not their names (names can differ).
mapfile -t WIFI_UUIDS < <(nmcli -t -f UUID,TYPE connection show 2>/dev/null | awk -F: '$2=="802-11-wireless"{print $1}')
SAVED_WIFI=""
((${#WIFI_UUIDS[@]})) && SAVED_WIFI=$(nmcli -g 802-11-wireless.ssid connection show "${WIFI_UUIDS[@]}" 2>/dev/null | sed 's/\\:/:/g')
NETWORKS_JSON=$({ printf "%s\n" "$SAVED_WIFI"; echo "---SCAN---"; printf "%s\n" "$NETWORKS_RAW"; } | awk -F: -v conn="$ssid" -v hs="$HOTSPOT_SSID" '
    /^---SCAN---$/ { scan = 1; next }
    !scan { saved[$0] = 1; next }
    {
        name = $3; gsub(/\x1f/, ":", name)
        if ($2 == "Infra" && name != "" && name != conn && (hs == "" || name != hs) && ($4+0) >= 25 && !seen[name]++) {
            sig = $4; sec = $5; gsub(/\x1f/, ":", sec);
            if (sig >= 80) ico="󰤨";
            else if (sig >= 60) ico="󰤥";
            else if (sig >= 40) ico="󰤢";
            else if (sig >= 20) ico="󰤟";
            else ico="󰤯";
            printf "%s\t%s\t%s\t%s\t%s\n", name, ico, sig, sec, (name in saved) ? "1" : "";
        }
    }
' | jq -Rsc '
    split("\n")
    | map(select(length > 0) | split("\t") | {
        id: .[0],
        ssid: .[0],
        icon: (.[1] // "󰤯"),
        signal: (.[2] // "0"),
        security: (.[3] // ""),
        saved: ((.[4] // "") == "1")
      })
')

[ -z "$NETWORKS_JSON" ] && NETWORKS_JSON="[]"

# Final JSON output & atomic cache write
FINAL_OUTPUT=$(jq -nc \
    --argjson connected "$CONNECTED_JSON" \
    --argjson networks "$NETWORKS_JSON" \
    '{present: true, power: "on", connected: $connected, networks: $networks}')
printf '%s\n' "$FINAL_OUTPUT" > "$CACHE_DIR/last_wifi.json.tmp.$$" && mv -f "$CACHE_DIR/last_wifi.json.tmp.$$" "$CACHE_DIR/last_wifi.json"
printf '%s\n' "$FINAL_OUTPUT"
