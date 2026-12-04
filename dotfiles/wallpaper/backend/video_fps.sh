#!/usr/bin/env bash
# Caps video wallpapers at 10 fps on battery and removes the cap on AC.
# The select filter only drops frames (a slower source is untouched); every dropped
# frame is a full-screen compositor redraw saved. Playback never pauses.
# Usage: video_fps.sh apply | wait <output>
set -u

RUN="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

on_ac() {
    local d
    for d in /sys/class/power_supply/*; do
        [ "$(cat "$d/type" 2>/dev/null)" = Battery ] && continue
        [ "$(cat "$d/online" 2>/dev/null)" = 1 ] && return 0
    done
    return 1
}

set_vf() {
    local vf=""
    on_ac || vf='lavfi=[select=isnan(prev_selected_t)+gte(t-prev_selected_t\\,0.1)]'
    printf '{ "command": ["set_property", "vf", "%s"] }\n' "$vf" | socat - "UNIX-CONNECT:$1" >/dev/null 2>&1
}

case "${1:-apply}" in
    apply)
        for sock in "$RUN"/mpvpaper-*.sock; do
            [ -S "$sock" ] && set_vf "$sock"
        done ;;
    wait)
        # Called from mpvpaper@.service ExecStartPost: wait for mpv's IPC socket to appear.
        sock="$RUN/mpvpaper-${2:?output}.sock"
        [ -S "$sock" ] || timeout 5 inotifywait -qq -e create --include "mpvpaper-${2}\.sock" "$RUN" 2>/dev/null
        [ -S "$sock" ] && set_vf "$sock" ;;
esac
exit 0
