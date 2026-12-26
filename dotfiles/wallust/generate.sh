#!/usr/bin/env bash
# ==============================================================================
# Self-Contained Wallust Theme Engine
# Usage: ./generate.sh <path-to-wallpaper|--neutral> [light|glass|dark]  (no mode: theme.sh decides)
# Emits theme files to: ~/.cache/theme/
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/terminal-opacity.sh"
TARGET_CACHE="$HOME/.cache/theme"

mkdir -p "$TARGET_CACHE"

hex2rgb() {
    local h="${1#'#'}"
    printf "%d,%d,%d" "0x${h:0:2}" "0x${h:2:2}" "0x${h:4:2}"
}

emit_kdeglobals() {
    local bg="$1"
    local fg="$2"
    local surf0="$3"
    local surf1="$4"
    local accent="$5"
    local sub0="$6"
    local target="$7"
    local mode="${8:-dark}"

    local rgb_bg; rgb_bg=$(hex2rgb "$bg")
    local rgb_fg; rgb_fg=$(hex2rgb "$fg")
    local rgb_surf0; rgb_surf0=$(hex2rgb "$surf0")
    local rgb_surf1; rgb_surf1=$(hex2rgb "$surf1")
    local rgb_accent; rgb_accent=$(hex2rgb "$accent")
    local rgb_sub0; rgb_sub0=$(hex2rgb "$sub0")

    local scheme_name="Wallust Dark"
    local scheme_id="WallustDark"
    if [ "$mode" = "light" ]; then
        scheme_name="Wallust Light"
        scheme_id="WallustLight"
    fi

    cat <<EOF > "$target.tmp.$$"
[General]
ColorScheme=$scheme_id
Name=$scheme_name

[KDE]
colorScheme=$scheme_id

[Colors:Window]
BackgroundNormal=$rgb_bg
BackgroundAlternate=$rgb_surf0
ForegroundNormal=$rgb_fg
ForegroundInactive=$rgb_sub0
ForegroundActive=$rgb_accent
ForegroundLink=$rgb_accent
ForegroundVisited=$rgb_accent
ForegroundNegative=218,68,83
ForegroundNeutral=246,116,0
ForegroundPositive=39,174,96
DecorationFocus=$rgb_accent
DecorationHover=$rgb_accent

[Colors:View]
BackgroundNormal=$rgb_bg
BackgroundAlternate=$rgb_surf0
ForegroundNormal=$rgb_fg
ForegroundInactive=$rgb_sub0
ForegroundActive=$rgb_accent
ForegroundLink=$rgb_accent
ForegroundVisited=$rgb_accent
ForegroundNegative=218,68,83
ForegroundNeutral=246,116,0
ForegroundPositive=39,174,96
DecorationFocus=$rgb_accent
DecorationHover=$rgb_accent

[Colors:Button]
BackgroundNormal=$rgb_surf0
BackgroundAlternate=$rgb_surf1
ForegroundNormal=$rgb_fg
ForegroundInactive=$rgb_sub0
ForegroundActive=$rgb_accent
ForegroundLink=$rgb_accent
ForegroundVisited=$rgb_accent
ForegroundNegative=218,68,83
ForegroundNeutral=246,116,0
ForegroundPositive=39,174,96
DecorationFocus=$rgb_accent
DecorationHover=$rgb_accent

[Colors:Header]
BackgroundNormal=$rgb_surf0
BackgroundAlternate=$rgb_surf1
ForegroundNormal=$rgb_fg
ForegroundInactive=$rgb_sub0
ForegroundActive=$rgb_accent
ForegroundLink=$rgb_accent
ForegroundVisited=$rgb_accent
ForegroundNegative=218,68,83
ForegroundNeutral=246,116,0
ForegroundPositive=39,174,96
DecorationFocus=$rgb_accent
DecorationHover=$rgb_accent

[Colors:Header][Inactive]
BackgroundNormal=$rgb_bg
BackgroundAlternate=$rgb_surf0
ForegroundNormal=$rgb_sub0
ForegroundInactive=$rgb_sub0
ForegroundActive=$rgb_sub0
ForegroundLink=$rgb_accent
ForegroundVisited=$rgb_accent
ForegroundNegative=218,68,83
ForegroundNeutral=246,116,0
ForegroundPositive=39,174,96
DecorationFocus=$rgb_accent
DecorationHover=$rgb_accent

[Colors:Selection]
BackgroundNormal=$rgb_accent
BackgroundAlternate=$rgb_accent
ForegroundNormal=$rgb_bg
ForegroundInactive=$rgb_bg
ForegroundActive=$rgb_bg
ForegroundLink=$rgb_bg
ForegroundVisited=$rgb_bg
ForegroundNegative=218,68,83
ForegroundNeutral=246,116,0
ForegroundPositive=39,174,96
DecorationFocus=$rgb_accent
DecorationHover=$rgb_accent

[Colors:Tooltip]
BackgroundNormal=$rgb_surf0
BackgroundAlternate=$rgb_surf1
ForegroundNormal=$rgb_fg
ForegroundInactive=$rgb_sub0
ForegroundActive=$rgb_accent
ForegroundLink=$rgb_accent
ForegroundVisited=$rgb_accent
ForegroundNegative=218,68,83
ForegroundNeutral=246,116,0
ForegroundPositive=39,174,96
DecorationFocus=$rgb_accent
DecorationHover=$rgb_accent
EOF
    mv -f "$target.tmp.$$" "$target"
}

