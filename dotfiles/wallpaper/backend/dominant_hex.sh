#!/usr/bin/env bash
# Prints the hex that decides an image's colour theme: the strongest colour family when at least
# 15% of the image is coloured, otherwise the most common colour (so mostly-dark or grey images stay Dark/Light).
set -uo pipefail
magick -define jpeg:size=800x800 "$1[0]" -strip -thumbnail 400x400^ -gravity center -extent 400x400 -scale 64x64 -colors 16 -format '%c\n' histogram:info: 2>/dev/null | gawk '
function fam(h) { return (h >= 315 || h < 10) ? 0 : (h < 45) ? 1 : (h < 75) ? 2 : (h < 165) ? 3 : (h < 205) ? 4 : (h < 255) ? 5 : 6 }
match($0, /#[0-9A-Fa-f]{6}/) {
    hex = tolower(substr($0, RSTART + 1, 6)); n = $1 + 0; total += n
    r = strtonum("0x" substr(hex, 1, 2)) / 255; g = strtonum("0x" substr(hex, 3, 2)) / 255; b = strtonum("0x" substr(hex, 5, 2)) / 255
    mx = r > g ? (r > b ? r : b) : (g > b ? g : b); mn = r < g ? (r < b ? r : b) : (g < b ? g : b)
    d = mx - mn; l = (mx + mn) / 2; s = (d < 1e-5) ? 0 : (l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn))
    if (d < 1e-5) h = 0; else if (mx == r) { h = (g - b) / d; if (g < b) h += 6 } else if (mx == g) h = (b - r) / d + 2; else h = (r - g) / d + 4
    h *= 60
    if (n > top) { top = n; tophex = hex }
    # Same lightness/saturation window colortheme.awk treats as a hue theme
    if (s >= 0.2 && l >= 0.12 && l <= 0.8) { f = fam(h); w = n * s; W[f] += w; colored += n; if (w > BW[f]) { BW[f] = w; BH[f] = hex } }
}
END {
    best = -1; for (f in W) if (W[f] > best) { best = W[f]; bf = f }
    if (total == 0) exit 1
    print (bf != "" && colored / total >= 0.15) ? BH[bf] : tophex
}'
