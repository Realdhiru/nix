#version 440
// Interlude for the music widget record: four lit 3D scenes in the wallpaper palette on a transparent
// background. One plays after the last clip, before the first clip returns. All follow the mouse.
//   0 gyroscope (three thick rings round a core)   1 metaballs   2 square tunnel   3 crystal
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
    float reveal;       // 0..1: how far the scene has wiped in (from the click)
    vec2 mouse;         // smoothed cursor, disc coordinates (-1..1, y down)
    vec2 click;         // where the last click landed
    vec4 p0; vec4 p1; vec4 p2; vec4 p3; vec4 p4; vec4 p5;   // wallpaper palette, dark to light
    vec4 a1;            // accent
};

const float PI = 3.14159265;
vec2 gM;                 // cursor, y up
float gPulse;            // 0..1 after a click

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
vec3 rotX(vec3 p, float a) { float c = cos(a), s = sin(a); return vec3(p.x, c * p.y - s * p.z, s * p.y + c * p.z); }
vec3 rotY(vec3 p, float a) { float c = cos(a), s = sin(a); return vec3(c * p.x + s * p.z, p.y, -s * p.x + c * p.z); }
vec3 rotZ(vec3 p, float a) { float c = cos(a), s = sin(a); return vec3(c * p.x - s * p.y, s * p.x + c * p.y, p.z); }
float smin(float a, float b, float k) { float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0); return mix(b, a, h) - k * h * (1.0 - h); }
float sdTorus(vec3 p, vec2 t) { return length(vec2(length(p.xz) - t.x, p.y)) - t.y; }
float sdOcta(vec3 p, float s) { p = abs(p); return (p.x + p.y + p.z - s) * 0.57735027; }

float gMat;              // which part of the object was nearest (for colour)

// the cursor turns every solid object
vec3 turn(vec3 p) { p = rotY(p, gM.x * 1.3); return rotX(p, -gM.y * 1.0); }

float mapGyro(vec3 p) {
    p = turn(p);
    float k = 1.0 + 0.05 * gPulse;
    float r1 = sdTorus(rotX(p, time * 0.7), vec2(0.95 * k, 0.085));
    float r2 = sdTorus(rotX(rotZ(p, time * 0.6), 1.25), vec2(0.72 * k, 0.085));
    float r3 = sdTorus(rotZ(rotY(p, time * 0.9), 1.5708), vec2(0.5 * k, 0.08));
    float core = length(p) - (0.2 + 0.03 * sin(time * 3.0) + 0.05 * gPulse);
    float d = min(min(r1, r2), min(r3, core));
    gMat = d == core ? 3.0 : (d == r1 ? 0.0 : (d == r2 ? 1.0 : 2.0));
    return d;
}
float mapBlobs(vec3 p) {
    float d = 1e3;
    vec3 mp = vec3(gM * 0.9, 0.0);
    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        vec3 c = 0.62 * vec3(sin(time * (0.5 + 0.13 * fi) + fi * 1.7), cos(time * (0.43 + 0.11 * fi) + fi * 2.3), 0.6 * sin(time * (0.37 + 0.1 * fi) + fi * 3.1));
        c += (mp - c) * (0.22 + 0.5 * step(float(i), 0.5)) * hover;
        d = smin(d, length(p - c) - (0.26 + 0.03 * gPulse), 0.42);
    }
    gMat = 0.0;
    return d;
}
float mapCrystal(vec3 p) {
    p = turn(p);
    float s = 0.68 + 0.05 * gPulse;
    float a = sdOcta(rotY(p, time * 0.5), s);
    float b = sdOcta(rotY(rotX(p, 0.9), -time * 0.4), s * 0.82);
    float d = min(a, b);
    float sat = 1e3;
    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        vec3 q = rotY(p, time * 0.6 + fi * 1.0472) - vec3(1.02, 0.28 * sin(time + fi * 2.0), 0.0);
        sat = min(sat, sdOcta(rotX(q, time * 1.5), 0.17));
    }
    gMat = sat < d ? 2.0 : (a < b ? 0.0 : 1.0);
    return min(d, sat);
}
float mapScene(vec3 p, int s) {
    if (s == 0) return mapGyro(p);
    if (s == 1) return mapBlobs(p);
    return mapCrystal(p);
}
vec3 normalAt(vec3 p, int s) {
    vec2 e = vec2(0.002, -0.002);
    return normalize(e.xyy * mapScene(p + e.xyy, s) + e.yyx * mapScene(p + e.yyx, s) +
                     e.yxy * mapScene(p + e.yxy, s) + e.xxx * mapScene(p + e.xxx, s));
}

