.pragma library
// Record animation: a real 3D scene drawn in characters, running without cuts.
//
//  - A solid that keeps morphing between sphere, torus, rounded cube and octahedron while it
//    twists, ripples and tumbles. It is ray-marched and lit, so heavy glyphs (@ #) are lit
//    faces, light ones (. :) are shadow, and distance fades things out.
//  - Two gyroscope rings and four satellites orbit it, passing in front of and behind it.
//  - A perspective grid floor runs away from the camera, with light pulses travelling along it.
//  - Stars stream toward the viewer, and near ones stretch into streaks.
//  - The camera orbits and dollies in and out, and the light circles the scene.
//
// Every value is a smooth function of time, so nothing switches and nothing repeats.
//
// begin(t) prepares one frame; cell(gx, gy, N, t, out) fills out.v (0..1), out.c (glyph) and
// out.h (palette position) for one cell of an N x N grid.

var TAU = Math.PI * 2;
var RAMP = " .:-=+*#%@";
var RIM = " // SIGNAL // 0x7F // NODE_09 // SYNC // LINK 100 // ";
var HATCH = ["-", "\\", "|", "/"];   // screen-space line glyphs by direction

function clamp(v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }
function fract(v) { return v - Math.floor(v); }
function smooth(a, b, x) { var t = clamp((x - a) / (b - a)); return t * t * (3 - 2 * t); }
function ramp(v) { return RAMP.charAt(Math.min(9, Math.floor(clamp(v) * 10))); }
function osc(t, period, phase) { return 0.5 + 0.5 * Math.sin(t * TAU / period + phase); }
function hash(a, b) {
    var h = (Math.imul(a | 0, 374761393) + Math.imul(b | 0, 668265263)) | 0;
    h = Math.imul(h ^ (h >>> 13), 1274126177);
    return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
}

// Rotation matrix Rz * Ry * Rx as 9 numbers, row by row.
function rotM(ax, ay, az) {
    var sx = Math.sin(ax), cx = Math.cos(ax), sy = Math.sin(ay), cy = Math.cos(ay), sz = Math.sin(az), cz = Math.cos(az);
    return [cz * cy, cz * sy * sx - sz * cx, cz * sy * cx + sz * sx,
            sz * cy, sz * sy * sx + cz * cx, sz * sy * cx - cz * sx,
            -sy, cy * sx, cy * cx];
}

var FLOOR_Y = -1.75, BOUND = 2.05, TAN = 0.62, SCALE = 1.35;
var STAR_N = 80, MAX_N = 48, STEPS = 18;

// Lookup tables: map() runs about twenty times per cell, so trig is looked up there, not computed.
var TBL = 256, SINT = [], COST = [];
for (var ti = 0; ti < TBL; ti++) { SINT.push(Math.sin(ti * TAU / TBL)); }
function fsin(a) { return SINT[(a * (TBL / TAU)) & (TBL - 1)]; }          // any angle, nearest entry
var TW_RANGE = 2.2, TW_N = 256;                                          // twist angle -2.2 .. 2.2 rad
for (var tj = 0; tj < TW_N; tj++) { var tk = (tj / (TW_N - 1) * 2 - 1) * TW_RANGE; COST.push([Math.cos(tk), Math.sin(tk)]); }

var W = {
    t: -1,
    ro: [0, 0, 4], fw: [0, 0, -1], rt: [1, 0, 0], up: [0, 1, 0], dist: 4,
    O: rotM(0, 0, 0), w0: 1, w1: 0, w2: 0, w3: 0, twist: 0, disp: 0,
    R1: rotM(0, 0, 0), R2: rotM(0, 0, 0), rr1: 1.45, rr2: 1.85,
    sat: [[0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0]],
    L: [0.5, 0.7, 0.5], pulse: 0, hue: 0,
    stars: new Array(STAR_N), N: 0,
    sv: new Float32Array(MAX_N * MAX_N), sc: new Array(MAX_N * MAX_N), sh: new Float32Array(MAX_N * MAX_N)
};
for (var si = 0; si < STAR_N; si++) W.stars[si] = { a: hash(si, 1) * TAU, k: 0.12 + 0.88 * hash(si, 2), p: hash(si, 3), s: 0.5 + hash(si, 4) };

var MAT = 0;   // what the last map() call was closest to: 0 solid, 1 ring, 2 satellite

