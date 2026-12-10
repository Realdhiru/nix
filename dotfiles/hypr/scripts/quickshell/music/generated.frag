#version 440
// Interlude for the music widget record: eight generated scenes (orbit, chibi, neko, koi, sakura,
// astronaut, mecha eye, kitsune) in the wallpaper palette that follow the mouse. They play once when the
// cycle of the user's clips has reached its end, before it starts again (see MusicPopup.qml).
// Compile after any change:  qsb --qt6 -o generated.frag.qsb generated.frag

// Record animation: illustrated themes drawn on the GPU at full resolution.
//
// Everything is procedural (no images, nothing from the network). Shapes are signed distance
// fields with anti-aliased edges, colours blend along a smooth ramp, and the picture is rendered
// at the screen's native resolution (QML sets the texture size).
//
// Themes (QML picks them; a click dissolves into the next):
//    0 orbit (3D)   1 chibi dancer   2 neko   3 koi pond   4 sakura night
//    5 astronaut    6 mecha eye      7 kitsune mask
//
// Mouse: QML sends a smoothed cursor position, so eyes and heads follow it like they would a
// real object. Every move leaves a soft ripple, and a click makes each theme react in its own
// way (clickT = seconds since the click).
//
// Compile after any change:  qsb --qt6 -o pixel_disc.frag.qsb pixel_disc.frag
//
// Colours come from the wallpaper: p0..p5 run from shadow to highlight in the wallpaper's hue,
// a1 and a2 are accents from the other wallpaper colours.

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
    float clickT;       // seconds since the last click (large when none)
    float res;          // texture size in pixels
    float speed;        // cursor speed, 0..1
    float aspectA;      // width / height of the picture in slot A (picture themes)
    float aspectB;
    vec2 mouse;         // smoothed cursor in disc coordinates (-1..1, y down)
    vec2 click;         // where the last click landed
    vec4 tr0; vec4 tr1; vec4 tr2; vec4 tr3; vec4 tr4; vec4 tr5; vec4 tr6; vec4 tr7;   // ripples: xy, age, alive
    vec4 p0; vec4 p1; vec4 p2; vec4 p3; vec4 p4; vec4 p5;
    vec4 a1;
    vec4 a2;
};

// Pictures from the user's folder: texA belongs to the theme being left, texB to the one arriving.
layout(binding = 1) uniform sampler2D texA;
layout(binding = 2) uniform sampler2D texB;

const float PI = 3.14159265;
const float TAU = 6.2831853;
const float OLW = 0.011;        // outline width in disc units

float gPX;                      // one pixel, in disc units
vec2 gPix;                      // pixel position in the texture
float gBay;                     // dither threshold of this pixel
float gGrain;                   // fine noise that keeps gradients from banding
vec2 gM;                        // smoothed cursor, y up
float gH;                       // hover strength
float gSp;                      // cursor speed
float gCl;                      // seconds since the last click

vec3 A1() { return a1.rgb; }
vec3 A2() { return a2.rgb; }
vec3 pal(int i) {
    if (i <= 0) return p0.rgb;
    if (i == 1) return p1.rgb;
    if (i == 2) return p2.rgb;
    if (i == 3) return p3.rgb;
    if (i == 4) return p4.rgb;
    return p5.rgb;
}
// Smooth position along the palette, 0 = p0 ... 5 = p5.
vec3 ramp(float x) {
    x = clamp(x, 0.0, 4.999);
    int i = int(floor(x));
    return mix(pal(i), pal(i + 1), x - float(i));
}

float hash1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float tri(float x) { return abs(fract(x) - 0.5) * 2.0; }
float b2(float x, float y) { return 2.0 * x + 3.0 * y - 4.0 * x * y; }
float bayer4(vec2 p) {
    vec2 q = mod(floor(p), 4.0);
    vec2 lo = mod(q, 2.0), hi = floor(q / 2.0);
    return (4.0 * b2(lo.x, lo.y) + b2(hi.x, hi.y) + 0.5) / 16.0;
}
float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    float a = hash21(i), b = hash21(i + vec2(1.0, 0.0)), c = hash21(i + vec2(0.0, 1.0)), d = hash21(i + vec2(1.0, 1.0));
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// ---- 2D shapes: negative inside -------------------------------------------------------------------
float sdCircle(vec2 p, float r) { return length(p) - r; }
float sdEll(vec2 p, vec2 r) { return (length(p / r) - 1.0) * min(r.x, r.y); }
float sdSeg(vec2 p, vec2 a, vec2 b, float r) {
    vec2 pa = p - a, ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0)) - r;
}
float sdBox(vec2 p, vec2 b) { vec2 d = abs(p) - b; return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0); }
float sdRBox(vec2 p, vec2 b, float r) { return sdBox(p, b - r) - r; }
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
float smin(float a, float b, float k) { float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0); return mix(b, a, h) - k * h * (1.0 - h); }
mat2 rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

