# Shared by indexer.sh and ingest.sh: hex (from dominant_hex.sh) -> band/key/cat/rank/shade.
function hex2score(hex, res,   r, g, b, max_c, min_c, d, l, s, h) {
    if (length(hex) < 6) { res["band"] = 0; res["key"] = 0; res["cat"] = "Dark"; res["rank"] = 99; res["shade"] = 500; return; }
    r = strtonum("0x" substr(hex, 1, 2)) / 255.0;
    g = strtonum("0x" substr(hex, 3, 2)) / 255.0;
    b = strtonum("0x" substr(hex, 5, 2)) / 255.0;
    max_c = (r > g ? (r > b ? r : b) : (g > b ? g : b));
    min_c = (r < g ? (r < b ? r : b) : (g < b ? g : b));
    d = max_c - min_c;
    l = (max_c + min_c) / 2.0;
    s = 0.0;
    h = 0.0;
    if (d > 0.00001) {
        s = (l > 0.5) ? d / (2.0 - max_c - min_c) : d / (max_c + min_c);
        if (max_c == r) {
            h = (g - b) / d + (g < b ? 6.0 : 0.0);
        } else if (max_c == g) {
            h = (b - r) / d + 2.0;
        } else {
            h = (r - g) / d + 4.0;
        }
        h *= 60.0;
    }
    if (s < 0.14 || l < 0.08 || l > 0.92) {
        res["band"] = 0;
        res["key"] = l * 100.0;
    } else {
        res["band"] = 1;
        res["key"] = h;
    }
    # Theme comes from lightness and hue only, never from the source folder
    if (l < 0.12) res["cat"] = "Dark";
    else if (l > 0.80 || (res["band"] == 0 && l >= 0.55)) res["cat"] = "Light";
    else if (res["band"] == 0) res["cat"] = "Dark";
    else if (h >= 315 || h < 10) res["cat"] = "Sakura";
    else if (h < 45) res["cat"] = "Sunset";
    else if (h < 75) res["cat"] = "Gruvbox";
    else if (h < 165) res["cat"] = "Emerald";
    else if (h < 205) res["cat"] = "Nord";
    else if (h < 255) res["cat"] = "Ocean";
    else res["cat"] = "Synthwave";
    # Picker order: hue themes around the wheel from red, then Light, then Dark; shade orders within a theme
    res["rank"] = index("Sakura Sunset Gruvbox Emerald Nord Ocean Synthwave Light Dark ", res["cat"] " ");
    # Tinted Light/Dark images follow the hue wheel too; greys come last, brightest first
    res["shade"] = (res["band"] == 0) ? 500 - l * 100 : (h + 45) % 360;
}