function begin(t, N) {
    if (t === W.t) return;
    W.t = t; W.N = N;

    // Camera: slow orbit, a gentle dolly and a bobbing pitch, always looking at the centre.
    var dist = 3.6 + 0.45 * Math.sin(t * 0.071), yaw = t * 0.05 + 0.5 * Math.sin(t * 0.031), pitch = 0.3 + 0.15 * Math.sin(t * 0.043 + 1);
    var cp = Math.cos(pitch);
    var ro = W.ro; ro[0] = Math.sin(yaw) * cp * dist; ro[1] = Math.sin(pitch) * dist; ro[2] = Math.cos(yaw) * cp * dist;
    W.dist = dist;
    var fw = W.fw; fw[0] = -ro[0] / dist; fw[1] = -ro[1] / dist; fw[2] = -ro[2] / dist;
    var rx = -fw[2], rz = fw[0], rl = Math.sqrt(rx * rx + rz * rz) || 1;   // right = forward x world-up
    var rt = W.rt; rt[0] = rx / rl; rt[1] = 0; rt[2] = rz / rl;
    var up = W.up;   // up = right x forward
    up[0] = rt[1] * fw[2] - rt[2] * fw[1]; up[1] = rt[2] * fw[0] - rt[0] * fw[2]; up[2] = rt[0] * fw[1] - rt[1] * fw[0];

    // The solid: four shapes, each fading in and out on its own period, blended.
    var a0 = osc(t, 29, 0.0), a1 = osc(t, 41, 2.0), a2 = osc(t, 53, 4.0), a3 = osc(t, 37, 1.0);
    a0 = a0 * a0 * a0; a1 = a1 * a1 * a1; a2 = a2 * a2 * a2; a3 = a3 * a3 * a3;
    var sum = a0 + a1 + a2 + a3 + 0.02;
    W.w0 = a0 / sum; W.w1 = a1 / sum; W.w2 = a2 / sum; W.w3 = a3 / sum;
    W.twist = 0.9 * Math.sin(t * 0.09) + 0.2;
    W.disp = 0.03 + 0.05 * osc(t, 23, 0.5);
    W.O = rotM(t * 0.19, t * 0.13 + 1, t * 0.09);

    // Gyroscope rings, tilted and turning against each other.
    W.R1 = rotM(1.1 * Math.sin(t * 0.08), t * 0.21, 0.6 * Math.sin(t * 0.05 + 1));
    W.R2 = rotM(0.7 + t * 0.11, -t * 0.16, 1.0 * Math.sin(t * 0.07));
    W.rr1 = 1.45 + 0.1 * Math.sin(t * 0.17); W.rr2 = 1.85 + 0.08 * Math.sin(t * 0.13 + 2);

    // Satellites on their own tilted orbits.
    for (var i = 0; i < 4; i++) {
        var ang = t * (0.35 + 0.17 * i) * (i & 1 ? -1 : 1) + i * 1.7, orad = 1.3 + 0.22 * i, tilt = 0.5 + 0.55 * i;
        var s = W.sat[i];
        s[0] = Math.cos(ang) * orad;
        s[1] = Math.sin(ang) * orad * Math.sin(tilt);
        s[2] = Math.sin(ang) * orad * Math.cos(tilt);
    }

    // The light circles the scene.
    var la = t * 0.31, lx = Math.cos(la), lz = Math.sin(la), ly = 0.75 + 0.3 * Math.sin(t * 0.11);
    var ll = Math.sqrt(lx * lx + ly * ly + lz * lz);
    W.L[0] = lx / ll; W.L[1] = ly / ll; W.L[2] = lz / ll;
    W.pulse = t; W.hue = fract(t * 0.009);
    W.tph = (t * 1.4) % TAU + TAU * 4;   // keeps the table index positive

    // Stars into a grid once per frame, so a cell only needs one lookup.
    var sv = W.sv, sc = W.sc, sh = W.sh;
    for (var q = 0; q < N * N; q++) { sv[q] = 0; sc[q] = ""; }
    for (var j = 0; j < STAR_N; j++) {
        var st = W.stars[j], dd = fract(st.p + t * 0.035 * st.s);
        var pr = (0.06 + 0.95 * dd * dd) * st.k * 1.15;
        var gx = Math.floor((Math.cos(st.a) * pr + 1) / 2 * N), gy = Math.floor((Math.sin(st.a) * pr + 1) / 2 * N);
        if (gx < 0 || gy < 0 || gx >= N || gy >= N) continue;
        var idx = gy * N + gx, sval = 0.2 + 0.7 * dd;
        if (sval > sv[idx]) { sv[idx] = sval; sh[idx] = 0.55 + 0.2 * st.k; sc[idx] = dd < 0.45 ? "." : (dd < 0.75 ? "+" : HATCH[Math.floor(fract(st.a / Math.PI + 0.125) * 4) % 4]); }
    }
}

