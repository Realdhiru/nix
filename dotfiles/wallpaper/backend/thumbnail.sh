#!/usr/bin/env bash

# Strict execution environment: Ensure failures inside the script are caught,
# but do not use `set -e` globally to prevent a single bad image from killing the batch.
set -uo pipefail

# Yield to foreground work: batch thumbnailing must never contend with an
# in-progress wallpaper switch (the 4-5s slow switches were this batch
# fighting awww/mpv/wallust for CPU under load).
renice -n 15 -p $$ 2>/dev/null || true
ionice -c 3 -p $$ 2>/dev/null || true

SRC="${WALLPAPER_DIR:-$HOME/Pictures/Wallpapers}"
CACHE_DIR="$HOME/.cache/quickshell/wallpaper_picker"
THUMB="$CACHE_DIR/thumbs"
COLOR_DIR="$CACHE_DIR/colors_markers"
FLAT_DIR="$CACHE_DIR/flat"
GIF_DIR="$HOME/.cache/converted_gifs"

# Ensure target directories exist before processing
mkdir -p "$THUMB" "$COLOR_DIR" "$FLAT_DIR" "$GIF_DIR"

# Ensure single-instance execution via non-blocking file lock
LOCK_FILE="$CACHE_DIR/thumbnail_generator.lock"
exec 200>"$LOCK_FILE"
# Wait up to 30s to acquire lock, ensuring queued change events don't get dropped
if ! flock -w 30 200; then
    exit 0
fi

# 1. Clean broken symlinks and invalid links (e.g. pointing to previews or scripts) in flat/
if [ -d "$FLAT_DIR" ]; then
    while IFS= read -r -d '' link; do
        target=$(readlink -f "$link" 2>/dev/null || true)
        if [ ! -e "$link" ] || [[ "$target" == *"/previews/"* ]] || [[ "$target" == *"/scripts/"* ]]; then
            base=$(basename "$link")
            raw_name="${base#*_}"
            
            rm -f "$THUMB/$base" "$THUMB/$base.jpg" "$THUMB/$raw_name" "$THUMB/$raw_name.jpg" 2>/dev/null || true
            rm -f "$COLOR_DIR/${base}_"* "$COLOR_DIR/${raw_name}_"* 2>/dev/null || true
            rm -f "$GIF_DIR/${base}.mp4" "$GIF_DIR/${raw_name}.mp4" 2>/dev/null || true
            rm -f "$link" 2>/dev/null || true
        fi
    done < <(find "$FLAT_DIR" -type l -print0 2>/dev/null)
fi

