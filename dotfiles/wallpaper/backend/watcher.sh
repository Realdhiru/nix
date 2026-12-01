#!/usr/bin/env bash
#
# wallpaper_watcher.sh -- background watcher that immediately cleans residue
# and synchronizes cache whenever wallpapers are added, deleted, or moved in ~/Pictures/Wallpapers.
#
set -uo pipefail

SRC="${WALLPAPER_DIR:-$HOME/Pictures/Wallpapers}"
PROJECTS_SRC="${WALLPAPER_ORGANIZER_PROJECTS_DIR:-$HOME/Projects/Wallpapers}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CACHE_DIR="$HOME/.cache/quickshell/wallpaper_picker"
THUMB="$CACHE_DIR/thumbs"
COLOR_DIR="$CACHE_DIR/colors_markers"
FLAT_DIR="$CACHE_DIR/flat"
GIF_DIR="$HOME/.cache/converted_gifs"
DESKTOP_STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
STATE_WALL_DIR="$DESKTOP_STATE_DIR/wallpaper"
STATE_MODES_DIR="$DESKTOP_STATE_DIR/modes"
CURRENT_TXT="$STATE_WALL_DIR/current_wallpaper.txt"
THUMB_SCRIPT="$SCRIPT_DIR/thumbnail.sh"

# Prevent multiple watcher instances
LOCKFILE="$HOME/.cache/wallpaper_watcher.lock"
exec 200>"$LOCKFILE"
if ! flock -n 200; then
    exit 0
fi