// Distance to the nearest thing in the scene.
function map(x, y, z) {
    var O = W.O;
    var ox = (O[0] * x + O[1] * y + O[2] * z) / SCALE, oy = (O[3] * x + O[4] * y + O[5] * z) / SCALE, oz = (O[6] * x + O[7] * y + O[8] * z) / SCALE;
    var k = W.twist * oy; k = k < -TW_RANGE ? -TW_RANGE : (k > TW_RANGE ? TW_RANGE : k);
    var cs2 = COST[((k + TW_RANGE) / (2 * TW_RANGE) * (TW_N - 1) + 0.5) | 0], c = cs2[0], s = cs2[1];
    var tx = c * ox - s * oz, tz = s * ox + c * oz;
    var ax = Math.abs(tx), ay = Math.abs(oy), az = Math.abs(tz);
    var dS = Math.sqrt(tx * tx + oy * oy + tz * tz) - 0.85;
    var q = Math.sqrt(tx * tx + tz * tz) - 0.7, dT = Math.sqrt(q * q + oy * oy) - 0.27;
    var bx = ax - 0.5, by = ay - 0.5, bz = az - 0.5, mx = bx > 0 ? bx : 0, my = by > 0 ? by : 0, mz = bz > 0 ? bz : 0;
    var dB = Math.sqrt(mx * mx + my * my + mz * mz) + Math.min(Math.max(bx, Math.max(by, bz)), 0) - 0.15;
    var dO = (ax + ay + az - 0.95) * 0.577;
    var best = (W.w0 * dS + W.w1 * dT + W.w2 * dB + W.w3 * dO + W.disp * fsin(5 * (tx + oy * 0.7) + W.tph)) * 0.8 * SCALE;
    MAT = 0;

    var R = W.R1, rx = R[0] * x + R[1] * y + R[2] * z, ry = R[3] * x + R[4] * y + R[5] * z, rz = R[6] * x + R[7] * y + R[8] * z;
    q = Math.sqrt(rx * rx + rz * rz) - W.rr1;
    var d = Math.sqrt(q * q + ry * ry) - 0.05;
    if (d < best) { best = d; MAT = 1; }
    R = W.R2; rx = R[0] * x + R[1] * y + R[2] * z; ry = R[3] * x + R[4] * y + R[5] * z; rz = R[6] * x + R[7] * y + R[8] * z;
    q = Math.sqrt(rx * rx + rz * rz) - W.rr2;
    d = Math.sqrt(q * q + ry * ry) - 0.045;
    if (d < best) { best = d; MAT = 1; }

    for (var i = 0; i < 4; i++) {
        var p = W.sat[i], dx = x - p[0], dy = y - p[1], dz = z - p[2];
        d = Math.sqrt(dx * dx + dy * dy + dz * dz) - 0.11;
        if (d < best) { best = d; MAT = 2; }
    }
    return best;
}

var BAYER = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map(function (b) { return (b + 0.5) / 16; });

