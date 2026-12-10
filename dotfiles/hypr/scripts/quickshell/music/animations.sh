#!/usr/bin/env bash
# Lists the clips and pictures for the music widget record, one per line: <kind>|<playable file>.
# kind is "video" or "image". GIFs are converted once to a cached MP4 (the player loops video
# seamlessly); other videos and pictures are used as they are. Conversions run in the background
# of the listing: a clip is printed when it is ready, so the first ones appear straight away.
# Usage: animations.sh [dir]     (default: $ANIMATIONS_DIR, else ~/Pictures/animations)
set -u
dir="${1:-${ANIMATIONS_DIR:-$HOME/Pictures/animations}}"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/desktop/animations"
mkdir -p "$dir" "$cache" 2>/dev/null
[ -d "$dir" ] || exit 0

# Cache key: path, size and mtime, so an edited file is converted again and a moved one is not.
key() { printf '%s' "$1|$(stat -Lc '%s|%Y' "$1")" | sha1sum | cut -c1-16; }

while IFS= read -r -d '' f; do
    case "${f,,}" in
        *.png|*.jpg|*.jpeg|*.webp|*.bmp)
            # An animated WebP is a clip; a still one is a picture.
            if [[ "${f,,}" == *.webp ]] && ffprobe -v error -select_streams v:0 -count_packets -show_entries stream=nb_read_packets -of csv=p=0 "$f" 2>/dev/null | grep -qE '^[2-9]|^[0-9]{2,}'; then
                kind=video
            else
                printf 'image|%s\n' "$f"; continue
            fi ;;
        *.gif) kind=video ;;
        *.mp4|*.webm|*.mkv|*.mov|*.m4v) printf 'video|%s\n' "$f"; continue ;;
        *) continue ;;
    esac
    out="$cache/$(key "$f").mp4"
    if [ ! -s "$out" ]; then
        tmp="$out.tmp.$$"
        # Flatten any transparency onto black, make the size even, and encode as H.264.
        ffmpeg -v error -nostdin -y -i "$f" -an \
            -filter_complex "[0:v]split[a][b];[a]drawbox=c=black:replace=1:t=fill[bg];[bg][b]overlay=format=auto,scale=trunc(iw/2)*2:trunc(ih/2)*2:flags=lanczos,format=yuv420p" \
            -c:v libx264 -crf 17 -preset veryfast -movflags +faststart -f mp4 "$tmp" 2>/dev/null \
            && mv -f "$tmp" "$out" || { rm -f "$tmp"; continue; }
    fi
    printf 'video|%s\n' "$out"
done < <(find -L "$dir" -maxdepth 1 -type f -print0 | sort -z)
