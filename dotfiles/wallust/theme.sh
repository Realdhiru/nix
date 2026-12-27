#!/usr/bin/env bash
# theme.sh -- the only place that decides the shell theme.
#
# Inputs
#   ui.themeMode                  requested mode (auto | light | glass), quickshell/state.json
#                                 auto = whichever of light and glass stays readable at the lower surface opacity
#   modes.json computed.opacity_solid   wallpaper-kill, gaming or power-saver: opaque surfaces
#   current_wallpaper.txt         palette source (or the seed passed to apply)
#   settings.json                 popupOpacity and cardOpacity for glass
#
# Output
#   ~/.cache/theme/theme.json     palette tokens + mode + solid flag + surface opacities
#   ~/.cache/theme/*              client files (alacritty, gtk, qt, hyprland), restored from the per-palette cache
#
# Usage
#   theme.sh apply [seed]  resolve the mode, restore or generate the palette, publish once
#   theme.sh publish       write theme.json and notify clients from the files now in the cache
#   theme.sh cycle         toggle between auto and the mode that is not applied (light or glass), then apply
set -euo pipefail

STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
STATE_JSON="$STATE_DIR/quickshell/state.json"
MODES_JSON="$STATE_DIR/modes/modes.json"
WALL_FILE="$STATE_DIR/wallpaper/current_wallpaper.txt"
SETTINGS_JSON="$STATE_DIR/settings.json"
[ -s "$SETTINGS_JSON" ] || SETTINGS_JSON="$HOME/.config/hypr/settings.json"
CACHE="$HOME/.cache/theme"
MODES_CACHE="$CACHE/modes"
SHELL_QML="$HOME/.config/hypr/scripts/quickshell/Shell.qml"
CONTRAST_TARGET=4.6   # ink vs blended surface; 4.5 minimum plus margin
OPACITY_CAP=0.72
LIGHT_BIAS=0.05      # light must need this much less opacity than glass to win auto
# Representative glass and light base/ink, used only to compare modes in auto.
GLASS_BASE="#141210"; GLASS_INK="#E6E7E4"; LIGHT_BASE="#F8F7F7"; LIGHT_INK="#544B45"
# Files generate.sh writes that clients read; cached together so a mode switch restores all of them.
CLIENT_FILES=(colors.json alacritty-colors.toml gtk.css hyprland-colors.conf kdeglobals qtct.conf qt-style.qss gsettings.ini cava obsidian.css)

SELF="$(readlink -f "${BASH_SOURCE[0]}")"
SELF_DIR="$(dirname "$SELF")"
GEN="$SELF_DIR/generate.sh"
source "$SELF_DIR/terminal-opacity.sh"

requested_mode() {
    local m
    m=$(jq -r '.ui.themeMode // "auto"' "$STATE_JSON" 2>/dev/null || true)
    case "$m" in auto|light|glass) printf '%s\n' "$m" ;; *) printf 'auto\n' ;; esac
}

flag() {
    jq -r --arg k "$1" '.active[$k] // false' "$MODES_JSON" 2>/dev/null || printf 'false\n'
}

setting() {
    jq -r --arg k "$1" --argjson d "$2" '.[$k] // $d' "$SETTINGS_JSON" 2>/dev/null || printf '%s\n' "$2"
}

# Wallpaper in use: the seed argument, else the current wallpaper file.
WALL=""
load_wall() {
    WALL="${1:-}"
    [ -n "$WALL" ] || WALL=$(cat "$WALL_FILE" 2>/dev/null || true)
    WALL_KEY=$(printf '%s' "$WALL" | sha1sum | cut -c1-16)
}

# "mean p25 p75" of the blurred wallpaper (0..1, sRGB-encoded gray), measured once per wallpaper.
wall_stats() {
    local f="$MODES_CACHE/$WALL_KEY.lum" src="$WALL" s
    if [ -s "$f" ]; then cat "$f"; return; fi
    case "${src,,}" in *.gif|*.webp|*.mp4|*.mkv|*.webm) src="${src}[0]" ;; esac
    s=$(magick "$src" -resize 16x16\! -colorspace Gray -depth 8 gray:- 2>/dev/null | od -An -v -tu1 | tr -s ' \n' '\n\n' | grep . | sort -n \
        | awk '{ a[NR] = $1; s += $1 } END { if (NR) printf "%.3f %.3f %.3f\n", s / NR / 255, a[int(NR * 0.25) + 1] / 255, a[int(NR * 0.75)] / 255 }' || true)
    if [ -z "$s" ]; then printf '0.300 0.200 0.400\n'; return; fi
    mkdir -p "$MODES_CACHE"
    printf '%s\n' "$s" | tee "$f"
}

