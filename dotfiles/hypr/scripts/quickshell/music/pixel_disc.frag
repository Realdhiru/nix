#version 440
// Record animation: a 3D scene drawn as pixel art.
//
// The scene is ray-marched here and drawn into a low-resolution texture that QML scales up
// without smoothing, so every pixel stays sharp. Shading is cut into a few palette steps with
// an ordered dither, and silhouettes get a dark outline.
//
//  - a solid that morphs between sphere, torus, rounded cube and octahedron while it twists
//  - two gyroscope rings and four satellites orbiting it
//  - a perspective grid floor with light pulses
//  - stars streaming toward the viewer, and a watch-face rim with a sweeping marker
//
// Compile after any change:  qsb --qt6 -o pixel_disc.frag.qsb pixel_disc.frag
//
// Colours come from the theme: p0..p5 are palette steps from shadow to highlight.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    vec4 p0;
    vec4 p1;
    vec4 p2;
    vec4 p3;
    vec4 p4;
    vec4 p5;
};

const float PI = 3.14159265;
const float TAU = 6.2831853;
const float SC = 1.35;          // size of the solid
const float BOUND = 2.05;       // everything but the floor and stars fits in this sphere
const float FLOOR_Y = -1.75;
const float TANF = 0.62;        // field of view

float gMat;                     // what map() was closest to: 0 solid, 1 ring, 2 satellite
mat3 gO, gR1, gR2;
vec3 gSat0, gSat1, gSat2, gSat3;
float gW0, gW1, gW2, gW3, gTwist, gDisp, gRR1, gRR2;

mat3 rotX(float a) { float c = cos(a), s = sin(a); return mat3(1.0, 0.0, 0.0, 0.0, c, s, 0.0, -s, c); }
mat3 rotY(float a) { float c = cos(a), s = sin(a); return mat3(c, 0.0, -s, 0.0, 1.0, 0.0, s, 0.0, c); }
mat3 rotZ(float a) { float c = cos(a), s = sin(a); return mat3(c, s, 0.0, -s, c, 0.0, 0.0, 0.0, 1.0); }
mat3 rotM(float ax, float ay, float az) { return rotZ(az) * rotY(ay) * rotX(ax); }

float osc(float t, float period, float ph) { return 0.5 + 0.5 * sin(t * TAU / period + ph); }
float hash1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float b2(float x, float y) { return 2.0 * x + 3.0 * y - 4.0 * x * y; }
float bayer4(vec2 p) {                      // 4x4 ordered dither, 0..1
    vec2 q = mod(floor(p), 4.0);
    vec2 lo = mod(q, 2.0), hi = floor(q / 2.0);
    return (4.0 * b2(lo.x, lo.y) + b2(hi.x, hi.y) + 0.5) / 16.0;
}
vec3 pal(int i) {
    if (i <= 0) return p0.rgb;
    if (i == 1) return p1.rgb;
    if (i == 2) return p2.rgb;
    if (i == 3) return p3.rgb;
    if (i == 4) return p4.rgb;
    return p5.rgb;
}

float map(vec3 p) {
    float rp = length(p);
    gMat = 0.0;
    float best;
    if (rp > 1.95) best = rp - 1.5;
    else {
        vec3 q = gO * p / SC;
        float k = gTwist * q.y, c = cos(k), s = sin(k);
        q.xz = vec2(c * q.x - s * q.z, s * q.x + c * q.z);
        float dS = length(q) - 0.85;
        float tq = length(q.xz) - 0.7;
        float dT = length(vec2(tq, q.y)) - 0.27;
        vec3 b = abs(q) - 0.5;
        float dB = length(max(b, 0.0)) + min(max(b.x, max(b.y, b.z)), 0.0) - 0.15;
        vec3 a = abs(q);
        float dO = (a.x + a.y + a.z - 0.95) * 0.577;
        best = (gW0 * dS + gW1 * dT + gW2 * dB + gW3 * dO + gDisp * sin(5.0 * (q.x + q.y * 0.7) + time * 1.4)) * 0.8 * SC;
    }
    vec3 r = gR1 * p;
    float dr = length(vec2(length(r.xz) - gRR1, r.y)) - 0.05;
    if (dr < best) { best = dr; gMat = 1.0; }
    r = gR2 * p;
    dr = length(vec2(length(r.xz) - gRR2, r.y)) - 0.045;
    if (dr < best) { best = dr; gMat = 1.0; }
    float ds = length(p - gSat0) - 0.11; if (ds < best) { best = ds; gMat = 2.0; }
    ds = length(p - gSat1) - 0.11; if (ds < best) { best = ds; gMat = 2.0; }
    ds = length(p - gSat2) - 0.11; if (ds < best) { best = ds; gMat = 2.0; }
    ds = length(p - gSat3) - 0.11; if (ds < best) { best = ds; gMat = 2.0; }
    return best;
}

