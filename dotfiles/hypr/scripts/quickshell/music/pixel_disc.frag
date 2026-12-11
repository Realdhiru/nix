#version 440
// Music widget record: shows the user's animations (GIFs, videos, pictures) in a circle,
// recoloured with the wallpaper palette.
//
// - Clips are drawn smooth at full resolution.
// - Palette: each cell's brightness picks a colour along the palette (p0 darkest ... p5 lightest).
//   Clips on a dark or light background have that background keyed out so the glass shows through.
// - The clips do not react to the mouse.
// - Change: the picture turns into ASCII characters cell by cell from the click point, then into the next picture.
// - Stills (pictures) get a slow camera move, and drifting sparkles. A clip that is a video moves by itself.
// - With nothing in the animations folder, a music note with ripples is drawn (fallback).
// Looping is not done here: QML hands over files that already loop cleanly.
//
// Compile after any change:  qsb --qt6 -o pixel_disc.frag.qsb pixel_disc.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float blend;        // 0..1: how far the change from A to B has gone
    float res;          // texture size in pixels
    float aspectA;      // width / height of the picture in channel A
    float aspectB;
    float paletteMix;   // 0 = the clip's own colours, 1 = fully recoloured
    float keyA;         // background of each clip: 0 fills the frame, 1 dark (keyed out), 2 light (keyed out)
    float keyB;
    float lightTheme;   // 1 on a light theme: ink is dark; 0 on a dark theme: ink is light
    float time;         // seconds, for stills and the fallback
    float stillA;       // 1 when channel A is a picture
    float stillB;
    float fallback;     // 1: draw the music note instead of clips
    float playing;      // 1 while music plays (the fallback's ripples quicken)
    vec2 click;         // where the last click landed
    vec4 contentA;      // where the picture sits inside the texture: x, y, width, height (0..1)
    vec4 contentB;
    vec4 ring;          // accent colour
    vec4 p0; vec4 p1; vec4 p2; vec4 p3; vec4 p4; vec4 p5;         // wallpaper palette, dark to light
};
layout(binding = 1) uniform sampler2D texA;
layout(binding = 2) uniform sampler2D texB;

const float PI = 3.14159265;
const float TAU = 6.2831853;
float gPX;

float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float cov(float d) { return clamp(0.5 - d / gPX, 0.0, 1.0); }

vec3 pal(int i) {
    if (i <= 0) return p0.rgb;
    if (i == 1) return p1.rgb;
    if (i == 2) return p2.rgb;
    if (i == 3) return p3.rgb;
    if (i == 4) return p4.rgb;
    return p5.rgb;
}
vec3 ramp(float x) {                       // smooth position along the palette: 0 = p0 ... 5 = p5
    x = clamp(x, 0.0, 4.999);
    int i = int(floor(x));
    return mix(pal(i), pal(i + 1), x - float(i));
}

// Recolour (premultiplied result). A clip that fills the frame is painted along the palette by
// brightness. A clip on a dark or light background has that background keyed out; what is left is
// drawn as palette "ink": light ink on dark glass, dark ink on light glass.
vec4 recolour(vec3 c, float key) {
    float lum = dot(c, vec3(0.299, 0.587, 0.114));
    float v = clamp(mix(lum, max(c.r, max(c.g, c.b)), 0.3), 0.0, 1.0);
    if (key < 0.5) return vec4(mix(c, ramp(pow(v, 0.92) * 5.0), paletteMix), 1.0);
    float ink = clamp(key < 1.5 ? v : 1.0 - lum, 0.0, 1.0);
    float a = smoothstep(0.04, 0.30, ink);
    float x = lightTheme > 0.5 ? 3.9 - ink * 3.4 : 1.0 + ink * 4.0;
    return vec4(mix(c, ramp(x), paletteMix) * a, a);
}

// Pixel grid: the centre of the cell that holds disc position p.
vec2 snap(vec2 p, float cells) {
    return (floor((p * 0.5 + 0.5) * cells) + 0.5) / cells * 2.0 - 1.0;
}

// The picture, scaled to fill the circle. A still moves like a slow camera: a big eased zoom and drift.
vec4 frame(vec2 uv, float asp, vec4 content, float key, float still, int ch) {
    float zoom = 1.04;
    vec2 pan = vec2(0.0);
    if (still > 0.5) {
        float e = 0.5 - 0.5 * cos(time * 0.2);                    // eased, about 31 s there and back
        zoom += 0.08 + 0.24 * e;
        pan = vec2(0.12 * sin(time * 0.11 + 1.0), 0.09 * sin(time * 0.083)) * (0.4 + 0.6 * e);
    }
    vec2 p = (uv + pan) / zoom;
    vec2 q = p * 0.5 + 0.5;
    if (asp > 1.0) q.x = 0.5 + (q.x - 0.5) / asp; else q.y = 0.5 + (q.y - 0.5) * asp;
    float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
    vec2 t = content.xy + clamp(q, 0.0, 1.0) * content.zw;
    vec3 c = ch == 0 ? texture(texA, t).rgb : texture(texB, t).rgb;
    return recolour(c, key) * inside;
}