# Smallest surface opacity at which ink stays at CONTRAST_TARGET over the worst part of the wallpaper.
# Args: worst-case wallpaper gray (0..1), surface hex, ink hex, minimum opacity. The compositor blends in sRGB.
solve_opacity() {
    awk -v w="$1" -v s="$2" -v i="$3" -v lo="$4" -v tgt="$CONTRAST_TARGET" -v cap="$OPACITY_CAP" '
    function h(x, k) { return strtonum("0x" substr(x, 2 + 2 * k, 2)) / 255 }
    function lin(c) { return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
    function lum(r, g, b) { return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b) }
    BEGIN {
        li = lum(h(i, 0), h(i, 1), h(i, 2))
        for (a = lo; a <= cap + 1e-9; a += 0.01) {
            lb = lum(w * (1 - a) + h(s, 0) * a, w * (1 - a) + h(s, 1) * a, w * (1 - a) + h(s, 2) * a)
            c = li > lb ? (li + 0.05) / (lb + 0.05) : (lb + 0.05) / (li + 0.05)
            if (c >= tgt) break
        }
        printf "%.2f\n", (a > cap) ? cap : a
    }'
}

write_state_mode() {
    local tmp
    tmp=$(mktemp "$STATE_JSON.XXXX")
    jq --arg m "$1" '.ui.themeMode = $m' "$STATE_JSON" > "$tmp" && mv -f "$tmp" "$STATE_JSON"
}

# Effective mode and solid flag from the inputs. Solid (wallpaper-kill, gaming, power-saver) wins over the requested mode.
# auto picks the mode whose ink needs the less opaque surface on this wallpaper; ties go to glass.
resolve() {
    local req mean p25 p75 need_glass need_light
    req=$(requested_mode)
    RESOLVED_SOLID=false
    if [ "$(jq -r '.computed.opacity_solid // false' "$MODES_JSON" 2>/dev/null || echo false)" = true ]; then
        RESOLVED_MODE=glass
        RESOLVED_SOLID=true
    elif [ "$req" = auto ]; then
        read -r mean p25 p75 < <(wall_stats)
        need_glass=$(solve_opacity "$p75" "$GLASS_BASE" "$GLASS_INK" 0)
        need_light=$(solve_opacity "$p25" "$LIGHT_BASE" "$LIGHT_INK" 0)
        # Threshold mean at 50% linear luminance (~0.735 sRGB) so mid-dark/neon scenes stay glass.
        if awk -v m="$mean" -v g="$need_glass" -v l="$need_light" -v b="$LIGHT_BIAS" 'BEGIN { lm = m <= 0.04045 ? m / 12.92 : ((m + 0.055) / 1.055) ^ 2.4; exit !(lm > 0.5 || l + b < g) }'; then
            RESOLVED_MODE=light
        else
            RESOLVED_MODE=glass
        fi
    else
        RESOLVED_MODE=$req
    fi
    RESOLVED_REQUESTED=$req
}

# Surface opacities: light and glass are both transparent glass; only solid modes are opaque.
compute_surfaces() {

    if [ "$RESOLVED_SOLID" = true ]; then
        PANEL=1.0; CARD=1.0; BACKING=0.0
        return
    fi
    # No coloured background: the panel keeps 0.06 only because Hyprland skips blur below ignore_alpha 0.05.
    PANEL=0.06; CARD=0.0; BACKING=0.0
}

# Write theme.json from the palette that is in colors.json right now.
write_theme() {
    local tmp="$CACHE/theme.json.tmp"
    jq --arg mode "$RESOLVED_MODE" --arg requested "$RESOLVED_REQUESTED" --argjson solid "$RESOLVED_SOLID" \
       --argjson panel "$PANEL" --argjson card "$CARD" --argjson backing "$BACKING" \
       '. + {mode: $mode, requested: $requested, solid: $solid,
             surfaces: {panel: $panel, card: $card, backing: $backing}}' \
       "$CACHE/colors.json" > "$tmp" && mv -f "$tmp" "$CACHE/theme.json"
}

# Install client files that live outside ~/.cache/theme atomically.
install_external_clients() {
    if [ -s "$CACHE/cava" ]; then
        mkdir -p "$HOME/.config/cava/themes"
        cp -f "$CACHE/cava" "$HOME/.config/cava/themes/wallust.tmp.$$" && mv -f "$HOME/.config/cava/themes/wallust.tmp.$$" "$HOME/.config/cava/themes/wallust"
    fi
    if [ -n "${OBSIDIAN_VAULT_DIR:-}" ] && [ -d "$OBSIDIAN_VAULT_DIR/.obsidian" ] && [ -s "$CACHE/obsidian.css" ]; then
        mkdir -p "$OBSIDIAN_VAULT_DIR/.obsidian/snippets"
        cp -f "$CACHE/obsidian.css" "$OBSIDIAN_VAULT_DIR/.obsidian/snippets/theme.css.tmp.$$" && mv -f "$OBSIDIAN_VAULT_DIR/.obsidian/snippets/theme.css.tmp.$$" "$OBSIDIAN_VAULT_DIR/.obsidian/snippets/theme.css"
    fi
}