# 2. Sweep thumbs directory for orphaned thumbnails
if [ -d "$THUMB" ] && [ -d "$FLAT_DIR" ]; then
    for t in "$THUMB"/*; do
        [ -f "$t" ] || continue
        t_name=$(basename "$t")
        clean_name="${t_name#*_}"
        clean_no_jpg="${clean_name%.jpg}"
        t_no_jpg="${t_name%.jpg}"

        found=0
        for candidate in "$t_name" "$t_no_jpg" "$clean_name" "$clean_no_jpg"; do
            if [ -e "$FLAT_DIR/$candidate" ]; then
                found=1
                break
            fi
        done
        [ "$found" -eq 0 ] && rm -f "$t" 2>/dev/null || true
    done
fi

# 3. Sweep color markers for orphaned markers
if [ -d "$COLOR_DIR" ] && [ -d "$FLAT_DIR" ]; then
    for m in "$COLOR_DIR"/*; do
        [ -f "$m" ] || continue
        m_name=$(basename "$m")
        wall_name="${m_name%_HEX_*}"
        wall_name="${wall_name%_CAT_*}"
        clean_wall="${wall_name#*_}"
        clean_no_jpg="${clean_wall%.jpg}"
        wall_no_jpg="${wall_name%.jpg}"

        found=0
        for candidate in "$wall_name" "$wall_no_jpg" "$clean_wall" "$clean_no_jpg"; do
            if [ -e "$FLAT_DIR/$candidate" ]; then
                found=1
                break
            fi
        done
        [ "$found" -eq 0 ] && rm -f "$m" 2>/dev/null || true
    done
fi

# 4. Sweep converted_gifs for orphaned mp4s (sources live in db/, so match against flat/ link names)
if [ -d "$GIF_DIR" ] && [ -d "$FLAT_DIR" ]; then
    declare -A live_gifs=()
    for l in "$FLAT_DIR"/*_*.[gG][iI][fF]; do
        [ -L "$l" ] || continue
        b="${l##*/}"; b="${b#*_}"
        live_gifs["${b%.*}"]=1
    done
    for g in "$GIF_DIR"/*.mp4; do
        [ -f "$g" ] || continue
        g_name=$(basename "$g" .mp4)
        [ -n "${live_gifs[$g_name]:-}" ] || rm -f "$g" 2>/dev/null || true
    done
fi

# Export variables so they are accessible by the xargs subshells
HEX_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/dominant_hex.sh"
export SRC THUMB COLOR_DIR FLAT_DIR GIF_DIR HEX_SCRIPT

# Define the processing logic as an exported function.
process_wallpaper() {
    local file="$1"
    local raw_name
    raw_name=$(basename "$file")
    local hash
    hash=$(md5sum <<< "$file" | cut -d' ' -f1)
    local name="${hash}_${raw_name}"

    # Extract repository category from relative path if present
    local rel="${file#"$SRC"/}"
    local category=""
    if [[ "$rel" == *"/"* ]]; then
        category="${rel%%/*}"
        category="${category,,}"
    fi

    [ -L "$FLAT_DIR/$name" ] || ln -sf "$file" "$FLAT_DIR/$name"

    local target="$THUMB/$name"
    local ext="${file##*.}"
    ext="${ext,,}" # lowercase extension

    # Video processing block
    if [[ "$ext" =~ ^(mp4|mkv|mov|webm)$ ]]; then
        target="$THUMB/$name.jpg"
        if [ ! -f "$target" ]; then
            # Safe ffmpeg extraction: 1 frame at 1s mark, cropped 400x400 to match image/GIF thumbnails
            ffmpeg -hide_banner -loglevel error -y -ss 00:00:01 -i "$file" -frames:v 1 -vf "scale=400:400:force_original_aspect_ratio=increase,crop=400:400" "$target"
        fi
    elif [[ "$ext" == "gif" ]]; then
        target="$THUMB/$name.jpg"
        if [ ! -f "$target" ]; then
            magick -define jpeg:size=800x800 "${file}[0]" -strip -thumbnail 400x400^ -gravity center -extent 400x400 "$target"
        fi
        local gif_mp4="$GIF_DIR/${raw_name%.*}.mp4"
        if [ ! -s "$gif_mp4" ]; then
            ffmpeg -hide_banner -loglevel error -y -i "$file" -vf "pad=ceil(iw/2)*2:ceil(ih/2)*2" -c:v libx264 -preset ultrafast -pix_fmt yuv420p -an -f mp4 "$gif_mp4.tmp" 2>/dev/null && mv -f "$gif_mp4.tmp" "$gif_mp4" || rm -f "$gif_mp4.tmp"
        fi
    else
        # Image processing block
        if [ ! -f "$target" ]; then
            # Inject memory-bound scaling constraint (-define jpeg:size) before loading the file
            # This drastically reduces RAM usage and I/O bottlenecks for 4K/8K images.
            magick -define jpeg:size=800x800 "${file}[0]" -strip -thumbnail 400x400^ -gravity center -extent 400x400 "$target"
        fi
    fi

    # Dominant color & category marker extraction block
    local marker
    if [ -n "$category" ]; then
        marker=$(find "$COLOR_DIR" -name "${name}_CAT_${category}_HEX_*" -print -quit 2>/dev/null)
    else
        marker=$(find "$COLOR_DIR" -name "${name}_HEX_*" -print -quit 2>/dev/null)
    fi

    if [ -z "$marker" ] && [ -f "$target" ]; then
        rm -f "$COLOR_DIR/${name}_"* 2>/dev/null || true

        local hex src_for_hex="$file"
        [[ "$ext" =~ ^(mp4|mkv|mov|webm|gif)$ ]] && src_for_hex="$target"
        hex=$("$HEX_SCRIPT" "$src_for_hex" || true)
        if [ -z "$hex" ] || [ "${#hex}" -ne 6 ]; then
            hex=$(magick "$target" -resize 1x1\! -format "%[hex:p{0,0}]" info: 2>/dev/null | cut -c 1-6 | tr '[:upper:]' '[:lower:]' || true)
        fi

        if [ -n "$hex" ] && [ "${#hex}" -eq 6 ]; then
            if [ -n "$category" ]; then
                touch "$COLOR_DIR/${name}_CAT_${category}_HEX_${hex}"
            else
                touch "$COLOR_DIR/${name}_HEX_${hex}"
            fi
        fi
    fi
}

export -f process_wallpaper

# Determine safe thread count (leave 1 thread free if possible to prevent UI locking)
CORES=$(nproc)
THREADS=$(( CORES > 2 ? CORES - 1 : 1 ))

# Execute the pipeline. Skip hidden paths, downloads, previews, and scripts.
find "$SRC" -not -path '*/.*' -not -path "$SRC/downloads/*" -not -path "$SRC/previews/*" -not -path "$SRC/scripts/*" -type f \( \
    -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o \
    -iname '*.gif' -o -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.mov' -o \
    -iname '*.webm' \) -print0 | xargs -0 -P "$THREADS" -I {} bash -c 'process_wallpaper "$@"' _ {}

# Automatically refresh QuickShell wallpaper index with fast native indexer
INDEXER_SCRIPT="$HOME/.config/hypr/scripts/quickshell/wallpaper/indexer.sh"
[ ! -f "$INDEXER_SCRIPT" ] && INDEXER_SCRIPT="${NIX_CONFIG_DIR:-$HOME/nix}/dotfiles/hypr/scripts/quickshell/wallpaper/indexer.sh"
if [ -f "$INDEXER_SCRIPT" ]; then
    "$INDEXER_SCRIPT" "$SRC" "$HOME/.cache/quickshell/wallpaper_index.json" >/dev/null 2>&1 &
fi


