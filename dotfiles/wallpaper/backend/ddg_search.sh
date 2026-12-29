#!/usr/bin/env bash
# Wallpaper search backend (keyless, desktop landscape quality).
#   photos -> Wallhaven API (1920x1080+, 16:9/16:10/landscape)
#   gif    -> DeviantArt RSS (real artist animated GIFs, landscape >= 500px, >= 4 frames)
#   video  -> DesktopHut GET /search?s= (real 1080p/4K MP4 live wallpapers)
#
# Output map ($MAP_FILE): <thumb_file>|<full_or_preview_url>|<kind>|<detail_page_url>
set -uo pipefail

QUERY="${1:-}"
MODE="${2:-photos}"
SCRIPT_DIR="$(dirname "$(realpath "$0")")"

CACHE_DIR="${QS_CACHE_WALLPAPER_PICKER:-$HOME/.cache/quickshell/wallpaper_picker}"
SEARCH_DIR="$CACHE_DIR/search_thumbs"
MAP_FILE="$CACHE_DIR/search_map.txt"
CONTROL_FILE="${QS_RUN_WALLPAPER_PICKER:-$HOME/.cache/quickshell/run}/ddg_search_control"
LOG_FILE="${QS_LOG_DIR:-$HOME/.cache}/ddg_downloader.log"
UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"

if [ -f "$SCRIPT_DIR/../../caching.sh" ]; then
    # shellcheck disable=SC1091
    source "$SCRIPT_DIR/../../caching.sh" 2>/dev/null || true
    [ "$(type -t qs_ensure_cache)" = "function" ] && qs_ensure_cache "wallpaper_picker"
fi

echo "=== Starting search for: '$QUERY' (mode: $MODE) ===" > "$LOG_FILE"
mkdir -p "$SEARCH_DIR" "$(dirname "$CONTROL_FILE")"

