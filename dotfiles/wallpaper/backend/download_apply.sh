#!/usr/bin/env bash
# Downloads (or reuses) a wallpaper search result into $WALLPAPER_DIR/downloads/
# with a real MIME-derived extension and applies it via wallpaper.sh set.
# Usage: download_apply.sh <safe_name> <stem> <downloads_dir> <map_file> <search_thumb> <outputs>
set -uo pipefail

SAFE_NAME="${1:-}"
STEM="${2:-}"
DOWNLOADS_DIR="${3:-}"
MAP_FILE="${4:-}"
SEARCH_THUMB="${5:-}"
OUTS="${6:-}"

if [ -z "$SAFE_NAME" ] || [ -z "$STEM" ] || [ -z "$DOWNLOADS_DIR" ]; then
    echo "Usage: $0 <safe_name> <stem> <downloads_dir> <map_file> <search_thumb> [outputs]" >&2
    exit 1
fi

UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"
LOG_FILE="${QS_LOG_DIR:-$HOME/.cache}/wallpaper_download.log"
WALLPAPER_SH="${HOME}/.config/wallpaper/wallpaper.sh"
[ -x "$WALLPAPER_SH" ] || WALLPAPER_SH="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/wallpaper.sh"

mkdir -p "$DOWNLOADS_DIR" "$(dirname "$LOG_FILE")"

{
    echo "=== $(date -Iseconds) apply '$SAFE_NAME' (stem='$STEM', outs='$OUTS') ==="
} >> "$LOG_FILE"

apply_file() {
    local target="$1"
    local -a out_args=()
    if [ -n "$OUTS" ] && [ "$OUTS" != "all" ]; then
        out_args=(--outputs "$OUTS")
    fi
    "$WALLPAPER_SH" set "${out_args[@]}" "$target" </dev/null >> "$LOG_FILE" 2>&1
}

# Reuse existing file with the same stem if already downloaded
DEST_EXISTING=""
for f in "$DOWNLOADS_DIR/$STEM".*; do
    if [ -f "$f" ] && [ -s "$f" ] && [[ "$f" != *.tmp ]]; then
        DEST_EXISTING="$f"
        break
    fi
done
if [ -n "$DEST_EXISTING" ]; then
    echo "Reusing existing file: $DEST_EXISTING" >> "$LOG_FILE"
    echo "SAVED:$(basename "$DEST_EXISTING")"
    apply_file "$DEST_EXISTING"
    exit $?
fi

MAP_LINE=$(awk -F'|' -v fname="$SAFE_NAME" '$1 == fname {print; exit}' "$MAP_FILE" 2>/dev/null || true)
IFS='|' read -r _ URL KIND PAGE_URL <<< "$MAP_LINE"
if [ -z "${URL:-}" ] && [ -z "${PAGE_URL:-}" ] && [ ! -s "$SEARCH_THUMB" ]; then
    echo "ERROR: Entry not found for $SAFE_NAME in $MAP_FILE" | tee -a "$LOG_FILE" >&2
    exit 1
fi

TMP_FILE="$DOWNLOADS_DIR/$STEM.tmp"
rm -f "$TMP_FILE"

# DeviantArt GIFs are already downloaded verbatim as validated animated GIFs
if [ "${KIND:-}" = "gif" ] && [ -s "$SEARCH_THUMB" ]; then
    TMIME=$(file -b --mime-type "$SEARCH_THUMB" 2>/dev/null || echo "")
    if [ "$TMIME" = "image/gif" ]; then
        cp -f "$SEARCH_THUMB" "$TMP_FILE"
        echo "Copied validated GIF thumb ($SEARCH_THUMB)" >> "$LOG_FILE"
    fi
fi

# DesktopHut detail pages carry the full 1080p/4K MP4 link
if [ ! -s "$TMP_FILE" ] && [ "${KIND:-}" = "video" ] && [[ "${PAGE_URL:-}" == *desktophut.com/* ]]; then
    FULL_MP4=$(curl -sL -m 15 -A "$UA" "$PAGE_URL" 2>/dev/null | grep -oE 'https://(media|www)\.desktophut\.com/files/[^"'\'' <>]+\.mp4' | head -1 || true)
    if [ -n "$FULL_MP4" ]; then
        echo "Resolved full MP4: $FULL_MP4" >> "$LOG_FILE"
        URL="$FULL_MP4"
    fi
fi

if [ ! -s "$TMP_FILE" ] && [ -n "${URL:-}" ]; then
    echo "Downloading: $URL" >> "$LOG_FILE"
    if ! curl -fsSL --max-time 60 --connect-timeout 10 -A "$UA" "$URL" -o "$TMP_FILE" 2>> "$LOG_FILE"; then
        rm -f "$TMP_FILE"
    fi
fi

if [ ! -s "$TMP_FILE" ] && [ -s "$SEARCH_THUMB" ]; then
    echo "Falling back to preview thumb: $SEARCH_THUMB" >> "$LOG_FILE"
    cp -f "$SEARCH_THUMB" "$TMP_FILE"
fi

if [ ! -s "$TMP_FILE" ]; then
    rm -f "$TMP_FILE"
    echo "ERROR: Download failed for $SAFE_NAME" | tee -a "$LOG_FILE" >&2
    exit 1
fi

MIME=$(file -b --mime-type "$TMP_FILE" 2>/dev/null || echo "")
case "$MIME" in
    video/mp4) EXT="mp4" ;;
    video/webm) EXT="webm" ;;
    video/x-matroska) EXT="mkv" ;;
    video/quicktime) EXT="mov" ;;
    image/gif) EXT="gif" ;;
    image/png) EXT="png" ;;
    image/webp) EXT="webp" ;;
    image/jpeg) EXT="jpg" ;;
    *)
        rm -f "$TMP_FILE"
        echo "ERROR: Unsupported mime $MIME for $SAFE_NAME" | tee -a "$LOG_FILE" >&2
        exit 1
        ;;
esac

DEST_FILE="$DOWNLOADS_DIR/$STEM.$EXT"
mv -f "$TMP_FILE" "$DEST_FILE"
echo "Saved: $DEST_FILE ($MIME)" >> "$LOG_FILE"
echo "SAVED:$(basename "$DEST_FILE")"

if ! apply_file "$DEST_FILE"; then
    echo "ERROR: wallpaper.sh set failed for $DEST_FILE" | tee -a "$LOG_FILE" >&2
    exit 1
fi
echo "Applied OK: $DEST_FILE" >> "$LOG_FILE"
