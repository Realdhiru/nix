#!/usr/bin/env bash
set -euo pipefail

# -----------------------------------------------------------------------------
# CACHING & INITIALIZATION
# -----------------------------------------------------------------------------
source "$(dirname "${BASH_SOURCE[0]}")/../../caching.sh"
qs_ensure_cache "weather"

export LC_ALL=C

cache_dir="$QS_CACHE_WEATHER"
json_file="${cache_dir}/weather.json"
view_file="${cache_dir}/view_id"
runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
lock_file="${runtime_dir}/desktop-weather.lock"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/desktop/calendar"
CONFIG_FILE="${STATE_DIR}/weather_config.json"
LOC_FILE="${STATE_DIR}/weather_location.json"

CACHE_LIMIT=900
LOCATION_TTL=3600

mkdir -p "$cache_dir" "$STATE_DIR"

# Palette colours from the active Wallust theme.
THEME_JSON="$HOME/.cache/theme/colors.json"
theme_hex() { jq -r --arg k "$1" '.[$k] // "transparent"' "$THEME_JSON" 2>/dev/null || echo "transparent"; }

read_mode() {
    if [ -f "$CONFIG_FILE" ]; then
        local m
        m=$(jq -r '.mode // empty' "$CONFIG_FILE" 2>/dev/null || echo "")
        if [ "$m" = "manual" ] && jq -e '(.latitude | type == "number") and (.longitude | type == "number")' "$CONFIG_FILE" >/dev/null 2>&1; then
            echo "manual"
            return 0
        fi
    fi
    echo "auto"
}

read_unit() {
    local country="${1:-}"
    local cfg_unit=""
    if [ -f "$CONFIG_FILE" ]; then
        cfg_unit=$(jq -r '.unit // empty' "$CONFIG_FILE" 2>/dev/null || echo "")
    fi
    case "$cfg_unit" in
        metric|imperial|standard) echo "$cfg_unit" ;;
        *)
            case "$country" in
                US|LR|MM) echo "imperial" ;;
                *) echo "metric" ;;
            esac
            ;;
    esac
}

unit_meta() {
    case "$1" in
        imperial) TEMP_UNIT="°F"; WIND_UNIT="mph"; UNIT_PARAMS="temperature_unit=fahrenheit&wind_speed_unit=mph" ;;
        standard) TEMP_UNIT="K";  WIND_UNIT="m/s"; UNIT_PARAMS="temperature_unit=celsius&wind_speed_unit=ms" ;;
        *)        TEMP_UNIT="°C"; WIND_UNIT="km/h"; UNIT_PARAMS="temperature_unit=celsius&wind_speed_unit=kmh" ;;
    esac
}

write_unavailable() {
    local tmp="${json_file}.tmp.$$"
    jq -n \
        --arg c_sub "$(theme_hex subtext1)" \
        --arg mode "$(read_mode)" \
        '{
            available: false,
            location_name: "Offline",
            country: "",
            location_source: "none",
            location_mode: $mode,
            timezone: "0",
            timezone_name: "",
            unit: "metric",
            temp_unit: "°C",
            wind_unit: "km/h",
            updated_at: 0,
            current_temp: "--",
            current_feels: "--",
            current_humidity: "--",
            current_wind: "--",
            current_pop: "--",
            current_is_day: 1,
            current_icon: "󰖐",
            current_hex: $c_sub,
            current_desc: "Location unavailable",
            forecast: []
        }' > "$tmp"
    mv -f "$tmp" "$json_file"
}

