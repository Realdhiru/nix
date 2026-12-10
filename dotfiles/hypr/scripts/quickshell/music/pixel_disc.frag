#version 440
// Record animation: pixel-art themes drawn on the GPU.
//
// Everything is procedural (no images, nothing from the network). The shader renders into a
// 128x128 texture that QML scales up without smoothing, so every pixel stays sharp.
//
// Themes (picked in QML, a click moves to the next one with a dissolve that spreads from the
// click):  0 orbit (3D scene)   1 chibi dancer   2 neko   3 koi pond   4 sakura night
//          5 neon rain city     6 mecha eye      7 kitsune mask
//
// Mouse: the characters look at the cursor, and on top of every theme runs one of eight cursor
// effects (QML picks them from a shuffled bag and gives each run its own random seed).
//
// Compile after any change:  qsb --qt6 -o pixel_disc.frag.qsb pixel_disc.frag
//
// Colours come from the theme: p0..p5 run from shadow to highlight, a1 and a2 are accents.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    float theme;        // theme shown where the transition has not reached yet
    float theme2;       // theme arriving
    float blend;        // transition progress 0..1
    float hover;        // 0..1, eased in QML
    float fxId;         // which cursor effect
    float fxT;          // seconds since that effect started
    float fxSeed;       // 0..1, new for every run
    vec2 mouse;         // cursor in disc coordinates (-1..1, y down)
    vec2 click;         // where the last click landed
    vec4 tr0; vec4 tr1; vec4 tr2; vec4 tr3; vec4 tr4; vec4 tr5; vec4 tr6; vec4 tr7;   // cursor trail: xy, age, alive
    vec4 p0; vec4 p1; vec4 p2; vec4 p3; vec4 p4; vec4 p5;
    vec4 a1;
    vec4 a2;
};

const float PI = 3.14159265;
const float TAU = 6.2831853;
const float PX = 2.0 / 128.0;   // one pixel of the low-res texture, in disc units

float gBay;                     // dither threshold of this pixel
vec2 gM;                        // cursor, y up
float gH;                       // hover strength

vec3 pal(int i) {
    if (i <= 0) return p0.rgb;
    if (i == 1) return p1.rgb;
    if (i == 2) return p2.rgb;
    if (i == 3) return p3.rgb;
    if (i == 4) return p4.rgb;
    return p5.rgb;
}

vec3 A1() { return a1.rgb; }
vec3 A2() { return a2.rgb; }

float hash1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float tri(float x) { return abs(fract(x) - 0.5) * 2.0; }
float b2(float x, float y) { return 2.0 * x + 3.0 * y - 4.0 * x * y; }
float bayer4(vec2 p) {
    vec2 q = mod(floor(p), 4.0);
    vec2 lo = mod(q, 2.0), hi = floor(q / 2.0);
    return (4.0 * b2(lo.x, lo.y) + b2(hi.x, hi.y) + 0.5) / 16.0;
}

// ---- 2D shapes: negative inside ---------------------------------------------------------------
float sdCircle(vec2 p, float r) { return length(p) - r; }
float sdEll(vec2 p, vec2 r) { return (length(p / r) - 1.0) * min(r.x, r.y); }
float sdSeg(vec2 p, vec2 a, vec2 b, float r) {
    vec2 pa = p - a, ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0)) - r;
}
float sdBox(vec2 p, vec2 b) { vec2 d = abs(p) - b; return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0); }
float sdTri(vec2 p, vec2 p0_, vec2 p1_, vec2 p2_) {
    vec2 e0 = p1_ - p0_, e1 = p2_ - p1_, e2 = p0_ - p2_;
    vec2 v0 = p - p0_, v1 = p - p1_, v2 = p - p2_;
    vec2 pq0 = v0 - e0 * clamp(dot(v0, e0) / dot(e0, e0), 0.0, 1.0);
    vec2 pq1 = v1 - e1 * clamp(dot(v1, e1) / dot(e1, e1), 0.0, 1.0);
    vec2 pq2 = v2 - e2 * clamp(dot(v2, e2) / dot(e2, e2), 0.0, 1.0);
    float s = sign(e0.x * e2.y - e0.y * e2.x);
    vec2 d = min(min(vec2(dot(pq0, pq0), s * (v0.x * e0.y - v0.y * e0.x)),
                     vec2(dot(pq1, pq1), s * (v1.x * e1.y - v1.y * e1.x))),
                     vec2(dot(pq2, pq2), s * (v2.x * e2.y - v2.y * e2.x)));
    return -sqrt(d.x) * sign(d.y);
}
float sdHeart(vec2 p, float s) {
    p /= s;
    return min(min(length(p - vec2(-0.5, 0.35)) - 0.55, length(p - vec2(0.5, 0.35)) - 0.55),
               sdTri(p, vec2(-1.02, 0.18), vec2(1.02, 0.18), vec2(0.0, -1.1))) * s;
}
float sdPlus(vec2 p, float arm, float w) { p = abs(p); return min(max(p.x - arm, p.y - w), max(p.x - w, p.y - arm)); }

// Draw a shape with a one-pixel outline, or flat.
void shape(inout vec4 c, float d, vec3 fill, vec3 line) {
    if (d < PX * 1.1) c = vec4(line, 1.0);
    if (d < 0.0) c = vec4(fill, 1.0);
}
void flat_(inout vec4 c, float d, vec3 fill) { if (d < 0.0) c = vec4(fill, 1.0); }

// ================================================================================================
// Theme 0: orbit. A ray-marched solid that morphs, gyroscope rings, satellites, a grid floor, stars.
// ================================================================================================
const float SC = 1.35, BOUND = 2.05, FLOOR_Y = -1.75, TANF = 0.62;
float gMat;
mat3 gO, gR1, gR2;
vec3 gSat0, gSat1, gSat2, gSat3;
float gW0, gW1, gW2, gW3, gTwist, gDisp, gRR1, gRR2;

mat3 rotX(float a) { float c = cos(a), s = sin(a); return mat3(1.0, 0.0, 0.0, 0.0, c, s, 0.0, -s, c); }
mat3 rotY(float a) { float c = cos(a), s = sin(a); return mat3(c, 0.0, -s, 0.0, 1.0, 0.0, s, 0.0, c); }
mat3 rotZ(float a) { float c = cos(a), s = sin(a); return mat3(c, s, 0.0, -s, c, 0.0, 0.0, 0.0, 1.0); }
mat3 rotM(float ax, float ay, float az) { return rotZ(az) * rotY(ay) * rotX(ax); }
float osc(float t, float period, float ph) { return 0.5 + 0.5 * sin(t * TAU / period + ph); }

