#!/usr/bin/env bash
# Prints the hex that decides an image's colour theme using the shared Oklab rules in colortheme.awk:
# strongest colour family when at least 8% of pixels have perceptible chroma, else most common colour.
set -uo pipefail
BACKEND_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AWK_LIB="$(cat "$BACKEND_DIR/colortheme.awk")"
magick -define jpeg:size=800x800 "$1[0]" -strip -thumbnail 400x400^ -gravity center -extent 400x400 -scale 64x64 -colors 16 -format '%c\n' histogram:info: 2>/dev/null | gawk "$AWK_LIB"'
match($0, /#[0-9A-Fa-f]{6}/) {
    hex = tolower(substr($0, RSTART + 1, 6)); n = $1 + 0; total += n
    hex2score(hex, sc); hex2oklab(hex, ok)
    if (n > top) { top = n; tophex = hex }
    if (sc["band"] == 1) {
        f = sc["cat"]; w = n * ok["C"]; W[f] += w; colored += n
        if (w > BW[f]) { BW[f] = w; BH[f] = hex }
    }
}
END {
    best = -1; for (f in W) if (W[f] > best) { best = W[f]; bf = f }
    if (total == 0) exit 1
    print (bf != "" && colored / total >= 0.08) ? BH[bf] : tophex
}'
