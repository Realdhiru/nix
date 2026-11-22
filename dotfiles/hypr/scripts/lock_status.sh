#!/usr/bin/env bash
# High-efficiency status helper for Hyprlock widgets
set -euo pipefail

case "${1:-}" in
    battery)
        cap=$(cat /sys/class/power_supply/BAT0/capacity 2>/dev/null || true)
        if [ -n "$cap" ]; then
            stat=$(cat /sys/class/power_supply/BAT0/status 2>/dev/null || true)
            if [ "$stat" = "Charging" ]; then
                echo "󱐋 ${cap}%"
            elif [ "$cap" -le 20 ]; then
                echo "󰁺 ${cap}%"
            elif [ "$cap" -le 50 ]; then
                echo "󰁽 ${cap}%"
            elif [ "$cap" -le 80 ]; then
                echo "󰂀 ${cap}%"
            else
                echo "󰁹 ${cap}%"
            fi
        fi
        ;;
    media)
        if command -v playerctl >/dev/null 2>&1; then
            stat=$(playerctl status 2>/dev/null || true)
            if [ "$stat" = "Playing" ] || [ "$stat" = "Paused" ]; then
                title=$(playerctl metadata --format '{{title}}' 2>/dev/null | cut -c 1-32 || true)
                artist=$(playerctl metadata --format '{{artist}}' 2>/dev/null | cut -c 1-20 || true)
                if [ -n "$title" ]; then
                    if [ -n "$artist" ]; then
                        echo "󰎆 ${title} • ${artist}"
                    else
                        echo "󰎆 ${title}"
                    fi
                fi
            fi
        fi
        ;;
    *)
        exit 0
        ;;
esac