float mapOrbit(vec3 p, float t) {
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
        best = (gW0 * dS + gW1 * dT + gW2 * dB + gW3 * dO + gDisp * sin(5.0 * (q.x + q.y * 0.7) + t * 1.4)) * 0.8 * SC;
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

vec4 thOrbit(vec2 uv, float t) {
    float r = length(uv), ang = atan(uv.y, uv.x);
    float dist = 3.6 + 0.45 * sin(t * 0.071);
    float yaw = t * 0.05 + 0.5 * sin(t * 0.031) + gM.x * 0.35 * gH, pitch = 0.3 + 0.15 * sin(t * 0.043 + 1.0) + gM.y * 0.15 * gH;
    vec3 ro = vec3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist;
    vec3 fw = -ro / dist;
    vec3 rt = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(rt, fw);
    vec3 rd = normalize(fw + rt * (uv.x * TANF) + up * (-uv.y * TANF));

    float a0 = osc(t, 29.0, 0.0), a1_ = osc(t, 41.0, 2.0), a2_ = osc(t, 53.0, 4.0), a3 = osc(t, 37.0, 1.0);
    a0 = a0 * a0 * a0; a1_ = a1_ * a1_ * a1_; a2_ = a2_ * a2_ * a2_; a3 = a3 * a3 * a3;
    float sum = a0 + a1_ + a2_ + a3 + 0.02;
    gW0 = a0 / sum; gW1 = a1_ / sum; gW2 = a2_ / sum; gW3 = a3 / sum;
    gTwist = 0.9 * sin(t * 0.09) + 0.2;
    gDisp = 0.03 + 0.05 * osc(t, 23.0, 0.5);
    gO = rotM(t * 0.19, t * 0.13 + 1.0, t * 0.09);
    gR1 = rotM(1.1 * sin(t * 0.08), t * 0.21, 0.6 * sin(t * 0.05 + 1.0));
    gR2 = rotM(0.7 + t * 0.11, -t * 0.16, sin(t * 0.07));
    gRR1 = 1.45 + 0.1 * sin(t * 0.17); gRR2 = 1.85 + 0.08 * sin(t * 0.13 + 2.0);
    gSat0 = satPos(t, 0.0); gSat1 = satPos(t, 1.0); gSat2 = satPos(t, 2.0); gSat3 = satPos(t, 3.0);

    float la = t * 0.31;
    vec3 L = normalize(vec3(cos(la) * 0.8 + ro.x / dist * 0.9, 0.75 + 0.3 * sin(t * 0.11) + ro.y / dist * 0.5, sin(la) * 0.8 + ro.z / dist * 0.9));

    bool hit = false; float th = 0.0; int steps = 0;
    float bb = dot(ro, rd), disc = bb * bb - (dist * dist - BOUND * BOUND);
    if (disc > 0.0) {
        float sq = sqrt(disc), tt = max(-bb - sq, 0.0), tf = -bb + sq;
        for (int i = 0; i < 56; i++) {
            float d = mapOrbit(ro + rd * tt, t);
            steps = i;
            if (d < 0.004 + tt * 0.0015) { hit = true; th = tt; break; }
            tt += d;
            if (tt > tf) break;
        }
    }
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
        vec3 n = normalize(vec3(mapOrbit(p + vec3(e, -e, -e), t) * vec3(1.0, -1.0, -1.0)
                              + mapOrbit(p + vec3(-e, -e, e), t) * vec3(-1.0, -1.0, 1.0)
                              + mapOrbit(p + vec3(-e, e, -e), t) * vec3(-1.0, 1.0, -1.0)
                              + mapOrbit(p + vec3(e, e, e), t)));
        float ndl = dot(n, L);
        float diff = ndl * 0.5 + 0.5; diff *= diff;
        float fillL = (-(n.x * L.z - n.z * L.x) * 0.5 + 0.5); fillL = fillL * fillL * 0.25;
        float ndv = max(-dot(n, rd), 0.0);
        float rim = pow(1.0 - ndv, 3.0);
        float sp = pow(max(dot(n, normalize(L - rd)), 0.0), 60.0);
        float fog = clamp(exp(-(th - 1.8) * 0.2), 0.3, 1.0);
        float ao = 1.0 - float(steps) / 56.0 * 0.45;
        float lum = (0.08 + 0.62 * diff + fillL + 0.3 * rim) * fog * ao * 0.92;
        float q = clamp(lum + (gBay - 0.5) * 0.2, 0.0, 0.999);
        int li = int(q * 5.0);
        if (mat < 0.5) col = pal(li);
        else if (mat < 1.5) col = pal(max(li, 2));
        else col = pal(li < 3 ? 4 : 5);
        if (ndv < 0.2 && mat < 1.5) col = pal(0);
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
            float q = clamp(v + (gBay - 0.5) * 0.25, 0.0, 0.999);
            if (q > 0.12) { col = pal(1 + int(q * 4.0)); al = 1.0; }
        }
    }
    if (al < 0.5) {
        for (int l = 0; l < 3; l++) {
            float A = 36.0 + 18.0 * float(l);
            float k = ang / TAU * A + float(l) * 7.0;
            float hh = hash1(floor(k) + 31.0 * float(l));
            float d = fract(hh * 7.0 + t * (0.03 + 0.04 * hh));
            float rs = 0.05 + 0.85 * d * d;
            if (abs(r - rs) < 0.008 + 0.012 * d && abs(fract(k) - 0.5) < 0.12) { col = pal(2 + int(d * 3.99)); al = 1.0; }
        }
    }
    return vec4(col, al);
}

