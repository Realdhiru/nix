# Role palette for every widget and terminal.
# Inputs: base (wallpaper background), accent (wallpaper accent), mode (dark|light).
# Output: "key hex" lines merged over colors.json.
#
# Rules:
# - Surfaces and text share the accent's hue, so the whole UI reads as one color family.
# - Chromatic colors keep fixed hues (red, green, ...) and a saturation band (0.50-0.75).
#   Wallpaper saturation is ignored on purpose: it made the terminal colors gray.
# - Lightness is picked per mode (dark: light colors on dark; light: dark colors on light),
#   then nudged only until the color reaches 4.5:1 against the surface. It is never pushed to white.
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
# Walk lightness from `start` toward the readable end of the surface until `target` contrast is met.
function fit(h, s, start, target,   l, c, step) {
    step = (mode == "light") ? -0.01 : 0.01
    for (l = start; l >= 0 && l <= 1; l += step) { c = tohex(h, s, l); if (contrast(c, surf) >= target) return c }
    return (mode == "light") ? "#000000" : "#FFFFFF"
}
function clamp(x, a, b) { return x < a ? a : (x > b ? b : x) }
BEGIN {
    hsl(accent); ah = HH; as = SS; al = LL
    cs = clamp(as, 0.50, 0.75)
    tint = clamp(as, 0.04, 0.10)
    dark = (mode != "light")

    # Surface and text: one hue family, dark or light by mode.
    if (dark) { bg = tohex(ah, tint, 0.07); fg = tohex(ah, 0.06, 0.90); crust = tohex(ah, tint, 0.04); mantle = tohex(ah, tint, 0.055) }
    else      { bg = tohex(ah, tint, 0.97); fg = tohex(ah, 0.10, 0.14); crust = tohex(ah, tint, 0.92); mantle = tohex(ah, tint, 0.945) }
    surf = bg
    print "base " bg; print "text " fg; print "crust " crust; print "mantle " mantle
    print "subtext0 " (dark ? tohex(ah, 0.05, 0.74) : tohex(ah, 0.08, 0.30))
    print "subtext1 " (dark ? tohex(ah, 0.05, 0.84) : tohex(ah, 0.08, 0.22))

    # Accent: contrast-checked against the new surface.
    acc = fit(ah, (as > 0.65 ? 0.65 : as), al, 4.5)
    print "accent " acc; print "primary " acc; print "mauve " acc; print "lavender " acc
    print "cursor_bg " acc; print "cursor_border " acc; print "selection_bg " acc; print "active_border_1 " acc
    print "on_accent " (lum(acc) > 0.18 ? (dark ? bg : tohex(ah, 0.05, 0.08)) : "#FFFFFF")

    # Muted text and surfaces.
    print "overlay0 " fit(ah, 0.06, dark ? 0.40 : 0.62, 4.5)
    print "overlay1 " fit(ah, 0.06, dark ? 0.48 : 0.56, 5.0)
    print "overlay2 " fit(ah, 0.06, dark ? 0.58 : 0.46, 5.6)
    print "surface0 " fit(ah, tint, dark ? 0.07 : 0.97, 1.10)
    print "surface1 " fit(ah, tint, dark ? 0.07 : 0.97, 1.22)
    print "surface2 " fit(ah, tint, dark ? 0.07 : 0.97, 1.36)

    # Named hues (fixed hue, wallpaper saturation band, mode lightness).
    Ln = dark ? 0.70 : 0.40
    Lb = dark ? 0.82 : 0.28
    print "red "      chroma(0.000, Ln)
    print "peach "    chroma(0.070, Ln)
    print "yellow "   chroma(0.130, Ln)
    print "green "    chroma(0.333, Ln)
    print "teal "     chroma(0.472, Ln)
    print "blue "     chroma(0.611, Ln)
    print "sapphire " chroma(0.555, Ln)
    print "pink "     chroma(0.930, Ln)
    print "maroon "   chroma(0.980, Ln)

    # Terminal ANSI 0-15. Normal 0-7 and bright 8-15 differ by lightness only.
    print "term0 "  tohex(ah, tint, dark ? 0.16 : 0.20)
    print "term1 "  chroma(0.000, Ln)
    print "term2 "  chroma(0.333, Ln)
    print "term3 "  chroma(0.130, Ln)
    print "term4 "  chroma(0.611, Ln)
    print "term5 "  chroma(0.833, Ln)
    print "term6 "  chroma(0.472, Ln)
    print "term7 "  tohex(ah, tint, dark ? 0.80 : 0.36)
    print "term8 "  tohex(ah, tint, dark ? 0.45 : 0.55)
    print "term9 "  chroma(0.000, Lb)
    print "term10 " chroma(0.333, Lb)
    print "term11 " chroma(0.130, Lb)
    print "term12 " chroma(0.611, Lb)
    print "term13 " chroma(0.833, Lb)
    print "term14 " chroma(0.472, Lb)
    print "term15 " tohex(ah, tint, dark ? 0.94 : 0.12)
}

function chroma(h, L,   c) {
    c = tohex(h, cs, L)
    return fit_chroma(c, h, L)
}

# Keep a chromatic color readable on the surface without pushing it toward white.
function fit_chroma(c, h, L,   i, step, cur) {
    step = dark ? 0.01 : -0.01
    cur = L
    for (i = 0; i < 20 && contrast(tohex(h, cs, cur), surf) < 4.5; i++) cur += step
    return tohex(h, cs, cur)
}
