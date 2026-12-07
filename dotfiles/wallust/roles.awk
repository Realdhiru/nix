# Role palette for every widget and terminal. Only colors that exist in the wallpaper are used.
# Inputs: accent (wallpaper accent), mode (dark|light), ansi (16 wallpaper colors, extracted),
#         mono (1 when the wallpaper has no measurable saturation, else 0).
# Output: "key hex" lines merged over colors.json.
#
# - mono=1: every role is a neutral gray. No hue is invented.
# - mono=0: chromatic roles take the extracted wallpaper color for their ANSI slot.
#           Black and white are always neutral, so a light wallpaper cannot turn magenta.
# - Surfaces and text follow the mode: dark surfaces with light text, or light surfaces with dark ink.
function hexv(h, i) { return strtonum("0x" substr(h, 2 + 2 * i, 2)) / 255.0 }
function lin(c) { return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
function lum(h) { return 0.2126 * lin(hexv(h, 0)) + 0.7152 * lin(hexv(h, 1)) + 0.0722 * lin(hexv(h, 2)) }
function contrast(a, b,   x, y) { x = lum(a); y = lum(b); return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05) }
function hsl(h,   r, g, b, mx, mn, d, H, S, L) {
    r = hexv(h, 0); g = hexv(h, 1); b = hexv(h, 2)
    mx = r > g ? (r > b ? r : b) : (g > b ? g : b); mn = r < g ? (r < b ? r : b) : (g < b ? g : b)
    L = (mx + mn) / 2
    if (mx == mn) { H = 0; S = 0 } else {
        d = mx - mn; S = L > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        if (mx == r) H = (g - b) / d + (g < b ? 6 : 0); else if (mx == g) H = (b - r) / d + 2; else H = (r - g) / d + 4
        H /= 6
    }
    HH = H; SS = S; LL = L
}
function hue2(p, q, t) { if (t < 0) t += 1; if (t > 1) t -= 1
    if (t < 1/6) return p + (q - p) * 6 * t; if (t < 1/2) return q; if (t < 2/3) return p + (q - p) * (2/3 - t) * 6; return p }
function tohex(h, s, l,   q, p) {
    if (l < 0) l = 0; if (l > 1) l = 1
    q = l < 0.5 ? l * (1 + s) : l + s - l * s; p = 2 * l - q
    return sprintf("#%02X%02X%02X", int(hue2(p, q, h + 1/3) * 255 + 0.5), int(hue2(p, q, h) * 255 + 0.5), int(hue2(p, q, h - 1/3) * 255 + 0.5))
}
# Lightness from `start` toward the readable end for this mode, until `target` contrast against the surface.
function fit(h, s, start, target,   l, c, step) {
    step = (mode == "light") ? -0.01 : 0.01
    for (l = start; l >= 0 && l <= 1; l += step) { c = tohex(h, s, l); if (contrast(c, surf) >= target) return c }
    return (mode == "light") ? "#000000" : "#FFFFFF"
}
BEGIN {
    dark = (mode != "light")
    hsl(accent); ah = HH; as = SS; al = LL
    if (mono == 1) { ah = 0; as = 0; tint = 0 }
    else { tint = as < 0.04 ? 0.04 : (as > 0.10 ? 0.10 : as) }

    # Surface and text.
    if (dark) { surf = tohex(ah, tint, 0.07); fg = tohex(ah, tint * 0.6, 0.90) }
    else      { surf = tohex(ah, tint, 0.97); fg = tohex(ah, tint * 1.2, 0.14) }
    print "base " surf; print "text " fg
    print "crust " (dark ? tohex(ah, tint, 0.04) : tohex(ah, tint, 0.92))
    print "mantle " (dark ? tohex(ah, tint, 0.055) : tohex(ah, tint, 0.945))
    print "subtext0 " (dark ? tohex(ah, tint, 0.74) : tohex(ah, tint, 0.30))
    print "subtext1 " (dark ? tohex(ah, tint, 0.84) : tohex(ah, tint, 0.22))

    # Accent: the wallpaper's own accent, or neutral ink when the wallpaper has no color.
    acc = (mono == 1) ? fit(0, 0, dark ? 0.85 : 0.25, 4.5) : fit(ah, (as > 0.65 ? 0.65 : as), al, 4.5)
    print "accent " acc; print "primary " acc; print "mauve " acc; print "lavender " acc
    print "cursor_bg " acc; print "cursor_border " acc; print "selection_bg " acc; print "active_border_1 " acc
    print "on_accent " (lum(acc) > 0.18 ? (dark ? surf : tohex(ah, 0, 0.08)) : "#FFFFFF")

    # Terminal ANSI 0-15, from the wallpaper. Chromatic slots keep their extracted hue.
    # Extraction order is arbitrary, so each slot takes the extracted color nearest its own hue; magenta is the accent.
    n = split(ansi, A, " ")
    split("0 0.3333 0.1667 0.6667 0.8333 0.5", CH, " ")
    for (hf = 0; hf < 2; hf++) for (k = 1; k <= 6; k++) {
        if (k == 5) { SRC[hf * 8 + k] = accent; continue }
        best = 9
        for (j = 1; j <= 6; j++) {
            idx = hf * 8 + j + 1; if (idx > n) continue
            hsl(A[idx]); d = HH - CH[k]; if (d < 0) d = -d; if (d > 0.5) d = 1 - d
            if (SS < 0.12) d += 1
            if (d < best) { best = d; SRC[hf * 8 + k] = A[idx] }
        }
    }
    for (i = 1; i <= n && i <= 16; i++) {
        k = (i - 1) % 8
        hsl(SRC[i - 1] != "" ? SRC[i - 1] : A[i])
        if (mono == 1 || k == 0 || k == 7) {
            if (i <= 8) v = (k == 0) ? (dark ? 0.16 : 0.20) : (dark ? 0.80 : 0.36)
            else        v = (k == 0) ? (dark ? 0.45 : 0.55) : (dark ? 0.94 : 0.12)
            T[i - 1] = tohex(mono == 1 ? 0 : ah, mono == 1 ? 0 : tint, v)
        } else {
            T[i - 1] = fit(HH, (SS > 0.9 ? 0.9 : SS), LL, 4.5)
        }
        print "term" (i - 1) " " T[i - 1]
    }

    # Named roles are the wallpaper colors that fill the matching slot. Nothing is generated.
    print "red "      T[1];  print "maroon "   T[9]
    print "green "    T[2];  print "teal "     T[6]
    print "yellow "   T[11]; print "peach "    T[3]
    print "blue "     T[4];  print "sapphire " T[12]
    print "pink "     T[13]

    # Muted text tiers and surface steps, measured against the surface.
    mt = dark ? 0.40 : 0.62
    print "overlay0 " fit(ah, tint, mt, 4.5); print "overlay1 " fit(ah, tint, mt, 5.0); print "overlay2 " fit(ah, tint, mt, 5.6)
    print "surface0 " fit(ah, tint, dark ? 0.07 : 0.97, 1.10)
    print "surface1 " fit(ah, tint, dark ? 0.07 : 0.97, 1.22)
    print "surface2 " fit(ah, tint, dark ? 0.07 : 0.97, 1.36)
}