// ================================================================================================
// Theme 1: chibi dancer. Hops to a steady beat, twin tails swing, eyes follow the cursor.
// ================================================================================================
vec4 thChibi(vec2 q, float t) {
    vec4 c = vec4(0.0);
    vec3 OL = pal(0), SKIN = pal(5), HAIR = pal(2), DRESS = pal(4), IRIS = pal(3);
    float beat = t * 3.1416;                       // one hop per second
    float hop = abs(sin(beat));
    float bob = hop * 0.05, sw = sin(beat);

    // Stage: a banded disc with a floor shadow, and sparkles rising out of it.
    float stage = length(q) - 0.86;
    if (stage < 0.0) {
        float g = clamp(q.y * 0.45 + 0.5 + (gBay - 0.5) * 0.4, 0.0, 0.999);
        c = vec4(pal(1 + int(g * 3.0)), 1.0);
    }
    for (int i = 0; i < 8; i++) {
        float fi = float(i);
        vec2 sp = vec2((hash1(fi) * 2.0 - 1.0) * 0.7 + sin(t * 0.7 + fi) * 0.06, fract(t * 0.1 + hash1(fi + 9.0)) * 1.7 - 0.85);
        float tw = 0.5 + 0.5 * sin(t * 5.0 + fi * 2.0);
        if (mod(fi, 2.0) < 0.5) flat_(c, sdPlus(q - sp, 0.03 * (0.5 + tw), 0.011), pal(5));
        else flat_(c, sdHeart(q - sp, 0.018), A1());
    }
    flat_(c, sdEll(q - vec2(0.0, -0.64), vec2(0.3 - 0.03 * hop, 0.05)), pal(0));

    vec2 H = vec2(0.03 * sw, 0.17 + bob);
    float near = gH * smoothstep(1.0, 0.25, length(gM - H));
    float sing = max(smoothstep(0.55, 0.95, abs(sin(beat + 1.0))), near);

    // twin tails (behind everything)
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        vec2 A = H + vec2(fs * 0.28, 0.1);
        for (int k = 0; k < 5; k++) {
            float fk = float(k);
            vec2 P = A + vec2(fs * (0.05 * fk) + 0.04 * fk * sin(beat + fk * 0.9 + fs), -0.1 * fk);
            shape(c, sdCircle(q - P, 0.1 - 0.015 * fk), HAIR, OL);
        }
    }
    // hair behind the head
    shape(c, sdEll(q - H - vec2(0.0, -0.03), vec2(0.35, 0.34)), HAIR, OL);

    // legs, dress, arms
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        float stp = sin(beat + (fs > 0.0 ? 0.0 : PI));
        vec2 hip = vec2(fs * 0.06, -0.34 + bob), foot = vec2(fs * 0.075 + stp * 0.03, -0.58 + max(stp, 0.0) * 0.05);
        shape(c, sdSeg(q, hip, foot, 0.033), SKIN, OL);
        shape(c, sdEll(q - foot - vec2(fs * 0.01, -0.02), vec2(0.06, 0.035)), pal(1), OL);
    }
    shape(c, sdTri(q, vec2(-0.22, -0.4 + bob), vec2(0.22, -0.4 + bob), vec2(0.0, -0.04 + bob)), DRESS, OL);
    flat_(c, sdBox(q - vec2(0.0, -0.37 + bob), vec2(0.2, 0.012)), pal(5));
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        vec2 sh = vec2(fs * 0.1, -0.07 + bob);
        float raise = fs > 0.0 ? sin(beat) : cos(beat);
        float ang = 0.9 + 0.7 * raise;
        vec2 hand = sh + vec2(fs * cos(ang), sin(ang)) * 0.21;
        if (fs > 0.0 && near > 0.01) hand = mix(hand, sh + normalize(gM - sh) * 0.21 + vec2(0.0, 0.03 * sin(t * 12.0)), near);
        shape(c, sdSeg(q, sh, hand, 0.032), SKIN, OL);
        shape(c, sdCircle(q - hand, 0.042), SKIN, OL);
    }
    shape(c, sdCircle(q - vec2(0.0, -0.05 + bob), 0.035), A1(), OL);       // bow

    // head and face
    shape(c, sdCircle(q - H, 0.3), SKIN, OL);
    float blinkClock = t * 0.33;
    float closed = (fract(blinkClock) > 0.94 && hash1(floor(blinkClock)) > 0.25) ? 1.0 : 0.0;
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        vec2 E = H + vec2(fs * 0.115, -0.03);
        vec2 gz = clamp((gM - E) * 0.5, vec2(-0.022), vec2(0.022));
        float ey = 1.0 - 0.9 * closed;
        shape(c, sdEll(q - E, vec2(0.058, 0.082 * ey)), pal(0), OL);
        if (closed < 0.5) {
            flat_(c, sdEll(q - E - gz, vec2(0.046, 0.068)), IRIS);
            flat_(c, sdEll(q - E - gz * 1.2, vec2(0.024, 0.04)), pal(0));
            flat_(c, sdBox(q - E - gz - vec2(-0.017, 0.028), vec2(0.011)), pal(5));
            flat_(c, sdBox(q - E - gz - vec2(0.014, -0.025), vec2(0.007)), pal(5));
        }
        vec2 br = H + vec2(fs * 0.115, 0.075 + 0.02 * near);
        flat_(c, sdSeg(q, br - vec2(0.04, 0.0), br + vec2(0.04, 0.012 * fs * near), 0.008), OL);
        if ((gBay < 0.55 + 0.3 * near))
            flat_(c, sdEll(q - H - vec2(fs * 0.19, -0.1), vec2(0.045, 0.02)), A1());
    }
    vec2 M = H + vec2(0.0, -0.17);
    if (sing < 0.25) {
        float arc = abs(length(q - M - vec2(0.0, 0.04)) - 0.05) - 0.007;
        if (q.y < M.y + 0.02) flat_(c, arc, OL);
    } else {
        shape(c, sdEll(q - M, vec2(0.032, 0.014 + 0.03 * sing)), pal(0), OL);
        flat_(c, sdEll(q - M - vec2(0.0, -0.012 * sing), vec2(0.02, 0.012 * sing)), A1());
    }

    // hair in front: jagged bangs, side locks, a tuft
    float bangs = max(sdCircle(q - H, 0.315), (H.y + 0.1 + 0.075 * tri(q.x * 8.0 + 0.5)) - q.y);
    shape(c, bangs, HAIR, OL);
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        shape(c, sdSeg(q, H + vec2(fs * 0.29, 0.05), H + vec2(fs * 0.27, -0.2), 0.035), HAIR, OL);
    }
    shape(c, sdSeg(q, H + vec2(0.0, 0.3), H + vec2(0.06 + 0.03 * sin(t * 2.0), 0.43), 0.014), HAIR, OL);
    flat_(c, sdPlus(q - H - vec2(-0.2, 0.2), 0.035, 0.012), pal(5));       // hair clip
    return c;
}

