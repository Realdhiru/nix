#version 440
// Music widget record: shows the user's animations (GIFs, videos, pictures) in a circle.
//
// A "channel" is one clip. While a loop is ending, QML plays the same clip a second time from its
// start and this shader blends the two (loopA / loopB), so a clip whose last frame does not match
// its first still repeats without a jump. Two channels exist during a change: the clip being left
// (A) and the one arriving (B); a pixel dissolve spreads out from the click to swap them.
//
// Colours are the clip's own; nothing is graded or generated.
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
    float loopA;        // 0..1: how much of the restarted copy is blended in
    float loopB;
    vec2 mouse;         // smoothed cursor, disc coordinates (-1..1, y down)
    vec2 click;         // where the last click landed
    vec4 contentA;      // where the picture sits inside the texture: x, y, width, height (0..1)
    vec4 contentB;
    vec4 ring;          // colour of the dissolve's leading edge
};
layout(binding = 1) uniform sampler2D texA0;    // channel A, playing
layout(binding = 2) uniform sampler2D texA1;    // channel A, restarted copy
layout(binding = 3) uniform sampler2D texB0;
layout(binding = 4) uniform sampler2D texB1;

float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

// The picture, scaled to fill the circle and nudged a little against the cursor for depth.
vec3 frame(vec2 uv, float asp, vec4 content, float loopMix, int ch) {
    vec2 p = (uv + mouse * 0.018 * hover) / 1.05;                   // a little zoom keeps the nudge inside the picture
    vec2 q = p * 0.5 + 0.5;
    if (asp > 1.0) q.x = 0.5 + (q.x - 0.5) / asp; else q.y = 0.5 + (q.y - 0.5) * asp;
    float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
    vec2 t = content.xy + clamp(q, 0.0, 1.0) * content.zw;
    vec3 a = ch == 0 ? texture(texA0, t).rgb : texture(texB0, t).rgb;
    if (loopMix > 0.001) {
        vec3 b = ch == 0 ? texture(texA1, t).rgb : texture(texB1, t).rgb;
        a = mix(a, b, loopMix);
    }
    return a * inside;
}

void main() {
    vec2 uv = qt_TexCoord0 * 2.0 - 1.0;          // the disc is the unit circle, y points down
    float r = length(uv);
    float px = 2.0 / res;
    float edge = 1.0 - smoothstep(1.0 - px * 1.5, 1.0, r);
    if (edge <= 0.0) { fragColor = vec4(0.0); return; }

    vec3 col = frame(uv, aspectA, contentA, loopA, 0);
    if (blend > 0.001) {
        // Pixel dissolve: blocks of about 1/48 of the disc flip one by one, nearest the click first,
        // each over a short soft band, so the change reads as a smooth fade made of pixels.
        float dd = length(uv - click);
        float front = blend * 3.2;
        float n = hash21(floor(qt_TexCoord0 * 48.0));
        float m = smoothstep(0.0, 0.45, (front - dd) - n * 0.6);
        if (m > 0.0) col = mix(col, frame(uv, aspectB, contentB, loopB, 1), m);
        float edgeBand = abs(dd - (front - 0.35)) - px * 1.4;
        col = mix(col, ring.rgb, clamp(0.5 - edgeBand / px, 0.0, 1.0) * (1.0 - blend) * 0.9);
    }
    fragColor = vec4(col * edge, edge) * qt_Opacity;
}
