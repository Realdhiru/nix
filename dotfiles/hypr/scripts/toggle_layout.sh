#!/usr/bin/env bash
# Toggle dwindle <-> scrolling on the active workspace.
# Each tiled window's last size is kept by address until the window closes,
# and re-applied after every switch.
set -euo pipefail

hyprctl() { timeout 3 env hyprctl "$@"; }
hl_eval() { hyprctl eval "$1" >/dev/null 2>&1 || true; }

STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}/layout"
mkdir -p "$STATE_DIR"
SIZES="$STATE_DIR/sizes.json"
exec 9>"$STATE_DIR/layout.lock"
flock -w 5 9 || { echo "toggle_layout.sh: layout operation lock timed out" >&2; exit 1; }

cur=$(hyprctl getoption general:layout -j | jq -r '.str // "dwindle"')
if [ "$cur" = "scrolling" ]; then next="dwindle"; else next="scrolling"; fi

ws_id=$(hyprctl activeworkspace -j | jq -r '.id')
clients=$(hyprctl clients -j)
tiled=$(jq -n --argjson c "$clients" --argjson ws "$ws_id" \
    '[$c[] | select(.mapped and (.floating | not) and .workspace.id == $ws and .size[0] > 50)]
     | sort_by(.at[0], .at[1])')

# 1. Save: drop closed windows, record current size of every tiled window here
live=$(jq -n --argjson c "$clients" '[$c[].address]')
# Sizes are kept per layout: {"<layout>": {"<address>": {w, h}}}
old=$(cat "$SIZES" 2>/dev/null || echo '{}')
jq -n --argjson old "$old" --argjson live "$live" --argjson t "$tiled" --arg cur "$cur" '
    ($old | with_entries(.value |= with_entries(select(.key as $k | $live | any(. == $k))))) as $o
    | $o | .[$cur] = (reduce $t[] as $w (($o[$cur] // {}); .[$w.address] = {w: $w.size[0], h: $w.size[1]}))' > "$SIZES.tmp"
mv -f "$SIZES.tmp" "$SIZES"

# 2. Switch
hl_eval "hl.config({ general = { layout = \"$next\" } })"
echo "$next" > "$STATE_DIR/current_layout.txt.tmp" && mv -f "$STATE_DIR/current_layout.txt.tmp" "$STATE_DIR/current_layout.txt"

# 3. Restore column widths when entering scrolling. colresize takes a fraction
#    of the usable width (monitor width minus 94px margins). Dwindle is not
#    restored: its splits cannot hold full-height columns.
active=$(hyprctl activewindow -j | jq -r '.address // empty')
if [ "$next" = "scrolling" ]; then
    usable=$(hyprctl monitors -j | jq -r '[.[] | select(.focused)][0] // .[0] | ((.width / .scale) | floor) - 94')
    while read -r addr; do
        [ -n "$addr" ] || continue
        w=$(jq -r --arg l "$next" --arg a "$addr" '.[$l][$a].w // empty' "$SIZES")
        [ -n "$w" ] || continue
        frac=$(awk -v w="$w" -v u="$usable" 'BEGIN { f = w / u; if (f < 0.2) f = 0.2; if (f > 1.0) f = 1.0; printf "%0.3f", f }')
        hl_eval "hl.dispatch(hl.dsp.focus({ window = \"address:$addr\" })); hl.dispatch(hl.dsp.layout(\"colresize $frac\"))"
    done < <(echo "$tiled" | jq -r '.[].address')
fi

if [ -n "$active" ]; then
    hl_eval "hl.dispatch(hl.dsp.focus({ window = \"address:$active\" }))"
fi

if [ "$next" = "scrolling" ]; then
    notify-send -a "Hyprland" "Layout: Scrolling"
else
    notify-send -a "Hyprland" "Layout: Dwindle"
fi