// ---- anti-aliased drawing into a premultiplied colour ----------------------------------------------
float cov(float d) { return clamp(0.5 - d / gPX, 0.0, 1.0); }
void over(inout vec4 c, vec3 col, float a) { c = c * (1.0 - a) + vec4(col * a, a); }
void shape(inout vec4 c, float d, vec3 fill, vec3 line) { over(c, line, cov(d - OLW)); over(c, fill, cov(d)); }
void flat_(inout vec4 c, float d, vec3 fill) { over(c, fill, cov(d)); }
void tint(inout vec4 c, float d, vec3 col, float a) { over(c, col, cov(d) * a); }       // translucent shape
void glow(inout vec4 c, float d, vec3 col, float radius, float k) { c.rgb += col * exp(-max(d, 0.0) / radius) * k * c.a; }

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
    float kick = exp(-gCl * 1.6) * 0.7;                                       // a click spins the scene
    float dist = 3.6 + 0.45 * sin(t * 0.071);
    float yaw = t * 0.05 + 0.5 * sin(t * 0.031) + gM.x * 0.35 * gH + kick, pitch = 0.3 + 0.15 * sin(t * 0.043 + 1.0) + gM.y * 0.15 * gH;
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

    // deep-space backdrop with a soft glow behind the solid
    vec4 c = vec4(ramp(0.0 + 0.9 * (1.0 - r * r) + 0.15 * vnoise(uv * 3.0 + t * 0.02)) + gGrain, 1.0);

    // stars
    for (int l = 0; l < 3; l++) {
        float A = 36.0 + 18.0 * float(l);
        float k = ang / TAU * A + float(l) * 7.0;
        float hh = hash1(floor(k) + 31.0 * float(l));
        float d = fract(hh * 7.0 + t * (0.03 + 0.04 * hh));
        float rs = 0.05 + 0.85 * d * d;
        float dr = abs(r - rs) - (0.004 + 0.007 * d);
        float da = (abs(fract(k) - 0.5) - 0.1) * r * TAU / A;
        flat_(c, max(dr, da), ramp(2.5 + d * 2.5));
    }

    bool hit = false; float th = 0.0; int steps = 0;
    float bb = dot(ro, rd), disc = bb * bb - (dist * dist - BOUND * BOUND);
    if (disc > 0.0) {
        float sq = sqrt(disc), tt = max(-bb - sq, 0.0), tf = -bb + sq;
        for (int i = 0; i < 56; i++) {
            float d = mapOrbit(ro + rd * tt, t);
            steps = i;
            if (d < 0.003 + tt * 0.001) { hit = true; th = tt; break; }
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
    if (hit) {
        vec3 p = ro + rd * th; float mat = gMat; float e = 0.006;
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
        vec3 col;
        if (mat < 0.5) col = ramp(0.4 + lum * 4.2);
        else if (mat < 1.5) col = ramp(1.6 + lum * 3.0);
        else col = ramp(3.0 + lum * 2.0);
        col = mix(pal(0), col, smoothstep(0.0, 0.3, ndv));                      // dark edge
        col = mix(col, pal(5), clamp(sp * 1.4, 0.0, 1.0));                      // glint
        c = vec4(col, 1.0);
    } else if (fl > 0.0) {
        vec2 g = abs(fract(fxz + 0.5) - 0.5);
        float lw = 0.04 + fl * 0.005;
        float line = min(g.x, g.y) - lw;
        float far = exp(-fl * 0.15);
        float edge = 1.0 - smoothstep(5.0, 7.5, length(fxz));
        float wave = 0.5 + 0.5 * sin(fl * 1.3 - t * 2.2 + atan(fxz.y, fxz.x) * 2.0);
        float v = (0.3 + 0.55 * wave) * far * edge;
        over(c, ramp(1.5 + v * 3.0), clamp(0.5 - line / (gPX * max(1.0, fl * 0.6)), 0.0, 1.0) * clamp(v * 1.6, 0.0, 1.0));
    }
    return c;
}

// ================================================================================================
// Theme 1: chibi dancer. Hops to a steady beat, twin tails swing; she looks and leans toward the
// cursor, waves when it is close, and jumps when you click.
// ================================================================================================
vec4 thChibi(vec2 q, float t) {
    vec3 OL = pal(0), SKIN = ramp(4.7), HAIR = ramp(1.3), DRESS = ramp(3.6), IRIS = ramp(2.9);
    float beat = t * 3.1416;                       // one hop per second
    float hop = abs(sin(beat));
    float jump = gCl < 1.3 ? exp(-gCl * 2.0) * abs(sin(gCl * 9.5)) * 0.13 : 0.0;     // click: a bigger jump
    float bob = hop * 0.05 + jump, sw = sin(beat);

    // stage: a soft spotlit disc, with sparkles rising out of it
    vec4 c = vec4(ramp(0.9 + 1.9 * (1.0 - smoothstep(0.0, 0.95, length(q - vec2(0.0, 0.1)))) + 0.4 * q.y) + gGrain, 1.0);
    for (int i = 0; i < 9; i++) {
        float fi = float(i);
        vec2 sp = vec2((hash1(fi) * 2.0 - 1.0) * 0.7 + sin(t * 0.7 + fi) * 0.06, fract(t * 0.1 + hash1(fi + 9.0)) * 1.7 - 0.85);
        float tw = 0.5 + 0.5 * sin(t * 5.0 + fi * 2.0);
        if (mod(fi, 2.0) < 0.5) flat_(c, sdPlus(q - sp, 0.03 * (0.5 + tw), 0.008), pal(5));
        else flat_(c, sdHeart(q - sp, 0.017), A1());
    }
    tint(c, sdEll(q - vec2(0.0, -0.645), vec2(0.3 - 0.03 * hop, 0.05)), pal(0), 0.45);

    vec2 H = vec2(0.03 * sw + clamp(gM.x, -1.0, 1.0) * 0.03 * gH, 0.17 + bob);
    float near = gH * smoothstep(1.0, 0.25, length(gM - H));
    float sing = max(smoothstep(0.55, 0.95, abs(sin(beat + 1.0))), near);
    float lean = clamp(gM.x - H.x, -1.0, 1.0) * 0.05 * gH;

    // twin tails (behind everything): tapered strands that swing with the beat
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        vec2 P = H + vec2(fs * 0.28, 0.1);
        float dT = 1e3, sT = 0.0;
        for (int k = 1; k < 7; k++) {
            float fk = float(k);
            vec2 Pp = P;
            P += vec2(fs * 0.045 + 0.05 * sin(beat + fk * 0.8 + fs) * (fk * 0.25), -0.085);
            vec2 pa = q - Pp, ba = P - Pp;
            float hh = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
            float rr = mix(0.1 - 0.0125 * (fk - 1.0), 0.1 - 0.0125 * fk, hh);
            float di = length(pa - ba * hh) - rr;
            if (di < dT) { dT = di; sT = fk - 1.0 + hh; }
        }
        over(c, OL, cov(dT - OLW));
        over(c, mix(HAIR, ramp(0.8), clamp(sT / 6.0, 0.0, 1.0) * 0.7), cov(dT));
        tint(c, max(dT, -(dT + 0.03)) , ramp(3.2), 0.0);
    }
    shape(c, sdEll(q - H - vec2(0.0, -0.03), vec2(0.35, 0.34)), ramp(0.9), OL);        // hair behind the head

    // legs, dress, arms
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        float stp = sin(beat + (fs > 0.0 ? 0.0 : PI));
        vec2 hip = vec2(fs * 0.06, -0.34 + bob), foot = vec2(fs * 0.075 + stp * 0.03, -0.58 + max(stp, 0.0) * 0.05 + jump * 0.5);
        shape(c, sdSeg(q, hip, foot, 0.033), SKIN, OL);
        shape(c, sdEll(q - foot - vec2(fs * 0.01, -0.02), vec2(0.06, 0.035)), ramp(1.2), OL);
    }
    float dr = sdTri(q, vec2(-0.22, -0.4 + bob), vec2(0.22, -0.4 + bob), vec2(0.0, -0.04 + bob));
    shape(c, dr, DRESS, OL);
    tint(c, max(dr, -sdTri(q, vec2(0.02, -0.4 + bob), vec2(0.24, -0.4 + bob), vec2(0.0, -0.04 + bob))), ramp(2.6), 0.35);     // shaded side
    flat_(c, sdBox(q - vec2(0.0, -0.37 + bob), vec2(0.2, 0.01)), pal(5));
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        vec2 sh = vec2(fs * 0.1, -0.07 + bob);
        float raise = fs > 0.0 ? sin(beat) : cos(beat);
        float ang = 0.9 + 0.7 * raise;
        vec2 hand = sh + vec2(fs * cos(ang), sin(ang)) * 0.21;
        if (gCl < 2.0) hand = mix(hand, sh + vec2(fs * 0.12, 0.2 + 0.03 * sin(t * 14.0)), exp(-gCl * 1.4));         // click: arms up
        if (fs > 0.0 && near > 0.01) hand = mix(hand, sh + normalize(gM - sh) * 0.21 + vec2(0.0, 0.025 * sin(t * 12.0)), near);
        shape(c, sdSeg(q, sh, hand, 0.032), SKIN, OL);
        shape(c, sdCircle(q - hand, 0.042), SKIN, OL);
    }
    shape(c, sdCircle(q - vec2(0.0, -0.05 + bob), 0.035), A1(), OL);       // bow

    // head and face
    float head = sdCircle(q - H, 0.3);
    shape(c, head, SKIN, OL);
    tint(c, max(head, -sdCircle(q - H - vec2(-0.03, 0.05), 0.3)), ramp(3.4), 0.35);                 // cheek shading
    float blinkClock = t * 0.33;
    float closed = (fract(blinkClock) > 0.94 && hash1(floor(blinkClock)) > 0.25) ? 1.0 : 0.0;
    float wide = exp(-gCl * 3.0);
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        vec2 E = H + vec2(fs * 0.115, -0.03);
        vec2 gz = clamp((gM - E) * 0.5, vec2(-0.024), vec2(0.024));
        float ey = (1.0 - 0.9 * closed) * (1.0 + 0.12 * wide);
        shape(c, sdEll(q - E, vec2(0.058, 0.082 * ey)), pal(0), OL);
        if (closed < 0.5) {
            float ir = sdEll(q - E - gz, vec2(0.047, 0.07 * ey));
            flat_(c, ir, IRIS);
            tint(c, max(ir, -(length((q - E - gz) / vec2(0.047, 0.07) - vec2(0.0, 0.5)) - 0.9)), ramp(4.0), 0.55);    // lit lower half
            flat_(c, sdEll(q - E - gz * 1.2, vec2(0.024, 0.04)), pal(0));
            flat_(c, sdCircle(q - E - gz - vec2(-0.017, 0.028), 0.0125), pal(5));
            flat_(c, sdCircle(q - E - gz - vec2(0.014, -0.025), 0.007), pal(5));
        }
        flat_(c, abs(length(q - E - vec2(0.0, 0.005)) - 0.066) - 0.006 + (q.y < E.y + 0.005 ? 10.0 : 0.0), pal(0));      // upper lash
        vec2 br = H + vec2(fs * 0.115, 0.078 + 0.02 * near);
        flat_(c, sdSeg(q, br - vec2(0.04, 0.0), br + vec2(0.04, 0.012 * fs * near), 0.008), OL);
        tint(c, sdEll(q - H - vec2(fs * 0.19, -0.1), vec2(0.045, 0.02)), A1(), 0.45 + 0.4 * near);
    }
    vec2 M = H + vec2(0.0, -0.17);
    if (sing < 0.25) {
        float arc = abs(length(q - M - vec2(0.0, 0.04)) - 0.05) - 0.007;
        if (q.y < M.y + 0.02) flat_(c, arc, OL);
    } else {
        shape(c, sdEll(q - M, vec2(0.032, 0.014 + 0.03 * sing)), pal(0), OL);
        flat_(c, sdEll(q - M - vec2(0.0, -0.012 * sing), vec2(0.02, 0.012 * sing)), A1());
    }

    // hair in front: jagged bangs with a light band, side locks, a tuft
    float bangs = max(sdCircle(q - H, 0.315), (H.y + 0.1 + 0.075 * tri(q.x * 8.0 + 0.5)) - q.y);
    shape(c, bangs, HAIR, OL);
    tint(c, max(bangs, abs(length(q - H - vec2(0.0, 0.02)) - 0.2) - 0.02), ramp(3.4), 0.45);       // shine
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        shape(c, sdSeg(q, H + vec2(fs * 0.29, 0.05), H + vec2(fs * 0.27, -0.2), 0.035), HAIR, OL);
    }
    shape(c, sdSeg(q, H + vec2(0.0, 0.3), H + vec2(0.06 + 0.03 * sin(t * 2.0) + lean, 0.43), 0.014), HAIR, OL);
    flat_(c, sdPlus(q - H - vec2(-0.2, 0.2), 0.035, 0.011), pal(5));
    if (gCl < 1.0) {                                    // click: a ring of sparkles
        for (int i = 0; i < 8; i++) {
            float a = float(i) / 8.0 * TAU + 0.4;
            vec2 sp = H + vec2(cos(a), sin(a)) * (0.3 + gCl * 0.6);
            flat_(c, sdPlus(q - sp, 0.03 * (1.0 - gCl), 0.008), (mod(float(i), 2.0) < 0.5) ? pal(5) : A1());
        }
    }
    return c;
}