// 5x5 pixel-font characters by density: space . : - = + * #  (one bit per dot, row-major, top row first)
int glyphBits(int g) {
    if (g == 1) return 131072;
    if (g == 2) return 131200;
    if (g == 3) return 31744;
    if (g == 4) return 1016800;
    if (g == 5) return 4357252;
    if (g == 6) return 4526404;
    if (g >= 7) return 11512810;
    return 0;
}
// One character cell of the ASCII change: brightness v (0..1) picks the character and its palette colour.
vec4 asciiCell(vec2 uv, float cells, float v) {
    vec2 f = fract((uv * 0.5 + 0.5) * cells);
    vec2 px = floor(f * 6.0);                                   // 6x6 sub-grid: a 5x5 character with a gap
    if (px.x > 4.0 || px.y > 4.0) return vec4(0.0);
    int bit = int(px.y) * 5 + int(px.x);
    if (((glyphBits(int(floor(clamp(v, 0.0, 1.0) * 7.99))) >> bit) & 1) == 0) return vec4(0.0);
    return vec4(lightTheme > 0.5 ? ramp(3.6 - v * 3.2) : ramp(1.4 + v * 3.4), 1.0);
}
// How much ink a picture has at a point: its coverage times its brightness (darkness on a light theme).
float inkOf(vec4 f) {
    float l = dot(f.rgb, vec3(0.299, 0.587, 0.114)) / max(f.a, 0.001);
    return f.a * (lightTheme > 0.5 ? 1.0 - l : l);
}

// Fallback: a music note, with ripples spreading from it.
vec4 noteScene(vec2 uv) {
    vec2 q = vec2(uv.x, -uv.y);
    float run = 0.5 + 0.5 * playing;
    vec3 ink = lightTheme > 0.5 ? ramp(0.7) : ramp(4.4);
    vec3 soft = lightTheme > 0.5 ? ramp(2.6) : ramp(2.4);
    vec4 c = vec4(0.0);
    for (int i = 0; i < 4; i++) {
        float ph = fract(time * 0.16 * (0.6 + 0.8 * run) + float(i) * 0.25);
        float k = cov(abs(length(q) - (0.28 + ph * 0.62)) - 0.004 - 0.004 * ph) * pow(1.0 - ph, 2.0) * 0.5;
        c += vec4(soft * k, k);
    }
    float bob = 0.018 * sin(time * 1.5);
    float sc = 1.0 + 0.03 * sin(time * 3.0) * playing;
    vec2 p = q / sc - vec2(0.0, bob);
    float ca = cos(-0.38), sa = sin(-0.38);
    vec2 h1 = p - vec2(-0.18, -0.2), h2 = p - vec2(0.24, -0.28);
    h1 = vec2(h1.x * ca - h1.y * sa, h1.x * sa + h1.y * ca);
    h2 = vec2(h2.x * ca - h2.y * sa, h2.x * sa + h2.y * ca);
    float d1 = (length(h1 / vec2(0.135, 0.095)) - 1.0) * 0.095;
    float d2 = (length(h2 / vec2(0.135, 0.095)) - 1.0) * 0.095;
    float stem1 = max(abs(p.x + 0.057) - 0.016, max(-0.22 - p.y, p.y - 0.3));
    float stem2 = max(abs(p.x - 0.363) - 0.016, max(-0.30 - p.y, p.y - 0.2));
    vec2 b0 = vec2(-0.057, 0.3), b1 = vec2(0.363, 0.2), pa = p - b0, ba = b1 - b0;
    float beam = length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0)) - 0.034;
    float d = min(min(d1, d2), min(min(stem1, stem2), beam));
    float glow = exp(-max(d, 0.0) * 7.0) * 0.22;
    c += vec4(soft * glow, glow);
    float k = cov(d);
    return c * (1.0 - k) + vec4(ink * k, k);
}

void main() {
    vec2 uv = qt_TexCoord0 * 2.0 - 1.0;          // the disc is the unit circle, y points down
    float r = length(uv);
    gPX = 2.0 / res;
    float edge = 1.0 - smoothstep(1.0 - gPX * 1.5, 1.0, r);
    if (edge <= 0.0) { fragColor = vec4(0.0); return; }
    if (fallback > 0.5) { fragColor = noteScene(uv) * edge * qt_Opacity; return; }


    // Clips are shown smooth at full resolution. A change turns the picture into ASCII characters, cell by cell,
    // spreading out from the click, and the characters resolve into the next picture.
    vec4 col = frame(uv, aspectA, contentA, keyA, stillA, 0);
    if (blend > 0.001) {
        float cells = 56.0;
        vec2 cell = floor((uv * 0.5 + 0.5) * cells);
        vec2 cuv = (cell + 0.5) / cells * 2.0 - 1.0;
        float t = blend * 2.4 - length(cuv - click) * 0.5 - hash21(cell) * 0.25;
        if (t >= 0.7) {
            col = frame(uv, aspectB, contentB, keyB, stillB, 1);
        } else if (t > 0.3) {
            float la = inkOf(frame(cuv, aspectA, contentA, keyA, stillA, 0));
            float lb = inkOf(frame(cuv, aspectB, contentB, keyB, stillB, 1));
            col = asciiCell(uv, cells, mix(la, lb, smoothstep(0.3, 0.7, t)));
        }
    }


    // sparkles drift up over a still
    if (stillA > 0.5 && blend < 0.001) {
        for (int i = 0; i < 14; i++) {
            float fi = float(i);
            vec2 sp2 = vec2(sin(time * 0.3 * (0.6 + hash21(vec2(fi, 1.0))) + fi * 2.3) * 0.8,
                            1.1 - fract(time * 0.05 * (0.5 + hash21(vec2(fi, 2.0))) + hash21(vec2(fi, 3.0))) * 2.3);
            float tw = 0.5 + 0.5 * sin(time * 3.0 + fi * 5.0);
            float k = cov(length(uv - sp2) - 0.006 - 0.006 * tw) * (0.5 + 0.5 * tw);
            col += vec4(ramp(4.8) * k, k * 0.8) * (1.0 - col.a * 0.0);
        }
    }
    fragColor = col * edge * qt_Opacity;
}
