#version 440
// Interlude for the music widget record: four generated cyber scenes in the wallpaper palette, drawn
// as pixels on a transparent background. One plays after the last clip, before the first clip returns.
// All of them follow the mouse (see MusicPopup.qml).
//   0 neon horizon grid   1 radar   2 node network   3 circuit traces
// Compile after any change:  qsb --qt6 -o generated.frag.qsb generated.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    float theme;        // scene 0..3
    float hover;        // 0..1, eased in QML
    float clickT;       // seconds since the last click (20 when none)
    float res;          // texture size in pixels
    float speed;        // cursor speed, 0..1
    vec2 mouse;         // smoothed cursor, disc coordinates (-1..1, y down)
    vec2 click;         // where the last click landed
    vec4 p0; vec4 p1; vec4 p2; vec4 p3; vec4 p4; vec4 p5;   // wallpaper palette, dark to light
    vec4 a1;            // accent
};

const float PI = 3.14159265;
const float TAU = 6.2831853;
const float CELLS = 120.0;       // pixel grid across the disc

float hash(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float hash2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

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
// glow of a thin feature: sharp core plus a soft halo, in pixels so it stays crisp on the grid
float core(float d, float w) { return 1.0 - smoothstep(0.0, w, d); }
float halo(float d, float k) { return exp(-d * k); }
float segd(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
}
vec4 add(vec3 c, float k) { return vec4(c * k, k); }

// 0: neon horizon grid with a striped sun; the vanishing point and horizon follow the mouse.
vec4 sceneGrid(vec2 q, vec2 m) {
    float h = 0.04 - m.y * 0.22;
    float vx = m.x * 0.35;
    vec4 c = vec4(0.0);
    if (q.y < h) {
        float dz = h - q.y;
        float z = 1.0 / dz;
        float u = (q.x - vx) * z * 3.0;
        float dx = abs(fract(u + 0.5) - 0.5) / (z * 3.0);                                  // distance to the nearest line running away from us
        float v = z * 0.35 - time * (0.35 + speed * 0.8);
        float dv = abs(fract(v + 0.5) - 0.5) * dz * dz / 0.35;                            // distance to the nearest line across
        float fade = smoothstep(0.03, 0.4, dz);
        float line = max(core(dx, 0.014 + dz * 0.03), core(dv, 0.012 + dz * 0.03));
        c += add(ramp(3.8), line * fade);
        c += add(ramp(2.6), halo(min(dx, dv), 30.0) * 0.16 * fade);
    }
    vec2 s = q - vec2(vx * 0.6, h + 0.3);
    float sun = 1.0 - smoothstep(0.30, 0.31, length(s));
    float band = step(0.0, sin((s.y + time * 0.04) * 38.0) + 0.9 + s.y * 3.2);
    if (q.y > h) c += add(mix(ramp(2.6), ramp(4.6), clamp(s.y * 1.8 + 0.5, 0.0, 1.0)), sun * band * 0.95);
    c += add(ramp(4.4), core(abs(q.y - h), 0.008) * 0.9);
    return c;
}

// 1: radar. The sweep speeds up when the cursor moves; a bright contact follows the cursor.
vec4 sceneRadar(vec2 q, vec2 m) {
    float r = length(q);
    float ang = atan(q.y, q.x);
    vec4 c = vec4(0.0);
    for (int i = 1; i <= 4; i++) c += add(ramp(2.2), core(abs(r - float(i) * 0.235), 0.007) * 0.5);
    c += add(ramp(2.2), core(abs(q.x), 0.005) * 0.35 * step(r, 0.94));
    c += add(ramp(2.2), core(abs(q.y), 0.005) * 0.35 * step(r, 0.94));
    float sw = time * (0.9 + speed * 2.5);
    float d = mod(sw - ang, TAU);
    c += add(ramp(3.4), exp(-d * 2.4) * step(r, 0.94) * 0.65);
    c += add(ramp(4.8), core(d * r, 0.01) * step(r, 0.94));
    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float a = hash(fi + 1.0) * TAU + time * 0.05 * (hash(fi + 7.0) - 0.5);
        float rr = 0.2 + 0.7 * hash(fi + 3.0);
        vec2 b = rr * vec2(cos(a), sin(a));
        float seen = exp(-mod(sw - a, TAU) * 1.1);
        c += add(ramp(4.4), core(length(q - b) - 0.018, 0.012) * (0.25 + 0.75 * seen));
    }
    vec2 mc = m;
    float ping = fract(time * 0.7);
    c += add(ramp(4.8), core(length(q - mc) - 0.022, 0.014) * hover);
    c += add(ramp(3.4), core(abs(length(q - mc) - ping * 0.18), 0.008) * (1.0 - ping) * hover);
    return c;
}