// ================================================================================================
// Theme 2: neko. A cat on a rooftop under a big moon. Ears, eyes and tail follow the cursor; a
// click startles her.
// ================================================================================================
vec4 thNeko(vec2 q, float t) {
    vec3 OL = pal(0), FUR = ramp(1.5), FURL = ramp(2.3), BELLY = ramp(4.1), EYE = ramp(4.6);
    vec4 c = vec4(ramp(0.7 + 2.0 * clamp(q.y * 0.4 + 0.5, 0.0, 1.0)) + gGrain, 1.0);
    for (int i = 0; i < 14; i++) {
        float fi = float(i);
        vec2 sp = vec2(hash1(fi) * 1.7 - 0.85, hash1(fi + 5.0) * 0.8 + 0.1);
        float tw = 0.5 + 0.5 * sin(t * 3.0 + fi * 4.0);
        flat_(c, sdPlus(q - sp, 0.016 + 0.014 * tw, 0.006), pal(5));
    }
    vec2 MO = vec2(0.36, 0.38);
    glow(c, sdCircle(q - MO, 0.3), ramp(4.5), 0.12, 0.35);
    shape(c, sdCircle(q - MO, 0.3), pal(5), ramp(4.2));
    flat_(c, sdCircle(q - MO - vec2(-0.1, 0.06), 0.05), ramp(4.6));
    flat_(c, sdCircle(q - MO - vec2(0.08, -0.1), 0.035), ramp(4.6));
    flat_(c, sdCircle(q - MO - vec2(0.1, 0.12), 0.02), ramp(4.6));
    // roof
    float roof = sdBox(q - vec2(0.0, -0.78), vec2(1.0, 0.24));
    shape(c, roof, pal(0), ramp(1.8));
    float tiles = step(0.5, fract((q.x + 0.5 * floor(q.y * 14.0)) * 9.0));
    if (roof < 0.0 && q.y > -0.7 && tiles > 0.5) flat_(c, roof, ramp(0.6));

    float startle = exp(-gCl * 2.5);
    float tw = clamp(gH * smoothstep(0.9, 0.3, length(gM - vec2(0.0, 0.1))) + startle, 0.0, 1.0);
    vec2 H = vec2(clamp(gM.x, -1.0, 1.0) * 0.03 * gH, 0.1 + 0.008 * sin(t * 1.6) + 0.02 * startle);
    // tail
    vec2 tp = vec2(0.24, -0.5);
    float ta = 0.2 + 0.25 * sin(t * (1.4 + 1.2 * tw));
    for (int k = 0; k < 9; k++) {
        float fk = float(k);
        ta += 0.2 + 0.18 * sin(t * (1.6 + tw) - fk * 0.55);
        tp += vec2(cos(ta), sin(ta)) * 0.065;
        shape(c, sdCircle(q - tp, 0.058 - 0.0035 * fk), k >= 7 ? BELLY : mix(FUR, FURL, mod(fk, 2.0) * 0.5), OL);
    }
    // body, chest, paws
    float body = sdEll(q - vec2(0.0, -0.33), vec2(0.3, 0.33));
    shape(c, body, FUR, OL);
    tint(c, max(body, -sdEll(q - vec2(-0.06, -0.3), vec2(0.3, 0.33))), FURL, 0.5);
    flat_(c, sdEll(q - vec2(0.0, -0.3), vec2(0.15, 0.24)), BELLY);
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        shape(c, sdSeg(q, vec2(fs * 0.11, -0.22), vec2(fs * 0.12, -0.58), 0.065), FUR, OL);
        shape(c, sdEll(q - vec2(fs * 0.12, -0.6), vec2(0.075, 0.045)), BELLY, OL);
    }
    // collar and bell
    shape(c, sdSeg(q, vec2(-0.18, -0.1), vec2(0.18, -0.1), 0.026), A1(), OL);
    shape(c, sdCircle(q - vec2(0.0, -0.15), 0.035), ramp(4.3), OL);
    flat_(c, sdBox(q - vec2(0.0, -0.16), vec2(0.014, 0.004)), OL);
    // ears: lean toward the cursor, flick now and then, snap up on a click
    float flick = step(0.96, fract(t * 0.23)) * sin(t * 40.0) * 0.02;
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        float lean = clamp(gM.x - H.x, -1.0, 1.0) * 0.04 * gH + (fs > 0.0 ? flick : 0.0);
        vec2 b0 = H + vec2(fs * 0.3, 0.08), b1 = H + vec2(fs * 0.07, 0.22), tip = H + vec2(fs * 0.25 + lean, 0.43 + 0.04 * startle);
        shape(c, sdTri(q, b0, b1, tip), FUR, OL);
        flat_(c, sdTri(q, b0 + vec2(-fs * 0.04, 0.03), b1 + vec2(fs * 0.02, 0.0), tip + vec2(-fs * 0.01, -0.07)), ramp(3.2) * 0.5 + A1() * 0.5);
    }
    // head
    float head = sdEll(q - H, vec2(0.32, 0.26));
    shape(c, head, FUR, OL);
    tint(c, max(head, -sdEll(q - H - vec2(-0.04, -0.03), vec2(0.32, 0.26))), FURL, 0.5);
    for (int k = -1; k <= 1; k++) flat_(c, sdSeg(q, H + vec2(float(k) * 0.07, 0.25), H + vec2(float(k) * 0.06, 0.15), 0.007), OL);
    flat_(c, sdEll(q - H - vec2(0.0, -0.1), vec2(0.15, 0.1)), BELLY);
    float bk = t * 0.28;
    float closed = (fract(bk) > 0.95 && hash1(floor(bk)) > 0.2) ? 1.0 : 0.0;
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        vec2 E = H + vec2(fs * 0.12, 0.02);
        vec2 dir = gM - E; float dl = length(dir);
        vec2 gz = dl > 0.001 ? dir / dl * min(dl, 0.3) * 0.12 : vec2(0.0);
        float ey = 1.0 - 0.92 * closed;
        float eye = sdEll(q - E, vec2(0.07, 0.08 * ey));
        shape(c, eye, EYE, OL);
        tint(c, max(eye, -(sdCircle(q - E - vec2(0.0, 0.05), 0.09))), ramp(3.2), 0.55);        // iris shade
        if (closed < 0.5) {
            float slit = 0.014 + 0.032 * tw + 0.012 * (0.5 + 0.5 * sin(t * 0.7));
            flat_(c, sdEll(q - E - gz, vec2(slit, 0.072)), pal(0));
            flat_(c, sdCircle(q - E - gz - vec2(-0.02, 0.03), 0.011), pal(5));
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
        flat_(c, sdSeg(q, a, b, 0.004), ramp(4.4));
    }
    for (int i = 0; i < 3; i++) {                       // purring hearts when the cursor is near the head
        float fi = float(i);
        float ph = fract(t * 0.5 + fi * 0.33);
        vec2 hp = H + vec2((fi - 1.0) * 0.14 + 0.04 * sin(t * 3.0 + fi), 0.35 + ph * 0.3);
        float hv = clamp((tw - 0.2) * 2.0, 0.0, 1.0);
        tint(c, sdHeart(q - hp, 0.02 * (1.0 - ph * 0.5)), A1(), hv);
    }
    return c;
}