# Terminal ANSI = wallpaper palette lifted to 4.5:1 (roles.awk term0..15); neutral text, magenta = accent.
emit_terminal_palette() {
    local out="$TARGET_CACHE/alacritty-colors.toml"
    jq -r '"[colors.primary]\nbackground = \"\(.base)\"\nforeground = \"\(.text)\"\n\n[colors.cursor]\ntext = \"\(.base)\"\ncursor = \"\(.accent)\"\n\n[colors.selection]\ntext = \"\(.on_accent)\"\nbackground = \"\(.accent)\"\n\n[colors.normal]\nblack = \"\(.term0)\"\nred = \"\(.term1)\"\ngreen = \"\(.term2)\"\nyellow = \"\(.term3)\"\nblue = \"\(.term4)\"\nmagenta = \"\(.term5)\"\ncyan = \"\(.term6)\"\nwhite = \"\(.term7)\"\n\n[colors.bright]\nblack = \"\(.term8)\"\nred = \"\(.term9)\"\ngreen = \"\(.term10)\"\nyellow = \"\(.term11)\"\nblue = \"\(.term12)\"\nmagenta = \"\(.term13)\"\ncyan = \"\(.term14)\"\nwhite = \"\(.term15)\"\n\n[window]\nopacity = 0.30"' \
        "$TARGET_CACHE/colors.json" > "$out.tmp" && mv -f "$out.tmp" "$out"
}

render_ui_templates() {
    local c4="$1" c2="$2" c3="$3" bg="$4" fg="$5" c0="$6" c8="$7"
    local tpl
    for tpl in gtk.css qtct.conf qt-style.qss; do
        [ -f "$SCRIPT_DIR/templates/$tpl" ] || continue
        sed -e "s/{{color4}}/${c4}/g" \
            -e "s/{{color2}}/${c2}/g" \
            -e "s/{{color3}}/${c3}/g" \
            -e "s/{{background}}/${bg}/g" \
            -e "s/{{foreground}}/${fg}/g" \
            -e "s/{{color0}}/${c0}/g" \
            -e "s/{{color8}}/${c8}/g" \
            "$SCRIPT_DIR/templates/$tpl" > "$TARGET_CACHE/$tpl.tmp.$$" && mv -f "$TARGET_CACHE/$tpl.tmp.$$" "$TARGET_CACHE/$tpl"
    done
}

sync_obsidian_snippet() {
    local out="$TARGET_CACHE/obsidian.css"
    if [ -f "$SCRIPT_DIR/templates/obsidian.css" ]; then
        awk -v cjson="$TARGET_CACHE/colors.json" '
            BEGIN {
                while ((getline line < cjson) > 0) {
                    if (match(line, /"([^"]+)":\s*"([^"]+)"/, m)) {
                        colors[m[1]] = m[2]
                    }
                }
                close(cjson)
            }
            {
                line = $0
                for (k in colors) {
                    gsub("{{" k "}}", colors[k], line)
                }
                print line
            }
        ' "$SCRIPT_DIR/templates/obsidian.css" > "$out.tmp.$$" 2>/dev/null && mv -f "$out.tmp.$$" "$out" || rm -f "$out.tmp.$$"
        if [ -s "$out" ] && [ -n "${OBSIDIAN_VAULT_DIR:-}" ] && [ -d "$OBSIDIAN_VAULT_DIR/.obsidian" ]; then
            mkdir -p "$OBSIDIAN_VAULT_DIR/.obsidian/snippets"
            cp -f "$out" "$OBSIDIAN_VAULT_DIR/.obsidian/snippets/theme.css.tmp.$$" && mv -f "$OBSIDIAN_VAULT_DIR/.obsidian/snippets/theme.css.tmp.$$" "$OBSIDIAN_VAULT_DIR/.obsidian/snippets/theme.css"
        fi
    fi
}

