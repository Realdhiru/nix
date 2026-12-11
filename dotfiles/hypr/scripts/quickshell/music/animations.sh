#!/usr/bin/env bash
# Lists the clips and pictures for the music widget record, one per line: <kind>|<file to play>|<background>.
# kind is "video" or "image". Every video line points at a file that is ready to loop forever:
#   - a clip whose last frame already flows into its first is played as it is (GIFs are first
#     converted once to a cached MP4);
#   - a clip whose end does not match its start gets a cached copy with the end cross-faded into
#     the start, so the loop has no jump either.
# A clip is printed when it is ready, so the first ones appear straight away; results are cached.
# Usage: animations.sh [dir]     (default: $ANIMATIONS_DIR, else ~/Pictures/animations)
set -u
dir="${1:-${ANIMATIONS_DIR:-$HOME/Pictures/animations}}"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/desktop/animations"
mkdir -p "$dir" "$cache" 2>/dev/null
[ -d "$dir" ] || exit 0

# Cache key: path, size and mtime, so an edited file is processed again and a moved one is not.
key() { printf '%s' "$1|$(stat -Lc '%s|%Y' "$1")" | sha1sum | cut -c1-16; }

# Tiny greyscale copies of every frame are compared: the step from the last frame back to the
# first against the steps between neighbouring frames. Within the usual range (with room to spare,
# so a doubtful clip is left alone) it is seamless. The frame border says what the background is:
# "dark", "light" or "full" (a picture that fills the frame). Prints "<bg> seamless" or "<bg> blend <frames> <fps>".
analyse() {
    local fps
    fps=$(ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of csv=p=0 "$1" 2>/dev/null | head -1)
    ffmpeg -v error -nostdin -i "$1" -an -vf "scale=32:32:flags=area,format=gray" -f rawvideo - 2>/dev/null \
        | od -An -v -tu1 -w1024 \
        | awk -v fps="${fps:-25/1}" '
            { n++; for (i = 1; i <= NF; i++) { cur[i] = $i; rr = int((i - 1) / 32); cc = (i - 1) % 32; if (rr == 0 || rr == 31 || cc == 0 || cc == 31) { bs += $i; bn++ } }
              if (n == 1) for (i = 1; i <= NF; i++) first[i] = $i
              if (n > 1) { s = 0; for (i = 1; i <= NF; i++) { d = cur[i] - prev[i]; s += d < 0 ? -d : d }; step[n - 1] = s / NF }
              for (i = 1; i <= NF; i++) prev[i] = cur[i] }
            END {
                split(fps, f, "/"); rate = (f[2] > 0) ? f[1] / f[2] : 25
                bm = bn > 0 ? bs / bn : 128; bg = bm < 38 ? "dark" : (bm > 217 ? "light" : "full")
                if (n < 8 || n > 3000) { print bg, "seamless"; exit }
                s = 0; for (i = 1; i <= NF; i++) { d = prev[i] - first[i]; s += d < 0 ? -d : d }; jump = s / NF
                m = n - 1; for (i = 1; i <= m; i++) a[i] = step[i]; asort(a)
                p80 = a[int(m * 0.8) > 0 ? int(m * 0.8) : 1]
                if (jump <= p80 * 2.0 + 1.0) print bg, "seamless"; else printf "%s blend %d %.4f\n", bg, n, rate
            }'
}

# Copy of $1 with its last frames cross-faded into its first ones: length n-ov frames, and the
# last frame leads straight into the first. $2 = frames, $3 = frames per second.
bake() {
    local in="$1" out="$2" n="$3" fps="$4" ov tmp="$2.tmp.$$"
    ov=$(awk -v n="$n" -v f="$fps" 'BEGIN { o = int(f * 1.2 + 0.5); m = int(n / 4); if (o > m) o = m; if (o < 2) o = 2; print o }')
    (( n >= ov * 3 )) || return 1
    ffmpeg -v error -nostdin -y -i "$in" -an -filter_complex \
        "[0:v]fps=$fps,split=3[a][b][c];[a]trim=start_frame=0:end_frame=$ov,setpts=PTS-STARTPTS[h];[b]trim=start_frame=$ov:end_frame=$((n - ov)),setpts=PTS-STARTPTS[m];[c]trim=start_frame=$((n - ov)):end_frame=$n,setpts=PTS-STARTPTS[t];[t][h]xfade=transition=fade:duration=$(awk -v o="$ov" -v f="$fps" 'BEGIN { printf "%.5f", o / f }'):offset=0[x];[x][m]concat=n=2:v=1:a=0,format=yuv420p" \
        -c:v libx264 -crf 17 -preset veryfast -movflags +faststart -f mp4 "$tmp" 2>/dev/null \
        && mv -f "$tmp" "$out" || { rm -f "$tmp"; return 1; }
}