// ================================================================================================
// Theme 3: koi pond. Fish swim lazy loops and drift toward the cursor, scatter on a click.
// ================================================================================================
vec2 koiPath(float k, float t) {
    return vec2(0.5 * sin(t * (0.21 + 0.05 * k) + k * 2.1), 0.42 * sin(t * (0.17 + 0.04 * k) * 1.3 + k * 1.3 + 1.0));
}
vec4 thKoi(vec2 q, float t) {
    vec3 OL = pal(0);
    float w = 0.5 + 0.5 * sin(q.y * 14.0 + sin(q.x * 6.0 + t * 0.7) * 1.4 - t * 0.9);
    float caustic = pow(0.5 + 0.5 * sin(q.x * 18.0 + sin(q.y * 11.0 + t * 0.6) * 2.0) * sin(q.y * 16.0 + sin(q.x * 9.0 - t * 0.5) * 2.0), 6.0);
    vec4 c = vec4(ramp(0.8 + 1.9 * clamp(q.y * 0.3 + 0.35, 0.0, 1.0) + 0.25 * w + 0.5 * caustic) + gGrain, 1.0);
    // lily pads
    for (int i = 0; i < 4; i++) {
        float fi = float(i);
        vec2 lp = vec2(hash1(fi + 2.0) * 1.3 - 0.65, hash1(fi + 8.0) * 1.1 - 0.55) + vec2(0.02 * sin(t * 0.5 + fi), 0.02 * cos(t * 0.4 + fi));
        float r0 = 0.15 + 0.05 * hash1(fi + 3.0);
        vec2 d = q - lp;
        float pad = sdCircle(d, r0);
        float notch = sdTri(d, vec2(0.0), vec2(r0 * 1.2, r0 * 0.28), vec2(r0 * 1.2, -r0 * 0.28));
        tint(c, sdCircle(d - vec2(0.012, -0.015), r0), pal(0), 0.3);
        shape(c, max(pad, -notch), ramp(2.8), OL);
        flat_(c, abs(max(pad, -notch) + 0.02), ramp(3.4));
        if (i == 1) { flat_(c, sdCircle(d - vec2(0.02, 0.02), 0.05), A1()); flat_(c, sdCircle(d - vec2(0.02, 0.02), 0.02), pal(5)); }
    }
    // fish: a tapered body drawn as one smooth shape, with translucent fins and koi patches
    for (int k = 0; k < 3; k++) {
        float fk = float(k);
        vec2 hd = koiPath(fk, t), prev = koiPath(fk, t - 0.4);
        vec2 dir = normalize(hd - prev + vec2(1e-4));
        float pull = 0.6 * gH * smoothstep(1.5, 0.2, length(gM - hd));
        vec2 chase = gM + vec2(0.18 * cos(t * 1.1 + fk * 2.1), 0.18 * sin(t * 0.9 + fk * 2.1));
        hd = mix(hd, chase, pull);
        vec2 away = normalize(hd - click * vec2(1.0, -1.0) + vec2(1e-4));                  // a click scatters them
        hd += away * 0.22 * exp(-gCl * 1.8) * (1.0 - exp(-gCl * 14.0));
        vec2 dir2 = normalize(mix(dir, normalize(chase - hd + vec2(1e-4)), pull) + away * exp(-gCl * 2.0) * 0.8 + vec2(1e-4));
        vec2 perp = vec2(-dir2.y, dir2.x);
        float spd = 4.0 + 3.0 * pull + 5.0 * exp(-gCl * 2.0);
        // body chain
        float dBody = 1e3, sBody = 0.0;
        vec2 Pp = hd, Pm = hd;
        for (int i = 1; i < 9; i++) {
            float fi = float(i);
            vec2 P = hd - dir2 * 0.075 * fi + perp * sin(t * spd - fi * 0.8 + fk) * 0.02 * fi;
            float hh;
            vec2 pa = q - Pp, ba = P - Pp;
            hh = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
            float di = length(pa - ba * hh) - mix(0.095 - 0.0105 * (fi - 1.0), 0.095 - 0.0105 * fi, hh);
            if (di < dBody) { dBody = di; sBody = fi - 1.0 + hh; }
            if (i == 3) Pm = P;
            Pp = P;
        }
        vec2 tailBase = Pp;
        vec2 sway = perp * sin(t * spd - 9.0 * 0.8 + fk) * 0.07;
        vec2 f1 = tailBase - dir2 * 0.2 + perp * 0.12 + sway, f2 = tailBase - dir2 * 0.2 - perp * 0.12 + sway;
        float dTail = sdTri(q, tailBase, f1, f2) - 0.018;
        float dF1 = sdTri(q, Pm + perp * 0.06, Pm + perp * 0.17 - dir2 * 0.1, Pm + perp * 0.07 - dir2 * 0.08) - 0.012;
        float dF2 = sdTri(q, Pm - perp * 0.06, Pm - perp * 0.17 - dir2 * 0.1, Pm - perp * 0.07 - dir2 * 0.08) - 0.012;
        tint(c, sdCircle(q - hd - vec2(0.02, -0.03), 0.1), pal(0), 0.12);
        float dFin = min(dTail, min(dF1, dF2));
        over(c, OL, cov(dFin - OLW));
        over(c, mix(pal(5), A1(), 0.15), cov(dFin) * 0.9);
        over(c, OL, cov(dBody - OLW));
        float pat = smoothstep(-0.15, 0.15, sin(sBody * 1.7 + fk * 2.3) + 0.35 * sin(sBody * 4.3 + fk));
        vec3 skin = mix(ramp(4.9), mix(A1(), ramp(3.6), 0.25 * (1.0 - pat)), pat);
        skin = mix(skin, ramp(3.2), clamp(-dBody * 5.0 - 0.2, 0.0, 0.4));                  // a little shading toward the centre line
        over(c, skin, cov(dBody));
        flat_(c, sdCircle(q - hd - perp * 0.04 - dir2 * 0.02, 0.012), OL);
        flat_(c, sdCircle(q - hd + perp * 0.04 - dir2 * 0.02, 0.012), OL);
    }
    // ripples from the cursor
    if (gH > 0.05) {
        for (int i = 0; i < 3; i++) {
            float ph = fract(t * 0.7 + float(i) * 0.33);
            tint(c, abs(length(q - gM) - ph * 0.3) - 0.004, pal(5), (1.0 - ph) * 0.9 * gH);
        }
    }
    return c;
}

