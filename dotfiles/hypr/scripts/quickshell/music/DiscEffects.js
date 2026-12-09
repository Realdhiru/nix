.pragma library
// Record animations used when the track has no cover. Each entry is a scalar field
// v(x, y, c) in [0, 1] over the disc, x and y in [-1, 1]. c is time in segments.
// Every field has period 8 segments (t = 2*pi*c/8); the catalogue cycles every 32
// segments and the QML crossfades the last 15% of each segment into the next field.

var RAMP = " .:-=+*#%@";

function clamp(v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }
function fract(v) { return v - Math.floor(v); }
function s(z) { return 0.5 + 0.5 * Math.sin(z); }
function smooth(a, b, x) { var t = clamp((x - a) / (b - a)); return t * t * (3 - 2 * t); }
function hash(n) { return fract(Math.sin(n * 12.9898) * 43758.5453); }
function tt(c) { return 2 * Math.PI * c / 8; }

// Stable per-track start index and time offset, so the same track always starts the same way.
function seedOf(title, artist) {
    var str = String(title) + "|" + String(artist), h = 0;
    for (var i = 0; i < str.length; i++) h = (h * 31 + str.charCodeAt(i)) % 100003;
    return h % 32;
}

var CATALOG = [
    { glyph: false, f: function (x, y, c) { var t = tt(c), r = Math.sqrt(x * x + y * y);
        return (s(5 * x + t) + s(5 * y + 2 * t) + s(4 * r - 3 * t) + s(5 * (x * Math.cos(t) + y * Math.sin(t)))) / 4; } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        var d1 = Math.sqrt(x * x + y * y), d2 = Math.sqrt((x - 0.4 * Math.cos(t)) * (x - 0.4 * Math.cos(t)) + (y - 0.4 * Math.sin(t)) * (y - 0.4 * Math.sin(t)));
        return 0.5 * s(16 * d1 - t) + 0.5 * s(16 * d2 + t); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), v = 0;
        for (var k = 0; k < 3; k++) {
            var px = 0.6 * Math.cos(t * (k + 1) + k * 2.1), py = 0.6 * Math.sin(t * (2 - k * 0.5) + k);
            v += 0.02 / ((x - px) * (x - px) + (y - py) * (y - py) + 0.02);
        }
        return clamp(v * 0.35); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), a = Math.atan2(y, x), r = Math.sqrt(x * x + y * y);
        return s(3 * a - 10 * r + t); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        var r1 = Math.sqrt((x + 0.7) * (x + 0.7) + y * y), r2 = Math.sqrt((x - 0.7) * (x - 0.7) + y * y);
        return 0.5 * s(22 * r1 - 2 * t) + 0.5 * s(22 * r2 + 2 * t); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        var px = 0.75 * Math.sin(2 * t + 0.3), py = 0.75 * Math.sin(3 * t);
        return 1 / (1 + 40 * ((x - px) * (x - px) + (y - py) * (y - py))); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), r = Math.sqrt(x * x + y * y) + 0.15;
        return s(8 / r - 2 * t) * clamp(1.2 - r); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), a = Math.atan2(y, x), r = Math.sqrt(x * x + y * y);
        var seg = Math.PI / 3, f = Math.abs(fract(a / seg + 0.5) - 0.5) * seg;
        return s(12 * r * f * 3 - t); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), a = Math.atan2(y, x), r = Math.sqrt(x * x + y * y);
        return s(4 * a + 6 * r * r - t); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), r = Math.sqrt(x * x + y * y);
        return s(14 * r - 2 * t) * (1 - r * 0.6); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        return s(12 * y + 2 * Math.sin(4 * x + t)); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        return s(3 * x + t) * s(3 * y + 2 * t) * s(3 * Math.sqrt(x * x + y * y) - t); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        var u = Math.floor(4 * x + 0.5 * Math.sin(t + 3 * y)), w = Math.floor(4 * y + 0.5 * Math.cos(t + 3 * x));
        return (u + w) % 2 === 0 ? 1 : 0.1; } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        var z = 0.4 / (y + 1.05), g = Math.max(Math.abs(fract(x * z * 2 + t / 6.28) - 0.5), Math.abs(fract(z * 2 - t / 6.28) - 0.5));
        return g < 0.06 ? 1 : (y > -0.1 ? 0.15 : 0.05); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), r = Math.sqrt(x * x + y * y) + 0.15, a = Math.atan2(y, x);
        return smooth(0.82, 1, fract(0.8 / r - c / 8)) * (0.5 + 0.5 * Math.sin(a * 10)); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), a = Math.atan2(y, x), r = Math.sqrt(x * x + y * y);
        var h = 0.3 + 0.6 * Math.abs(Math.sin(a * 7 + t) * Math.sin(a * 3 - t)); return r < h ? 1 : 0; } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), u = 4 * y - t;
        return clamp(1 - 6 * Math.abs(x - 0.55 * Math.sin(u))) + 0.5 * clamp(1 - 6 * Math.abs(x + 0.55 * Math.sin(u))); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        return s(9 * (y - 0.3 * Math.cos(5 * x + t) - 0.2 * Math.sin(3 * x - t))); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        return s(10 * (x * Math.cos(t) + y * Math.sin(t)) + 2 * Math.sin(9 * (y * Math.cos(t) - x * Math.sin(t)))); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        return s(14 * (Math.abs(x) + Math.abs(y)) - t); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        return s(16 * Math.max(Math.abs(x), Math.abs(y)) - t); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        return s(7 * (y - 0.4 * Math.sin(3 * x + t))) * s(7 * (y + 0.4 * Math.sin(3 * x + t + 1.5))); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), a = Math.atan2(y, x), r = Math.sqrt(x * x + y * y);
        return s(20 * r - 8 * Math.sin(a * 6 + t)); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        return s(4 * y + 1.5 * Math.sin(3 * x + t) + 0.8 * Math.sin(5 * x - t)) * (1 - Math.abs(y) * 0.5); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        return fract((y + 1) * 0.5 + 0.25 * Math.sin(5 * x + t)); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        var d = Math.max(Math.abs(x), Math.abs(0.5 * x + 0.866 * y), Math.abs(-0.5 * x + 0.866 * y));
        return s(12 * d - t); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), a = Math.atan2(y, x);
        return Math.pow(Math.max(0, Math.cos(a - t)), 4) * (0.4 + 0.6 * s(8 * Math.sqrt(x * x + y * y))); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c), r = Math.sqrt(x * x + y * y);
        return Math.pow(s(12 * r - 2 * t), 4) * (1 - r * 0.5); } },
    { glyph: false, f: function (x, y, c) { var t = tt(c);
        var xr = x * Math.cos(t) - y * Math.sin(t), yr = x * Math.sin(t) + y * Math.cos(t);
        return s(3 * Math.PI * (xr + yr)) * s(3 * Math.PI * (yr - xr)); } },
    { glyph: true,  f: function (x, y, c) { var t = tt(c);
        return s(5 * x + t) * 0.5 + s(5 * y - 2 * t) * 0.5 + 0.2 * s(7 * Math.sqrt(x * x + y * y) - t); } },
    { glyph: true,  f: function (x, y, c) { var t = tt(c), a = Math.atan2(y, x), r = Math.sqrt(x * x + y * y);
        return s(3 * a - 9 * r + t) * clamp(1.1 - r); } },
    { glyph: true,  f: function (x, y, c) { var t = tt(c), h = hash(Math.floor((x + 1) * 12));
        var sp = 1 + Math.floor(h * 3);
        return Math.pow(fract(h + (1 - y) * 0.5 - (c / 8) * sp), 4); } }
];

// Glyph used by glyph-style fields for a value in [0, 1].
function glyphFor(v) { return RAMP.charAt(Math.min(RAMP.length - 1, Math.floor(clamp(v) * RAMP.length))); }