function cell(gx, gy, N, t, out) {
    var x = (gx + 0.5) / N * 2 - 1, y = (gy + 0.5) / N * 2 - 1;
    var r = Math.sqrt(x * x + y * y);
    if (r > 1) { out.v = 0; return; }
    var cs = 2 / N;

    if (r > 0.9) {
        // Rim: one ring of status text turning slowly, one character per cell.
        if (r < 0.925) { out.v = 0; return; }
        var slots = Math.floor(TAU * 0.96 * N / 2);
        var rc = RIM.charAt(Math.floor(fract(Math.atan2(y, x) / TAU + t * 0.012) * slots) % RIM.length);
        out.c = rc; out.v = rc === " " ? 0 : 0.55; out.h = 0.05 + 0.1 * Math.sin(t * 0.3 + y);
        return;
    }

    // Ray through this cell.
    var ro = W.ro, fw = W.fw, rt = W.rt, up = W.up;
    var sx = x * TAN, sy = -y * TAN;
    var dx = fw[0] + rt[0] * sx + up[0] * sy, dy = fw[1] + rt[1] * sx + up[1] * sy, dz = fw[2] + rt[2] * sx + up[2] * sy;
    var dl = 1 / Math.sqrt(dx * dx + dy * dy + dz * dz);
    dx *= dl; dy *= dl; dz *= dl;

    // March the solid, rings and satellites inside a bounding sphere around the origin.
    var hit = false, th = 0, steps = 0;
    var b = ro[0] * dx + ro[1] * dy + ro[2] * dz, disc = b * b - (W.dist * W.dist - BOUND * BOUND);
    if (disc > 0) {
        var sq = Math.sqrt(disc), tt = -b - sq, tf = -b + sq;
        if (tt < 0) tt = 0;
        for (steps = 0; steps < STEPS; steps++) {
            var d = map(ro[0] + dx * tt, ro[1] + dy * tt, ro[2] + dz * tt);
            if (d < 0.014) { hit = true; th = tt; break; }
            tt += d;
            if (tt > tf) break;
        }
    }

    // The floor: a grid on a plane under the scene, cut to a round pad.
    var fl = -1, fx = 0, fz = 0;
    if (dy < -0.01) {
        var tfl = (FLOOR_Y - ro[1]) / dy;
        if (tfl > 0 && tfl < 22 && (!hit || tfl < th)) {
            fx = ro[0] + dx * tfl; fz = ro[2] + dz * tfl;
            if (fx * fx + fz * fz < 56) fl = tfl;
        }
    }

    var v = 0, c = " ", h = 0;
    if (hit) {
        var px = ro[0] + dx * th, py = ro[1] + dy * th, pz = ro[2] + dz * th, mat = MAT, e = 0.02;
        var n0 = map(px + e, py - e, pz - e), n1 = map(px - e, py - e, pz + e), n2 = map(px - e, py + e, pz - e), n3 = map(px + e, py + e, pz + e);
        var nx = n0 - n1 - n2 + n3, ny = -n0 - n1 + n2 + n3, nz = -n0 + n1 - n2 + n3;
        var nl = 1 / (Math.sqrt(nx * nx + ny * ny + nz * nz) || 1);
        nx *= nl; ny *= nl; nz *= nl;
        var L = W.L, ndl = nx * L[0] + ny * L[1] + nz * L[2];
        var diff = ndl * 0.5 + 0.5; diff = diff * diff;                       // wrapped light: the dark side keeps its shape
        var fillL = -(nx * L[2] - nz * L[0]) * 0.5 + 0.5; fillL = fillL * fillL * 0.25;   // weak second light from the side
        var ndv = -(nx * dx + ny * dy + nz * dz); if (ndv < 0) ndv = 0;
        var rim = Math.pow(1 - ndv, 3);
        var hx = L[0] - dx, hy = L[1] - dy, hz = L[2] - dz, hl = 1 / Math.sqrt(hx * hx + hy * hy + hz * hz);
        var sp = nx * hx * hl + ny * hy * hl + nz * hz * hl; sp = sp > 0 ? Math.pow(sp, 26) : 0;
        var fog = Math.exp(-(th - 1.8) * 0.2); fog = fog > 1 ? 1 : (fog < 0.3 ? 0.3 : fog);
        var ao = 1 - steps / STEPS * 0.45;
        var lum = (0.05 + 0.62 * diff + fillL + 0.3 * rim + 0.8 * sp) * fog * ao;
        v = Math.max(0.16, clamp(lum));
        var dz4 = (BAYER[(gy & 3) * 4 + (gx & 3)] - 0.5) * 0.11;   // ordered dither: smooth gradients from a few glyph weights
        var vq = clamp(v + dz4);
        if (mat === 0) { c = sp > 0.45 ? "@" : ramp(vq); h = 0.02 + 0.3 * (0.5 + 0.5 * ny) + 0.12 * fog; }
        else if (mat === 1) { c = sp > 0.3 ? "#" : (rim > 0.5 ? "=" : ramp(vq * 1.1)); v = Math.min(1, v * 1.1 + 0.1); h = 0.55 + 0.1 * (0.5 + 0.5 * nx); }
        else { c = v > 0.6 ? "@" : "O"; v = Math.max(v, 0.6); h = 0.85 + 0.05 * ny; }
    } else if (fl > 0) {
        var gxl = Math.abs(fract(fx + 0.5) - 0.5), gzl = Math.abs(fract(fz + 0.5) - 0.5);
        var lw = 0.05 + fl * 0.006, lineX = gxl < lw, lineZ = gzl < lw;
        if (lineX || lineZ) {
            var far = Math.exp(-fl * 0.15), edge = 1 - smooth(5.0, 7.5, Math.sqrt(fx * fx + fz * fz));
            var wave = 0.5 + 0.5 * Math.sin(fl * 1.3 - t * 2.2 + Math.atan2(fz, fx) * 2);
            v = (0.3 + 0.55 * wave) * far * edge;
            c = lineX && lineZ ? "+" : (lineX ? "|" : "-");
            h = 0.62 + 0.15 * wave;
        }
    }
    if (v < 0.08 && !hit) {
        var sidx = gy * N + gx;
        if (W.sv[sidx] > 0) { out.v = W.sv[sidx] * (1 - smooth(0.78, 0.9, r)); out.c = W.sc[sidx]; out.h = W.sh[sidx]; return; }
    }

    // Fade toward the rim so the scene sits inside the text ring.
    v *= 1 - smooth(0.78, 0.9, r);
    out.v = v; out.c = v > 0 ? c : " "; out.h = h + W.hue;
}