detect_location() {
    local raw parsed now
    now=$(date +%s)

    raw=$(curl -sf -m 6 "https://ipwho.is/" 2>/dev/null || echo "")
    parsed=$(echo "$raw" | jq -ce --argjson now "$now" '
        select(.success == true)
        | (.latitude | tonumber) as $lat
        | (.longitude | tonumber) as $lon
        | select($lat >= -90 and $lat <= 90 and $lon >= -180 and $lon <= 180)
        | {
            latitude: $lat,
            longitude: $lon,
            city: ((.city // .region // "Unknown") | tostring),
            country_code: ((.country_code // "") | tostring),
            timezone: ((.timezone.id // "") | tostring),
            source: "ip",
            updated_at: $now
          }
    ' 2>/dev/null || echo "")

    if [ -z "$parsed" ]; then
        raw=$(curl -sf -m 6 "https://get.geojs.io/v1/ip/geo.json" 2>/dev/null || echo "")
        parsed=$(echo "$raw" | jq -ce --argjson now "$now" '
            (.latitude | tonumber) as $lat
            | (.longitude | tonumber) as $lon
            | select($lat >= -90 and $lat <= 90 and $lon >= -180 and $lon <= 180)
            | {
                latitude: $lat,
                longitude: $lon,
                city: ((.city // .region // "Unknown") | tostring),
                country_code: ((.country_code // "") | tostring),
                timezone: ((.timezone // "") | tostring),
                source: "ip",
                updated_at: $now
              }
        ' 2>/dev/null || echo "")
    fi

    if [ -n "$parsed" ]; then
        local tmp="${LOC_FILE}.tmp.$$"
        printf '%s\n' "$parsed" > "$tmp"
        mv -f "$tmp" "$LOC_FILE"
        return 0
    fi
    return 1
}

ensure_location() {
    local force_loc="${1:-0}"
    local now age last
    now=$(date +%s)

    if [ "$force_loc" -eq 0 ] && [ -f "$LOC_FILE" ]; then
        last=$(jq -r '.updated_at // 0' "$LOC_FILE" 2>/dev/null || echo "0")
        if [[ "$last" =~ ^[0-9]+$ ]]; then
            age=$((now - last))
            if [ "$age" -lt "$LOCATION_TTL" ] && jq -e '.latitude and .longitude' "$LOC_FILE" >/dev/null 2>&1; then
                return 0
            fi
        fi
    fi

    if detect_location; then
        return 0
    fi
    [ -f "$LOC_FILE" ] && jq -e '.latitude and .longitude' "$LOC_FILE" >/dev/null 2>&1
}

get_data() {
    local force_loc="${1:-0}"
    local mode lat lon city country source unit now url raw_api

    mode=$(read_mode)
    if [ "$mode" = "manual" ]; then
        lat=$(jq -r '.latitude' "$CONFIG_FILE")
        lon=$(jq -r '.longitude' "$CONFIG_FILE")
        city=$(jq -r '.city // "Pinned"' "$CONFIG_FILE")
        country=$(jq -r '.country_code // ""' "$CONFIG_FILE")
        source="manual"
    else
        if ! ensure_location "$force_loc"; then
            if [ ! -f "$json_file" ]; then
                write_unavailable
            fi
            return 0
        fi
        lat=$(jq -r '.latitude' "$LOC_FILE")
        lon=$(jq -r '.longitude' "$LOC_FILE")
        city=$(jq -r '.city // "Unknown"' "$LOC_FILE")
        country=$(jq -r '.country_code // ""' "$LOC_FILE")
        source="ip"
    fi

    unit=$(read_unit "$country")
    unit_meta "$unit"
    now=$(date +%s)

    url="https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m,precipitation_probability&hourly=temperature_2m,relative_humidity_2m,apparent_temperature,precipitation_probability,weather_code,wind_speed_10m,is_day&daily=weather_code,temperature_2m_max,temperature_2m_min,apparent_temperature_max,precipitation_probability_max,wind_speed_10m_max,relative_humidity_2m_mean&timezone=auto&forecast_days=5&${UNIT_PARAMS}"
    raw_api=$(curl -sf -m 8 "$url" 2>/dev/null || echo "")

    if [ -z "$raw_api" ] || ! echo "$raw_api" | jq -e '.current and .daily and .hourly' >/dev/null 2>&1; then
        if [ ! -f "$json_file" ]; then
            write_unavailable
        fi
        return 0
    fi

    local tmp="${json_file}.tmp.$$"
    echo "$raw_api" | jq \
        --arg unit "$unit" \
        --arg temp_unit "$TEMP_UNIT" \
        --arg wind_unit "$WIND_UNIT" \
        --arg city "$city" \
        --arg country "$country" \
        --arg loc_source "$source" \
        --arg loc_mode "$mode" \
        --argjson lat "$lat" \
        --argjson lon "$lon" \
        --argjson updated_at "$now" \
        --arg c_yellow "$(theme_hex yellow)" \
        --arg c_sub "$(theme_hex subtext1)" \
        --arg c_blue "$(theme_hex blue)" \
        --arg c_sapphire "$(theme_hex sapphire)" \
        --arg c_lavender "$(theme_hex lavender)" \
        --arg c_text "$(theme_hex text)" '
      def wmo_icon(code; is_day):
        if code == 0 then (if is_day == 0 then "󰖔" else "󰖙" end)
        elif code == 1 or code == 2 then (if is_day == 0 then "󰼱" else "󰖕" end)
        elif code == 3 then "󰖐"
        elif code == 45 or code == 48 then "󰖑"
        elif code >= 51 and code <= 55 then "󰖗"
        elif code == 56 or code == 57 or code == 66 or code == 67 then "󰙿"
        elif (code >= 61 and code <= 65) or (code >= 80 and code <= 82) then "󰖖"
        elif (code >= 71 and code <= 77) or (code >= 85 and code <= 86) then "󰖘"
        elif code >= 95 then "󰖓"
        else "󰖐" end;

      def wmo_hex(code; is_day):
        if code == 0 then (if is_day == 0 then $c_lavender else $c_yellow end)
        elif code <= 3 then $c_sub
        elif code == 45 or code == 48 then $c_blue
        elif (code >= 51 and code <= 67) or (code >= 80 and code <= 82) then $c_sapphire
        elif (code >= 71 and code <= 77) or (code >= 85 and code <= 86) then $c_text
        elif code >= 95 then $c_yellow
        else $c_text end;

      def wmo_desc(code):
        if code == 0 then "Clear Sky"
        elif code == 1 then "Mainly Clear"
        elif code == 2 then "Partly Cloudy"
        elif code == 3 then "Overcast"
        elif code == 45 or code == 48 then "Fog"
        elif code >= 51 and code <= 55 then "Drizzle"
        elif code == 56 or code == 57 then "Freezing Drizzle"
        elif code >= 61 and code <= 65 then "Rain"
        elif code == 66 or code == 67 then "Freezing Rain"
        elif code >= 71 and code <= 77 then "Snow"
        elif code >= 80 and code <= 82 then "Rain Showers"
        elif code >= 85 and code <= 86 then "Snow Showers"
        elif code >= 95 then "Thunderstorm"
        else "Partly Cloudy" end;

      def temp_val(v):
        if v == null then 0
        elif $unit == "standard" then v + 273.15
        else v end;

      def temp_str(v):
        if v == null then "--"
        else (temp_val(v) | round | tostring) end;

      def num_str(v):
        if v == null then "--"
        else (v | round | tostring) end;

      {
        available: true,
        location_name: $city,
        country: $country,
        location_source: $loc_source,
        location_mode: $loc_mode,
        latitude: $lat,
        longitude: $lon,
        timezone: ((.utc_offset_seconds // 0) | tostring),
        timezone_name: (.timezone // ""),
        unit: $unit,
        temp_unit: $temp_unit,
        wind_unit: $wind_unit,
        updated_at: $updated_at,
        current_temp: temp_str(.current.temperature_2m),
        current_feels: temp_str(.current.apparent_temperature),
        current_humidity: num_str(.current.relative_humidity_2m),
        current_wind: num_str(.current.wind_speed_10m),
        current_pop: num_str(.current.precipitation_probability // 0),
        current_is_day: (.current.is_day // 1),
        current_icon: wmo_icon(.current.weather_code; (.current.is_day // 1)),
        current_hex: wmo_hex(.current.weather_code; (.current.is_day // 1)),
        current_desc: wmo_desc(.current.weather_code),
        forecast: [
          range(0; (.daily.time | length)) as $i |
          {
            id: ($i | tostring),
            day: (.daily.time[$i] | strptime("%Y-%m-%d") | strftime("%a")),
            day_full: (.daily.time[$i] | strptime("%Y-%m-%d") | strftime("%A")),
            date: (.daily.time[$i] | strptime("%Y-%m-%d") | strftime("%d %b")),
            max: temp_str(.daily.temperature_2m_max[$i]),
            min: temp_str(.daily.temperature_2m_min[$i]),
            feels_like: temp_str(.daily.apparent_temperature_max[$i]),
            wind: num_str(.daily.wind_speed_10m_max[$i]),
            humidity: num_str(.daily.relative_humidity_2m_mean[$i] // 0),
            pop: num_str(.daily.precipitation_probability_max[$i] // 0),
            icon: wmo_icon(.daily.weather_code[$i]; 1),
            hex: wmo_hex(.daily.weather_code[$i]; 1),
            desc: wmo_desc(.daily.weather_code[$i]),
            hourly: [
              range(0; 8) as $h |
              ($i * 24 + $h * 3) as $idx |
              {
                time: (.hourly.time[$idx] | split("T")[1]),
                hour: ((.hourly.time[$idx] | split("T")[1] | split(":")[0]) | tonumber),
                temp: temp_str(.hourly.temperature_2m[$idx]),
                feels_like: temp_str(.hourly.apparent_temperature[$idx]),
                humidity: num_str(.hourly.relative_humidity_2m[$idx] // 0),
                wind: num_str(.hourly.wind_speed_10m[$idx] // 0),
                pop: num_str(.hourly.precipitation_probability[$idx] // 0),
                is_day: (.hourly.is_day[$idx] // 1),
                icon: wmo_icon(.hourly.weather_code[$idx]; (.hourly.is_day[$idx] // 1)),
                hex: wmo_hex(.hourly.weather_code[$idx]; (.hourly.is_day[$idx] // 1)),
                desc: wmo_desc(.hourly.weather_code[$idx])
              }
            ]
          }
        ]
      }
    ' > "$tmp"
    mv -f "$tmp" "$json_file"
}

locked_refresh() {
    local force_data="${1:-0}"
    local force_loc="${2:-0}"

    exec 9>"$lock_file"
    if ! flock -n 9; then
        [ -f "$json_file" ] && cat "$json_file"
        return 0
    fi

    if [ "$force_data" -eq 1 ] || [ ! -f "$json_file" ]; then
        get_data "$force_loc"
    else
        local last_update current_time diff
        last_update=$(stat -c %Y "$json_file" 2>/dev/null || echo "0")
        current_time=$(date +%s)
        diff=$((current_time - last_update))
        if [ "$diff" -gt "$CACHE_LIMIT" ]; then
            touch "$json_file"
            get_data "$force_loc"
        fi
    fi
    [ -f "$json_file" ] && cat "$json_file"
}

search_cities() {
    local query="${1:-}"
    if [ "${#query}" -lt 2 ]; then
        echo "[]"
        return 0
    fi
    local encoded raw
    encoded=$(jq -rn --arg q "$query" '$q|@uri')
    raw=$(curl -sf -m 6 "https://geocoding-api.open-meteo.com/v1/search?name=${encoded}&count=6&language=en&format=json" 2>/dev/null || echo "{}")
    echo "$raw" | jq -c '[.results[]? | {
        name: (.name // ""),
        admin1: (.admin1 // ""),
        country: (.country // .country_code // ""),
        country_code: (.country_code // ""),
        latitude: .latitude,
        longitude: .longitude
    }]' 2>/dev/null || echo "[]"
}

# -----------------------------------------------------------------------------
# CLI INTERFACE
# -----------------------------------------------------------------------------
action="${1:---getdata}"

if [[ "$action" == "--getdata" || "$action" == "--json" ]]; then
    locked_refresh 0 0
elif [[ "$action" == "--force" ]]; then
    locked_refresh 1 1
elif [[ "$action" == "--search" ]]; then
    search_cities "${2:-}"
elif [[ "$action" == "--set-location" ]]; then
    lat="${2:-}"
    lon="${3:-}"
    city="${4:-}"
    cc="${5:-}"
    if [[ ! "$lat" =~ ^-?[0-9]+([.][0-9]+)?$ || ! "$lon" =~ ^-?[0-9]+([.][0-9]+)?$ || -z "$city" ]] || \
       ! awk -v lat="$lat" -v lon="$lon" 'BEGIN { exit !(lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180) }'; then
        echo "usage: weather.sh --set-location <lat> <lon> <city> [country_code]" >&2
        exit 2
    fi
    existing="{}"
    [ -f "$CONFIG_FILE" ] && existing=$(cat "$CONFIG_FILE" 2>/dev/null || echo "{}")
    tmp_cfg="${CONFIG_FILE}.tmp.$$"
    printf '%s' "$existing" | jq \
        --argjson lat "$lat" \
        --argjson lon "$lon" \
        --arg city "$city" \
        --arg cc "$cc" \
        '{mode: "manual", latitude: $lat, longitude: $lon, city: $city, country_code: $cc} + (if (.unit? == "metric" or .unit? == "imperial" or .unit? == "standard") then {unit: .unit} else {} end)' \
        > "$tmp_cfg"
    mv -f "$tmp_cfg" "$CONFIG_FILE"
    locked_refresh 1 0
elif [[ "$action" == "--auto" ]]; then
    existing="{}"
    [ -f "$CONFIG_FILE" ] && existing=$(cat "$CONFIG_FILE" 2>/dev/null || echo "{}")
    tmp_cfg="${CONFIG_FILE}.tmp.$$"
    printf '%s' "$existing" | jq \
        '{mode: "auto"} + (if (.unit? == "metric" or .unit? == "imperial" or .unit? == "standard") then {unit: .unit} else {} end)' \
        > "$tmp_cfg"
    mv -f "$tmp_cfg" "$CONFIG_FILE"
    locked_refresh 1 1
elif [[ "$action" == "--unit" ]]; then
    new_unit="${2:-}"
    case "$new_unit" in
        metric|imperial|standard)
            existing="{}"
            [ -f "$CONFIG_FILE" ] && existing=$(cat "$CONFIG_FILE" 2>/dev/null || echo "{}")
            tmp_cfg="${CONFIG_FILE}.tmp.$$"
            printf '%s' "$existing" | jq --arg unit "$new_unit" '. + {unit: $unit}' > "$tmp_cfg"
            mv -f "$tmp_cfg" "$CONFIG_FILE"
            locked_refresh 1 0
            ;;
        *)
            echo "usage: weather.sh --unit metric|imperial|standard" >&2
            exit 2
            ;;
    esac
elif [[ "$action" == "--view-listener" ]]; then
    if [ ! -f "$view_file" ]; then echo "0" > "$view_file"; fi
    tail -F "$view_file"
elif [[ "$action" == "--nav" ]]; then
    if [ ! -f "$view_file" ]; then echo "0" > "$view_file"; fi
    current=$(cat "$view_file")
    direction="${2:-next}"
    max_idx=4
    if [[ "$direction" == "next" ]]; then
        if [ "$current" -lt "$max_idx" ]; then
            echo $((current + 1)) > "$view_file"
        fi
    elif [[ "$direction" == "prev" ]]; then
        if [ "$current" -gt 0 ]; then
            echo $((current - 1)) > "$view_file"
        fi
    fi
elif [[ "$action" == "--icon" ]]; then
    jq -r '.forecast[0].icon // empty' "$json_file" 2>/dev/null || true
elif [[ "$action" == "--temp" ]]; then
    t=$(jq -r '.forecast[0].max // empty' "$json_file" 2>/dev/null || echo "")
    u=$(jq -r '.temp_unit // "°C"' "$json_file" 2>/dev/null || echo "°C")
    [ -n "$t" ] && echo "${t}${u}" || true
elif [[ "$action" == "--hex" ]]; then
    jq -r '.forecast[0].hex // empty' "$json_file" 2>/dev/null || true
elif [[ "$action" == "--current-icon" ]]; then
    icon=$(jq -r '.current_icon // empty' "$json_file" 2>/dev/null || echo "")
    if [[ -z "$icon" || "$icon" == "null" ]]; then
        locked_refresh 1 0 >/dev/null
        icon=$(jq -r '.current_icon // "󰖐"' "$json_file" 2>/dev/null || echo "󰖐")
    fi
    echo "$icon"
elif [[ "$action" == "--current-temp" ]]; then
    t=$(jq -r '.current_temp // empty' "$json_file" 2>/dev/null || echo "")
    if [[ -z "$t" || "$t" == "null" ]]; then
        locked_refresh 1 0 >/dev/null
        t=$(jq -r '.current_temp // "--"' "$json_file" 2>/dev/null || echo "--")
    fi
    u=$(jq -r '.temp_unit // "°C"' "$json_file" 2>/dev/null || echo "°C")
    echo "${t}${u}"
elif [[ "$action" == "--current-hex" ]]; then
    hex=$(jq -r '.current_hex // empty' "$json_file" 2>/dev/null || echo "")
    if [[ -z "$hex" || "$hex" == "null" ]]; then
        locked_refresh 1 0 >/dev/null
        hex=$(jq -r '.current_hex // empty' "$json_file" 2>/dev/null || echo "")
        hex=${hex:-$(theme_hex subtext1)}
    fi
    echo "$hex"
fi