// ================================================================================================
// Theme 4: sakura night. Moon, mountains, a torii gate and petals the cursor blows around; a
// click sends a gust through them.
// ================================================================================================
vec4 thSakura(vec2 q, float t) {
    vec3 OL = pal(0);
    vec4 c = vec4(ramp(0.6 + 2.6 * clamp(q.y * 0.5 + 0.35, 0.0, 1.0)) + gGrain, 1.0);
    for (int i = 0; i < 16; i++) {
        float fi = float(i);
        vec2 sp = vec2(hash1(fi) * 1.8 - 0.9, hash1(fi + 4.0) * 0.5 + 0.35);
        float tw = 0.5 + 0.5 * sin(t * 2.0 + fi * 5.0);
        flat_(c, sdCircle(q - sp, 0.004 + 0.004 * tw), pal(5));
    }
    vec2 MO = vec2(-0.3, 0.38);
    glow(c, sdCircle(q - MO, 0.28), ramp(4.4), 0.18, 0.5);
    shape(c, sdCircle(q - MO, 0.28), pal(5), ramp(4.3));
    flat_(c, sdCircle(q - MO - vec2(0.08, 0.05), 0.05), ramp(4.5));
    flat_(c, sdCircle(q - MO - vec2(-0.09, -0.08), 0.035), ramp(4.5));
    float far = -0.12 + 0.16 * sin(q.x * 3.1 + 1.0) + 0.07 * sin(q.x * 7.3);
    over(c, ramp(1.2), cov(q.y - far));
    float mid = -0.27 + 0.12 * sin(q.x * 2.3 + 4.0) + 0.05 * sin(q.x * 6.1);
    over(c, ramp(0.8), cov(q.y - mid));
    float near = -0.4 + 0.1 * sin(q.x * 4.3 + 2.0) + 0.05 * sin(q.x * 9.0);
    over(c, pal(0), cov(q.y - near));
    // torii gate
    vec3 RED = A1();
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        float pil = sdBox(q - vec2(fs * 0.3, -0.18), vec2(0.04, 0.37));
        shape(c, pil, RED, OL);
        tint(c, max(pil, -sdBox(q - vec2(fs * 0.3 - 0.012, -0.18), vec2(0.04, 0.37))), pal(0), 0.3);
        flat_(c, sdBox(q - vec2(fs * 0.3 - 0.026, -0.18), vec2(0.006, 0.36)), ramp(4.6) * 0.45 + RED * 0.55);
    }
    shape(c, sdBox(q - vec2(0.0, 0.0), vec2(0.4, 0.028)), RED, OL);
    shape(c, sdSeg(q, vec2(-0.5, 0.2), vec2(0.5, 0.2), 0.03), pal(0), OL);
    shape(c, sdSeg(q, vec2(-0.42, 0.17), vec2(-0.5, 0.25), 0.026), pal(0), OL);
    shape(c, sdSeg(q, vec2(0.42, 0.17), vec2(0.5, 0.25), 0.026), pal(0), OL);
    shape(c, sdBox(q - vec2(0.0, 0.09), vec2(0.04, 0.07)), RED, OL);
    // lanterns
    float fl = 0.8 + 0.2 * sin(t * 9.0) * sin(t * 5.3);
    for (int s = -1; s <= 1; s += 2) {
        vec2 lp = vec2(float(s) * 0.17, -0.09);
        float ld = sdEll(q - lp, vec2(0.03, 0.045));
        glow(c, ld, ramp(4.6), 0.07 * fl, 0.9);
        shape(c, ld, pal(5), OL);
    }
    // petals: the cursor pushes the wind, a click sends a gust
    float wind = 0.05 * sin(t * 0.3) + 0.35 * gM.x * gH + 0.9 * exp(-gCl * 1.3) * (click.x > 0.0 ? -1.0 : 1.0);
    for (int i = 0; i < 26; i++) {
        float fi = float(i);
        float sp = 0.5 + hash1(fi + 2.0);
        float ph = fract(t * 0.04 * sp + hash1(fi + 3.0));
        float y = 1.0 - ph * 2.1;
        vec2 pp = vec2((hash1(fi + 4.0) * 2.0 - 1.0) * 1.0 + sin(t * 0.9 * sp + fi) * 0.08 + wind * ph * 1.2, y);
        float rot = t * 1.6 * sp + fi;
        vec2 d = q - pp;
        d = vec2(d.x * cos(rot) - d.y * sin(rot), d.x * sin(rot) + d.y * cos(rot));
        flat_(c, sdEll(d, vec2(0.022, 0.011)), (mod(fi, 3.0) < 1.0) ? pal(5) : mix(A1(), pal(5), 0.4));
    }
    return c;
}