// ================================================================================================
// Theme 2: neko. A cat on a rooftop under a big moon; ears, eyes and tail all follow the cursor.
// ================================================================================================
vec4 thNeko(vec2 q, float t) {
    vec4 c = vec4(0.0);
    vec3 OL = pal(0), FUR = pal(1), BELLY = pal(4), EYE = pal(5);
    float sky = clamp(q.y * 0.4 + 0.5 + (gBay - 0.5) * 0.4, 0.0, 0.999);
    if (length(q) < 0.86) c = vec4(pal(1 + int(sky * 2.0)), 1.0);
    for (int i = 0; i < 12; i++) {
        float fi = float(i);
        vec2 sp = vec2(hash1(fi) * 1.7 - 0.85, hash1(fi + 5.0) * 0.8 + 0.1);
        float tw = step(0.35, 0.5 + 0.5 * sin(t * 3.0 + fi * 4.0));
        if (tw > 0.5) flat_(c, sdPlus(q - sp, 0.02, 0.008), pal(5));
    }
    vec2 MO = vec2(0.36, 0.38);
    shape(c, sdCircle(q - MO, 0.3), pal(5), pal(4));
    flat_(c, sdCircle(q - MO - vec2(-0.1, 0.06), 0.05), pal(4));
    flat_(c, sdCircle(q - MO - vec2(0.08, -0.1), 0.035), pal(4));
    // roof
    float roof = sdBox(q - vec2(0.0, -0.78), vec2(1.0, 0.24));
    shape(c, roof, pal(0), pal(2));
    float tiles = step(0.5, fract((q.x + 0.5 * floor(q.y * 14.0)) * 9.0));
    if (roof < 0.0 && q.y > -0.7 && tiles > 0.5) flat_(c, roof, pal(1));

    float tw = gH * smoothstep(0.9, 0.3, length(gM - vec2(0.0, 0.1)));
    vec2 H = vec2(clamp(gM.x, -1.0, 1.0) * 0.03 * gH, 0.1 + 0.008 * sin(t * 1.6));
    // tail
    vec2 tp = vec2(0.24, -0.5);
    float ta = 0.2 + 0.25 * sin(t * (1.4 + 1.2 * tw));
    for (int k = 0; k < 9; k++) {
        float fk = float(k);
        ta += 0.2 + 0.18 * sin(t * (1.6 + tw) - fk * 0.55);
        tp += vec2(cos(ta), sin(ta)) * 0.065;
        shape(c, sdCircle(q - tp, 0.058 - 0.0035 * fk), k >= 7 ? BELLY : FUR, OL);
    }
    // body, chest, paws
    shape(c, sdEll(q - vec2(0.0, -0.33), vec2(0.3, 0.33)), FUR, OL);
    flat_(c, sdEll(q - vec2(0.0, -0.3), vec2(0.15, 0.24)), BELLY);
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        shape(c, sdSeg(q, vec2(fs * 0.11, -0.22), vec2(fs * 0.12, -0.58), 0.065), FUR, OL);
        shape(c, sdEll(q - vec2(fs * 0.12, -0.6), vec2(0.075, 0.045)), BELLY, OL);
    }
    // collar and bell
    shape(c, sdSeg(q, vec2(-0.18, -0.1), vec2(0.18, -0.1), 0.026) , A1(), OL);
    shape(c, sdCircle(q - vec2(0.0, -0.15), 0.035), pal(4), OL);
    flat_(c, sdBox(q - vec2(0.0, -0.16), vec2(0.014, 0.004)), OL);
    // ears (lean toward the cursor, flick now and then)
    float flick = step(0.96, fract(t * 0.23)) * sin(t * 40.0) * 0.02;
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        float lean = clamp(gM.x - H.x, -1.0, 1.0) * 0.04 * gH + (fs > 0.0 ? flick : 0.0);
        vec2 b0 = H + vec2(fs * 0.3, 0.08), b1 = H + vec2(fs * 0.07, 0.22), tip = H + vec2(fs * 0.25 + lean, 0.43);
        shape(c, sdTri(q, b0, b1, tip), FUR, OL);
        flat_(c, sdTri(q, b0 + vec2(-fs * 0.04, 0.03), b1 + vec2(fs * 0.02, -0.0), tip + vec2(-fs * 0.01, -0.07)), A1());
    }
    // head
    shape(c, sdEll(q - H, vec2(0.32, 0.26)), FUR, OL);
    for (int k = -1; k <= 1; k++) flat_(c, sdSeg(q, H + vec2(float(k) * 0.07, 0.25), H + vec2(float(k) * 0.06, 0.15), 0.008), OL);
    flat_(c, sdEll(q - H - vec2(0.0, -0.1), vec2(0.15, 0.1)), BELLY);
    float bk = t * 0.28;
    float closed = (fract(bk) > 0.95 && hash1(floor(bk)) > 0.2) ? 1.0 : 0.0;
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        vec2 E = H + vec2(fs * 0.12, 0.02);
        vec2 dir = gM - E; float dl = length(dir);
        vec2 gz = dl > 0.001 ? dir / dl * min(dl, 0.3) * 0.12 : vec2(0.0);
        float ey = 1.0 - 0.92 * closed;
        shape(c, sdEll(q - E, vec2(0.07, 0.08 * ey)), EYE, OL);
        if (closed < 0.5) {
            float slit = 0.014 + 0.03 * tw + 0.012 * (0.5 + 0.5 * sin(t * 0.7));
            flat_(c, sdEll(q - E - gz, vec2(slit, 0.072)), pal(0));
            flat_(c, sdBox(q - E - gz - vec2(-0.02, 0.03), vec2(0.009)), pal(5));
        }
    }
    flat_(c, sdTri(q, H + vec2(-0.03, -0.045), H + vec2(0.03, -0.045), H + vec2(0.0, -0.08)), A1());
    float mw = abs(length(q - H - vec2(-0.03, -0.1)) - 0.03) - 0.006;
    if (q.y < H.y - 0.1 && q.x < H.x) flat_(c, mw, OL);
    mw = abs(length(q - H - vec2(0.03, -0.1)) - 0.03) - 0.006;
    if (q.y < H.y - 0.1 && q.x > H.x) flat_(c, mw, OL);
    for (int s = -1; s <= 1; s += 2) for (int k = 0; k < 3; k++) {
        float fs = float(s), fk = float(k);
        vec2 a = H + vec2(fs * 0.17, -0.08 + 0.025 * fk), b = H + vec2(fs * (0.4 + 0.02 * fk), -0.04 + 0.05 * fk + 0.012 * sin(t * 3.0 + fk));
        flat_(c, sdSeg(q, a, b, 0.005), pal(4));
    }
    // purring hearts when the cursor is near the head
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float ph = fract(t * 0.5 + fi * 0.33);
        vec2 hp = H + vec2((fi - 1.0) * 0.14 + 0.04 * sin(t * 3.0 + fi), 0.35 + ph * 0.3);
        if (tw > 0.2) flat_(c, sdHeart(q - hp, 0.02 * (1.0 - ph * 0.5)), A1());
    }
    return c;
}