// A solid scene by ray marching: key light, rim light, specular and ambient occlusion, mapped onto the palette.
vec4 solid(vec2 uv, int s) {
    vec3 ro = vec3(0.0, 0.0, -3.1);
    vec3 rd = normalize(vec3(uv * 0.5, 1.0));
    float t = 0.0, dmin = 1e3, dEdge = 1e3;
    bool hit = false;
    for (int i = 0; i < 56; i++) {
        float d = mapScene(ro + rd * t, s);
        dEdge = min(dEdge, d / max(t, 0.1));
        dmin = min(dmin, d);
        if (d < 0.0012) { hit = true; break; }
        t += d;
        if (t > 6.0) break;
    }
    float px = 2.0 / res * 0.5;                                   // angle covered by one pixel
    if (!hit) {
        float cov = 1.0 - smoothstep(0.0, px * 1.5, dEdge);          // soft silhouette edge
        float glow = exp(-dmin * 7.0) * 0.28;
        vec3 edgeCol = ramp(3.4);
        float a = max(cov * 0.9, glow);
        return vec4(edgeCol * a, a);
    }
    vec3 p = ro + rd * t;
    float mat = gMat;
    vec3 n = normalAt(p, s);
    vec3 L = normalize(vec3(-0.55, 0.75, -0.65));
    float diff = max(dot(n, L), 0.0);
    float fres = pow(1.0 - max(dot(n, -rd), 0.0), 3.0);
    float spec = pow(max(dot(reflect(rd, n), L), 0.0), 40.0);
    float ao = 1.0;
    for (int i = 1; i <= 3; i++) { float h = 0.06 * float(i); ao -= (h - mapScene(p + n * h, s)) * (0.9 / float(i + 1)); }
    ao = clamp(ao, 0.25, 1.0);
    float back = max(dot(n, -L), 0.0);
    float x = 0.4 + diff * 2.9 * ao + 0.5 * ao + spec * 1.6 + mat * 0.2;
    vec3 col = ramp(x);
    col += ramp(4.7) * fres * 0.55 + ramp(3.0) * back * fres * 0.4;                 // rim light
    col = mix(col, ramp(1.0), clamp(0.5 - ao * 0.5, 0.0, 0.4));
    return vec4(col, 1.0);
}

// 2: square tunnel of thick bevelled frames flying toward you; the cursor steers it.
vec4 tunnel(vec2 uv) {
    vec2 c = uv - gM * 0.35 * (0.4 + 0.6 * hover);
    float r = max(abs(c.x), abs(c.y));
    float rr = max(r, 0.02);
    float z = 0.3 / rr;
    float f = fract(z * 0.9 - time * (0.5 + speed * 0.9));
    float band = smoothstep(0.0, 0.05, f) * (1.0 - smoothstep(0.34, 0.40, f));          // the frame
    float along = clamp(f / 0.37, 0.0, 1.0);                                            // 0 front edge .. 1 back edge of the frame
    float depthK = smoothstep(0.03, 0.7, r);                                            // far = small r
    float side = abs(c.x) > abs(c.y) ? 1.0 : 0.0;
    float lit = 0.5 + 0.5 * (1.0 - along) + 0.25 * side;                                 // bevel: the front edge catches the light
    vec3 col = ramp(0.6 + 2.6 * lit * (0.35 + 0.65 * depthK));
    col += ramp(4.8) * pow(1.0 - along, 6.0) * 0.5 * depthK;
    float fade = 1.0 - smoothstep(0.8, 1.3, r);
    float a = band * smoothstep(0.02, 0.18, r) * fade;
    float gl = (1.0 - band) * smoothstep(0.03, 0.4, r) * 0.07;
    return vec4(col * a + ramp(2.2) * gl, clamp(a + gl, 0.0, 1.0));
}

// Change wipe: a soft-edged circle grows from the click point; inside it the new picture shows. t = 0..1.
// Returns the revealed share (0..1) and, in rimOut, a thin highlight along the moving edge.
float wipe(vec2 uv, vec2 origin, float t, out float rimOut) {
    float e = t * 2.6 - 0.1;
    float d = length(uv - origin);
    rimOut = exp(-pow((d - e) * 16.0, 2.0)) * sin(3.14159265 * clamp(t, 0.0, 1.0));
    return 1.0 - smoothstep(e - 0.12, e + 0.12, d);
}

void main() {
    vec2 uv = qt_TexCoord0 * 2.0 - 1.0;
    float r = length(uv);
    float px = 2.0 / res;
    float edge = 1.0 - smoothstep(1.0 - px * 1.5, 1.0, r);
    if (edge <= 0.0) { fragColor = vec4(0.0); return; }
    vec2 q = vec2(uv.x, -uv.y);
    gM = vec2(mouse.x, -mouse.y) * (0.35 + 0.65 * hover);
    gPulse = exp(-clickT * 3.0);
    int s = int(theme + 0.5);
    vec4 c = s == 2 ? tunnel(q) : solid(q, s);
    float rim;
    float m = reveal < 0.999 ? wipe(uv, click, reveal, rim) : 1.0;
    if (reveal < 0.999) c = c * m + vec4(ramp(4.8) * rim * 0.22, rim * 0.22) * (reveal > 0.001 ? 1.0 : 0.0);
    fragColor = clamp(c, 0.0, 1.0) * edge * qt_Opacity;
}