# One burst, after every file is in place: shell first, then terminals, then GTK.
notify_clients() {
    install_external_clients
    timeout 3 quickshell ipc -p "$SHELL_QML" call main reloadTheme >/dev/null 2>&1 || true
    pkill -USR2 cava 2>/dev/null || true
    alacritty msg config -r >/dev/null 2>&1 || true
    local ini="$CACHE/gsettings.ini" k v want=0
    [ -f "$ini" ] || return 0
    # dconf load writes all keys in one transaction, so GTK apps repaint once; skip it when nothing changed.
    while IFS="=" read -r k v; do
        [ -n "$v" ] || continue
        [ "$(gsettings get org.gnome.desktop.interface "$k" 2>/dev/null || true)" = "$v" ] || want=1
    done < <(grep -v '^\[' "$ini")
    [ "$want" = 0 ] || dconf load /org/gnome/desktop/interface/ < "$ini" >/dev/null 2>&1 || true
}

publish() {
    resolve
    compute_surfaces
    export THEME_UI_MODE="$RESOLVED_MODE" THEME_PANEL_OPACITY="$PANEL"
    apply_terminal_opacity
    write_theme
    notify_clients
}

apply() {
    load_wall "${1:-}"
    resolve
    local palette key dir gen_rev
    palette=$([ "$RESOLVED_MODE" = light ] && echo light || echo dark)
    # Include generator, roles, and templates so any palette/template edit rebuilds cached palettes.
    gen_rev=$(cat "$GEN" "$SELF_DIR/roles.awk" "$SELF_DIR"/templates/* 2>/dev/null | cksum | cut -d" " -f1)
    if [ "$RESOLVED_SOLID" = true ]; then key="neutral-$gen_rev"; else key="$WALL_KEY-$palette-$gen_rev"; fi
    dir="$MODES_CACHE/$key"
    mkdir -p "$dir" "$CACHE"

    local f cache_ok=1
    for f in "${CLIENT_FILES[@]}"; do
        if [ ! -s "$dir/$f" ]; then cache_ok=0; break; fi
    done

    if [ "$cache_ok" -eq 0 ]; then
        local gen_ok=0
        if [ "$RESOLVED_SOLID" = true ]; then
            THEME_FROM_RESOLVER=1 "$GEN" --neutral >/dev/null 2>&1 && gen_ok=1 || exit 1
        elif [ -n "$WALL" ] && [ -f "$WALL" ]; then
            if THEME_FROM_RESOLVER=1 THEME_UI_MODE="$RESOLVED_MODE" "$GEN" "$WALL" "$palette" >/dev/null 2>&1; then
                gen_ok=1
            elif [ ! -s "$CACHE/colors.json" ]; then
                THEME_FROM_RESOLVER=1 "$GEN" --neutral >/dev/null 2>&1 || exit 1
            fi
        fi
        if [ "$gen_ok" -eq 1 ]; then
            for f in "${CLIENT_FILES[@]}"; do
                if [ -s "$CACHE/$f" ]; then
                    cp -f "$CACHE/$f" "$dir/$f.tmp.$$" && mv -f "$dir/$f.tmp.$$" "$dir/$f"
                fi
            done
        fi
    else
        for f in "${CLIENT_FILES[@]}"; do
            cp -f "$dir/$f" "$CACHE/$f.tmp.$$" && mv -f "$CACHE/$f.tmp.$$" "$CACHE/$f"
        done
    fi
    [ -s "$CACHE/colors.json" ] || exit 1
    publish
}

cycle() {
    # Two choices only: auto, and the mode that is not applied now (light <-> glass).
    local req next shown
    req=$(requested_mode)
    shown=$(jq -r '.mode // "glass"' "$CACHE/theme.json" 2>/dev/null || echo glass)
    if [ "$req" = auto ]; then
        if [ "$shown" = light ]; then next=glass; else next=light; fi
    else
        next=auto
    fi
    write_state_mode "$next"
    notify-send -a "Theme" "${next^}" 2>/dev/null || true
    # Detached: a palette that is not cached takes seconds; clients update together when it is ready.
    nohup "$SELF" apply >/dev/null 2>&1 &
    printf '%s\n' "$next"
}
case "${1:-apply}" in
    # Serialise applies so fast Super+L presses cannot interleave palette writes.
    apply) mkdir -p "$CACHE"; exec 8>"$CACHE/.apply.lock"; flock 8; apply "${2:-}" ;;
    publish) load_wall ""; publish ;;
    cycle) cycle ;;
    *) echo "usage: theme.sh {apply [seed]|publish|cycle}" >&2; exit 1 ;;
esac