if [ $# -lt 1 ]; then
    echo "Usage: $0 <path-to-wallpaper|--neutral> [dark|light]"
    exit 1
fi

WALLPAPER="$1"
MODE="${2:-}"

emit_neutral_theme() {
    cat <<'EOF' > "$TARGET_CACHE/colors.json.tmp.$$"
{
  "base": "#000000",
  "mantle": "#000000",
  "crust": "#000000",
  "surface0": "#1C1C1C",
  "surface1": "#262626",
  "surface2": "#333333",
  "overlay0": "#767676",
  "overlay1": "#8A8A8A",
  "overlay2": "#9E9E9E",
  "text": "#F5F5F5",
  "subtext0": "#D4D4D4",
  "subtext1": "#A8A8A8",
  "blue": "#9A9A9A",
  "sapphire": "#A4A4A4",
  "peach": "#B0B0B0",
  "green": "#9E9E9E",
  "red": "#8A8A8A",
  "mauve": "#F5F5F5",
  "pink": "#BDBDBD",
  "yellow": "#A8A8A8",
  "maroon": "#949494",
  "teal": "#B8B8B8",
  "lavender": "#F5F5F5",
  "isLight": false,
  "topLuminance": 0.0,
  "primary": "#F5F5F5",
  "accent": "#F5F5F5",
  "on_accent": "#000000",
  "background": "#000000",
  "foreground": "#F5F5F5",
  "opacity": 1.0,
  "cursor_bg": "#FFFFFF",
  "cursor_fg": "#000000",
  "cursor_border": "#FFFFFF",
  "selection_bg": "#333333",
  "selection_fg": "#FFFFFF",
  "active_border_1": "#F5F5F5",
  "active_border_2": "#D4D4D4",
  "inactive_border": "#1C1C1C",
  "term0": "#262626",
  "term1": "#8A8A8A",
  "term2": "#9E9E9E",
  "term3": "#A8A8A8",
  "term4": "#9A9A9A",
  "term5": "#F5F5F5",
  "term6": "#B8B8B8",
  "term7": "#D4D4D4",
  "term8": "#767676",
  "term9": "#949494",
  "term10": "#A8A8A8",
  "term11": "#B0B0B0",
  "term12": "#A4A4A4",
  "term13": "#BDBDBD",
  "term14": "#E6E6E6",
  "term15": "#FFFFFF",
  "ansi": [
    "#1C1C1C",
    "#8A8A8A",
    "#9E9E9E",
    "#A8A8A8",
    "#9A9A9A",
    "#F5F5F5",
    "#B8B8B8",
    "#D4D4D4"
  ],
  "brights": [
    "#767676",
    "#949494",
    "#A8A8A8",
    "#B0B0B0",
    "#A4A4A4",
    "#BDBDBD",
    "#E6E6E6",
    "#FFFFFF"
  ]
}
EOF
    mv -f "$TARGET_CACHE/colors.json.tmp.$$" "$TARGET_CACHE/colors.json"

    cat <<'EOF' > "$TARGET_CACHE/cava.tmp.$$"
[color]
gradient = 1
gradient_count = 8
gradient_color_1 = '#424242'
gradient_color_2 = '#5a5a5a'
gradient_color_3 = '#737373'
gradient_color_4 = '#8b8b8b'
gradient_color_5 = '#a3a3a3'
gradient_color_6 = '#bcbcbc'
gradient_color_7 = '#d4d4d4'
gradient_color_8 = '#f5f5f5'
EOF
    mv -f "$TARGET_CACHE/cava.tmp.$$" "$TARGET_CACHE/cava"

    # Substitute EVERY placeholder the templates declare cleanly.
    render_ui_templates "#F5F5F5" "#9E9E9E" "#A8A8A8" "#000000" "#F5F5F5" "#1C1C1C" "#333333"
    emit_kdeglobals "#000000" "#F5F5F5" "#1C1C1C" "#333333" "#F5F5F5" "#9E9E9E" "$TARGET_CACHE/kdeglobals"
    cat <<'EOF' > "$TARGET_CACHE/hyprland-colors.conf.tmp.$$"
$active_border_col_1 = rgb(F5F5F5)
$active_border_col_2 = rgb(D4D4D4)
$inactive_border_col = rgb(262626)
$text = rgb(F5F5F5)
$subtext = rgb(D4D4D4)
$surface = rgba(1C1C1Ccc)
$surface_solid = rgb(1C1C1C)
$accent = rgb(F5F5F5)
$fail = rgb(CC2222)
$check = rgb(9E9E9E)
EOF
    mv -f "$TARGET_CACHE/hyprland-colors.conf.tmp.$$" "$TARGET_CACHE/hyprland-colors.conf"

    # Emit terminal palette directly from colors.json so ANSI slots and selection stay consistent.
    emit_terminal_palette

    # Generate Obsidian theme snippet in cache (and live vault if present).
    sync_obsidian_snippet

    if [ -z "${THEME_FROM_RESOLVER:-}" ]; then
        apply_terminal_opacity
    fi
}
# Without an explicit mode the resolver picks it (auto follows wallpaper lightness).
if [ "$WALLPAPER" != "--neutral" ] && { [ -z "$MODE" ] || [ "$MODE" = auto ]; } && [ -z "${THEME_FROM_RESOLVER:-}" ]; then
    exec "$SCRIPT_DIR/theme.sh" apply "$WALLPAPER"
fi


# 1. Handle Neutral Theme Mode (pure pitch-black OLED desktop state)
if [ "$WALLPAPER" = "--neutral" ]; then
    emit_neutral_theme
    printf "[/]\ncolor-scheme='prefer-dark'\ngtk-theme='Adwaita:dark'\naccent-color='slate'\n" > "$TARGET_CACHE/gsettings.ini.tmp.$$"
    mv -f "$TARGET_CACHE/gsettings.ini.tmp.$$" "$TARGET_CACHE/gsettings.ini"
    [ -n "${THEME_FROM_RESOLVER:-}" ] || "$SCRIPT_DIR/theme.sh" publish
    exit 0
fi

if [ ! -f "$WALLPAPER" ]; then
    echo "Error: Image not found: $WALLPAPER" >&2
    exit 1
fi

# For animated formats (GIFs), restrict input to the first frame [0]
# to prevent ImageMagick from iterating over all frames in the animation.
WALL_INPUT="$WALLPAPER"
WALL_LOWER="${WALLPAPER,,}"
if [[ "$WALL_LOWER" == *.gif ]]; then
    WALL_INPUT="${WALLPAPER}[0]"
fi

# Compute top-edge luminance from a small downsample; the overall average was unused.
TOP_LUM="50"
if command -v magick >/dev/null 2>&1; then
    TOP_LUM=$(magick "$WALL_INPUT" -resize 128x128\! -gravity North -crop 128x13+0+0 +repage -colorspace Gray -format "%[fx:mean*100]" info: 2>/dev/null || echo "50")
elif command -v convert >/dev/null 2>&1; then
    TOP_LUM=$(convert "$WALL_INPUT" -resize 128x128\! -gravity North -crop 128x13+0+0 +repage -colorspace Gray -format "%[fx:mean*100]" info: 2>/dev/null || echo "50")
fi

TOP_LUM_VAL=$(awk -v l="$TOP_LUM" 'BEGIN {printf "%.1f", l}')

# MODE is light | glass | dark, set by theme.sh. Glass uses the dark palette roles; only surfaces differ.
[ "$MODE" = "glass" ] && MODE=dark
IS_LIGHT_VAL=$([ "$MODE" = "light" ] && echo "true" || echo "false")

# 2. Run Wallust natively to generate all template outputs
# The palette always comes from the wallpaper the same way. Mode only changes the roles
# (roles.awk), so Super+L never changes the wallpaper-derived colors.
# Wallpaper saturation decides whether any color may appear. A monochrome wallpaper gets gray only.
SAT=$(magick "$WALL_INPUT" -resize 64x64\! -colorspace HSL -channel G -separate -format "%[fx:mean]" info: 2>/dev/null || echo 1)
MONO=$(awk -v s="$SAT" 'BEGIN { print (s + 0 < 0.03) ? 1 : 0 }')
PALETTE="saliencedark16"
COLORSPACE="salience"

if ! wallust run \
    --config-dir "$SCRIPT_DIR" \
    --palette "$PALETTE" \
    --colorspace "$COLORSPACE" \
    --check-contrast \
    -s \
    -q \
    "$WALLPAPER" 2>/dev/null; then
    # No palette from this wallpaper. Keep the previous colors.json; no hardcoded substitute.
    echo "wallust: could not derive a palette from $WALLPAPER" >&2
    exit 1
fi
apply_terminal_opacity

# 3. Read generated palette and select the true signature wallpaper accent
# Uses direct ImageMagick quantization histogram to capture the authentic dominant chromatic tone
RAW_HIST=$(magick "$WALL_INPUT" -resize 64x64\! -colors 16 -format "%c" histogram:info: 2>/dev/null || true)

ACCENT=$(echo "$RAW_HIST" | awk -v mode="$MODE" '
function hex2hsl(h,   r, g, b, max, min, d, hue, sat, lum) {
    h = substr(h, 2);
    r = strtonum("0x" substr(h, 1, 2)) / 255.0;
    g = strtonum("0x" substr(h, 3, 2)) / 255.0;
    b = strtonum("0x" substr(h, 5, 2)) / 255.0;
    max = (r > g) ? ((r > b) ? r : b) : ((g > b) ? g : b);
    min = (r < g) ? ((r < b) ? r : b) : ((g < b) ? g : b);
    lum = (max + min) / 2.0;
    if (max == min) { hue = 0; sat = 0; }
    else {
        d = max - min;
        sat = lum > 0.5 ? d / (2.0 - max - min) : d / (max + min);
        if (max == r) hue = (g - b) / d + (g < b ? 6 : 0);
        else if (max == g) hue = (b - r) / d + 2;
        else hue = (r - g) / d + 4;
        hue /= 6.0;
    }
    return hue " " sat " " lum;
}
function hsl2rgb(h, s, l,   q, p, c, t, i) {
    q = l < 0.5 ? l * (1.0 + s) : l + s - l * s;
    p = 2.0 * l - q;
    for (i = 1; i <= 3; i++) {
        t = (i == 1) ? h + 1.0/3.0 : ((i == 2) ? h : h - 1.0/3.0);
        if (t < 0) t += 1.0;
        if (t > 1) t -= 1.0;
        if (t < 1.0/6.0) c[i] = p + (q - p) * 6.0 * t;
        else if (t < 1.0/2.0) c[i] = q;
        else if (t < 2.0/3.0) c[i] = p + (q - p) * (2.0/3.0 - t) * 6.0;
        else c[i] = p;
    }
    return sprintf("#%02X%02X%02X", int(c[1]*255 + 0.5), int(c[2]*255 + 0.5), int(c[3]*255 + 0.5));
}
BEGIN {
    total_sat = 0;
    total_cnt = 0;
    n = 0;
}
{
    match($0, /#[0-9A-Fa-f]{6}/);
    if (RSTART > 0) {
        hex_arr[n] = substr($0, RSTART, RLENGTH);
        cnt_arr[n] = $1 + 0;
        split(hex2hsl(hex_arr[n]), hsl, " ");
        h_arr[n] = hsl[1];
        s_arr[n] = hsl[2];
        l_arr[n] = hsl[3];
        total_sat += s_arr[n] * cnt_arr[n];
        total_cnt += cnt_arr[n];
        n++;
    }
}
END {
    avg_sat = (total_cnt > 0) ? (total_sat / total_cnt) : 0;
    best_score = -1;
    best_idx = -1;

    # Evaluate each palette color using coverage-weighted atmospheric dominance
    for (i = 0; i < n; i++) {
        cov = (total_cnt > 0) ? (cnt_arr[i] / total_cnt) : 0;
        cl = l_arr[i];
        cs = s_arr[i];

        # Include vibrant tones from deep backgrounds (luminance >= 0.04 up to 0.95)
        if (cl >= 0.04 && cl <= 0.95) {
            cov_factor = (cnt_arr[i] ^ 0.50);
            # Heavily reward authentic chromatic saturation over neutral blacks/grays:
            chroma_factor = (cs >= 0.02) ? (cs ^ 0.75) : 0.001;
            # Balance UI visibility while respecting authentic color:
            lum_factor = 1.0 - (cl - 0.50) * (cl - 0.50) * 1.5;
            if (lum_factor < 0.2) lum_factor = 0.2;

            score = cov_factor * chroma_factor * lum_factor;
            if (score > best_score) {
                best_score = score;
                best_idx = i;
            }
        }
    }

    # MONOCHROME GATE: If wallpaper has virtually zero saturation (< 2.5%),
    # it is strictly black and white. Never invent blue/green/yellow accents!
    if (avg_sat < 0.025 || (best_idx >= 0 && s_arr[best_idx] < 0.025)) {
        if (mode == "light") {
            print "#2D3139";
        } else {
            print "#EAEAEA";
        }
        exit;
    }

    if (best_idx >= 0) {
        final_h = h_arr[best_idx];
        final_s = s_arr[best_idx];
        final_l = l_arr[best_idx];

        if (mode == "light") {
            if (final_l > 0.45) final_l = 0.38;
            else if (final_l < 0.20) final_l = 0.28;
        } else {
            # ONLY adjust if the color is actually muddy or dull:
            # 1. Truly muddy/dull (low saturation + dark): lift luminance to make it legible
            if (final_s < 0.25 && final_l < 0.35) {
                final_l = 0.48;
            }
            # 2. Richly saturated but very dark: lift gently while capping saturation to avoid neon eye-strain
            else if (final_l < 0.30) {
                final_l = 0.36;
                if (final_s > 0.48) final_s = 0.45;
            }
            # 3. Blown out / washed out highlights: pull down slightly
            else if (final_l > 0.72) {
                final_l = 0.60;
            }
        }

        print hsl2rgb(final_h, final_s, final_l);
    } else {
        print (mode == "light" ? "#2D3139" : "#EAEAEA");
    }
}' 2>/dev/null || echo "#EAEAEA")

[ -z "$ACCENT" ] && ACCENT=$([ "$MODE" = "light" ] && echo "#2D3139" || echo "#EAEAEA")

# 4. Generate high-contrast wallpaper-tinted typography
DERIVED_COLORS=$(awk -v hex="$ACCENT" -v mode="$MODE" '
function hex2rgb(h,   rgb) {
    h = substr(h, 2);
    rgb["r"] = strtonum("0x" substr(h, 1, 2)) / 255.0;
    rgb["g"] = strtonum("0x" substr(h, 3, 2)) / 255.0;
    rgb["b"] = strtonum("0x" substr(h, 5, 2)) / 255.0;
    return rgb["r"] "," rgb["g"] "," rgb["b"];
}
function rgb2hsl(r, g, b,   max, min, d, h, s, l) {
    max = (r > g) ? ((r > b) ? r : b) : ((g > b) ? g : b);
    min = (r < g) ? ((r < b) ? r : b) : ((g < b) ? g : b);
    l = (max + min) / 2.0;
    if (max == min) {
        h = 0; s = 0;
    } else {
        d = max - min;
        s = l > 0.5 ? d / (2.0 - max - min) : d / (max + min);
        if (max == r) h = (g - b) / d + (g < b ? 6 : 0);
        else if (max == g) h = (b - r) / d + 2;
        else h = (r - g) / d + 4;
        h /= 6.0;
    }
    return h "," s "," l;
}
function hsl2rgb(h, s, l,   q, p, c, t, i) {
    q = l < 0.5 ? l * (1.0 + s) : l + s - l * s;
    p = 2.0 * l - q;
    for (i = 1; i <= 3; i++) {
        t = (i == 1) ? h + 1.0/3.0 : ((i == 2) ? h : h - 1.0/3.0);
        if (t < 0) t += 1.0;
        if (t > 1) t -= 1.0;
        if (t < 1.0/6.0) c[i] = p + (q - p) * 6.0 * t;
        else if (t < 1.0/2.0) c[i] = q;
        else if (t < 2.0/3.0) c[i] = p + (q - p) * (2.0/3.0 - t) * 6.0;
        else c[i] = p;
    }
    return sprintf("#%02X%02X%02X", int(c[1]*255 + 0.5), int(c[2]*255 + 0.5), int(c[3]*255 + 0.5));
}
BEGIN {
    split(hex2rgb(hex), rgb, ",");
    split(rgb2hsl(rgb[1], rgb[2], rgb[3]), hsl, ",");
    h = hsl[1];
    if (mode == "light") {
        # Crisp wallpaper-tinted dark typography for light backgrounds (WCAG AAA >= 7:1)
        printf "%s %s %s", hsl2rgb(h, 0.05, 0.12), hsl2rgb(h, 0.05, 0.28), hsl2rgb(h, 0.05, 0.42);
    } else {
        # Crisp wallpaper-tinted white (L=96%, subtle 7.5% tint matching wallpaper hue)
        # Subtext0: 82% luminance
        # Subtext1: 70% luminance
        printf "%s %s %s", hsl2rgb(h, 0.075, 0.96), hsl2rgb(h, 0.075, 0.82), hsl2rgb(h, 0.075, 0.70);
    }
}' 2>/dev/null || echo "$([ "$MODE" = "light" ] && echo "#18181A #40424A #60636E" || echo "#F2F1F0 #D2CECC #B3AEA9")")

read -r TEXT_COLOR SUBTEXT0 SUBTEXT1 <<< "$DERIVED_COLORS"

# 5. Merge metadata & vibrant accent into colors.json in-place
RAW_COLORS="$TARGET_CACHE/colors.json.raw"
[ ! -f "$RAW_COLORS" ] && RAW_COLORS="$TARGET_CACHE/colors.json"
if [ -f "$RAW_COLORS" ]; then
    jq --argjson il "$IS_LIGHT_VAL" --arg tl "$TOP_LUM_VAL" --arg ac "$ACCENT" --arg tx "$TEXT_COLOR" --arg s0 "$SUBTEXT0" --arg s1 "$SUBTEXT1" \
        '. + {
            isLight: $il,
            topLuminance: ($tl|tonumber),
            mauve: (if $ac != "" then $ac else .mauve end),
            primary: (if $ac != "" then $ac else .primary end),
            accent: (if $ac != "" then $ac else .primary end),
            cursor_bg: (if $ac != "" then $ac else .primary end),
            cursor_border: (if $ac != "" then $ac else .primary end),
            selection_bg: (if $ac != "" then $ac else .primary end),
            active_border_1: (if $ac != "" then $ac else .primary end),
            active_border_2: $s0,
            inactive_border: (if $il then "#D0D0D0" else "#010101" end),
            text: $tx,
            foreground: $tx,
            subtext0: $s0,
            subtext1: $s1,
            overlay0: (if .overlay0 == "#6c7086" or .overlay0 == null then $s1 else .overlay0 end),
            overlay1: (if .overlay1 == "#7f849c" or .overlay1 == null then $s0 else .overlay1 end),
            overlay2: (if .overlay2 == "#9399b2" or .overlay2 == null then $tx else .overlay2 end)
        }' \
        "$RAW_COLORS" > "$TARGET_CACHE/colors.json.tmp" 2>/dev/null && \
    mv -f "$TARGET_CACHE/colors.json.tmp" "$TARGET_CACHE/colors.json"
    rm -f "$TARGET_CACHE/colors.json.raw" 2>/dev/null || true

    # 6. Contrast-safe, consistent UI roles (see roles.awk).
    if awk -v mono="$MONO" -v accent="$ACCENT" -v mode="$MODE" -v ansi="$(jq -r '(.ansi + .brights) | join(" ")' "$TARGET_CACHE/colors.json")" -f "$SCRIPT_DIR/roles.awk" > "$TARGET_CACHE/roles.txt" 2>/dev/null; then
        jq --rawfile r "$TARGET_CACHE/roles.txt" '. + ($r | split("\n") | map(select(length > 0) | split(" ") | {(.[0]): .[1]}) | add)' \
            "$TARGET_CACHE/colors.json" > "$TARGET_CACHE/colors.json.tmp" && mv -f "$TARGET_CACHE/colors.json.tmp" "$TARGET_CACHE/colors.json"
        ACCENT=$(jq -r '.accent' "$TARGET_CACHE/colors.json")
        emit_terminal_palette
        apply_terminal_opacity
    fi
    rm -f "$TARGET_CACHE/roles.txt"
fi

# 5. Inject dynamic wallpaper palette into GTK, Qt, WezTerm, and Cava
if [ -n "$ACCENT" ]; then
    BG=$(jq -r '.base // "#121318"' "$TARGET_CACHE/colors.json" 2>/dev/null || echo "#121318")
    FG=$(jq -r '.text // "#F5F5F5"' "$TARGET_CACHE/colors.json" 2>/dev/null || echo "#F5F5F5")
    SURF0=$(jq -r '.surface0 // "#16171f"' "$TARGET_CACHE/colors.json" 2>/dev/null || echo "#16171f")
    SURF1=$(jq -r '.surface1 // "#2b2d3a"' "$TARGET_CACHE/colors.json" 2>/dev/null || echo "#2b2d3a")

    render_ui_templates "$ACCENT" "${SUBTEXT0:-#5E5E60}" "${SUBTEXT1:-#747576}" "$BG" "$FG" "$SURF0" "$SURF1"

    emit_kdeglobals "$BG" "$FG" "$SURF0" "$SURF1" "$ACCENT" "${SUBTEXT0:-#8B8C8E}" "$TARGET_CACHE/kdeglobals" "$MODE"

    RED=$(jq -r '.red // "#CC2222"' "$TARGET_CACHE/colors.json" 2>/dev/null || echo "#CC2222")
    GREEN=$(jq -r '.green // "#595F60"' "$TARGET_CACHE/colors.json" 2>/dev/null || echo "#595F60")
    INACTIVE_BORDER=$(jq -r '.inactive_border // "#282828"' "$TARGET_CACHE/colors.json" 2>/dev/null || echo "#282828")

    cat <<EOF > "$TARGET_CACHE/hyprland-colors.conf.tmp.$$"
\$active_border_col_1 = rgb(${ACCENT#'#'})
\$active_border_col_2 = rgb(${SUBTEXT0#'#'})
\$inactive_border_col = rgb(${INACTIVE_BORDER#'#'})
\$text = rgb(${FG#'#'})
\$subtext = rgb(${SUBTEXT0#'#'})
\$surface = rgba(${SURF0#'#'}cc)
\$surface_solid = rgb(${SURF0#'#'})
\$accent = rgb(${ACCENT#'#'})
\$fail = rgb(${RED#'#'})
\$check = rgb(${GREEN#'#'})
EOF
    mv -f "$TARGET_CACHE/hyprland-colors.conf.tmp.$$" "$TARGET_CACHE/hyprland-colors.conf"

    r=$((16#${ACCENT:1:2}))
    g=$((16#${ACCENT:3:2}))
    b=$((16#${ACCENT:5:2}))
    awk -v r="$r" -v g="$g" -v b="$b" '
BEGIN {
    print "[color]\ngradient = 1\ngradient_count = 8"
    for (i = 0; i < 8; i++) {
        t = 0.28 + (0.72 * (i / 7.0))
        printf "gradient_color_%d = \"#%02x%02x%02x\"\n", i+1, int(r * t), int(g * t), int(b * t)
    }
}' > "$TARGET_CACHE/cava.tmp.$$" 2>/dev/null && mv -f "$TARGET_CACHE/cava.tmp.$$" "$TARGET_CACHE/cava" || rm -f "$TARGET_CACHE/cava.tmp.$$"
    if [ -s "$TARGET_CACHE/cava" ]; then
        mkdir -p "$HOME/.config/cava/themes"
        cp -f "$TARGET_CACHE/cava" "$HOME/.config/cava/themes/wallust.tmp.$$" && mv -f "$HOME/.config/cava/themes/wallust.tmp.$$" "$HOME/.config/cava/themes/wallust"
    fi

    # Generate Obsidian theme snippet if vault exists
    sync_obsidian_snippet
fi

GS_SCHEME=prefer-dark; GS_THEME="Adwaita:dark"
if [ "$MODE" = "light" ]; then GS_SCHEME=prefer-light; GS_THEME=Adwaita; fi
if true; then
    if [ -n "${ACCENT:-}" ] && [ "${#ACCENT}" -ge 7 ]; then
        r=$((16#${ACCENT:1:2}))
        g=$((16#${ACCENT:3:2}))
        b=$((16#${ACCENT:5:2}))
        GNOME_ACCENT=$(awk -v r="$r" -v g="$g" -v b="$b" '
BEGIN {
    rf = r / 255.0; gf = g / 255.0; bf = b / 255.0;
    max = (rf > gf ? (rf > bf ? rf : bf) : (gf > bf ? gf : bf));
    min = (rf < gf ? (rf < bf ? rf : bf) : (gf < bf ? gf : bf));
    delta = max - min;
    if (delta == 0) { h = 0; s = 0; }
    else {
        s = delta / max;
        if (rf == max) { h = (gf - bf) / delta; if (h < 0) h += 6; }
        else if (gf == max) { h = 2 + (bf - rf) / delta; }
        else { h = 4 + (rf - gf) / delta; }
        h = h / 6.0;
    }
    if (s < 0.15) print "slate";
    else if (h < 0.05 || h >= 0.95) print "red";
    else if (h < 0.12) print "orange";
    else if (h < 0.20) print "yellow";
    else if (h < 0.45) print "green";
    else if (h < 0.55) print "teal";
    else if (h < 0.70) print "blue";
    else if (h < 0.82) print "purple";
    else print "pink";
}' 2>/dev/null || echo "purple")
        :
    fi
fi
printf "[/]\ncolor-scheme='%s'\ngtk-theme='%s'\naccent-color='%s'\n" "$GS_SCHEME" "$GS_THEME" "${GNOME_ACCENT:-slate}" > "$TARGET_CACHE/gsettings.ini.tmp.$$"
mv -f "$TARGET_CACHE/gsettings.ini.tmp.$$" "$TARGET_CACHE/gsettings.ini"

[ -n "${THEME_FROM_RESOLVER:-}" ] || "$SCRIPT_DIR/theme.sh" publish
