#!/usr/bin/env bash
# QuickShell System-Wide State Restoration Script
# Supports `--sunset-only` when invoked by sunset toggle/reset flows so
# mode_ctl, Bluetooth, and power-key inhibition are not needlessly re-applied.
hyprctl() { timeout 3 env hyprctl "$@"; }
SUNSET_ONLY=0
[ "${1:-}" = "--sunset-only" ] && SUNSET_ONLY=1
DESKTOP_STATE_DIR="${DESKTOP_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/desktop}"
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_DIR="$DESKTOP_STATE_DIR/quickshell"
STATE_FILE="$STATE_DIR/state.json"
MODES_DIR="$DESKTOP_STATE_DIR/modes"
POWER_DIR="$DESKTOP_STATE_DIR/power"
REC_DIR="$DESKTOP_STATE_DIR/recording"
SHADER_FILE="$HOME/.cache/screen_shader.frag"

mkdir -p "$STATE_DIR" "$MODES_DIR" "$POWER_DIR" "$REC_DIR"

# Seed mutable per-user UI settings from the read-only distro template once.
if [ ! -s "$DESKTOP_STATE_DIR/settings.json" ] && [ -s "$HOME/.config/hypr/settings.json" ]; then
    cp -f "$HOME/.config/hypr/settings.json" "$DESKTOP_STATE_DIR/settings.json"
fi

# NOTE: the old `hyprctl monitors -j > monitors.json` snapshot write was retired —
# its only consumer (Main.qml monitorPhys* via FileView) now reads live per-screen
# geometry (masterWindow.screen → Quickshell.screens), and the monitor popup polls
# Hyprland directly. Nothing reads monitors.json anymore.

# Initialize default state JSON via state_ctl.sh (locked + atomic) if missing or empty
if [ ! -s "$STATE_FILE" ]; then
    bash "$SCRIPTS_DIR/quickshell/state_ctl.sh" >/dev/null 2>&1 || true
fi

# Parse state JSON via jq
TEMP=6500; GAMMA=100; SAT=100; SHADOWS=0; MIDTONES=0; HIGHLIGHTS=0; GRAIN=0; CRT=0; SCANLINES=0; CHROMA=0; GRILLE=0; VIGNETTE=0; STEREO3D=0
COFFEE=false; POWER_PROF="balanced"; SUNSET_ACTIVE=false

