# Normalizes UI color roles so every widget gets readable, consistent colors.
# Input vars: base, accent, mode (dark|light). Output: "key hex" lines.
# - accent: wallpaper hue/saturation, lightness moved until contrast vs base >= 4.5.
# - mauve/primary/lavender = accent; blue/sapphire/teal/pink keep their hues with the accent's saturation.
# - red/peach/yellow/green/maroon keep their meaning (fixed hues), matched to the accent's saturation.
# - term0..15: wallpaper ANSI colors lifted to 4.5:1.
# - overlay0..2: muted text tiers (contrast 4.5 / 5.0 / 5.6); surface0..2: visible card steps (1.10 / 1.22 / 1.36).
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
# Lightness closest to `start` (moving away from the base) that reaches `target` contrast.
function fit(h, s, start, target,   l, c, step) {
    step = (mode == "light") ? -0.01 : 0.01
    for (l = start; l >= 0 && l <= 1; l += step) { c = tohex(h, s, l); if (contrast(c, base) >= target) return c }
    return (mode == "light") ? "#000000" : "#FFFFFF"
}
BEGIN {
    hsl(accent); ah = HH; as = SS; al = LL
    hsl(base); bh = HH; bs = SS; bl = LL
    if (as < 0.05) { s = 0.55 } else { s = as < 0.40 ? 0.40 : (as > 0.62 ? 0.62 : as) }
    acc = fit(ah, (as > 0.65 ? 0.65 : as), al, 4.5)  # >65% saturation reads as neon on large UI areas
    print "accent " acc; print "primary " acc; print "mauve " acc; print "lavender " acc
    print "cursor_bg " acc; print "cursor_border " acc; print "selection_bg " acc; print "active_border_1 " acc
    hsl(acc); l0 = LL
    sl = (mode == "light") ? 0.42 : 0.62
    print "blue " fit(0.61, s, sl, 4.5); print "sapphire " fit(0.555, s, sl, 4.5)
    print "teal " fit(0.486, s * 0.85, sl, 4.5); print "pink " fit(0.917, s, sl, 4.5)
    print "red " fit(0.995, s, sl, 4.5); print "maroon " fit(0.97, s * 0.8, sl, 4.5)
    print "peach " fit(0.07, s, sl, 4.5); print "yellow " fit(0.125, s, sl, 4.5)
    print "green " fit(0.36, s * 0.85, sl, 4.5)
    print "overlay0 " fit(ah, 0.06, bl, 4.5); print "overlay1 " fit(ah, 0.06, bl, 5.0); print "overlay2 " fit(ah, 0.06, bl, 5.6)
    ss = bs > 0.10 ? 0.10 : bs
    print "surface0 " fit(bh, ss, bl, 1.10); print "surface1 " fit(bh, ss, bl, 1.22); print "surface2 " fit(bh, ss, bl, 1.36)
    # Terminal ANSI: the wallpaper palette itself, each color made readable on the background.
    n = split(ansi, A, " ")
    for (i = 1; i <= n; i++) { hsl(A[i]); print "term" (i - 1) " " fit(HH, (SS > 0.7 ? 0.7 : SS), LL, 4.5) }
    print "on_accent " (lum(acc) > 0.18 ? (mode == "light" ? tohex(ah, 0.05, 0.08) : base) : "#FFFFFF")
}