// ================================================================================================
// Theme 5: astronaut. A chibi astronaut floats past a ringed planet. The eyes behind the visor
// follow the cursor, the arm waves when it is close or when you click.
// ================================================================================================
vec4 thAstro(vec2 q, float t) {
    vec3 OL = pal(0);
    float neb = sin(q.x * 3.1 + sin(q.y * 2.3 + t * 0.05) * 1.3) * sin(q.y * 2.7 - q.x * 1.7 + t * 0.04);
    vec4 c = vec4(ramp(0.0 + 0.9 * (1.0 - length(q) * 0.7) + 0.35 * max(neb, 0.0)) + gGrain, 1.0);
    c.rgb = mix(c.rgb, A2() * 0.55, max(neb, 0.0) * 0.18);
    for (int l = 0; l < 3; l++) {                                                       // stars in three layers
        float sc = 12.0 + 12.0 * float(l);
        vec2 g = q * sc + vec2(t * 0.15 * float(l + 1), 0.0);
        vec2 id = floor(g);
        float h = hash21(id + float(l) * 17.0);
        if (h > 0.55) {
            vec2 sp = id + 0.5 + (vec2(hash21(id + 3.1), hash21(id + 7.7)) - 0.5) * 0.7;
            float tw = 0.5 + 0.5 * sin(t * (2.0 + 3.0 * h) + h * 40.0);
            flat_(c, (length(g - sp) - (0.06 + 0.07 * tw * h)) / sc, ramp(3.0 + 2.0 * h));
        }
    }
    // planet with rings
    vec2 PC = vec2(-0.42, -0.42); float PR = 0.34;
    vec2 pl = rot2(0.35) * (q - PC);
    float ringE = length(pl / vec2(1.0, 0.28));
    float ringD = abs(ringE - PR * 1.55) - PR * 0.2;
    if (pl.y > 0.0) flat_(c, ringD, mix(ramp(2.4), ramp(3.5), 0.5 + 0.5 * sin(ringE * 40.0)));
    float pd = sdCircle(q - PC, PR);
    vec3 nrm = vec3((q - PC) / PR, sqrt(max(1.0 - dot((q - PC) / PR, (q - PC) / PR), 0.0)));
    float ndl = dot(nrm, normalize(vec3(0.6, 0.5, 0.65)));
    float bands = 0.5 + 0.5 * sin(nrm.y * 9.0 + 1.4 * sin(nrm.x * 3.0 + t * 0.1));
    over(c, ramp(0.8 + (ndl * 0.5 + 0.5) * 3.3 + bands * 0.5), cov(pd));
    tint(c, abs(pd + 0.012), pal(0), 0.5);
    if (pl.y <= 0.0) flat_(c, ringD, mix(ramp(2.8), ramp(4.0), 0.5 + 0.5 * sin(ringE * 40.0)));

    // the astronaut
    float wv = clamp(gH * smoothstep(1.0, 0.3, length(gM - vec2(0.15, 0.05))) + exp(-gCl * 1.2), 0.0, 1.0);
    vec2 A = vec2(0.17 + 0.03 * sin(t * 0.45), 0.02 + 0.05 * sin(t * 0.65)) - clamp(gM, vec2(-1.0), vec2(1.0)) * 0.015 * gH;
    float tilt = 0.08 * sin(t * 0.5) + 0.05 * clamp(gM.x, -1.0, 1.0) * gH;
    vec2 a = rot2(-tilt) * (q - A);
    for (int i = 0; i < 12; i++) {                                                      // tether
        float fi = float(i);
        vec2 tp = vec2(-0.1 - 0.075 * fi, -0.12 - 0.02 * fi + 0.035 * sin(t * 1.4 + fi * 0.7));
        flat_(c, sdCircle(a - tp, 0.011), ramp(4.0));
    }
    shape(c, sdRBox(a - vec2(-0.02, -0.07), vec2(0.17, 0.17), 0.05), ramp(2.0), OL);                  // backpack
    for (int s = -1; s <= 1; s += 2) {                                                              // legs
        float fs = float(s);
        float fl = sin(t * 1.1 + fs) * 0.05;
        shape(c, sdSeg(a, vec2(fs * 0.06, -0.2), vec2(fs * 0.09 + fl, -0.4), 0.05), ramp(4.2), OL);
        shape(c, sdEll(a - vec2(fs * 0.09 + fl, -0.42), vec2(0.06, 0.04)), ramp(2.2), OL);
    }
    float torso = sdEll(a - vec2(0.0, -0.1), vec2(0.15, 0.17));
    shape(c, torso, ramp(4.5), OL);
    tint(c, max(torso, -sdEll(a - vec2(-0.05, -0.08), vec2(0.15, 0.17))), ramp(3.0), 0.5);
    shape(c, sdRBox(a - vec2(0.0, -0.1), vec2(0.075, 0.05), 0.015), ramp(1.4), OL);                 // chest panel
    flat_(c, sdCircle(a - vec2(-0.035, -0.1), 0.014), A1());
    flat_(c, sdCircle(a - vec2(0.0, -0.1), 0.014), pal(5));
    flat_(c, sdCircle(a - vec2(0.035, -0.1), 0.014), A2());
    for (int s = -1; s <= 1; s += 2) {                                                              // arms
        float fs = float(s);
        vec2 sh = vec2(fs * 0.14, -0.04);
        vec2 hand = sh + vec2(fs * 0.12, -0.12 + 0.04 * sin(t * 1.3 + fs));
        if (fs > 0.0) hand = mix(hand, sh + vec2(0.1, 0.2) + vec2(0.04 * sin(t * 9.0), 0.03 * sin(t * 9.0)), wv);
        shape(c, sdSeg(a, sh, hand, 0.04), ramp(4.4), OL);
        shape(c, sdCircle(a - hand, 0.05), ramp(2.6), OL);
    }
    vec2 hc = vec2(0.0, 0.17);                                                                      // helmet
    float helm = sdCircle(a - hc, 0.22);
    shape(c, helm, ramp(4.8), OL);
    flat_(c, abs(sdCircle(a - hc, 0.19)) - 0.006, ramp(3.4));
    float visor = sdEll(a - hc - vec2(0.0, -0.01), vec2(0.165, 0.13));
    shape(c, visor, ramp(0.5), OL);
    for (int s = -1; s <= 1; s += 2) {                                                              // eyes behind the glass
        float fs = float(s);
        vec2 E = hc + vec2(fs * 0.06, -0.015);
        vec2 gz = clamp((gM - (A + E)) * 0.4, vec2(-0.02), vec2(0.02));
        float blink = (fract(t * 0.3) > 0.95) ? 0.15 : 1.0;
        float ed = sdEll(a - E, vec2(0.036, 0.05 * blink));
        if (visor < 0.0) {
            flat_(c, ed, pal(5));
            flat_(c, sdEll(a - E - gz, vec2(0.02, 0.032 * blink)), pal(0));
            flat_(c, sdCircle(a - E - gz - vec2(-0.007, 0.012), 0.006), pal(5));
        }
    }
    tint(c, max(visor, abs(length(a - hc - vec2(-0.03, 0.05)) - 0.13) - 0.012), pal(5), 0.4 * step(0.0, a.y - hc.y));   // glass reflection
    flat_(c, sdSeg(a, hc + vec2(0.1, 0.2), hc + vec2(0.14, 0.3), 0.012), OL);                       // antenna
    float on = 0.5 + 0.5 * sin(t * 4.0);
    glow(c, sdCircle(a - hc - vec2(0.14, 0.31), 0.02), A1(), 0.05, 0.8 * on);
    flat_(c, sdCircle(a - hc - vec2(0.14, 0.31), 0.02), on > 0.5 ? A1() : ramp(2.0));
    return c;
}