if [ -f "$STATE_FILE" ]; then
    vals=$(jq -r '[
        (.sunset.temp // 6500),
        (.sunset.gamma // 100),
        (.sunset.sat // 100),
        (.sunset.shadows // 0),
        (.sunset.midtones // 0),
        (.sunset.highlights // 0),
        (.sunset.grain // 0),
        (.sunset.crt // 0),
        (.sunset.scanlines // 0),
        (.sunset.chroma // 0),
        (.sunset.grille // 0),
        (.sunset.vignette // 0),
        (.sunset.stereo3d // 0),
        (.modes.coffee // false),
        (.power.profile // "balanced"),
        (.sunset.active // false)
    ] | @tsv' "$STATE_FILE" 2>/dev/null || true)

    if [ -n "$vals" ]; then
        read -r TEMP GAMMA SAT SHADOWS MIDTONES HIGHLIGHTS GRAIN CRT SCANLINES CHROMA GRILLE VIGNETTE STEREO3D COFFEE POWER_PROF SUNSET_ACTIVE <<< "$vals"
    fi
fi


# 1. Hardware CTM Restoration (hyprsunset)
if ! pgrep -x hyprsunset >/dev/null 2>&1; then
    systemctl --user start hyprsunset.service 2>/dev/null || true
fi

if [ "$SUNSET_ACTIVE" = "true" ] && { [ "$TEMP" -ne 6500 ] || [ "$GAMMA" -ne 100 ]; }; then
    hyprctl hyprsunset temperature "$TEMP" >/dev/null 2>&1 || true
    hyprctl hyprsunset gamma "$GAMMA" >/dev/null 2>&1 || true
else
    hyprctl hyprsunset identity >/dev/null 2>&1 || true
    hyprctl hyprsunset gamma 100 >/dev/null 2>&1 || true
fi

# 2. Shader Restoration (3-band Tone / Saturation / Stylized Passes)
NEEDS_SHADER=0
if [ "$SUNSET_ACTIVE" = "true" ] && { [ "$SAT" -ne 100 ] || [ "$SHADOWS" -ne 0 ] || [ "$MIDTONES" -ne 0 ] || [ "$HIGHLIGHTS" -ne 0 ] || [ "$GRAIN" -gt 0 ] || [ "$CRT" -gt 0 ] || [ "$SCANLINES" -gt 0 ] || [ "$CHROMA" -gt 0 ] || [ "$GRILLE" -gt 0 ] || [ "$VIGNETTE" -gt 0 ] || [ "$STEREO3D" -gt 0 ]; }; then
    NEEDS_SHADER=1
fi

if [ "$NEEDS_SHADER" -eq 0 ]; then
    hyprctl eval "hl.config({ decoration = { screen_shader = '' }, debug = { damage_tracking = 2 } })" >/dev/null 2>&1 || true
    rm -f "$SHADER_FILE"
else
    SAT_FLOAT=$(awk -v s="$SAT" 'BEGIN { printf "%.3f", s/100.0 }')
    SHADOWS_FLOAT=$(awk -v v="$SHADOWS" 'BEGIN { printf "%.3f", v/100.0 }')
    MIDTONES_FLOAT=$(awk -v v="$MIDTONES" 'BEGIN { printf "%.3f", v/100.0 }')
    HIGHLIGHTS_FLOAT=$(awk -v v="$HIGHLIGHTS" 'BEGIN { printf "%.3f", v/100.0 }')
    GRAIN_FLOAT=$(awk -v g="$GRAIN" 'BEGIN { printf "%.3f", (g/100.0)*1.5 }')
    CRT_FLOAT=$(awk -v c="$CRT" 'BEGIN { printf "%.3f", c/100.0 }')
    SCANLINES_FLOAT=$(awk -v s="$SCANLINES" 'BEGIN { printf "%.3f", s/100.0 }')
    CHROMA_FLOAT=$(awk -v c="$CHROMA" 'BEGIN { printf "%.5f", (c/100.0)*0.004 }')
    GRILLE_FLOAT=$(awk -v g="$GRILLE" 'BEGIN { printf "%.3f", g/100.0 }')
    VIGNETTE_FLOAT=$(awk -v v="$VIGNETTE" 'BEGIN { printf "%.3f", (v/100.0)*0.65 }')
    STEREO3D_FLOAT=$(awk -v d="$STEREO3D" 'BEGIN { printf "%.5f", (d/100.0)*0.0055 }')
    DAMAGE_MODE=2
    [ "$CRT" -gt 0 ] && DAMAGE_MODE=0

    cat <<EOF > "$SHADER_FILE"
#version 300 es
precision highp float;

in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;

float paper_grain(vec2 p){
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return (fract((p3.x + p3.y) * p3.z) * 2.0 - 1.0) * 0.06;
}

vec2 crtCurve(vec2 uv, float strength){
    if (strength <= 0.0) return uv;
    vec2 p = uv * 2.0 - 1.0;
    vec2 off = abs(p.yx) / 4.0;
    p += (p * off * off) * strength;
    return p * 0.5 + 0.5;
}

void main(){
    vec2 uv0 = v_texcoord;

    float crtStrength = ${CRT_FLOAT};
    vec2 uv = crtCurve(uv0, crtStrength);

    // Zero edge crop: mid-edges map 1:1 to [0,1]; corners bow inward without black borders
    // Pure curvature only; scanlines and grain are controlled by their own sliders.
    vec2 clampedUv = clamp(uv, 0.0, 1.0);
    vec4 pix = texture(tex, clampedUv);
    vec3 col = pix.rgb;

    // Radial RGB chromatic fringe (separate from CRT curve; 2 extra fetches only when enabled)
    float chromaVal = ${CHROMA_FLOAT};
    if (chromaVal > 0.0) {
        vec2 ca = (clampedUv - 0.5) * chromaVal;
        float r = texture(tex, clamp(clampedUv + ca, 0.0, 1.0)).r;
        float b = texture(tex, clamp(clampedUv - ca, 0.0, 1.0)).b;
        col = vec3(r, col.g, b);
    }

    // Horizontal red/cyan stereoscopic 3D offset (anaglyph; stronger toward outer edges)
    float stereoVal = ${STEREO3D_FLOAT};
    if (stereoVal > 0.0) {
        float depth = 0.35 + 0.65 * length(clampedUv - 0.5);
        vec2 shift = vec2(stereoVal * depth, 0.0);
        float sr = texture(tex, clamp(clampedUv + shift, 0.0, 1.0)).r;
        vec2 sgb = texture(tex, clamp(clampedUv - shift, 0.0, 1.0)).gb;
        col = mix(col, vec3(sr, sgb.x, sgb.y), 0.9);
    }

    // 3-band luminance tone grading (Shadows / Midtones / Highlights, Rec.709, zero hue shift)
    float shVal = ${SHADOWS_FLOAT};
    float miVal = ${MIDTONES_FLOAT};
    float hiVal = ${HIGHLIGHTS_FLOAT};
    if (shVal != 0.0 || miVal != 0.0 || hiVal != 0.0) {
        float l = dot(col, vec3(0.2126, 0.7152, 0.0722));
        if (l > 0.0001) {
            float lNorm = clamp(l, 0.0, 1.0);
            float wS = (1.0 - lNorm) * (1.0 - lNorm);
            float wM = 4.0 * lNorm * (1.0 - lNorm);
            float toneExp = exp2(-(shVal * wS * 0.80 + miVal * wM * 0.65));
            float lNew = pow(lNorm, toneExp);
            float wH = lNew * lNew;
            lNew = clamp(lNew * (1.0 + hiVal * 0.28 * wH), 0.0, 1.0);
            col = clamp(col * (lNew / l), 0.0, 1.0);
        }
    }

    // Saturation pass (0% grayscale -> 100% neutral -> 150% vivid, Rec.709)
    float sat = ${SAT_FLOAT};
    if (sat != 1.0) {
        float gray = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = clamp(mix(vec3(gray), col, sat), 0.0, 1.0);
    }

    // Integer-pixel phosphor scanlines (3 px period, zero moire)
    float scanStrength = ${SCANLINES_FLOAT};
    if (scanStrength > 0.0) {
        float row = mod(floor(gl_FragCoord.y), 3.0);
        float scan = (row < 1.0) ? (1.0 - 0.45 * scanStrength)
                   : (row < 2.0) ? (1.0 - 0.10 * scanStrength)
                   : 1.0;
        col *= scan;
    }

    // Integer-pixel RGB aperture grille (3 px triad, zero extra texture fetches)
    float grilleStrength = ${GRILLE_FLOAT};
    if (grilleStrength > 0.0) {
        float px = mod(floor(gl_FragCoord.x), 3.0);
        vec3 triad = (px < 1.0) ? vec3(1.12, 0.90, 0.90)
                   : (px < 2.0) ? vec3(0.90, 1.12, 0.90)
                   : vec3(0.90, 0.90, 1.12);
        col *= mix(vec3(1.0), triad, grilleStrength * 0.65);
    }

    // Smooth radial edge vignette (zero extra texture fetches)
    float vigVal = ${VIGNETTE_FLOAT};
    if (vigVal > 0.0) {
        vec2 d = (uv0 - 0.5) * 1.4142135;
        col *= 1.0 - smoothstep(0.35, 1.35, length(d)) * vigVal;
    }

    // Isotropic pixel grain pass (trig-free hash, no aspect stretch)
    float grainVal = ${GRAIN_FLOAT};
    if (grainVal > 0.0) {
        float g = paper_grain(gl_FragCoord.xy);
        col = clamp(col + g * grainVal, 0.0, 1.0);
    }

    fragColor = vec4(col, pix.a);
}
EOF
    hyprctl eval "hl.config({ decoration = { screen_shader = '${SHADER_FILE}' }, debug = { damage_tracking = ${DAMAGE_MODE} } })" >/dev/null 2>&1 || true
fi

if [ "$SUNSET_ONLY" -eq 1 ]; then
    exit 0
fi

# 3. Synchronize modes via mode_ctl.sh (Single Source of Truth)
MODES_CTL="$SCRIPTS_DIR/mode_ctl.sh"
[ ! -x "$MODES_CTL" ] && MODES_CTL="${NIX_CONFIG_DIR:-$HOME/nix}/dotfiles/hypr/scripts/mode_ctl.sh"
[ -x "$MODES_CTL" ] && bash "$MODES_CTL" apply >/dev/null 2>&1 || true



# 6. Power Profile Synchronization
echo "$POWER_PROF" > "$POWER_DIR/profile.tmp" && mv -f "$POWER_DIR/profile.tmp" "$POWER_DIR/profile"
rm -f "$HOME/.cache/qs_power_profile" /tmp/qs_power_profile /tmp/qs_requested_profile

# 7. Coffee Mode (Idle Inhibit) Synchronization
if [ "$COFFEE" = "true" ]; then
    if ! systemctl --user is-active --quiet coffee-mode 2>/dev/null && ! systemd-inhibit --list 2>/dev/null | grep -q "idle-inhibit-toggle"; then
        systemd-run --user --unit=coffee-mode systemd-inhibit --what=idle:sleep --who=idle-inhibit-toggle --why="Coffee mode (idle inhibit)" --mode=block sleep infinity >/dev/null 2>&1
    fi
else
    if systemctl --user is-active --quiet coffee-mode 2>/dev/null || systemd-inhibit --list 2>/dev/null | grep -q "idle-inhibit-toggle"; then
        systemctl --user stop coffee-mode 2>/dev/null || true
        pkill -f "idle-inhibit-toggle" 2>/dev/null || true
    fi
fi

# 8. Remove obsolete hyprsunset_state.json if present
rm -f "$HOME/.cache/hyprsunset_state.json"

# 9. Power Key Inhibit Synchronization (routes power button to Hyprland XF86PowerOff)
if ! systemctl --user is-active --quiet inhibit-power-key 2>/dev/null && ! systemd-inhibit --list 2>/dev/null | grep -q "handle-power-key"; then
    systemd-run --user --unit=inhibit-power-key systemd-inhibit --what=handle-power-key --who=hyprland --why="Handle power key in Hyprland" --mode=block sleep infinity >/dev/null 2>&1 || true
fi

# 10. Bluetooth Power State Restoration (Strictly respect persistent state)
BT_STATE_DIR="$DESKTOP_STATE_DIR/bluetooth"
if [ -f "$BT_STATE_DIR/power" ]; then
    BT_SAVED_POWER="$(cat "$BT_STATE_DIR/power" 2>/dev/null | tr -d '\r\n')"
    if [ "$BT_SAVED_POWER" = "off" ]; then
        timeout 0.5 bluetoothctl power off >/dev/null 2>&1 || true
    elif [ "$BT_SAVED_POWER" = "on" ]; then
        rfkill unblock bluetooth 2>/dev/null || true
        timeout 0.5 bluetoothctl power on >/dev/null 2>&1 || true
    fi
else
    # Default to OFF if never explicitly turned on
    timeout 0.5 bluetoothctl power off >/dev/null 2>&1 || true
    mkdir -p "$BT_STATE_DIR"
    echo "off" > "$BT_STATE_DIR/power"
fi

# 11. Online Wallpaper Search Cache Cleanup (Clean temporary search history on startup)
rm -rf "$HOME/.cache/quickshell/wallpaper_picker/search_thumbs"/* 2>/dev/null || true
rm -f "$HOME/.cache/quickshell/wallpaper_picker/search_map.txt" 2>/dev/null || true
rm -f "$DESKTOP_STATE_DIR/wallpaper/search_history.txt" 2>/dev/null || true

