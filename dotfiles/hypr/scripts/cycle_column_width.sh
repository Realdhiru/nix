#!/usr/bin/env bash
# Next column width preset for the focused column (scrolling layout).
# Keeps the column where it was on screen whenever the new width still fits;
# the view only scrolls when the wider column would leave the screen.
set -euo pipefail

hyprctl() { timeout 3 env hyprctl "$@"; }
hl_eval() { hyprctl eval "$1" >/dev/null 2>&1 || true; }

STATE="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}/layout/cycle_anchor.json"
mkdir -p "${STATE%/*}"

win=$(hyprctl activewindow -j 2>/dev/null)
addr=$(jq -r '.address // empty' <<<"$win")
[ -n "$addr" ] || exit 0
[ "$(jq -r '.floating' <<<"$win")" = "false" ] || exit 0
cur_x=$(jq -r '.at[0]' <<<"$win")

# Anchor = x the column had before the first press of this cycle.
# A different window, or a manual scroll since the last press, starts a new cycle.
anchor=$cur_x
if [ -f "$STATE" ]; then
    s_addr=$(jq -r '.addr' "$STATE"); s_last=$(jq -r '.last' "$STATE"); s_anchor=$(jq -r '.anchor' "$STATE")
    if [ "$s_addr" = "$addr" ] && [ "$s_last" = "$cur_x" ]; then anchor=$s_anchor; fi
fi

hl_eval 'hl.dispatch(hl.dsp.layout("colresize +conf"))'

win=$(hyprctl activewindow -j)
new_x=$(jq -r '.at[0]' <<<"$win")
new_w=$(jq -r '.size[0]' <<<"$win")
mon=$(hyprctl monitors -j | jq -c '[.[] | select(.focused)][0]')
fits=$(jq -n --argjson m "$mon" --argjson a "$anchor" --argjson w "$new_w" \
    '(($m.width / $m.scale) | floor) as $W | ($a >= $m.reserved[0] and ($a + $w) <= ($W - $m.reserved[2]))')

if [ "$fits" = "true" ] && [ "$new_x" != "$anchor" ]; then
    delta=$((anchor - new_x))
    [ "$delta" -gt 0 ] && delta="+$delta"
    hl_eval "hl.dispatch(hl.dsp.layout(\"move $delta\"))"
fi
hl_eval 'clamp_view()'
new_x=$(hyprctl activewindow -j | jq -r '.at[0]')

jq -n --arg a "$addr" --argjson l "$new_x" --argjson n "$anchor" '{addr: $a, last: $l, anchor: $n}' > "$STATE.tmp"
mv -f "$STATE.tmp" "$STATE"