// ================================================================================================
// Theme 6: mecha eye. A sentinel eye in rotating rings; the pupil tracks the cursor, a scan line
// sweeps the iris and a shutter blinks now and then (and on a click).
// ================================================================================================
vec4 thMecha(vec2 q, float t) {
    vec3 OL = pal(0);
    float r = length(q), a = atan(q.y, q.x);
    vec2 hx = q * 7.0; hx.x += hx.y * 0.577;
    float grid = min(abs(fract(hx.x) - 0.5), abs(fract(hx.y) - 0.5));
    vec4 c = vec4(mix(ramp(1.3), ramp(0.5), smoothstep(0.0, 0.9, r)) + gGrain, 1.0);
    over(c, ramp(2.2), clamp(0.5 - (grid - 0.03) / (gPX * 14.0), 0.0, 1.0) * 0.5);
    flat_(c, abs(r - 0.78) - 0.007, ramp(3.2));
    float rot1 = t * 0.2;
    float ringO = abs(r - 0.7) - 0.05;
    float seg = fract((a + rot1) / TAU * 36.0);
    over(c, seg < 0.55 ? ramp(2.4) : ramp(1.4), cov(ringO));
    tint(c, abs(ringO) - 0.003, OL, 0.8);
    float rot2 = -t * 0.45;
    float seg2 = fract((a + rot2) / TAU * 6.0);
    float ringM = abs(r - 0.57) - 0.045;
    over(c, seg2 < 0.7 ? ramp(4.0) : ramp(1.6), cov(ringM));
    tint(c, abs(ringM) - 0.003, OL, 0.8);

    vec2 pup = clamp(gM * 0.3, vec2(-0.14), vec2(0.14));
    float eyeR = 0.44;
    float bk = t * 0.17;
    float lidOpen = ((fract(bk) > 0.95 && hash1(floor(bk)) > 0.3) ? 0.12 : 1.0) * (gCl < 0.25 ? 0.2 + 0.8 * smoothstep(0.0, 0.25, gCl) : 1.0);
    float sclera = sdCircle(q, eyeR);
    float opening = max(sclera, abs(q.y) - eyeR * lidOpen);
    shape(c, opening, pal(5), OL);
    vec2 d = q - pup;
    float ir = length(d), ia = atan(d.y, d.x);
    float irisD = max(sdCircle(d, 0.3), abs(q.y) - eyeR * lidOpen);
    float band = clamp(ir / 0.3, 0.0, 1.0);
    float spokes = 0.5 + 0.5 * sin(ia * 24.0);
    vec3 icol = ramp(2.0 + band * 1.8 + spokes * 0.5);
    float fan = abs(fract(ia / TAU * 9.0 + t * 0.05) - 0.5);
    icol = mix(icol, ramp(1.2), smoothstep(0.35, 0.5, fan) * 0.6 * band);
    over(c, icol, cov(irisD));
    over(c, OL, cov(abs(irisD) - 0.004));
    flat_(c, max(sdCircle(d, 0.12 + 0.03 * sin(t * 2.0)), abs(q.y) - eyeR * lidOpen), OL);
    float scan = fract(t * 0.35);
    flat_(c, max(irisD, abs(q.y - (-0.3 + 0.6 * scan)) - 0.006), ramp(4.8));
    flat_(c, max(sdBox(d - vec2(-0.09, 0.09), vec2(0.022)) - 0.01, abs(q.y) - eyeR * lidOpen), pal(5));
    if (sclera < 0.0 && abs(q.y) > eyeR * lidOpen) over(c, ramp(1.2), cov(sclera));
    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float aa = fi * TAU / 6.0 + t * 0.3;
        vec2 sp = vec2(cos(aa), sin(aa)) * (0.63 + 0.03 * sin(t * 3.0 + fi));
        flat_(c, sdCircle(q - sp, 0.012), pal(5));
    }
    float flash = exp(-gCl * 3.0);                                                       // click: a ring of light
    tint(c, abs(r - (0.2 + gCl * 0.8)) - 0.01, pal(5), flash);
    return c;
}

// ================================================================================================
// Theme 7: kitsune. A floating fox mask with three tails and wisps of spirit fire; the mask
// turns toward the cursor and the fire flares on a click.
// ================================================================================================
vec4 thKitsune(vec2 q, float t) {
    vec3 OL = pal(0);
    vec4 c = vec4(ramp(0.2 + 1.5 * (1.0 - smoothstep(0.0, 0.95, length(q))) + 0.1 * vnoise(q * 4.0 + t * 0.05)) + gGrain, 1.0);
    // tails, fanned out behind the mask: tapered fur with a white tip
    for (int k = 0; k < 3; k++) {
        float fk = float(k);
        vec2 P = vec2(0.0, -0.22 + 0.03 * sin(t * 1.3));
        float ang = 2.0 - fk * 0.42 + 0.1 * sin(t * 1.1 + fk * 1.7) + 0.15 * gM.x * gH;
        float dT = 1e3, sT = 0.0;
        for (int i = 1; i < 9; i++) {
            float fi = float(i);
            vec2 Pp = P;
            ang += (fk - 1.0) * -0.11 + 0.13 * sin(t * 1.3 + fi * 0.55 + fk * 2.0);
            P += vec2(cos(ang), sin(ang)) * 0.118;
            vec2 pa = q - Pp, ba = P - Pp;
            float hh = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
            float rr = 0.085 + 0.075 * sin(PI * clamp((fi - 1.0 + hh) / 8.0, 0.0, 1.0) * 0.85 + 0.3);   // plump in the middle, tapering to the tip
            float di = length(pa - ba * hh) - rr;
            if (di < dT) { dT = di; sT = fi - 1.0 + hh; }
        }
        over(c, OL, cov(dT - OLW));
        vec3 fur = mix(mix(ramp(2.6), A1(), 0.35), ramp(4.0), clamp(sT / 6.0, 0.0, 1.0));
        fur = mix(fur, pal(5), smoothstep(5.6, 6.6, sT + 0.5 * sin(q.x * 40.0 + q.y * 30.0)));        // white tip with a ragged edge
        over(c, fur, cov(dT));
    }
    // spirit fire orbiting the mask
    float flare = 1.0 + 1.2 * exp(-gCl * 2.0);
    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float ang = t * (0.5 + 0.1 * fi) + fi * 1.3;
        vec2 fp = vec2(cos(ang) * 0.62, sin(ang * 0.9) * 0.5);
        float fl = 0.5 + 0.5 * sin(t * 8.0 + fi * 3.0);
        for (int k = 1; k < 5; k++) {
            float fk = float(k);
            float a2_ = ang - fk * 0.14;
            vec2 tp = vec2(cos(a2_) * 0.62, sin(a2_ * 0.9) * 0.5);
            tint(c, sdCircle(q - tp, (0.03 - 0.005 * fk) * flare), (k < 3) ? ramp(4.6) : A1(), 0.8 - 0.18 * fk);
        }
        glow(c, sdCircle(q - fp, 0.035 * flare), A1(), 0.07, 0.9);
        flat_(c, sdTri(q, fp + vec2(-0.03, 0.0) * flare, fp + vec2(0.03, 0.0) * flare, fp + vec2(0.0, 0.07 + 0.03 * fl) * flare), A1());
        shape(c, sdCircle(q - fp, 0.04 * flare), pal(5), A1());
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
        flat_(c, max(ear, 0.43 - m.y), pal(0));
    }
    float face = smin(sdEll(m - vec2(0.0, 0.08), vec2(0.36, 0.36)), sdTri(m, vec2(-0.26, -0.05), vec2(0.26, -0.05), vec2(0.0, -0.42)), 0.12);
    shape(c, face, pal(5), OL);
    tint(c, max(face, -sdEll(m - vec2(-0.04, 0.1), vec2(0.36, 0.36))), ramp(3.6), 0.55);              // soft shadow on one side
    for (int s = -1; s <= 1; s += 2) {
        float fs = float(s);
        for (int k = 0; k < 3; k++) {
            float fk = float(k);
            flat_(c, sdSeg(m, vec2(fs * 0.2, -0.02 - 0.05 * fk), vec2(fs * (0.34 - 0.05 * fk), -0.1 - 0.07 * fk), 0.011), A1());
        }
        flat_(c, sdSeg(m, vec2(fs * 0.06, 0.2), vec2(fs * 0.25, 0.27), 0.014), A1());
        vec2 E = vec2(fs * 0.15, 0.1);
        float slit = sdSeg(m, E + vec2(-fs * 0.1, -0.04), E + vec2(fs * 0.1, 0.045), 0.02);
        shape(c, slit, pal(0), pal(0));
        vec2 gz = clamp((gM - E) * 0.1, vec2(-0.03), vec2(0.03));
        if (slit < 0.0) flat_(c, sdBox(m - E - gz, vec2(0.012)), A1());
    }
    flat_(c, sdCircle(m - vec2(0.0, -0.37), 0.032), pal(0));
    flat_(c, sdCircle(m - vec2(0.0, 0.24), 0.028), A1());
    flat_(c, sdTri(m, vec2(-0.03, 0.3), vec2(0.03, 0.3), vec2(0.0, 0.34)), A1());
    return c;
}

