#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../../caching.sh"
qs_ensure_cache "music"

STATE_FILE="$QS_STATE_MUSIC/last_state.json"


# Colours always come from the active Wallust palette (never fixed values). The fallback is only used when the palette file is missing.
THEME_JSON="$HOME/.cache/theme/colors.json"
theme_hex() { jq -r --arg k "$1" '.[$k] // "transparent"' "$THEME_JSON" 2>/dev/null || echo "transparent"; }
PALETTE_GRAD="linear-gradient(45deg, $(theme_hex mauve), $(theme_hex blue), $(theme_hex red), $(theme_hex mauve))"
PALETTE_TEXT="$(theme_hex text)"

PT="timeout 1.5 playerctl"


# Detect active/current player name and status (prioritize playing > paused > any)
ACTIVE_PLAYER=$(playerctl -a metadata -f "{{playerName}} {{status}}" 2>/dev/null | grep -i "Playing" | head -n 1 | awk '{print $1}')
if [ -z "$ACTIVE_PLAYER" ]; then
    ACTIVE_PLAYER=$(playerctl -a metadata -f "{{playerName}} {{status}}" 2>/dev/null | grep -i "Paused" | head -n 1 | awk '{print $1}')
fi
if [ -z "$ACTIVE_PLAYER" ]; then
    ACTIVE_PLAYER=$($PT metadata -f "{{playerName}}" 2>/dev/null | head -n 1)
fi

if [ -n "$ACTIVE_PLAYER" ]; then
    PT="timeout 1.5 playerctl -p $ACTIVE_PLAYER"
    STATUS=$($PT metadata -f "{{status}}" 2>/dev/null)
else
    STATUS=$($PT status 2>/dev/null)
fi

format_time() {
    local s=$1
    if [ -z "$s" ]; then s=0; fi
    if [ "$s" -ge 3600 ]; then
        printf "%d:%02d:%02d" $((s/3600)) $(( (s%3600)/60 )) $((s%60))
    else
        printf "%02d:%02d" $((s/60)) $((s%60))
    fi
}

get_active_playback_device() {
    local target_sink="@DEFAULT_AUDIO_SINK@"
    local inspect_out node_name node_desc active_target target_desc
    
    inspect_out=$(timeout 0.5 wpctl inspect "$target_sink" 2>/dev/null)
    node_name=$(echo "$inspect_out" | awk -F'"' '/node\.name/ {print $2}')
    node_desc=$(echo "$inspect_out" | awk -F'"' '/node\.description/ {print $2}')

    if [[ "$node_name" == *"effect_input"* ]]; then
        active_target=$(pw-link -l 2>/dev/null | awk '/effect_output.eq10:output_FL/ {
            while ((getline line) > 0) {
                if (line !~ /^[ |>-]+/) break;
                sub(/^[ |>-]+/, "", line);
                sub(/:playback_FL.*/, "", line);
                if (line !~ /cava|echo[-_]cancel/ && line != "") {
                    print line;
                    exit;
                }
            }
        }' || echo "")
        if [ -n "$active_target" ]; then
            node_name="$active_target"
            target_desc=$(pw-dump Node 2>/dev/null | jq -r --arg name "$node_name" '.[] | select(.info.props["node.name"] == $name) | (.info.props["node.description"] // .info.props["node.nick"] // empty)' 2>/dev/null | head -n 1 || echo "")
            if [[ "$node_name" == *"Speaker"* ]]; then
                node_desc="Laptop Speaker"
            elif [ -n "$target_desc" ]; then
                node_desc="$target_desc"
            elif [[ "$node_name" == *"Headphone"* || "$node_name" == *"headset"* ]]; then
                node_desc="Headphones"
            else
                node_desc="$node_name"
            fi
        fi
    fi

    local dev_icon="󰓃"
    local dev_name="${node_desc:-Laptop Speaker}"

    if [[ "$node_name" == *"bluez"* ]]; then
        dev_icon="󰂯"
    elif [[ "$node_name" == *"Headphone"* || "$node_name" == *"headset"* ]]; then
        dev_icon="󰋋"
    elif [[ "$node_name" == *"usb"* ]]; then
        dev_icon="󰋋"
    elif [[ "$node_name" == *"Speaker"* || "$node_name" == *"pci"* ]]; then
        dev_icon="󰓃"
    fi

    echo "$dev_icon|$dev_name"
}

