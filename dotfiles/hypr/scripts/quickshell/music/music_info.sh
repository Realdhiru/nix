#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/../../caching.sh"
qs_ensure_cache "music"

TMP_DIR="$QS_RUN_MUSIC/covers"
STATE_FILE="$QS_STATE_MUSIC/last_state.json"

mkdir -p "$TMP_DIR"

# Colours always come from the active Wallust palette (never fixed values). The fallback is only used when the palette file is missing.
THEME_JSON="$HOME/.cache/theme/colors.json"
theme_hex() { jq -r --arg k "$1" '.[$k] // "transparent"' "$THEME_JSON" 2>/dev/null || echo "transparent"; }
PALETTE_GRAD="linear-gradient(45deg, $(theme_hex mauve), $(theme_hex blue), $(theme_hex red), $(theme_hex mauve))"
PALETTE_TEXT="$(theme_hex text)"
PLACEHOLDER="$TMP_DIR/placeholder_$(theme_hex surface0 | tr -d '#').png"

PT="timeout 1.5 playerctl"

if [ ! -f "$PLACEHOLDER" ]; then
    magick -size 500x500 xc:"$(theme_hex surface0)" "$PLACEHOLDER" 2>/dev/null || convert -size 500x500 xc:"$(theme_hex surface0)" "$PLACEHOLDER"