// ================================================================================================
// Theme 3: koi pond. Fish swim lazy loops and drift toward the cursor, which sends out ripples.
// ================================================================================================
vec2 koiPath(float k, float t) {
    return vec2(0.5 * sin(t * (0.21 + 0.05 * k) + k * 2.1), 0.42 * sin(t * (0.17 + 0.04 * k) * 1.3 + k * 1.3 + 1.0));
}
vec4 thKoi(vec2 q, float t) {
    vec4 c = vec4(0.0);
    vec3 OL = pal(0);
    float w = 0.5 + 0.5 * sin(q.y * 14.0 + sin(q.x * 6.0 + t * 0.7) * 1.4 - t * 0.9);
    float g = clamp(q.y * 0.3 + 0.35 + (gBay - 0.5) * 0.35 + 0.1 * w, 0.0, 0.999);
    if (length(q) < 0.88) c = vec4(pal(1 + int(g * 2.0)), 1.0);
    if (w > 0.93) flat_(c, -1.0, pal(3));
    // lily pads
    for (int i = 0; i < 4; i++) {
        float fi = float(i);
        vec2 lp = vec2(hash1(fi + 2.0) * 1.3 - 0.65, hash1(fi + 8.0) * 1.1 - 0.55) + vec2(0.02 * sin(t * 0.5 + fi), 0.02 * cos(t * 0.4 + fi));
        float r0 = 0.15 + 0.05 * hash1(fi + 3.0);
        vec2 d = q - lp;
        float pad = sdCircle(d, r0);
        float notch = sdTri(d, vec2(0.0), vec2(r0 * 1.2, r0 * 0.28), vec2(r0 * 1.2, -r0 * 0.28));
        shape(c, max(pad, -notch), pal(3), OL);
        if (i == 1) { flat_(c, sdCircle(d - vec2(0.02, 0.02), 0.05), A1()); flat_(c, sdCircle(d - vec2(0.02, 0.02), 0.02), pal(5)); }
    }
    // fish: drawn in two passes (all outlines, then all fills) so the body reads as one shape
    for (int k = 0; k < 3; k++) {
        float fk = float(k);
        vec2 hd = koiPath(fk, t), prev = koiPath(fk, t - 0.4);
        vec2 dir = normalize(hd - prev + vec2(1e-4));
        float pull = 0.6 * gH * smoothstep(1.5, 0.2, length(gM - hd));
        vec2 chase = gM + vec2(0.18 * cos(t * 1.1 + fk * 2.1), 0.18 * sin(t * 0.9 + fk * 2.1));
        hd = mix(hd, chase, pull);
        vec2 dir2 = normalize(mix(dir, normalize(chase - hd + vec2(1e-4)), pull) + vec2(1e-4));
        vec2 perp = vec2(-dir2.y, dir2.x);
        float spd = 4.0 + 3.0 * pull;
        vec2 tailBase = hd - dir2 * 0.07 * 7.0 + perp * sin(t * spd - 7.0 * 0.8 + fk) * 0.018 * 7.0;
        vec2 sway = perp * sin(t * spd - 8.0 * 0.8 + fk) * 0.06;
        vec2 f1 = tailBase - dir2 * 0.2 + perp * 0.11 + sway, f2 = tailBase - dir2 * 0.2 - perp * 0.11 + sway;
        vec2 mid = hd - dir2 * 0.07 * 3.0 + perp * sin(t * spd - 3.0 * 0.8 + fk) * 0.018 * 3.0;
        for (int pass = 0; pass < 2; pass++) {
            float ol = pass == 0 ? PX * 1.2 : 0.0;
            vec3 colr = pass == 0 ? OL : pal(5);
            float dt = sdTri(q, tailBase, f1, f2) - ol;
            if (dt < 0.0) c = vec4(colr, 1.0);
            float d1 = sdTri(q, mid + perp * 0.05, mid + perp * 0.16 - dir2 * 0.1, mid + perp * 0.06 - dir2 * 0.07) - ol;
            float d2 = sdTri(q, mid - perp * 0.05, mid - perp * 0.16 - dir2 * 0.1, mid - perp * 0.06 - dir2 * 0.07) - ol;
            if (d1 < 0.0 || d2 < 0.0) c = vec4(colr, 1.0);
            for (int i = 0; i < 8; i++) {
                float fi = float(i);
                vec2 P = hd - dir2 * 0.07 * fi + perp * sin(t * spd - fi * 0.8 + fk) * 0.018 * fi;
                float rr = 0.092 - 0.0095 * fi;
                vec3 body = (mod(fi + fk, 3.0) < 1.0) ? A1() : pal(4);
                if (sdCircle(q - P, rr) - ol < 0.0) c = vec4(pass == 0 ? OL : body, 1.0);
            }
        }
        flat_(c, sdCircle(q - hd - perp * 0.04 - dir2 * 0.02, 0.012), OL);
        flat_(c, sdCircle(q - hd + perp * 0.04 - dir2 * 0.02, 0.012), OL);
    }
    // ripples from the cursor
    if (gH > 0.05) {
        for (int i = 0; i < 3; i++) {
            float ph = fract(t * 0.7 + float(i) * 0.33);
            float rd = abs(length(q - gM) - ph * 0.3) - 0.006;
            if (ph < 0.95) flat_(c, rd, pal(5));
        }
    }
    return c;
}

// ================================================================================================
// Theme 4: sakura night. Moon, mountains, a torii gate and petals the cursor blows around.
// ================================================================================================
vec4 thSakura(vec2 q, float t) {
    vec4 c = vec4(0.0);
    vec3 OL = pal(0);
    if (length(q) < 0.88) {
        float g = clamp(q.y * 0.5 + 0.35 + (gBay - 0.5) * 0.3, 0.0, 0.999);
        c = vec4(pal(1 + int(g * 2.99)), 1.0);
    }
    for (int i = 0; i < 14; i++) {
        float fi = float(i);
        vec2 sp = vec2(hash1(fi) * 1.8 - 0.9, hash1(fi + 4.0) * 0.5 + 0.35);
        if (sin(t * 2.0 + fi * 5.0) > -0.3) flat_(c, sdBox(q - sp, vec2(0.008)), pal(5));
    }
    vec2 MO = vec2(-0.3, 0.38);
    flat_(c, sdCircle(q - MO, 0.42), pal(2));
    shape(c, sdCircle(q - MO, 0.28), pal(5), pal(4));
    flat_(c, sdCircle(q - MO - vec2(0.08, 0.05), 0.05), pal(4));
    flat_(c, sdCircle(q - MO - vec2(-0.09, -0.08), 0.035), pal(4));
    float far = -0.12 + 0.16 * sin(q.x * 3.1 + 1.0) + 0.07 * sin(q.x * 7.3);
    if (q.y < far) c = vec4(pal(1), 1.0);
    float near = -0.4 + 0.1 * sin(q.x * 4.3 + 2.0) + 0.05 * sin(q.x * 9.0);
    if (q.y < near && length(q) < 0.9) c = vec4(pal(0), 1.0);
    // torii gate
    vec3 RED = A1();
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        shape(c, sdBox(q - vec2(fs * 0.3, -0.18), vec2(0.04, 0.37)), RED, OL);
    }
    shape(c, sdBox(q - vec2(0.0, 0.0), vec2(0.4, 0.028)), RED, OL);
    shape(c, sdSeg(q, vec2(-0.5, 0.2), vec2(0.5, 0.2), 0.03) , pal(0), OL);
    shape(c, sdSeg(q, vec2(-0.42, 0.17), vec2(-0.5, 0.25), 0.026), pal(0), OL);
    shape(c, sdSeg(q, vec2(0.42, 0.17), vec2(0.5, 0.25), 0.026), pal(0), OL);
    shape(c, sdBox(q - vec2(0.0, 0.09), vec2(0.04, 0.07)), RED, OL);
    // lanterns
    float fl = 0.8 + 0.2 * sin(t * 9.0) * sin(t * 5.3);
    for (int s = -1; s <= 1; s += 2) {
        vec2 lp = vec2(float(s) * 0.17, -0.09);
        flat_(c, sdCircle(q - lp, 0.1 * fl), (gBay < 0.5 * fl) ? pal(3) : pal(2));
        shape(c, sdEll(q - lp, vec2(0.03, 0.045)), pal(5), OL);
    }
    // petals: the cursor pushes the wind
    float wind = 0.05 * sin(t * 0.3) + 0.35 * gM.x * gH;
    for (int i = 0; i < 30; i++) {
        float fi = float(i);
        float sp = 0.5 + hash1(fi + 2.0);
        float ph = fract(t * 0.045 * sp + hash1(fi + 3.0));
        float y = 1.0 - ph * 2.1;
        vec2 pp = vec2((hash1(fi + 4.0) * 2.0 - 1.0) * 1.0 + sin(t * 0.9 * sp + fi) * 0.08 + wind * ph * 2.0, y);
        float rot = t * 2.0 * sp + fi;
        vec2 d = q - pp;
        d = vec2(d.x * cos(rot) - d.y * sin(rot), d.x * sin(rot) + d.y * cos(rot));
        flat_(c, sdEll(d, vec2(0.022, 0.011)), (mod(fi, 3.0) < 1.0) ? pal(5) : A1());
    }
    return c;
}