// 2: node network. Nodes drift; they lean toward the cursor, which links to the nearest ones.
vec4 sceneNet(vec2 q, vec2 m) {
    vec2 n[10];
    vec4 c = vec4(0.0);
    for (int i = 0; i < 10; i++) {
        float fi = float(i);
        vec2 p = 0.72 * vec2(sin(time * (0.12 + 0.1 * hash(fi)) + fi * 2.1), cos(time * (0.1 + 0.1 * hash(fi + 5.0)) + fi * 1.7));
        vec2 t = m - p;
        p += t * 0.35 * hover * exp(-dot(t, t) * 1.6);
        n[i] = p;
    }
    for (int i = 0; i < 10; i++) {
        float di = length(q - n[i]);
        c += add(ramp(4.6), core(di - 0.022, 0.012));
        c += add(ramp(3.0), halo(max(di - 0.02, 0.0), 22.0) * 0.18);
        float dm = length(n[i] - m);
        float lm = hover * smoothstep(0.75, 0.2, dm);
        if (lm > 0.0) c += add(ramp(4.2), core(segd(q, n[i], m), 0.009) * lm);
        for (int j = i + 1; j < 10; j++) {
            float dd = length(n[i] - n[j]);
            if (dd < 0.7) c += add(ramp(2.8), core(segd(q, n[i], n[j]), 0.006) * (1.0 - dd / 0.7) * 0.8);
        }
    }
    c += add(ramp(4.8), core(length(q - m) - 0.012, 0.01) * hover);
    return c;
}

// 3: circuit traces. Pulses run along the traces away from the cursor, or from the last click.
vec4 sceneCircuit(vec2 q, vec2 m) {
    float cell = 0.2;
    vec2 id = floor(q / cell);
    vec2 f = fract(q / cell) - 0.5;
    float hsh = hash2(id);
    float horiz = step(0.5, hash2(id + 11.0));
    vec2 centre = (id + 0.5) * cell;
    float line = horiz > 0.5 ? abs(f.y) : abs(f.x);
    float along = horiz > 0.5 ? f.x : f.y;
    float on = step(0.25, hsh);
    vec4 c = add(ramp(3.4), core(line * cell, 0.008) * on * 0.75);
    vec2 origin = clickT < 3.0 ? click : (hover > 0.05 ? m : vec2(sin(time * 0.3) * 0.5, cos(time * 0.23) * 0.5));
    float wave = sin(length(centre - origin) * 9.0 - time * 3.0);
    float pulse = smoothstep(0.3, 0.9, wave) * on;
    c += add(ramp(4.6), core(line * cell, 0.011) * pulse);
    float node = step(0.7, hsh) * on;
    c += add(ramp(4.0), core(length(f * cell) - 0.02, 0.012) * node * (0.5 + 0.5 * pulse));
    c += add(ramp(3.0), core(abs(along * cell) - 0.07, 0.006) * on * 0.0);
    return c;
}

void main() {
    vec2 uv = qt_TexCoord0 * 2.0 - 1.0;
    float r = length(uv);
    float px = 2.0 / res;
    float edge = 1.0 - smoothstep(1.0 - px * 1.5, 1.0, r);
    if (edge <= 0.0) { fragColor = vec4(0.0); return; }
    vec2 g = (floor((uv * 0.5 + 0.5) * CELLS) + 0.5) / CELLS * 2.0 - 1.0;     // pixel grid
    vec2 q = vec2(g.x, -g.y);
    vec2 m = vec2(mouse.x, -mouse.y);
    int s = int(theme + 0.5);
    vec4 c;
    if (s == 1) c = sceneRadar(q, m);
    else if (s == 2) c = sceneNet(q, m);
    else if (s == 3) c = sceneCircuit(q, m);
    else c = sceneGrid(q, m);
    c = clamp(c, 0.0, 1.0);
    fragColor = c * edge * qt_Opacity;
}