# Copy of $1 at a steady 60 fps, slowed to about 0.75x: each source frame is held a whole number of frames, so
# the frame pacing is even on 60 Hz and 120 Hz screens and the player needs no playback-rate change.
pace() {
    local in="$1" out="$2" fps hold tmp="$2.tmp.$$"
    fps=$(ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of csv=p=0 "$in" 2>/dev/null | head -1)
    hold=$(awk -v f="${fps:-25/1}" 'BEGIN { split(f, a, "/"); r = (a[2] > 0) ? a[1] / a[2] : 25; h = int(60 / (r * 0.75) + 0.5); print (h < 1 ? 1 : h) }')
    ffmpeg -v error -nostdin -y -i "$in" -an -vf "setpts=N*$hold/(60*TB),fps=60,format=yuv420p" \
        -c:v libx264 -crf 17 -preset veryfast -movflags +faststart -f mp4 "$tmp" 2>/dev/null \
        && mv -f "$tmp" "$out" || { rm -f "$tmp"; return 1; }
}

# Print the file to play for the video $1 (whose cache key is $2), preparing it if needed.
emit_video() {
    local src="$1" k="$2" mode bg m n fps
    if [ -s "$cache/$k.mode4" ]; then mode=$(<"$cache/$k.mode4"); else mode=$(analyse "$src"); printf '%s\n' "$mode" > "$cache/$k.mode4"; fi
    read -r bg m n fps <<< "$mode"
    local play="$src"
    if [ "$m" = blend ]; then
        [ -s "$cache/$k.loop.mp4" ] || bake "$src" "$cache/$k.loop.mp4" "$n" "$fps" || { printf 'video|%s|%s\n' "$src" "$bg"; return; }
        play="$cache/$k.loop.mp4"
    fi
    [ -s "$cache/$k.play.mp4" ] || pace "$play" "$cache/$k.play.mp4" || { printf 'video|%s|%s\n' "$play" "$bg"; return; }
    printf 'video|%s|%s\n' "$cache/$k.play.mp4" "$bg"
}

while IFS= read -r -d '' f; do
    k=$(key "$f")
    case "${f,,}" in
        *.png|*.jpg|*.jpeg|*.bmp) printf 'image|%s|full\n' "$f" ;;
        *.webp)
            # An animated WebP is a clip, a still one a picture.
            if ffprobe -v error -select_streams v:0 -count_packets -show_entries stream=nb_read_packets -of csv=p=0 "$f" 2>/dev/null | grep -qE '^([2-9]|[0-9]{2,})$'; then
                mp4="$cache/$k.mp4"
                [ -s "$mp4" ] || ffmpeg -v error -nostdin -y -i "$f" -an -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p" -c:v libx264 -crf 17 -preset veryfast -movflags +faststart -f mp4 "$mp4.tmp.$$" 2>/dev/null && mv -f "$mp4.tmp.$$" "$mp4"
                [ -s "$mp4" ] && emit_video "$mp4" "$k"
            else
                printf 'image|%s|full\n' "$f"
            fi ;;
        *.gif)
            mp4="$cache/$k.mp4"
            if [ ! -s "$mp4" ]; then
                tmp="$mp4.tmp.$$"
                # Flatten any transparency onto black, make the size even, and encode as H.264.
                ffmpeg -v error -nostdin -y -i "$f" -an \
                    -filter_complex "[0:v]split[a][b];[a]drawbox=c=black:replace=1:t=fill[bg];[bg][b]overlay=format=auto,scale=trunc(iw/2)*2:trunc(ih/2)*2:flags=lanczos,format=yuv420p" \
                    -c:v libx264 -crf 17 -preset veryfast -movflags +faststart -f mp4 "$tmp" 2>/dev/null \
                    && mv -f "$tmp" "$mp4" || { rm -f "$tmp"; continue; }
            fi
            emit_video "$mp4" "$k" ;;
        *.mp4|*.webm|*.mkv|*.mov|*.m4v) emit_video "$f" "$k" ;;
    esac
done < <(find -L "$dir" -maxdepth 1 -type f -print0 | sort -z)