// ================================================================================================
// Theme 5: neon rain city. Three parallax skylines, flickering windows, rain, a wet street.
// ================================================================================================
float skyline(vec2 q, float layer, float t, out float win) {
    float w = 0.12 + 0.05 * layer;
    float off = gM.x * gH * (0.05 + 0.04 * layer) + t * 0.004 * (layer + 1.0);
    float x = q.x + off;
    float id = floor(x / w);
    float h = -0.1 + 0.07 * layer + 0.38 * hash1(id * 3.7 + layer * 17.0);
    float inside = (q.y < h && abs(fract(x / w) - 0.5) < 0.47) ? 1.0 : 0.0;
    vec2 cell = vec2(floor(fract(x / w) * 4.0), floor((q.y + 1.0) * 14.0));
    float lit = step(0.62, hash21(cell + id * 13.0 + floor(t * 0.4 * hash1(id)) * 0.31));
    win = inside * lit * step(0.35, fract(x / w * 4.0)) * step(0.25, fract((q.y + 1.0) * 14.0));
    return inside;
}
vec4 thNeon(vec2 q, float t) {
    vec4 c = vec4(0.0);
    vec3 OL = pal(0);
    float horizon = -0.5;
    if (length(q) < 0.88) {
        float g = clamp(q.y * 0.55 + 0.5 + (gBay - 0.5) * 0.4, 0.0, 0.999);
        c = vec4(pal(int(g * 2.99)), 1.0);
    }
    // two passes: the city above the street, and its dim reflection below it
    bool refl = q.y < horizon;
    vec2 p = refl ? vec2(q.x, 2.0 * horizon - q.y) : q;
    p.x += refl ? 0.01 * sin(q.y * 60.0 + t * 3.0) : 0.0;
    for (int L = 0; L < 3; L++) {
        float fl = float(L);
        float win;
        float b = skyline(p, fl, t, win);
        if (b > 0.5) {
            vec3 wall = pal(1 - (L > 1 ? 1 : 0) + (L == 0 ? 1 : 0));
            c = vec4(wall, 1.0);
            if (win > 0.5) c = vec4(pal(4 - L), 1.0);
        }
    }
    // neon signs
    float flick = step(0.1, abs(sin(t * 13.0 + floor(t * 2.0) * 7.0)));
    vec2 s1 = p - vec2(-0.25, 0.1);
    if (sdBox(s1, vec2(0.11, 0.035)) < 0.0 && length(q) < 0.88) c = vec4(flick > 0.5 ? A1() : pal(2), 1.0);
    vec2 s2 = p - vec2(0.3, 0.2);
    if (sdBox(s2, vec2(0.025, 0.1)) < 0.0 && length(q) < 0.88) c = vec4(pal(5), 1.0);
    if (refl) {
        if (c.a > 0.5) c.rgb = mix(c.rgb, pal(0), 0.45 + 0.2 * gBay);
    }
    // street and cars
    if (abs(q.y - horizon) < PX * 1.2) c = vec4(pal(3), 1.0);
    for (int i = 0; i < 2; i++) {
        float fi = float(i);
        float cx = fract(t * (0.08 + 0.05 * fi) * (fi > 0.5 ? -1.0 : 1.0) + fi * 0.4) * 2.6 - 1.3;
        float cy = -0.62 - 0.09 * fi;
        flat_(c, sdBox(q - vec2(cx, cy), vec2(0.04, 0.012)), fi > 0.5 ? A1() : pal(5));
        flat_(c, sdBox(q - vec2(cx, cy - 0.04), vec2(0.02, 0.05)), (gBay < 0.5) ? (fi > 0.5 ? A1() : pal(4)) : pal(0));
    }
    // rain
    for (int l = 0; l < 2; l++) {
        float fl = float(l);
        float col = floor((q.x + q.y * 0.18) * (70.0 + 30.0 * fl));
        float sp = 1.3 + hash1(col) * 1.6 + fl;
        float ph = fract(q.y * 0.7 + t * sp + hash1(col + 5.0) * 7.0);
        if (hash1(col + 3.0) > 0.72 && ph < 0.075 && length(q) < 0.88) c = vec4(pal(4 + l), 1.0);
    }
    // splashes under the cursor
    if (gH > 0.05 && gM.y < horizon + 0.3) {
        float ph = fract(t * 1.6);
        float rd = abs(length((q - vec2(gM.x, horizon - 0.1)) * vec2(1.0, 3.0)) - ph * 0.3) - 0.01;
        if (ph < 0.9) flat_(c, rd, pal(5));
    }
    return c;
}