cleanup_residue() {
    # 1. Clean broken symlinks and invalid links (pointing to previews or scripts) in flat/
    if [ -d "$FLAT_DIR" ]; then
        while IFS= read -r -d '' link; do
            local target
            target=$(readlink -f "$link" 2>/dev/null || true)
            if [ ! -e "$link" ] || [[ "$target" == *"/previews/"* ]] || [[ "$target" == *"/scripts/"* ]]; then
                local base
                base=$(basename "$link")
                local raw_name="${base#*_}"
                
                rm -f "$THUMB/$base" "$THUMB/$base.jpg" "$THUMB/$raw_name" "$THUMB/$raw_name.jpg" 2>/dev/null || true
                rm -f "$COLOR_DIR/${base}_"* "$COLOR_DIR/${raw_name}_"* 2>/dev/null || true
                rm -f "$GIF_DIR/${base}.mp4" "$GIF_DIR/${raw_name}.mp4" 2>/dev/null || true
                rm -f "$link" 2>/dev/null || true
            fi
        done < <(find "$FLAT_DIR" -type l -print0 2>/dev/null)
    fi

    # 2. Clean orphaned thumbs
    if [ -d "$THUMB" ] && [ -d "$FLAT_DIR" ]; then
        for t in "$THUMB"/*; do
            [ -f "$t" ] || continue
            local t_name
            t_name=$(basename "$t")
            local clean_name="${t_name#*_}"
            local clean_no_jpg="${clean_name%.jpg}"
            local t_no_jpg="${t_name%.jpg}"

            local found=0
            for candidate in "$t_name" "$t_no_jpg" "$clean_name" "$clean_no_jpg"; do
                if [ -e "$FLAT_DIR/$candidate" ]; then
                    found=1
                    break
                fi
            done
            [ "$found" -eq 0 ] && rm -f "$t" 2>/dev/null || true
        done
    fi

    # 3. Clean orphaned color markers
    if [ -d "$COLOR_DIR" ] && [ -d "$FLAT_DIR" ]; then
        for m in "$COLOR_DIR"/*; do
            [ -f "$m" ] || continue
            local m_name
            m_name=$(basename "$m")
            local wall_name="${m_name%_HEX_*}"
            wall_name="${wall_name%_CAT_*}"
            local clean_wall="${wall_name#*_}"
            local clean_no_jpg="${clean_wall%.jpg}"
            local wall_no_jpg="${wall_name%.jpg}"

            local found=0
            for candidate in "$wall_name" "$wall_no_jpg" "$clean_wall" "$clean_no_jpg"; do
                if [ -e "$FLAT_DIR/$candidate" ]; then
                    found=1
                    break
                fi
            done
            [ "$found" -eq 0 ] && rm -f "$m" 2>/dev/null || true
        done
    fi

    # 4. Clean orphaned converted gifs
    if [ -d "$GIF_DIR" ] && [ -d "$FLAT_DIR" ]; then
        for g in "$GIF_DIR"/*.mp4; do
            [ -f "$g" ] || continue
            local g_name
            g_name=$(basename "$g" .mp4)
            local clean_gif="${g_name#*_}"
            local gif_name1="$clean_gif"
            local gif_name2="${clean_gif%.gif}.gif"
            local raw_name1="$g_name"
            local raw_name2="${g_name%.gif}.gif"

            local found=0
            for candidate in "$raw_name1" "$raw_name2" "$gif_name1" "$gif_name2"; do
                if [ -e "$FLAT_DIR/$candidate" ] || [ -f "$SRC/$candidate" ]; then
                    found=1
                    break
                fi
            done
            [ "$found" -eq 0 ] && rm -f "$g" 2>/dev/null || true
        done
    fi

    is_wallpaper_killed() {
        local modes_json="$STATE_MODES_DIR/modes.json"
        if [ -f "$modes_json" ]; then
            [ "$(jq -r '.computed.wallpaper_active // true' "$modes_json" 2>/dev/null || true)" = "false" ]
            return $?
        fi
        [ -f "$STATE_MODES_DIR/wallpaper_killed" ]
    }

    # 5. Check if currently active wallpaper was deleted or points to previews
    if ! is_wallpaper_killed && [ -f "$CURRENT_TXT" ]; then
        local cur_path
        cur_path="$(cat "$CURRENT_TXT" 2>/dev/null || echo "")"
        if [ -n "$cur_path" ] && [ ! -f "$cur_path" ] && [[ "$cur_path" != *"/previews/"* ]]; then
            # Debounce check to avoid racing against active wallpaper switchers
            sleep 0.8
            cur_path="$(cat "$CURRENT_TXT" 2>/dev/null || echo "")"
            if [ -n "$cur_path" ] && [ ! -f "$cur_path" ] && ! is_wallpaper_killed; then
                "$SCRIPT_DIR/../wallpaper.sh" boot &
            fi
        fi
    fi

    # 6. Clean last wallpaper cache if deleted
    local last_wall_file="$STATE_WALL_DIR/last_wallpaper.txt"
    if [ -f "$last_wall_file" ]; then
        local p
        p="$(cat "$last_wall_file" 2>/dev/null || echo "")"
        if [ -z "$p" ] || [ ! -f "$p" ] || [[ "$p" == *"/previews/"* ]]; then
            rm -f "$last_wall_file"
        fi
    fi
}

# Run initial cleanup and sync on startup
cleanup_residue
if command -v python3 >/dev/null 2>&1 && [ -f "$SRC/scripts/auto_organize.py" ]; then
    python3 "$SRC/scripts/auto_organize.py" --force >/dev/null 2>&1 || true
fi
if command -v python3 >/dev/null 2>&1 && [ -d "$PROJECTS_SRC" ] && [ -f "$PROJECTS_SRC/scripts/auto_organize.py" ]; then
    python3 "$PROJECTS_SRC/scripts/auto_organize.py" --force >/dev/null 2>&1 || true
fi
if [ -x "$THUMB_SCRIPT" ]; then
    "$THUMB_SCRIPT" &
fi

# Watch ~/Pictures/Wallpapers and ~/Projects/Wallpapers recursively for any media changes (line-buffered for instant response)
WATCH_DIRS=()
[ -d "$SRC" ] && WATCH_DIRS+=("$SRC")
[ -d "$PROJECTS_SRC" ] && WATCH_DIRS+=("$PROJECTS_SRC")

if [ ${#WATCH_DIRS[@]} -eq 0 ]; then
    exit 0
fi

stdbuf -oL inotifywait -m -r -q \
    -e create -e delete -e moved_from -e moved_to -e close_write \
    --exclude "(\.git|previews|scripts|.*\.tmp|.*~)" \
    --format '%w%f' \
    "${WATCH_DIRS[@]}" 2>/dev/null | while read -r changed_file; do
    # Debounce: drain any events arriving in rapid succession within 0.5s
    while read -t 0.5 -r _; do
        :
    done

    # If the change occurred in Projects/Wallpapers, auto-organize that repository
    if [[ "$changed_file" == "$PROJECTS_SRC"* ]]; then
        if command -v python3 >/dev/null 2>&1 && [ -f "$PROJECTS_SRC/scripts/auto_organize.py" ]; then
            python3 "$PROJECTS_SRC/scripts/auto_organize.py" --force >/dev/null 2>&1 || true
        fi
    fi

    # If the change occurred in Pictures/Wallpapers, auto-organize desktop wallpapers & update caches
    if [[ "$changed_file" == "$SRC"* ]]; then
        if command -v python3 >/dev/null 2>&1 && [ -f "$SRC/scripts/auto_organize.py" ]; then
            python3 "$SRC/scripts/auto_organize.py" --force >/dev/null 2>&1 || true
        fi

        cleanup_residue
        if [ -x "$THUMB_SCRIPT" ]; then
            "$THUMB_SCRIPT" &
        fi
    fi
done