// ================================================================================================
// Picture themes (id 8 and up): a picture from the user's folder, brought to life. Cut-outs float
// over a soft background; the picture drifts against the cursor for depth, breathes, catches a
// sweep of light and is graded a little toward the wallpaper colours.
// ================================================================================================
vec4 thImage(vec2 uv, float t, float asp, int slot) {
    float r = length(uv);
    float punch = exp(-gCl * 3.0);
    float zoom = 1.06 + 0.012 * sin(t * 0.6) + 0.05 * punch;
    vec2 shift = -mouse * 0.035 * hover + vec2(0.006 * sin(t * 0.5), 0.005 * cos(t * 0.43));
    vec2 bp = uv - shift * 0.4;                                              // the background moves less: depth
    vec4 c = vec4(ramp(0.5 + 2.2 * (1.0 - smoothstep(0.0, 1.05, length(bp))) + 0.3 * vnoise(bp * 2.5 + t * 0.03)) + gGrain, 1.0);
    for (int i = 0; i < 8; i++) {                                           // soft out-of-focus lights
        float fi = float(i);
        vec2 bpos = vec2(sin(t * 0.06 * (0.6 + hash1(fi)) + fi * 2.1) * 0.7, fract(t * 0.02 * (0.5 + hash1(fi + 3.0)) + hash1(fi + 7.0)) * 2.2 - 1.1);
        tint(c, sdCircle(bp - bpos, 0.05 + 0.06 * hash1(fi + 5.0)), ramp(3.4 + hash1(fi)), 0.13);
    }
    vec2 u = (uv + shift) / zoom * 0.5 + 0.5;
    if (asp > 1.0) u.x = 0.5 + (u.x - 0.5) / asp; else u.y = 0.5 + (u.y - 0.5) * asp;
    vec4 s = slot == 0 ? texture(texA, u) : texture(texB, u);
    s *= step(0.0, u.x) * step(u.x, 1.0) * step(0.0, u.y) * step(u.y, 1.0);
    c.rgb = c.rgb * (1.0 - s.a) + s.rgb;                                    // textures are premultiplied
    float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
    c.rgb = mix(c.rgb, ramp(0.3 + lum * 4.4), 0.26);
    float sw = fract(t * 0.07) * 3.2 - 1.2;                                 // a slow sweep of light
    c.rgb += pal(5) * exp(-pow((uv.x * 0.7 + uv.y * 0.55 - sw) * 5.0, 2.0)) * 0.1;
    for (int i = 0; i < 12; i++) {                                          // motes drifting up
        float fi = float(i);
        vec2 mp = vec2((hash1(fi + 11.0) * 2.0 - 1.0) * 0.85 + 0.05 * sin(t * 0.7 + fi), fract(t * 0.05 * (0.5 + hash1(fi + 13.0)) + hash1(fi + 17.0)) * 2.1 - 1.05);
        float tw = 0.5 + 0.5 * sin(t * 3.0 + fi * 5.0);
        flat_(c, sdCircle(uv - vec2(mp.x, -mp.y), 0.004 + 0.004 * hash1(fi)), mix(c.rgb, pal(5), 0.5 + 0.5 * tw));
    }
    c.rgb *= 1.0 - 0.3 * smoothstep(0.5, 1.0, r);
    c.rgb += pal(5) * punch * 0.12;                                         // click: a soft flash
    return c;
}

// ---- theme dispatch ----------------------------------------------------------------------------------
vec4 renderTheme(float id, vec2 uv, float t, int slot) {
    vec2 q = vec2(uv.x, -uv.y);
    int i = int(id + 0.5);
    if (i >= 8) return thImage(uv, t, slot == 0 ? aspectA : aspectB, slot);
    if (i == 1) return thChibi(q, t);
    if (i == 2) return thNeko(q, t);
    if (i == 3) return thKoi(q, t);
    if (i == 4) return thSakura(q, t);
    if (i == 5) return thAstro(q, t);
    if (i == 6) return thMecha(q, t);
    if (i == 7) return thKitsune(q, t);
    return thOrbit(uv, t);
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
    gPX = 2.0 / res;
    gPix = qt_TexCoord0 * res;
    gBay = bayer4(gPix);
    gGrain = (hash21(gPix + fract(t) * 17.0) - 0.5) * (1.0 / 90.0);
    gM = vec2(mouse.x, -mouse.y);
    gH = hover; gSp = speed; gCl = clickT;
    if (r > 1.0 + gPX) { fragColor = vec4(0.0); return; }
    float ang = atan(uv.y, uv.x);

    // ---- rim: a dial with 60 ticks and a marker sweeping round it ------------------------------
    if (r > 0.9) {
        float k = ang / TAU * 60.0;
        float f = abs(fract(k) - 0.5);
        float major = mod(floor(k + 60.0), 5.0) < 0.5 ? 1.0 : 0.0;
        float inner = mix(0.95, 0.915, major);
        float sweep = fract((ang / TAU) - t * 0.04);
        float tail = pow(1.0 - sweep, 4.0);
        float tickW = (0.2 - f) * r * TAU / 60.0;
        float d = max(max(inner - r, r - 0.985), -tickW);
        vec3 col = mix(ramp(1.2 + major * 1.0), ramp(3.0 + 2.0 * tail), clamp(tail * 1.6, 0.0, 1.0));
        float al = min(cov(d) * (0.55 + 0.45 * clamp(tail * 1.6, 0.0, 1.0) + 0.3 * major), 1.0);
        fragColor = vec4(col * al, al) * qt_Opacity;
        return;
    }

    // ---- the theme (two while a transition runs) -------------------------------------------------
    // Cursor ripples bend the picture a little, like touching water.
    vec2 wuv = uv;
    for (int i = 0; i < 8; i++) {
        vec4 tp = trailAt(i);
        if (tp.w > 0.5) {
            vec2 d = uv - tp.xy; float dl = length(d);
            float R = tp.z * 0.42;
            float env = exp(-pow((dl - R) * 11.0, 2.0)) * (1.0 - tp.z / 1.4);
            wuv += (dl > 0.001 ? d / dl : vec2(0.0)) * sin((dl - R) * 70.0) * env * 0.006;
        }
    }
    vec4 sc = renderTheme(theme, wuv, t, 0);
    if (blend > 0.001) {
        float dd = length(uv - click);
        float front = blend * 3.0;
        float n = 0.55 * gBay + 0.45 * hash21(gPix);
        float m = smoothstep(0.0, 0.5, (front - dd) - n * 0.5);
        if (m > 0.0) sc = mix(sc, renderTheme(theme2, wuv, t, 1), m);
        float ringD = abs(dd - (front - 0.3)) - gPX * 1.2;
        sc.rgb = mix(sc.rgb, pal(5), cov(ringD) * (1.0 - blend));
    }

    // ---- ripples drawn on top ----------------------------------------------------------------------
    for (int i = 0; i < 8; i++) {
        vec4 tp = trailAt(i);
        if (tp.w > 0.5) {
            float dl = length(uv - tp.xy);
            float R = tp.z * 0.42;
            float fade = pow(1.0 - tp.z / 1.4, 2.0);
            float ring = cov(abs(dl - R) - 0.003);
            float ring2 = cov(abs(dl - R * 0.7) - 0.0025) * 0.5;
            sc.rgb = mix(sc.rgb, pal(5), (ring + ring2) * fade * 0.55);
        }
    }
    // a faint glint at the cursor itself
    if (hover > 0.01) {
        float dm = length(uv - mouse);
        sc.rgb += pal(5) * exp(-dm * dm * 260.0) * 0.12 * hover;
    }

    float al = sc.a * (1.0 - smoothstep(0.86, 0.885, r));                       // soft edge toward the dial
    fragColor = vec4(sc.rgb * (sc.a > 0.001 ? al / sc.a : 0.0), al) * qt_Opacity;
}