OUTPUT_JSON=$(
if [ "$STATUS" = "Playing" ] || [ "$STATUS" = "Paused" ]; then

    title=$($PT metadata xesam:title 2>/dev/null)
    artist=$($PT metadata xesam:artist 2>/dev/null)

    # Palette only: no cover art, no network.
    displayGrad="$PALETTE_GRAD"
    displayText="$PALETTE_TEXT"


    # Retrieve length safely
    len_micro=$($PT metadata mpris:length 2>/dev/null)
    if [[ -n "$len_micro" && "$len_micro" =~ ^[0-9]+$ ]]; then
        len_sec=$((len_micro / 1000000))
    else
        len_sec=0
    fi
    if [ "$len_sec" -eq 0 ]; then len_sec=1; fi
    len_str=$(format_time "$len_sec")

    # Retrieve position securely using seconds float, ignoring microsecond regex failures
    if [ "$STATUS" = "Playing" ]; then
        pos_sec_float=$(LC_ALL=C $PT position 2>/dev/null)
        pos_sec=$(LC_ALL=C awk -v p="$pos_sec_float" 'BEGIN { printf "%.0f", p }' 2>/dev/null)
        
        if ! [[ "$pos_sec" =~ ^[0-9]+$ ]]; then
            if [ -f "$STATE_FILE" ]; then pos_sec=$(jq -r '.pos_sec' "$STATE_FILE" 2>/dev/null); else pos_sec=0; fi
        fi
        if [ -z "$pos_sec" ] || [ "$pos_sec" = "null" ]; then pos_sec=0; fi

        local_state_tmp="${STATE_FILE}.tmp.$$"
        jq -n -c \
            --argjson pos_sec "$pos_sec" \
            --argjson len_sec "$len_sec" \
            '{pos_sec: $pos_sec, len_sec: $len_sec}' \
            > "$local_state_tmp" && mv -f "$local_state_tmp" "$STATE_FILE"
    else
        pos_sec=0
        if [ -f "$STATE_FILE" ]; then
            saved_pos=$(jq -r '.pos_sec' "$STATE_FILE" 2>/dev/null)
            saved_len=$(jq -r '.len_sec' "$STATE_FILE" 2>/dev/null)
            if [ "$saved_len" = "$len_sec" ] && [ -n "$saved_pos" ] && [ "$saved_pos" != "null" ]; then
                pos_sec=$saved_pos
            fi
        fi
    fi

    percent=$((pos_sec * 100 / len_sec))
    pos_str=$(format_time "$pos_sec")
    time_str="${pos_str} / ${len_str}"

    player_raw=$($PT status -f "{{playerName}}" 2>/dev/null | head -n 1)
    player_nice="${player_raw^}"
    IFS='|' read -r dev_icon dev_name < <(get_active_playback_device)

    jq -n -c \
        --arg title "$title" \
        --arg artist "$artist" \
        --arg status "$STATUS" \
        --arg len "$len_sec" \
        --arg pos "$pos_sec" \
        --arg len_str "$len_str" \
        --arg pos_str "$pos_str" \
        --arg time_str "$time_str" \
        --arg percent "$percent" \
        --arg source "$player_nice" \
        --arg pname "$player_raw" \
        --arg grad "$displayGrad" \
        --arg txtColor "$displayText" \
        --arg devIcon "$dev_icon" \
        --arg devName "$dev_name" \
        '{
            title: $title,
            artist: $artist,
            status: $status,
            length: $len,
            position: $pos,
            lengthStr: $len_str,
            positionStr: $pos_str,
            timeStr: $time_str,
            percent: $percent,
            source: $source,
            playerName: $pname,
            grad: $grad,
            textColor: $txtColor,
            deviceIcon: $devIcon,
            deviceName: $devName
        }'

elif STREAM=$(pw-dump 2>/dev/null | jq -c 'first(.[] | select(.type == "PipeWire:Interface:Node" and .info.props["media.class"] == "Stream/Output/Audio" and .info.state == "running" and .info.props["application.name"] != null) | {id, app: .info.props["application.name"]})') && [ -n "$STREAM" ]; then
    # No MPRIS player, but an app (e.g. a Wine game) is playing audio. It cannot be paused from
    # outside, so the widget's play/pause mutes the stream instead (playerName "stream:<id>").
    sid=$(jq -r .id <<< "$STREAM"); app=$(jq -r .app <<< "$STREAM"); app="${app%.exe}"
    muted=$(wpctl get-volume "$sid" 2>/dev/null | grep -q MUTED && echo 1 || echo 0)
    IFS='|' read -r dev_icon dev_name < <(get_active_playback_device)
    jq -n -c --arg title "$app" --arg status "$([ "$muted" = 1 ] && echo Paused || echo Playing)" \
        --arg pname "stream:$sid" --arg devIcon "$dev_icon" --arg devName "$dev_name" \
        '{ title: $title, artist: "", status: $status, percent: "0", lengthStr: "", positionStr: "", timeStr: "",
           source: "App audio", playerName: $pname, grad: "", textColor: "", deviceIcon: $devIcon,
           deviceName: $devName }'
else
    if [ -f "$STATE_FILE" ]; then
        last_pos_sec=$(jq -r '.pos_sec' "$STATE_FILE" 2>/dev/null)
        last_len_sec=$(jq -r '.len_sec' "$STATE_FILE" 2>/dev/null)
    else
        last_pos_sec=0; last_len_sec=0
    fi

    if [ -z "$last_pos_sec" ] || [ "$last_pos_sec" = "null" ]; then last_pos_sec=0; fi
    if [ -z "$last_len_sec" ] || [ "$last_len_sec" = "null" ] || [ "$last_len_sec" -eq 0 ]; then last_len_sec=1; fi

    last_percent=$((last_pos_sec * 100 / last_len_sec))
    last_pos_str=$(format_time "$last_pos_sec")
    last_len_str=$(format_time "$last_len_sec")
    last_time_str="${last_pos_str} / ${last_len_str}"

    IFS='|' read -r dev_icon dev_name < <(get_active_playback_device)
    jq -n -c \
    --arg pos_str "$last_pos_str" \
    --arg len_str "$last_len_str" \
    --arg time_str "$last_time_str" \
    --arg percent "$last_percent" \
    --arg devIcon "$dev_icon" \
    --arg devName "$dev_name" \
    '{
        title: "Not Playing",
        artist: "",
        status: "Stopped",
        percent: $percent,
        lengthStr: $len_str,
        positionStr: $pos_str,
        timeStr: $time_str,
        source: "Offline",
        playerName: "",
        grad: "$PALETTE_GRAD",
        textColor: "$PALETTE_TEXT",
        deviceIcon: $devIcon,
        deviceName: $devName
    }'
fi
)

OUT_JSON="${QS_RUN_MUSIC}/music_info.json"
TMP_OUT="${OUT_JSON}.tmp.$$"
printf '%s\n' "$OUTPUT_JSON" > "$TMP_OUT"
mv -f "$TMP_OUT" "$OUT_JSON"

printf '%s\n' "$OUTPUT_JSON"