vec3 satPos(float t, float i) {
    float ang = t * (0.35 + 0.17 * i) * (mod(i, 2.0) > 0.5 ? -1.0 : 1.0) + i * 1.7;
    float orad = 1.3 + 0.22 * i, tilt = 0.5 + 0.55 * i;
    return vec3(cos(ang) * orad, sin(ang) * orad * sin(tilt), sin(ang) * orad * cos(tilt));
}

void main() {
    float t = time;
    vec2 uv = qt_TexCoord0 * 2.0 - 1.0;          // the disc is the unit circle, y points down
    float r = length(uv);
    vec2 pix = qt_TexCoord0 * float(128);          // pixel grid of the low-res layer
    float bay = bayer4(pix);
    if (r > 1.0) { fragColor = vec4(0.0); return; }
    float ang = atan(uv.y, uv.x);

    // ---- rim: a dial with 60 ticks and a marker sweeping round it --------------------------
    if (r > 0.9) {
        float k = ang / TAU * 60.0;
        float f = abs(fract(k) - 0.5);
        float major = mod(floor(k + 60.0), 5.0) < 0.5 ? 1.0 : 0.0;
        float inner = mix(0.95, 0.915, major);
        vec3 col = vec3(0.0); float al = 0.0;
        if (f < 0.2 && r > inner && r < 0.985) {
            float sweep = fract((ang / TAU) - t * 0.04);
            float tail = pow(1.0 - sweep, 4.0);                 // bright just behind the marker
            int lv = tail > 0.55 ? 5 : (tail > 0.25 ? 3 : (major > 0.5 ? 2 : 1));
            col = pal(lv); al = 1.0;
        }
        fragColor = vec4(col * al, al) * qt_Opacity;
        return;
    }

    // ---- scene set-up: everything is a smooth function of t ------------------------------
    float dist = 3.6 + 0.45 * sin(t * 0.071);
    float yaw = t * 0.05 + 0.5 * sin(t * 0.031), pitch = 0.3 + 0.15 * sin(t * 0.043 + 1.0);
    vec3 ro = vec3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist;
    vec3 fw = -ro / dist;
    vec3 rt = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(rt, fw);
    vec3 rd = normalize(fw + rt * (uv.x * TANF) + up * (-uv.y * TANF));

    float a0 = osc(t, 29.0, 0.0), a1 = osc(t, 41.0, 2.0), a2 = osc(t, 53.0, 4.0), a3 = osc(t, 37.0, 1.0);
    a0 = a0 * a0 * a0; a1 = a1 * a1 * a1; a2 = a2 * a2 * a2; a3 = a3 * a3 * a3;
    float sum = a0 + a1 + a2 + a3 + 0.02;
    gW0 = a0 / sum; gW1 = a1 / sum; gW2 = a2 / sum; gW3 = a3 / sum;
    gTwist = 0.9 * sin(t * 0.09) + 0.2;
    gDisp = 0.03 + 0.05 * osc(t, 23.0, 0.5);
    gO = rotM(t * 0.19, t * 0.13 + 1.0, t * 0.09);
    gR1 = rotM(1.1 * sin(t * 0.08), t * 0.21, 0.6 * sin(t * 0.05 + 1.0));
    gR2 = rotM(0.7 + t * 0.11, -t * 0.16, sin(t * 0.07));
    gRR1 = 1.45 + 0.1 * sin(t * 0.17); gRR2 = 1.85 + 0.08 * sin(t * 0.13 + 2.0);
    gSat0 = satPos(t, 0.0); gSat1 = satPos(t, 1.0); gSat2 = satPos(t, 2.0); gSat3 = satPos(t, 3.0);

    // The light circles the scene but is pulled toward the camera, so the visible side is lit.
    float la = t * 0.31;
    vec3 L = normalize(vec3(cos(la) * 0.8 + ro.x / dist * 0.9, 0.75 + 0.3 * sin(t * 0.11) + ro.y / dist * 0.5, sin(la) * 0.8 + ro.z / dist * 0.9));

    // ---- march the solid, rings and satellites -----------------------------------------
    bool hit = false; float th = 0.0; int steps = 0;
    float bb = dot(ro, rd), disc = bb * bb - (dist * dist - BOUND * BOUND);
    if (disc > 0.0) {
        float sq = sqrt(disc), tt = max(-bb - sq, 0.0), tf = -bb + sq;
        for (int i = 0; i < 64; i++) {
            float d = map(ro + rd * tt);
            steps = i;
            if (d < 0.004 + tt * 0.0015) { hit = true; th = tt; break; }
            tt += d;
            if (tt > tf) break;
        }
    }

    // ---- floor grid under the scene, cut to a round pad -------------------------------------
    float fl = -1.0; vec2 fxz = vec2(0.0);
    if (rd.y < -0.01) {
        float tfl = (FLOOR_Y - ro.y) / rd.y;
        if (tfl > 0.0 && tfl < 22.0 && (!hit || tfl < th)) {
            fxz = ro.xz + rd.xz * tfl;
            if (dot(fxz, fxz) < 56.0) fl = tfl;
        }
    }

    vec3 col = vec3(0.0); float al = 0.0;
    if (hit) {
        vec3 p = ro + rd * th; float mat = gMat; float e = 0.01;
        vec3 n = normalize(vec3(map(p + vec3(e, -e, -e)) * vec3(1.0, -1.0, -1.0)
                              + map(p + vec3(-e, -e, e)) * vec3(-1.0, -1.0, 1.0)
                              + map(p + vec3(-e, e, -e)) * vec3(-1.0, 1.0, -1.0)
                              + map(p + vec3(e, e, e))));
        float ndl = dot(n, L);
        float diff = ndl * 0.5 + 0.5; diff *= diff;                           // wrapped light
        float fillL = (-(n.x * L.z - n.z * L.x) * 0.5 + 0.5); fillL = fillL * fillL * 0.25;
        float ndv = max(-dot(n, rd), 0.0);
        float rim = pow(1.0 - ndv, 3.0);
        float sp = pow(max(dot(n, normalize(L - rd)), 0.0), 60.0);
        float fog = clamp(exp(-(th - 1.8) * 0.2), 0.3, 1.0);
        float ao = 1.0 - float(steps) / 64.0 * 0.45;
        float lum = (0.08 + 0.62 * diff + fillL + 0.3 * rim) * fog * ao * 0.92;
        float q = clamp(lum + (bay - 0.5) * 0.2, 0.0, 0.999);
        int li = int(q * 5.0);                                                 // steps 0..4; the top step is kept for glints
        if (mat < 0.5) col = pal(li);
        else if (mat < 1.5) col = pal(max(li, 2));                                  // rings stay off the darkest step
        else col = pal(li < 3 ? 4 : 5);                                        // satellites are bright
        if (ndv < 0.2 && mat < 1.5) col = pal(0);                              // outline
        if (sp > 0.6) col = pal(5);
        al = 1.0;
    } else if (fl > 0.0) {
        vec2 g = abs(fract(fxz + 0.5) - 0.5);
        float lw = 0.05 + fl * 0.006;
        if (g.x < lw || g.y < lw) {
            float far = exp(-fl * 0.15);
            float edge = 1.0 - smoothstep(5.0, 7.5, length(fxz));
            float wave = 0.5 + 0.5 * sin(fl * 1.3 - t * 2.2 + atan(fxz.y, fxz.x) * 2.0);
            float v = (0.3 + 0.55 * wave) * far * edge;
            float q = clamp(v + (bay - 0.5) * 0.25, 0.0, 0.999);
            if (q > 0.12) { col = pal(1 + int(q * 4.0)); al = 1.0; }
        }
    }

    // ---- stars: three layers of spokes, each star flying outward from the centre -----------
    if (al < 0.5) {
        for (int l = 0; l < 3; l++) {
            float A = 36.0 + 18.0 * float(l);
            float k = ang / TAU * A + float(l) * 7.0;
            float sector = floor(k);
            float hh = hash1(sector + 31.0 * float(l));
            float d = fract(hh * 7.0 + t * (0.03 + 0.04 * hh));
            float rs = 0.05 + 0.85 * d * d;
            if (abs(r - rs) < 0.008 + 0.012 * d && abs(fract(k) - 0.5) < 0.12) {
                col = pal(2 + int(d * 3.99)); al = 1.0;
            }
        }
    }

    // Fade out toward the dial; the fade is dithered so the edge stays pixel-sharp.
    if (r > 0.86 + (bay - 0.5) * 0.07) al = 0.0;
    fragColor = vec4(col * al, al) * qt_Opacity;
}