// ================================================================================================
// Theme 6: mecha eye. A sentinel eye in rotating rings; the pupil tracks the cursor, a scan line
// sweeps the iris and a shutter blinks now and then.
// ================================================================================================
vec4 thMecha(vec2 q, float t) {
    vec4 c = vec4(0.0);
    vec3 OL = pal(0);
    float r = length(q), a = atan(q.y, q.x);
    if (r < 0.88) {
        vec2 hx = q * 7.0; hx.x += hx.y * 0.577;
        float grid = min(abs(fract(hx.x) - 0.5), abs(fract(hx.y) - 0.5));
        c = vec4(pal(grid < 0.04 ? 2 : 1), 1.0);
    }
    flat_(c, abs(r - 0.78) - 0.012, pal(3));
    // outer ring with ticks, turning slowly
    float rot1 = t * 0.2;
    if (abs(r - 0.7) < 0.05) {
        float seg = fract((a + rot1) / TAU * 36.0);
        c = vec4(seg < 0.55 ? pal(2) : pal(1), 1.0);
        if (abs(r - 0.7) < PX * 1.1) c = vec4(OL, 1.0);
    }
    // middle ring: arcs turning the other way
    float rot2 = -t * 0.45;
    if (abs(r - 0.57) < 0.045) {
        float seg = fract((a + rot2) / TAU * 6.0);
        if (seg < 0.7) c = vec4(pal(4), 1.0); else c = vec4(pal(1), 1.0);
    }
    // eye
    vec2 pup = clamp(gM * 0.3, vec2(-0.14), vec2(0.14));
    float eyeR = 0.44;
    float bk = t * 0.17;
    float lidOpen = (fract(bk) > 0.95 && hash1(floor(bk)) > 0.3) ? 0.12 : 1.0;
    float sclera = sdCircle(q, eyeR);
    shape(c, max(sclera, abs(q.y) - eyeR * lidOpen), pal(5), OL);
    vec2 d = q - pup;
    float ir = length(d), ia = atan(d.y, d.x);
    float irisD = max(sdCircle(d, 0.3), abs(q.y) - eyeR * lidOpen);
    if (irisD < 0.0) {
        float band = clamp(ir / 0.3, 0.0, 1.0);
        float spokes = step(0.5, fract(ia / TAU * 18.0 + t * 0.15 * 0.0));
        c = vec4(pal(2 + int(clamp(band * 2.0 + spokes * 0.8, 0.0, 2.99))), 1.0);
        if (abs(ir - 0.3) < PX) c = vec4(OL, 1.0);
        if (ir < 0.12 + 0.03 * sin(t * 2.0)) c = vec4(OL, 1.0);
        float scan = fract(t * 0.35);
        if (abs((q.y - (-0.3 + 0.6 * scan))) < 0.012) c = vec4(pal(5), 1.0);
        flat_(c, sdBox(d - vec2(-0.09, 0.09), vec2(0.022)), pal(5));
    }
    // shutter lids
    float lid = abs(q.y) - eyeR * lidOpen;
    if (sclera < 0.0 && lid > 0.0) c = vec4(pal(1), 1.0);
    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float aa = fi * TAU / 6.0 + t * 0.3;
        vec2 sp = vec2(cos(aa), sin(aa)) * (0.63 + 0.03 * sin(t * 3.0 + fi));
        flat_(c, sdBox(q - sp, vec2(0.014)), pal(5));
    }
    return c;
}

// ================================================================================================
// Theme 7: kitsune. A floating fox mask with three tails and wisps of spirit fire; the mask
// turns toward the cursor.
// ================================================================================================
float smin(float a, float b, float k) { float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0); return mix(b, a, h) - k * h * (1.0 - h); }
vec4 thKitsune(vec2 q, float t) {
    vec4 c = vec4(0.0);
    vec3 OL = pal(0);
    if (length(q) < 0.88) {
        float g = clamp(length(q) * 0.9 + (gBay - 0.5) * 0.3, 0.0, 0.999);
        c = vec4(pal(int(g * 2.6)), 1.0);
    }
    // tails, fanned out behind the mask
    for (int k = 0; k < 3; k++) {
        float fk = float(k);
        vec2 P = vec2(0.0, -0.08 + 0.03 * sin(t * 1.3));
        float ang = 2.55 - fk * 0.95 + 0.1 * sin(t * 1.1 + fk * 1.7) + 0.15 * gM.x * gH;
        for (int i = 0; i < 7; i++) {
            float fi = float(i);
            ang += (fk - 1.0) * -0.035 + 0.1 * sin(t * 1.3 + fi * 0.6 + fk * 2.0);
            P += vec2(cos(ang), sin(ang)) * 0.095;
            shape(c, sdCircle(q - P, 0.115 - 0.011 * fi), i >= 5 ? pal(5) : pal(4), OL);
        }
    }
    // spirit fire orbiting the mask
    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float ang = t * (0.5 + 0.1 * fi) + fi * 1.3;
        vec2 fp = vec2(cos(ang) * 0.62, sin(ang * 0.9) * 0.5);
        float fl = 0.5 + 0.5 * sin(t * 8.0 + fi * 3.0);
        for (int k = 1; k < 4; k++) {
            float fk = float(k);
            float a2_ = ang - fk * 0.16;
            vec2 tp = vec2(cos(a2_) * 0.62, sin(a2_ * 0.9) * 0.5);
            if (gBay < 1.0 - fk * 0.28) flat_(c, sdCircle(q - tp, 0.024 - 0.005 * fk), (k < 2) ? pal(5) : A1());
        }
        flat_(c, sdTri(q, fp + vec2(-0.03, 0.0), fp + vec2(0.03, 0.0), fp + vec2(0.0, 0.07 + 0.03 * fl)), A1());
        shape(c, sdCircle(q - fp, 0.04), pal(5), A1());
    }
    // the mask
    float bob = 0.03 * sin(t * 1.3);
    vec2 turn = vec2(clamp(gM.x, -1.0, 1.0) * 0.06, clamp(gM.y, -1.0, 1.0) * 0.03) * gH;
    vec2 m = (q - vec2(0.0, bob) - turn) * 1.22;
    float tilt = 0.12 * clamp(gM.x, -1.0, 1.0) * gH;
    m = vec2(m.x * cos(tilt) - m.y * sin(tilt), m.x * sin(tilt) + m.y * cos(tilt));
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        float ear = sdTri(m, vec2(fs * 0.34, 0.12), vec2(fs * 0.1, 0.3), vec2(fs * 0.36, 0.62));
        shape(c, ear, pal(5), OL);
        flat_(c, sdTri(m, vec2(fs * 0.3, 0.2), vec2(fs * 0.15, 0.31), vec2(fs * 0.32, 0.5)), A1());
        flat_(c, max(ear, 0.43 - m.y * 1.0 - 0.0) , pal(0));              // dark ear tips
    }
    float face = smin(sdEll(m - vec2(0.0, 0.08), vec2(0.36, 0.36)), sdTri(m, vec2(-0.26, -0.05), vec2(0.26, -0.05), vec2(0.0, -0.42)), 0.12);
    shape(c, face, pal(5), OL);
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        // red markings: cheek stripes and a brow line
        for (int k = 0; k < 3; k++) {
            float fk = float(k);
            flat_(c, sdSeg(m, vec2(fs * 0.2, -0.02 - 0.05 * fk), vec2(fs * (0.34 - 0.05 * fk), -0.1 - 0.07 * fk), 0.011), A1());
        }
        flat_(c, sdSeg(m, vec2(fs * 0.06, 0.2), vec2(fs * 0.25, 0.27), 0.014), A1());
        // eyes: narrow slants with a glint that follows the cursor
        vec2 E = vec2(fs * 0.15, 0.1);
        float slit = sdSeg(m, E + vec2(-fs * 0.1, -0.04), E + vec2(fs * 0.1, 0.045), 0.02);
        shape(c, slit, pal(0), pal(0));
        vec2 gz = clamp((gM - E) * 0.1, vec2(-0.03), vec2(0.03));
        if (slit < 0.0) flat_(c, sdBox(m - E - gz, vec2(0.012)), (0.5 + 0.5 * sin(t * 3.0)) > 0.3 ? A1() : pal(5));
    }
    flat_(c, sdCircle(m - vec2(0.0, -0.37), 0.032), pal(0));
    flat_(c, sdCircle(m - vec2(0.0, 0.24), 0.028), A1());
    flat_(c, sdTri(m, vec2(-0.03, 0.3), vec2(0.03, 0.3), vec2(0.0, 0.34)), A1());
    return c;
}

