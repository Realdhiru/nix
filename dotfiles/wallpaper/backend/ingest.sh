#!/usr/bin/env bash
# Moves every wallpaper found outside $WALLPAPER_DIR/db into db/ as <theme>-<name>.<ext>.
# theme = color theme (dark, light, sakura, sunset, gruvbox, emerald, nord, ocean, synthwave), gif or video.
set -uo pipefail

SRC="${WALLPAPER_DIR:-$HOME/Pictures/Wallpapers}"
DB="$SRC/db"
BACKEND_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
THEME_AWK="$BACKEND_DIR/colortheme.awk"
STATE_WALL_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}/wallpaper"
FAV_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/wallpaper_favorites.txt"
GIF_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/converted_gifs"
LOCK="${XDG_CACHE_HOME:-$HOME/.cache}/wallpaper_ingest.lock"

[ -d "$SRC" ] || exit 0
mkdir -p "$DB" "$(dirname "$LOCK")"
exec 9>"$LOCK"
flock -w 30 9 || exit 0

THEMES="dark light sakura sunset gruvbox emerald nord ocean synthwave gif video"
NOISE=" wallpaper wallpapers wallhaven img image dsc download photo unsplash pexels pixabay copy "

theme_of() {
    local hex
    hex=$(magick -define jpeg:size=800x800 "$1[0]" -strip -thumbnail 400x400^ -gravity center -extent 400x400 jpg:- 2>/dev/null | magick jpg:- -scale 50x50 -colors 8 -format '%c\n' histogram:info: 2>/dev/null \
        | sort -nr | grep -oE '#[0-9A-Fa-f]{6}' | head -n 1 | tr -d '#' | tr 'A-F' 'a-f')
    [ ${#hex} -eq 6 ] || hex=1e1e2e
    local cat
    cat=$(gawk -v hex="$hex" "$(cat "$THEME_AWK")"' BEGIN { hex2score(hex, sc); print tolower(sc["cat"]) }')
    printf '%s %s' "${cat:-dark}" "$hex"
}

clean_stem() {
    local s="${1,,}" out=() t
    s="${s//[^a-z0-9]/-}"
    IFS='-' read -ra toks <<< "$s"
    for t in "${toks[@]}"; do
        [ -n "$t" ] || continue
        [[ "$NOISE" == *" $t "* ]] && continue
        [[ "$t" =~ ^[0-9a-f]{8,}$ ]] && continue
        [[ "$t" =~ ^[0-9]+$ ]] && [ ${#t} -gt 4 ] && continue
        out+=("$t")
    done
    while [ ${#out[@]} -gt 0 ] && [[ " $THEMES " == *" ${out[0]} "* ]]; do out=("${out[@]:1}"); done
    local joined
    joined=$(IFS='-'; echo "${out[*]}")
    printf '%s' "${joined:0:60}"
}

MAP="$(mktemp)"
trap 'rm -f "$MAP"' EXIT
moved=0

while IFS= read -r -d '' f; do
    base="$(basename "$f")"
    ext="${base##*.}"; ext="${ext,,}"
    [ "$ext" = jpeg ] && ext=jpg
    stem="${base%.*}"

    case "$ext" in
        gif) prefix=gif; hex="" ;;
        mp4|mkv|mov|webm) prefix=video; hex="" ;;
        *) read -r prefix hex <<< "$(theme_of "$f")" ;;
    esac

    name="$(clean_stem "$stem")"
    [ -n "$name" ] || name="${hex:-$(md5sum < "$f" | cut -c1-8)}"
    dest="$DB/$prefix-$name.$ext"

    n=2
    while [ -e "$dest" ]; do
        if cmp -s "$f" "$dest"; then
            gio trash "$f" 2>/dev/null || true
            continue 2
        fi
        dest="$DB/$prefix-$name-$n.$ext"
        n=$((n + 1))
    done

    if mv -n -- "$f" "$dest"; then
        printf '%s\t%s\n' "$f" "$dest" >> "$MAP"
        moved=$((moved + 1))
    fi
done < <(find "$SRC" -mindepth 1 \( -path "$DB" -o -path "$SRC/.git" -o -path "$SRC/previews" -o -path "$SRC/scripts" -o -name '.*' \) -prune -o \
    -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' \
    -o -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.mov' -o -iname '*.webm' \) -print0)

[ "$moved" -gt 0 ] || exit 0

# Keep favorites, current/last wallpaper and the GIF mp4 cache pointing at the new names
for file in "$FAV_FILE" "$STATE_WALL_DIR/current_wallpaper.txt" "$STATE_WALL_DIR/last_wallpaper.txt"; do
    [ -f "$file" ] || continue
    gawk -F'\t' 'NR==FNR { m[$1]=$2; next } { print ($0 in m) ? m[$0] : $0 }' "$MAP" "$file" > "$file.tmp" \
        && mv -f "$file.tmp" "$file"
done
while IFS=$'\t' read -r old new; do
    o="$GIF_CACHE/$(basename "${old%.*}").mp4"
    [ -f "$o" ] && mv -n -- "$o" "$GIF_CACHE/$(basename "${new%.*}").mp4"
done < "$MAP"

# Drop folders left empty by the move
find "$SRC" -mindepth 1 -type d -empty ! -path "$DB" ! -path "$SRC/.git*" ! -path "$SRC/previews*" ! -path "$SRC/scripts*" ! -name '.*' -delete 2>/dev/null

notify-send -a "Wallpaper" -u low "$moved added" 2>/dev/null || true
