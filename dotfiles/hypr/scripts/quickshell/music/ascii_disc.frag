#version 440
// Interlude scene: a round audio spectrum in pixel blocks. 64 bars (32 bands, mirrored) grow outward from a ring
// as the music gets louder; a bigger block marks each bar's falling peak. Colour follows the distance from the
// centre along the wallpaper palette (dark ink on a light theme, light ink on a dark theme), never the loudness.
// reveal 0..1 turns the cells on from the click point.
//
// Compile after any change:  qsb --qt6 -o ascii_disc.frag.qsb ascii_disc.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float cells;        // blocks across the disc
    float reveal;       // 0..1
    float res;          // texture size in pixels
    float lightTheme;   // 1 on a light theme
    float time;         // seconds, advances while the scene is alive
    vec2 click;
    vec4 l0; vec4 l1; vec4 l2; vec4 l3; vec4 l4; vec4 l5; vec4 l6; vec4 l7;   // 32 band levels, 0..1
    vec4 k0; vec4 k1; vec4 k2; vec4 k3; vec4 k4; vec4 k5; vec4 k6; vec4 k7;   // 32 peak levels, 0..1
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
float pick(vec4 a, vec4 b, vec4 c, vec4 d, vec4 e, vec4 f, vec4 g, vec4 h, int i) {
    int j = i / 4;
    vec4 v = j == 0 ? a : j == 1 ? b : j == 2 ? c : j == 3 ? d : j == 4 ? e : j == 5 ? f : j == 6 ? g : h;
    return v[i - j * 4];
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

    float r = length(cuv);
    float u = fract(atan(cuv.y, cuv.x) / (2.0 * PI) + 0.25 + time * 0.012);    // 0..1 round the disc, drifting slowly
    float pos = (u < 0.5 ? u : 1.0 - u) * 2.0 * 31.0;               // mirrored: left and right halves match
    int i0 = int(floor(pos));
    int i1 = min(i0 + 1, 31);
    float f = smoothstep(0.0, 1.0, fract(pos));                     // blend neighbouring bands: a smooth outline, no steps
    float L = mix(pick(l0, l1, l2, l3, l4, l5, l6, l7, i0), pick(l0, l1, l2, l3, l4, l5, l6, l7, i1), f);
    float P = mix(pick(k0, k1, k2, k3, k4, k5, k6, k7, i0), pick(k0, k1, k2, k3, k4, k5, k6, k7, i1), f);
    float e = dot(l0 + l1 + l2 + l3 + l4 + l5 + l6 + l7, vec4(1.0)) / 32.0;            // overall energy: 0 when silent
    float live = smoothstep(0.0, 0.05, e);
    // lift quiet bands and keep a slow swell going while there is sound, so the disc stays full
    float swell = 0.06 * (1.0 + sin(u * 6.2831853 * 3.0 + time * 0.5) * 0.7 + sin(u * 6.2831853 * 5.0 - time * 0.33) * 0.3) * live;
    L = clamp(pow(L, 0.75) * 1.25 + swell, 0.0, 1.0);
    P = clamp(pow(P, 0.75) * 1.25 + swell, 0.0, 1.0);
    float r0 = 0.12, span = 0.85, c1 = 1.0 / cells;

    // block size follows the level continuously, so the tips grow and shrink instead of switching on and off
    float body = r >= r0 ? clamp((r0 + L * span - r) / c1 + 0.5, 0.0, 1.0) : 0.0;
    float peak = P > 0.03 ? 1.0 - clamp(abs(r - (r0 + P * span)) / (c1 * 1.2), 0.0, 1.0) : 0.0;
    float ringDot = step(abs(r - (r0 - 0.05)), c1 * 0.5);          // a quiet ring of dots marks where the bars start
    float half_ = max(0.34 * body, 0.42 * peak);
    // dust: small dots that swell and fade one by one, more of them the louder it is
    float dph = fract(time * 0.16 + hash(cell + 3.7));
    float dust = step(hash(cell + 9.1), 0.07 + 0.22 * e * 4.0) * sin(dph * PI) * step(r, 0.97);
    bool isDust = half_ < 0.05 && dust > 0.05 && live > 0.0;
    if (isDust) half_ = 0.05 + 0.2 * dust * live;
    if (half_ < 0.05) half_ = ringDot * 0.12;
    if (half_ < 0.05) { fragColor = vec4(0.0); return; }

    vec2 q = (floor(fract((uv * 0.5 + 0.5) * cells) * 8.0) + 0.5) / 8.0 - 0.5;
    if (max(abs(q.x), abs(q.y)) > half_) { fragColor = vec4(0.0); return; }

    float c = clamp((r - r0) / span, 0.0, 1.0);
    vec3 rgb = lightTheme > 0.5 ? ramp(0.5 + c * 2.6) : ramp(4.4 - c * 2.8);
    float al = isDust ? 0.7 : (max(body, peak) < 0.1 ? 0.45 : 1.0);
    fragColor = vec4(rgb * al, al) * edge * qt_Opacity * smoothstep(0.3, 0.7, t);
}
