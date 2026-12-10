#version 440
// Music widget record: shows the user's animations (GIFs, videos, pictures) in a circle,
// recoloured with the wallpaper palette.
//
// Each pixel's brightness picks a colour along the palette (p0 darkest ... p5 lightest), so a clip
// keeps all its detail and motion but is painted in the wallpaper's colours instead of its own.
// Two channels exist during a change: the clip being left (A) and the one arriving (B); a pixel
// dissolve spreads out from the click to swap them. Looping is not done here: QML hands over
// files that already loop cleanly.
//
// Compile after any change:  qsb --qt6 -o pixel_disc.frag.qsb pixel_disc.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float blend;        // 0..1: how far the dissolve from A to B has spread
    float res;          // texture size in pixels
    float hover;        // 0..1, eased in QML
    float aspectA;      // width / height of the picture in channel A
    float aspectB;
    float paletteMix;   // 0 = the clip's own colours, 1 = fully recoloured
    vec2 mouse;         // smoothed cursor, disc coordinates (-1..1, y down)
    vec2 click;         // where the last click landed
    vec4 contentA;      // where the picture sits inside the texture: x, y, width, height (0..1)
    vec4 contentB;
    vec4 ring;          // colour of the dissolve's leading edge
    vec4 p0; vec4 p1; vec4 p2; vec4 p3; vec4 p4; vec4 p5;     // wallpaper palette, dark to light
};
layout(binding = 1) uniform sampler2D texA;
layout(binding = 2) uniform sampler2D texB;

float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec3 pal(int i) {
    if (i <= 0) return p0.rgb;
    if (i == 1) return p1.rgb;
    if (i == 2) return p2.rgb;
    if (i == 3) return p3.rgb;
    if (i == 4) return p4.rgb;
    return p5.rgb;
}
// Smooth position along the palette: 0 = p0 ... 5 = p5.
vec3 ramp(float x) {
    x = clamp(x, 0.0, 4.999);
    int i = int(floor(x));
    return mix(pal(i), pal(i + 1), x - float(i));
}
// Recolour: brightness (with a little of the strongest channel, so saturated colours stay apart
// from dark ones) decides the position on the palette.
vec3 recolour(vec3 c) {
    float lum = dot(c, vec3(0.299, 0.587, 0.114));
    float v = mix(lum, max(c.r, max(c.g, c.b)), 0.3);
    return mix(c, ramp(pow(clamp(v, 0.0, 1.0), 0.92) * 5.0), paletteMix);
}

// The picture, scaled to fill the circle and nudged a little against the cursor for depth.
vec3 frame(vec2 uv, float asp, vec4 content, int ch) {
    vec2 p = (uv + mouse * 0.018 * hover) / 1.05;                   // a little zoom keeps the nudge inside the picture
    vec2 q = p * 0.5 + 0.5;
    if (asp > 1.0) q.x = 0.5 + (q.x - 0.5) / asp; else q.y = 0.5 + (q.y - 0.5) * asp;
    float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
    vec2 t = content.xy + clamp(q, 0.0, 1.0) * content.zw;
    vec3 c = ch == 0 ? texture(texA, t).rgb : texture(texB, t).rgb;
    return mix(p0.rgb, recolour(c), inside);                        // outside the picture is the darkest palette colour
}

void main() {
    vec2 uv = qt_TexCoord0 * 2.0 - 1.0;          // the disc is the unit circle, y points down
    float r = length(uv);
    float px = 2.0 / res;
    float edge = 1.0 - smoothstep(1.0 - px * 1.5, 1.0, r);
    if (edge <= 0.0) { fragColor = vec4(0.0); return; }

    vec3 col = frame(uv, aspectA, contentA, 0);
    if (blend > 0.001) {
        // Pixel dissolve: blocks of about 1/48 of the disc flip one by one, nearest the click first,
        // each over a short soft band, so the change reads as a smooth fade made of pixels.
        float dd = length(uv - click);
        float front = blend * 3.2;
        float n = hash21(floor(qt_TexCoord0 * 48.0));
        float m = smoothstep(0.0, 0.45, (front - dd) - n * 0.6);
        if (m > 0.0) col = mix(col, frame(uv, aspectB, contentB, 1), m);
        float edgeBand = abs(dd - (front - 0.35)) - px * 1.4;
        col = mix(col, ring.rgb, clamp(0.5 - edgeBand / px, 0.0, 1.0) * (1.0 - blend) * 0.9);
    }
    fragColor = vec4(col * edge, edge) * qt_Opacity;
}