# Normalize query and build safe human-readable filename slug
QUERY=$(printf '%s' "$QUERY" | tr '_-' ' ' | xargs 2>/dev/null || printf '%s' "$QUERY")
lower_q=$(printf '%s' "$QUERY" | tr '[:upper:]' '[:lower:]')
slug_q=$(printf '%s' "$lower_q" | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' | cut -c1-32)
[ -n "$slug_q" ] || slug_q="wallpaper"
encoded_q=$(jq -rn --arg q "$QUERY" '$q|@uri')

check_control() {
    local state
    state=$(tr -d '[:space:]' < "$CONTROL_FILE" 2>/dev/null || echo "run")
    if [ "$state" = "stop" ]; then
        echo "Stop signal received. Exiting." >> "$LOG_FILE"
        exit 0
    fi
    while [ "$state" = "pause" ]; do
        inotifywait -qq -e close_write,moved_to,create "$(dirname "$CONTROL_FILE")" 2>/dev/null || return 0
        state=$(tr -d '[:space:]' < "$CONTROL_FILE" 2>/dev/null || echo "run")
        [ "$state" = "stop" ] && exit 0
    done
}

# Validate a downloaded preview/GIF before exposing it in search_thumbs/.
# Args: <tmp_file> <min_width> <require_animated_gif:0|1>
valid_thumb() {
    local f="$1" min_w="$2" req_gif="$3"
    [ -s "$f" ] || return 1
    local mime
    mime=$(file -b --mime-type "$f" 2>/dev/null || echo "")
    if [ "$req_gif" -eq 1 ]; then
        [ "$mime" = "image/gif" ] || return 1
        local packets
        packets=$(ffprobe -v error -select_streams v:0 -count_packets -show_entries stream=nb_read_packets -of csv=p=0 "$f" 2>/dev/null | head -1 || echo "0")
        [[ "$packets" =~ ^[0-9]+$ ]] && [ "$packets" -ge 4 ] || return 1
    else
        [[ "$mime" =~ ^image/(jpeg|png|webp|gif)$ ]] || return 1
    fi
    local dims w h
    dims=$(magick identify -format '%w %h' "${f}[0]" 2>/dev/null || echo "0 0")
    read -r w h <<< "$dims"
    [[ "$w" =~ ^[0-9]+$ ]] && [[ "$h" =~ ^[0-9]+$ ]] || return 1
    [ "$w" -ge "$min_w" ] && [ "$h" -ge 180 ] && [ "$w" -gt "$h" ] || return 1
    return 0
}

# Commit validated entries atomically: append search_map.txt lines before moving files into place
# so WallpaperPicker never observes a thumbnail without its metadata entry.
# Entries are tab-separated: tmp\tfp\tfn\tfu\tkind\tpage
commit_batch() {
    local min_w="$1" req_gif="$2"
    shift 2
    local entry tmp fp fn fu kind page map_buf="" kept=0
    local -a valid_pairs=()
    for entry in "$@"; do
        IFS=$'\t' read -r tmp fp fn fu kind page <<< "$entry"
        if valid_thumb "$tmp" "$min_w" "$req_gif"; then
            map_buf+="${fn}|${fu}|${kind}|${page}"$'\n'
            valid_pairs+=( "${tmp}"$'\t'"${fp}" )
            kept=$((kept + 1))
        else
            rm -f "$tmp"
        fi
    done
    [ -n "$map_buf" ] && printf '%s' "$map_buf" >> "$MAP_FILE"
    for entry in "${valid_pairs[@]}"; do
        IFS=$'\t' read -r tmp fp <<< "$entry"
        mv -f "$tmp" "$fp"
    done
    LAST_KEPT="$kept"
    echo "Committed $kept validated thumbnails." >> "$LOG_FILE"
}

LAST_KEPT=0

# -----------------------------------------------------------------------------
# VIDEO: DesktopHut real landscape 1080p/4K MP4 live wallpapers (GET /search?s=)
# -----------------------------------------------------------------------------
if [ "$MODE" = "video" ]; then
    check_control
    dh_q="$QUERY"
    [ -n "$dh_q" ] || dh_q="landscape"

    parse_desktophut() {
        local html="$1"
        printf '%s' "$html" | gawk '
            BEGIN { RS="class=\"wallpaper-card\"" }
            NR > 1 {
                page=""; img=""; vid="";
                if (match($0, /href="(\/[a-zA-Z0-9_-]+)"/, m)) page = "https://www.desktophut.com" m[1];
                if (match($0, /<img[^>]+src="(https:\/\/(www|media)\.desktophut\.com\/images\/[^"]+)"/, m)) img = m[1];
                if (match($0, /data-src="(https:\/\/(www|media)\.desktophut\.com\/previews\/[^"]+\.mp4)"/, m)) vid = m[1];
                if (page != "" && img != "" && vid != "" && !(page in seen)) {
                    seen[page] = 1;
                    print page "|" img "|" vid;
                }
            }' | head -n 20
    }

    dh_enc=$(jq -rn --arg q "$dh_q" '$q|@uri')
    echo "Querying DesktopHut videos: https://www.desktophut.com/search?s=$dh_enc" >> "$LOG_FILE"
    dh_html=$(curl -sL -m 12 -A "$UA" "https://www.desktophut.com/search?s=${dh_enc}" 2>/dev/null || true)
    mapfile -t dh_cards < <(parse_desktophut "$dh_html")

    if [ "${#dh_cards[@]}" -eq 0 ] && [[ "$dh_q" == *" "* ]]; then
        first_tok="${dh_q%% *}"
        dh_enc=$(jq -rn --arg q "$first_tok" '$q|@uri')
        echo "Retrying DesktopHut with '$first_tok'..." >> "$LOG_FILE"
        dh_html=$(curl -sL -m 12 -A "$UA" "https://www.desktophut.com/search?s=${dh_enc}" 2>/dev/null || true)
        mapfile -t dh_cards < <(parse_desktophut "$dh_html")
    fi

    curl_args=()
    batch_entries=()
    idx=0
    for card in "${dh_cards[@]}"; do
        IFS='|' read -r page_url thumb_url preview_mp4 <<< "$card"
        ext="${thumb_url##*.}"; ext="${ext%%\?*}"; ext="${ext,,}"
        [[ "$ext" =~ ^(jpg|jpeg|png|webp)$ ]] || ext="webp"
        short_id=$(printf '%s' "$page_url" | sha1sum | cut -c1-6)
        idx=$((idx + 1))
        fn="${slug_q}-vid-${idx}-${short_id}.${ext}"
        fp="$SEARCH_DIR/$fn"
        tmp="${fp}.tmp"
        curl_args+=( "$thumb_url" -o "$tmp" )
        batch_entries+=( "${tmp}"$'\t'"${fp}"$'\t'"${fn}"$'\t'"${preview_mp4}"$'\t'"video"$'\t'"${page_url}" )
    done

    if [ "${#curl_args[@]}" -gt 0 ]; then
        curl -Z -s -L -m 12 -A "$UA" "${curl_args[@]}" || true
        check_control
        commit_batch 360 0 "${batch_entries[@]}"
    fi

    echo 'done' > "$CONTROL_FILE"
    echo "=== Pipeline finished (mode: video) ===" >> "$LOG_FILE"
    exit 0
fi

# -----------------------------------------------------------------------------
# GIF: DeviantArt RSS artist animated GIFs (landscape >= 500x250, >= 4 frames)
# -----------------------------------------------------------------------------
if [ "$MODE" = "gif" ]; then
    check_control
    clean_q=$(printf '%s' "$lower_q" | sed -E 's/\b(gif|gifs|animated|animation|loop)\b//g' | xargs 2>/dev/null || echo "")
    [ -n "$clean_q" ] || clean_q="pixel art landscape"

    declare -A seen_da=()
    total_kept=0
    idx=0

    fetch_da_query() {
        local da_q="$1" offset="$2"
        local da_enc xml
        da_enc=$(jq -rn --arg q "$da_q" '$q|@uri')
        echo "Querying DeviantArt RSS (offset=$offset): $da_q" >> "$LOG_FILE"
        xml=$(curl -sL -m 12 -A "$UA" "https://backend.deviantart.com/rss.xml?type=deviation&q=${da_enc}&offset=${offset}" 2>/dev/null || true)
        [ -n "$xml" ] || return 0

        local -a items=()
        mapfile -t items < <(printf '%s' "$xml" | gawk '
            BEGIN { RS="<item>" }
            NR > 1 {
                page=""; murl=""; w=0; h=0;
                if (match($0, /<link>([^<]+)<\/link>/, m)) page = m[1];
                if (match($0, /<media:content [^>]+>/, tag)) {
                    t = tag[0];
                    if (match(t, /url="([^"]+)"/, u)) murl = u[1];
                    if (match(t, /width="([0-9]+)"/, wm)) w = wm[1] + 0;
                    if (match(t, /height="([0-9]+)"/, hm)) h = hm[1] + 0;
                }
                gsub(/&amp;/, "\\&", murl);
                gsub(/&amp;/, "\\&", page);
                if (murl ~ /\.gif(\?|$)/ && w >= 500 && h >= 250 && w > h) {
                    print murl "\t" page;
                }
            }')

        local -a curl_args=()
        local -a batch_entries=()
        local row murl page_url short_id fn fp tmp
        for row in "${items[@]}"; do
            IFS=$'\t' read -r murl page_url <<< "$row"
            [ -n "$murl" ] || continue
            short_id=$(printf '%s' "${page_url:-$murl}" | sha1sum | cut -c1-6)
            [ -n "${seen_da[$short_id]:-}" ] && continue
            seen_da["$short_id"]=1
            idx=$((idx + 1))
            fn="${slug_q}-da-${idx}-${short_id}.gif"
            fp="$SEARCH_DIR/$fn"
            tmp="${fp}.tmp"
            curl_args+=( "$murl" -o "$tmp" )
            batch_entries+=( "${tmp}"$'\t'"${fp}"$'\t'"${fn}"$'\t'"${murl}"$'\t'"gif"$'\t'"${page_url}" )
            [ "${#batch_entries[@]}" -ge 24 ] && break
        done

        if [ "${#curl_args[@]}" -gt 0 ]; then
            echo "Fetching ${#batch_entries[@]} candidate DeviantArt GIFs..." >> "$LOG_FILE"
            curl -Z -s -L -m 15 --max-filesize 12582912 -A "$UA" "${curl_args[@]}" || true
            check_control
            commit_batch 500 1 "${batch_entries[@]}"
            total_kept=$((total_kept + LAST_KEPT))
        fi
    }

    fetch_da_query "${clean_q} gif" 0
    if [ "$total_kept" -lt 16 ]; then
        check_control
        fetch_da_query "${clean_q} gif" 60
    fi
    if [ "$total_kept" -lt 8 ] && [[ "$clean_q" != *pixel* ]]; then
        check_control
        fetch_da_query "${clean_q} pixel art gif" 0
    fi
    if [ "$total_kept" -lt 4 ] && [[ "$clean_q" == *" "* ]]; then
        check_control
        fetch_da_query "${clean_q%% *} gif" 0
    fi

    echo "DeviantArt GIF search finished ($total_kept valid landscape animated GIFs)." >> "$LOG_FILE"
    echo 'done' > "$CONTROL_FILE"
    echo "=== Pipeline finished (mode: gif) ===" >> "$LOG_FILE"
    exit 0
fi

# -----------------------------------------------------------------------------
# PHOTOS: Wallhaven curated 1920x1080+ landscape wallpapers only
# -----------------------------------------------------------------------------
for page in 1 2; do
    check_control
    if [ -z "$QUERY" ]; then
        url="https://wallhaven.cc/api/v1/search?sorting=toplist&topRange=1M&order=desc&categories=111&purity=100&ratios=16x9,16x10,landscape&atleast=1920x1080&page=${page}"
    else
        url="https://wallhaven.cc/api/v1/search?q=${encoded_q}&categories=111&purity=100&sorting=favorites&order=desc&ratios=16x9,16x10,landscape&atleast=1920x1080&page=${page}"
    fi

    echo "Querying Wallhaven page $page: $url" >> "$LOG_FILE"
    res=$(curl -sL -m 10 -A "$UA" "$url" 2>/dev/null || true)
    count=$(printf '%s' "$res" | jq -r '.data | length' 2>/dev/null || echo "0")

    # Fallback keeps >= 1920x1080 and landscape ratio, switching to relevance sorting
    if [ "$count" -eq 0 ] && [ "$page" -eq 1 ] && [ -n "$QUERY" ]; then
        url="https://wallhaven.cc/api/v1/search?q=${encoded_q}&categories=111&purity=100&sorting=relevance&order=desc&ratios=16x9,16x10,landscape&atleast=1920x1080&page=1"
        echo "Retrying Wallhaven with relevance sorting..." >> "$LOG_FILE"
        res=$(curl -sL -m 10 -A "$UA" "$url" 2>/dev/null || true)
        count=$(printf '%s' "$res" | jq -r '.data | length' 2>/dev/null || echo "0")
    fi

    [ "$count" -eq 0 ] && break

    curl_args=()
    batch_entries=()
    while IFS='|' read -r wid thumb_url full_url; do
        [ -z "$thumb_url" ] || [ -z "$full_url" ] && continue
        ext="${thumb_url##*.}"; ext="${ext%%\?*}"; ext="${ext,,}"
        [[ "$ext" =~ ^(jpg|jpeg|png|webp)$ ]] || ext="jpg"
        fn="${slug_q}-wh-${wid}.${ext}"
        fp="$SEARCH_DIR/$fn"
        tmp="${fp}.tmp"
        curl_args+=( "$thumb_url" -o "$tmp" )
        batch_entries+=( "${tmp}"$'\t'"${fp}"$'\t'"${fn}"$'\t'"${full_url}"$'\t'"photo"$'\t'"" )
    done < <(printf '%s' "$res" | jq -r '.data[]? | "\(.id)|\(.thumbs.large // .thumbs.original // .thumbs.small)|\(.path)"' 2>/dev/null || true)

    if [ "${#curl_args[@]}" -gt 0 ]; then
        curl -Z -s -L -m 12 -A "$UA" "${curl_args[@]}" || true
        check_control
        commit_batch 400 0 "${batch_entries[@]}"
    fi
done

echo 'done' > "$CONTROL_FILE"
echo "=== Pipeline finished (mode: photos) ===" >> "$LOG_FILE"
