#version 440
// Interlude scene: an uneven ASCII tunnel with depth. Noise bends the walls, the centre snakes, spacing and speed
// drift, speed streaks rush outward, near lines are bold and far ones faint. Hovering distorts the pixels around
// the cursor: blocks of characters snap to a coarse grid, tear sideways and flicker. Wallpaper palette; dark ink
// on a light theme, light ink on a dark theme. reveal 0..1 turns the characters on cell by cell from the click point.
// Compile after any change:  qsb --qt6 -o ascii_disc.frag.qsb ascii_disc.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float cells;        // characters across the disc
    float time;         // seconds, frozen while nothing needs it
    float reveal;       // 0..1
    float res;          // texture size in pixels
    float lightTheme;   // 1 on a light theme
    float hover;        // 0..1, eased in QML
    vec2 mouse;         // cursor in disc coordinates (-1..1), eased in QML
    vec2 click;
    vec4 p0; vec4 p1; vec4 p2; vec4 p3; vec4 p4; vec4 p5;
};

const float PI = 3.14159265;

vec3 pal(int i) {
    if (i <= 0) return p0.rgb;
    if (i == 1) return p1.rgb;
    if (i == 2) return p2.rgb;
    if (i == 3) return p3.rgb;
    if (i == 4) return p4.rgb;
    return p5.rgb;
}
vec3 ramp(float x) {
    x = clamp(x, 0.0, 4.999);
    int i = int(floor(x));
    return mix(pal(i), pal(i + 1), x - float(i));
}
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void main() {
    vec2 uv = qt_TexCoord0 * 2.0 - 1.0;
    float gPX = 2.0 / res;
    float edge = 1.0 - smoothstep(1.0 - gPX * 1.5, 1.0, length(uv));
    if (edge <= 0.0) { fragColor = vec4(0.0); return; }

    vec2 cell = floor((uv * 0.5 + 0.5) * cells);
    vec2 cuv = (cell + 0.5) / cells * 2.0 - 1.0;
    float t = reveal * 2.4 - length(cuv - click) * 0.5 - hash(cell) * 0.25;
    if (t <= 0.3) { fragColor = vec4(0.0); return; }

    // hover: pixel distortion around the cursor. Blocks of characters snap to a coarse grid and tear sideways.
    float w = hover * smoothstep(0.6, 0.05, length(cuv - mouse));
    vec2 block = floor(cell / 3.0);
    float tear = hash(vec2(block.y, floor(time * 9.0))) - 0.5;
    vec2 sq = (block * 3.0 + 1.5) / cells * 2.0 - 1.0;
    vec2 pc = mix(cuv, sq, step(0.35, w) * step(0.4, hash(block + floor(time * 6.0))));
    pc.x += tear * w * 0.45;

    // an uneven tunnel: its centre snakes, the walls are warped by noise, the speed surges
    float tt = time + 0.7 * sin(time * 0.6);
    vec2 warp = vec2(vnoise(pc * 2.6 + tt * 0.35), vnoise(pc * 2.6 - tt * 0.3 + 7.0)) - 0.5;
    vec2 look = vec2(sin(tt * 0.5), cos(tt * 0.37)) * 0.18 + warp * 0.25;
    vec2 d = pc - look;
    float rr = max(length(d), 0.02);
    float a = atan(d.y, d.x);
    float z = 0.38 / rr + tt * 1.3 + 1.4 * vnoise(vec2(a * 1.5, tt * 0.3)) + 0.5 * sin(a * 2.0 + tt * 0.7);
    float near = smoothstep(0.04, 0.95, rr);

    // rings round the tunnel and ribs along it, with spacing and count that drift
    float ring = smoothstep(0.5, 0.95, sin(z * (2.4 + 1.2 * vnoise(vec2(a * 2.0, z * 0.2))) + sin(a * 3.0 + tt * 0.5) * 0.9));
    float rib = smoothstep(0.78, 1.0, sin(a * (6.0 + 4.0 * vnoise(vec2(z * 0.3, 1.0))) + z * 0.5 + tt * 0.3));
    // speed streaks rushing outward, each lane at its own pace
    float lane = floor((a + PI) / (2.0 * PI) * 28.0);
    float sp = 0.6 + hash(vec2(lane, 3.0));
    float streak = step(0.78, hash(vec2(lane, 1.0))) * step(fract(rr * 2.2 - tt * 0.55 * sp + hash(vec2(lane, 2.0))), 0.22);

    float dens = max(max(ring, rib * 0.85), streak);
    dens = max(dens, w * step(0.5, hash(cell + floor(time * 12.0))) * 0.9);        // glitch specks under the cursor
    dens *= 0.22 + 0.78 * near;
    if (dens < 0.2) {
        float tile = 0.05 + 0.08 * near;                                           // faint tiles keep the depth readable
        vec3 rgb0 = lightTheme > 0.5 ? ramp(2.6) : ramp(1.6);
        fragColor = vec4(rgb0 * tile, tile) * edge * qt_Opacity;
        return;
    }

    // glyph angle: round the ring, along the rib, outward on a streak
    float ga = a + 0.5 * PI;
    if (rib > ring) ga = a + 0.25 * sin(z);
    if (streak > 0.5) ga = a;

    vec2 q = (floor(fract((uv * 0.5 + 0.5) * cells) * 8.0) + 0.5) / 8.0 - 0.5;    // 8x8 pixels in the character
    vec2 dir = vec2(cos(ga), sin(ga));
    float len = 0.12 + 0.34 * dens;
    float dist = length(q - dir * clamp(dot(q, dir), -len, len));
    float width = 0.09 + 0.07 * near;
    if (dist > width) { fragColor = vec4(0.0); return; }

    float c = clamp(near * 0.75 + dens * 0.25, 0.0, 1.0);
    vec3 rgb = lightTheme > 0.5 ? ramp(0.4 + (1.0 - c) * 2.6) : ramp(4.6 - (1.0 - c) * 2.8);
    float al = 0.45 + 0.55 * near;
    fragColor = vec4(rgb * al, al) * edge * qt_Opacity;
}