// ---- theme dispatch ---------------------------------------------------------------------------------
vec4 renderTheme(float id, vec2 uv, float t) {
    vec2 q = vec2(uv.x, -uv.y);
    int i = int(id + 0.5);
    if (i == 1) return thChibi(q, t);
    if (i == 2) return thNeko(q, t);
    if (i == 3) return thKoi(q, t);
    if (i == 4) return thSakura(q, t);
    if (i == 5) return thNeon(q, t);
    if (i == 6) return thMecha(q, t);
    if (i == 7) return thKitsune(q, t);
    return thOrbit(uv, t);
}

// ---- cursor effects: bend space before the theme is drawn --------------------------------------------
vec2 warpUv(vec2 uv) {
    if (hover < 0.01) return uv;
    vec2 d = uv - mouse;
    float r = length(d);
    float s = hover * smoothstep(0.0, 0.3, fxT);
    int id = int(fxId + 0.5);
    if (id == 0) {                                               // ripples
        float w = sin(r * (22.0 + fxSeed * 18.0) - fxT * 9.0) * 0.03 * exp(-r * 2.2) * s;
        uv += (r > 0.001 ? d / r : vec2(0.0)) * w;
    } else if (id == 1) {                                        // magnifying lens
        uv = mouse + d * (1.0 - (0.35 + 0.2 * fxSeed) * exp(-r * r * 7.0) * s);
    } else if (id == 2) {                                        // whirlpool
        float a = (1.2 + fxSeed) * s * exp(-r * 3.0) * (fxSeed > 0.5 ? 1.0 : -1.0);
        float cs = cos(a), sn = sin(a);
        uv = mouse + vec2(cs * d.x - sn * d.y, sn * d.x + cs * d.y);
    } else if (id == 3) {                                        // glitch bands around the cursor row
        float row = floor((uv.y + 1.0) * 16.0 + fxSeed * 10.0 + floor(fxT * 7.0));
        float hh = hash1(row);
        float near = exp(-abs(uv.y - mouse.y) * 4.0);
        if (hh > 0.5) uv.x += (hh - 0.75) * 0.45 * near * s;
    } else if (id == 5) {                                        // chunky pixel lens
        float k = s * exp(-r * r * 5.0);
        if (k > 0.15) { float cell = PX * (1.0 + floor(k * 5.0)); uv = (floor(uv / cell) + 0.5) * cell; }
    } else if (id == 6) {                                        // shock rings
        float R = mod(fxT * (0.8 + 0.4 * fxSeed), 1.7);
        float ring = exp(-pow((r - R) * 12.0, 2.0));
        uv += (r > 0.001 ? d / r : vec2(0.0)) * ring * 0.07 * s * (1.0 - R / 1.7);
    }
    return uv;
}

vec4 trailAt(int i) {
    if (i == 0) return tr0;
    if (i == 1) return tr1;
    if (i == 2) return tr2;
    if (i == 3) return tr3;
    if (i == 4) return tr4;
    if (i == 5) return tr5;
    if (i == 6) return tr6;
    return tr7;
}

void main() {
    float t = time;
    vec2 uv = qt_TexCoord0 * 2.0 - 1.0;          // the disc is the unit circle, y points down
    float r = length(uv);
    vec2 pix = qt_TexCoord0 * 128.0;
    gBay = bayer4(pix);
    gM = vec2(mouse.x, -mouse.y);
    gH = hover;
    if (r > 1.0) { fragColor = vec4(0.0); return; }
    float ang = atan(uv.y, uv.x);

    // ---- rim: a dial with 60 ticks and a marker sweeping round it -------------------------------
    if (r > 0.9) {
        float k = ang / TAU * 60.0;
        float f = abs(fract(k) - 0.5);
        float major = mod(floor(k + 60.0), 5.0) < 0.5 ? 1.0 : 0.0;
        float inner = mix(0.95, 0.915, major);
        vec3 col = vec3(0.0); float al = 0.0;
        if (f < 0.2 && r > inner && r < 0.985) {
            float sweep = fract((ang / TAU) - t * 0.04);
            float tail = pow(1.0 - sweep, 4.0);
            int lv = tail > 0.55 ? 5 : (tail > 0.25 ? 3 : (major > 0.5 ? 2 : 1));
            col = pal(lv); al = 1.0;
        }
        fragColor = vec4(col * al, al) * qt_Opacity;
        return;
    }

    // ---- the theme (two while a transition runs), seen through the cursor effect ----------------
    vec2 wuv = warpUv(uv);
    vec4 sc = renderTheme(theme, wuv, t);
    if (blend > 0.001) {
        float dd = length(uv - click);
        float front = blend * 3.0;
        float n = 0.55 * gBay + 0.45 * hash21(pix);
        if ((front - dd) > n * 0.7) sc = renderTheme(theme2, wuv, t);
        if (abs(dd - (front - 0.35)) < PX * 0.9 && blend < 0.98) sc = vec4(pal(5), 1.0);
    }
    vec3 col = sc.rgb; float al = sc.a;

    // ---- cursor effects drawn on top -------------------------------------------------------------
    if (hover > 0.01) {
        int id = int(fxId + 0.5);
        float s = hover * smoothstep(0.0, 0.3, fxT);
        vec2 d = uv - mouse;
        if (id == 4) {                                           // sparkle trail
            for (int i = 0; i < 8; i++) {
                vec4 tp = trailAt(i);
                if (tp.w > 0.5) {
                    vec2 dd = uv - tp.xy;
                    float size = 0.1 * (1.0 - tp.z / 1.4) * (0.6 + 0.4 * hash1(float(i) + fxSeed * 9.0));
                    if (sdPlus(dd, size, 0.014) < 0.0) { col = (mod(float(i), 2.0) < 0.5) ? pal(5) : a1.rgb; al = 1.0; }
                }
            }
        } else if (id == 7) {                                    // inverted spotlight
            float R = 0.22 + 0.06 * sin(fxT * 5.0);
            if (length(d) < R * s) {
                int bi = 0; float bd = 9.0;                          // nearest palette step, then its mirror
                for (int i = 0; i < 6; i++) { vec3 dv = col - pal(i); float dq = dot(dv, dv); if (dq < bd) { bd = dq; bi = i; } }
                col = pal(5 - bi); al = 1.0;
            }
        } else if (id == 3 && abs(uv.y - mouse.y) < PX * 0.8) {
            col = pal(5); al = 1.0;
        }
        // a small ring marks the cursor in every theme
        float ring = abs(length(d) - 0.06 - 0.01 * sin(fxT * 6.0));
        if (ring < PX * 0.55 && fract(atan(d.y, d.x) / TAU * 8.0 + fxT * 0.6) < 0.6) { col = pal(5); al = 1.0; }
    }

    // Fade toward the dial; the fade is dithered so the edge stays pixel-sharp.
    if (r > 0.88 + (gBay - 0.5) * 0.07) al = 0.0;
    fragColor = vec4(col * al, al) * qt_Opacity;
}