fi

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

    rawUrl=$($PT metadata mpris:artUrl 2>/dev/null)
    mediaUrl=$($PT metadata xesam:url 2>/dev/null)
    title=$($PT metadata xesam:title 2>/dev/null)
    artist=$($PT metadata xesam:artist 2>/dev/null)

    # Fall back to local media file if artUrl is empty but xesam:url is a local file
    if [ -z "$rawUrl" ] && [[ "$mediaUrl" == file://* ]]; then
        candidate_file="${mediaUrl#file://}"
        candidate_file="$(printf '%b' "${candidate_file//%/\\x}")"
        if [ -f "$candidate_file" ]; then
            rawUrl="$mediaUrl"
        fi
    fi

    if [ -n "$rawUrl" ]; then
        trackHash=$(echo "$rawUrl" | md5sum | cut -d" " -f1)
    else
        idStr="${title:-unknown}-${artist:-unknown}"
        trackHash=$(echo "$idStr" | md5sum | cut -d" " -f1)
    fi

    finalArt="$TMP_DIR/${trackHash}_art.jpg"
    blurPath="$TMP_DIR/${trackHash}_blur.png"
    colorPath="$TMP_DIR/${trackHash}_grad.txt"
    textPath="$TMP_DIR/${trackHash}_text.txt"
    lockFile="$TMP_DIR/${trackHash}.lock"

    displayArt="$PLACEHOLDER"
    displayBlur="$PLACEHOLDER"
    displayGrad="$PALETTE_GRAD"
    displayText="$PALETTE_TEXT"
    artReady="false"

    if [ -f "$finalArt" ] && [ -s "$finalArt" ]; then
        displayArt="$finalArt"
        artReady="true"
        if [ -f "$blurPath" ]; then displayBlur="$blurPath"; fi
    else
        if [ ! -f "$lockFile" ] && [ -n "$rawUrl" ]; then
            touch "$lockFile"
            (
                tempArt="$TMP_DIR/${trackHash}_temp_art.jpg"
                # Fast native fetcher handles encoded file:// URIs and http/https
                if [[ "$rawUrl" == file://* ]]; then
                    local_url="${rawUrl#file://}"
                    decoded_url="$(printf '%b' "${local_url//%/\\x}")"
                    mime_type=$(file -b --mime-type "$decoded_url" 2>/dev/null)
                    if [[ "$mime_type" == image/* ]]; then
                        cp "$decoded_url" "$tempArt" 2>/dev/null || true
                    elif [[ "$mime_type" == video/* ]]; then
                        ffmpegthumbnailer -i "$decoded_url" -o "$tempArt" -s 500 -q 8 2>/dev/null || \
                            ffmpeg -ss 00:00:01 -i "$decoded_url" -vframes 1 -q:v 2 "$tempArt" -y 2>/dev/null || true
                    elif [[ "$mime_type" == audio/* ]]; then
                        ffmpeg -i "$decoded_url" -an -vcodec copy "$tempArt" -y 2>/dev/null || true
                    fi
                else
                    curl -sSL --max-time 8 -A "Mozilla/5.0" "$rawUrl" -o "$tempArt" 2>/dev/null || true
                fi

                if [ -s "$tempArt" ]; then
                    # Check if extracted artwork is actually just a browser/app icon
                    is_app_icon=false
                    _data_dirs="${XDG_DATA_DIRS:-/run/current-system/sw/share:/usr/share}"
                    _icon_cand=""
                    _old_ifs="$IFS"
                    IFS=':'
                    for _d in $_data_dirs; do
                        for _rel in icons/hicolor/256x256/apps/brave-browser.png icons/hicolor/128x128/apps/zen.png; do
                            _icon_cand="$_d/$_rel"
                            if [ -f "$_icon_cand" ]; then
                                ae_diff=$(magick compare -metric AE -fuzz 5% "$tempArt" "$_icon_cand" null: 2>&1 || true)
                                if [ "${ae_diff%% *}" = "0" ]; then
                                    is_app_icon=true
                                    break 2
                                fi
                            fi
                        done
                    done
                    IFS="$_old_ifs"

                    if [ "$is_app_icon" = true ]; then
                        rm -f "$tempArt"
                    else
                        # Real track artwork succeeded
                        echo "$PALETTE_GRAD" > "$colorPath"
                        echo "$PALETTE_TEXT" > "$textPath"
                        cp "$tempArt" "$blurPath"
                        mv "$tempArt" "$finalArt"
                        bash "${BASH_SOURCE[0]}" </dev/null >/dev/null 2>&1  # rerun: pick up the cover in music_info.json
                    fi
                fi

                if [ ! -s "$finalArt" ]; then
                    rm -f "$tempArt"
                fi

                rm -f "$lockFile"
                (cd "$TMP_DIR" && ls -1t | grep -vE '^(placeholder_blank\.png|.*\.lock)$' | tail -n +21 | xargs -r rm -f 2>/dev/null)
            ) </dev/null >/dev/null 2>&1 &
        fi
    fi

    # Record visual: the cover as a 96x96 luminance grid (palette ramp in QML).
    # No cover: "fx" (local animation in DiscEffects.js).
    gridPath="$TMP_DIR/${trackHash}_grid96.txt"
    gridLock="$TMP_DIR/${trackHash}.grid.lock"
    if [ "$artReady" = "true" ] && [ ! -s "$gridPath" ] && [ ! -f "$gridLock" ] && [ ! -f "$gridPath.failed" ]; then
        touch "$gridLock"
        (
            magick "$finalArt" -gravity center -crop "%[fx:min(w,h)]x%[fx:min(w,h)]+0+0" +repage \
                -colorspace Gray -equalize -unsharp 0x2 -resize 96x96! -depth 8 gray:- 2>/dev/null \
                | od -An -v -tu1 | tr -s " \n" "\n" | grep -E "^[0-9]+$" > "$gridPath.vals"
            n=$(wc -l < "$gridPath.vals")
            if [ "$n" -eq 9216 ]; then
                lo=$(sort -n "$gridPath.vals" | sed -n "$((n * 2 / 100 + 1))p")
                hi=$(sort -n "$gridPath.vals" | sed -n "$((n * 98 / 100 + 1))p")
                awk -v lo="$lo" -v hi="$hi" 'BEGIN { s = hi - lo; if (s < 8) s = 8; H = "0123456789abcdef" }
                    { t = ($1 - lo) / s; if (t < 0) t = 0; if (t > 1) t = 1; printf "%s", substr(H, int(t * 15) + 1, 1) }
                    END { printf "\n" }' "$gridPath.vals" > "$gridPath.tmp" && mv -f "$gridPath.tmp" "$gridPath"
            fi
            rm -f "$gridPath.vals" "$gridPath.tmp" "$gridLock"
            [ -s "$gridPath" ] || touch "$gridPath.failed"
            bash "${BASH_SOURCE[0]}" </dev/null >/dev/null 2>&1  # rerun: pick up the grid in music_info.json
        ) </dev/null >/dev/null 2>&1 &
    fi
    visual=fx
    grid=""
    if [ -s "$gridPath" ]; then
        visual=thumb
        grid=$(tr -d "\n" < "$gridPath")
    elif [ -f "$gridLock" ] || [ -f "$lockFile" ]; then
        visual=pending
    fi

    # Palette only: the record uses wallpaper colours, so no per-cover colour extraction.
    accents_json='[]'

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

    finalArtUrl="${displayArt}"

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
        --arg blur "$displayBlur" \
        --arg grad "$displayGrad" \
        --arg txtColor "$displayText" \
        --arg devIcon "$dev_icon" \
        --arg devName "$dev_name" \
        --arg finalArt "$finalArtUrl" \
        --arg artReady "$artReady" \
        --argjson accents "$accents_json" \
        --arg visual "$visual" \
        --arg grid "$grid" \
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
            blur: $blur,
            grad: $grad,
            textColor: $txtColor,
            deviceIcon: $devIcon,
            deviceName: $devName,
            artUrl: $finalArt,
            artReady: $artReady,
            accents: $accents,
            grid: $grid,
            visual: $visual
        }'

elif STREAM=$(pw-dump 2>/dev/null | jq -c 'first(.[] | select(.type == "PipeWire:Interface:Node" and .info.props["media.class"] == "Stream/Output/Audio" and .info.state == "running" and .info.props["application.name"] != null) | {id, app: .info.props["application.name"]})') && [ -n "$STREAM" ]; then
    # No MPRIS player, but an app (e.g. a Wine game) is playing audio. It cannot be paused from
    # outside, so the widget's play/pause mutes the stream instead (playerName "stream:<id>").
    sid=$(jq -r .id <<< "$STREAM"); app=$(jq -r .app <<< "$STREAM"); app="${app%.exe}"
    muted=$(wpctl get-volume "$sid" 2>/dev/null | grep -q MUTED && echo 1 || echo 0)
    IFS='|' read -r dev_icon dev_name < <(get_active_playback_device)
    jq -n -c --arg title "$app" --arg status "$([ "$muted" = 1 ] && echo Paused || echo Playing)" \
        --arg pname "stream:$sid" --arg art "$PLACEHOLDER" --arg devIcon "$dev_icon" --arg devName "$dev_name" \
        '{ title: $title, artist: "", status: $status, percent: "0", lengthStr: "", positionStr: "", timeStr: "",
           source: "App audio", playerName: $pname, blur: $art, grad: "", textColor: "", deviceIcon: $devIcon,
           deviceName: $devName, artUrl: $art, artReady: "false" }'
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
    finalArtUrl="${PLACEHOLDER}"

    jq -n -c \
    --arg placeholder "$finalArtUrl" \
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
        blur: $placeholder,
        grad: "$PALETTE_GRAD",
        textColor: "$PALETTE_TEXT",
        deviceIcon: $devIcon,
        deviceName: $devName,
        artUrl: $placeholder,
        artReady: "false"
    }'
fi
)

OUT_JSON="${QS_RUN_MUSIC}/music_info.json"
TMP_OUT="${OUT_JSON}.tmp.$$"
printf '%s\n' "$OUTPUT_JSON" > "$TMP_OUT"
mv -f "$TMP_OUT" "$OUT_JSON"

printf '%s\n' "$OUTPUT_JSON"
