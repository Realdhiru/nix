# Shared by indexer.sh, ingest.sh, and dominant_hex.sh: hex -> Oklab perceptual L/C/h -> band/key/cat/rank/shade.
# Oklab avoids HSL's near-black saturation blow-up and sRGB's non-linear hue/blue distortion.
function _srgb_lin(v) { return (v <= 0.04045) ? v / 12.92 : ((v + 0.055) / 1.055) ^ 2.4; }
function _cbrt(x) { return (x < 0) ? -((-x) ^ (1.0 / 3.0)) : (x ^ (1.0 / 3.0)); }
function hex2oklab(hex, out,   r, g, b, l_, m_, s_) {
    r = _srgb_lin(strtonum("0x" substr(hex, 1, 2)) / 255.0);
    g = _srgb_lin(strtonum("0x" substr(hex, 3, 2)) / 255.0);
    b = _srgb_lin(strtonum("0x" substr(hex, 5, 2)) / 255.0);
    l_ = _cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    m_ = _cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    s_ = _cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    out["L"] = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_;
    out["a"] = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_;
    out["b"] = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_;
    out["C"] = sqrt(out["a"] * out["a"] + out["b"] * out["b"]);
    out["h"] = (atan2(out["b"], out["a"]) * 180.0 / 3.14159265358979 + 360.0) % 360.0;
}
function hex2score(hex, res,   ok, L, C, h) {
    if (length(hex) < 6) { res["band"] = 0; res["key"] = 0; res["cat"] = "Dark"; res["rank"] = 99; res["shade"] = 100; return; }
    hex2oklab(hex, ok);
    L = ok["L"]; C = ok["C"]; h = ok["h"];
    # Perceptual chroma >= 0.015 between near-black (L=0.14) and near-white (L=0.96) -> hue tag
    if (C >= 0.015 && L >= 0.14 && L <= 0.96) {
        res["band"] = 1;
        res["key"] = h;
    } else {
        res["band"] = 0;
        res["key"] = L * 100.0;
    }
    # 8 unambiguous Oklab colour tags:
    # - Red is true crimson/scarlet only (no pinks; pastel pinks < h=28 with L>=0.70 go to Purple).
    # - Amber merges orange, yellow, gold, and warm browns.
    # - Purple merges violet, magenta, neon pink, and pastel pink.
    if (res["band"] == 0) res["cat"] = (L >= 0.42) ? "White" : "Black";
    else if (h >= 280 || h < 18 || (h < 28 && L >= 0.70)) res["cat"] = "Purple";
    else if (h < 34) res["cat"] = "Red";
    else if (h < 100 || (h < 106 && L >= 0.80)) res["cat"] = "Amber";
    else if (h < 178) res["cat"] = "Green";
    else if (h < 232) res["cat"] = "Teal";
    else res["cat"] = "Blue";
    # Picker order matches WallpaperPicker.qml filterData; shade orders continuously within each tag
    res["rank"] = index("Red Amber Green Teal Blue Purple White Black ", res["cat"] " ");
    if (res["cat"] == "White" || res["cat"] == "Black") res["shade"] = 100.0 - L * 100.0;
    else res["shade"] = (res["band"] == 0) ? 500 - L * 100.0 : (h + 80) % 360;
}
