// NotesCard.qml  --  tactile torn-paper reminder desk window & quick-capture modal for Quickshell (Hyprland)
//
// Desktop desk card is a native Wayland FloatingWindow ("DeskNotes") movable with SUPER + Z
// and resizable with SUPER + X / SUPER + mouse:273. It is automatically maintained at the bottom
// of the window stack beneath active application windows.
//
// Typography dynamically scales with paper dimensions.
// SUPER + I spawns the floating quick-capture memo modal on WlrLayer.Overlay.
// SUPER + SHIFT + I toggles desk card visibility.

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import ".."

Scope {
    id: root

    Theme { id: theme }

    property bool   shown: true
    property bool   quickModalOpen: false
    property real   cardWidth: 420
    property real   cardHeight: 490

    // Dynamic responsive font and layout scaling based on paper dimensions
    readonly property real scaleX: cardWidth / 420.0
    readonly property real scaleY: cardHeight / 490.0
    readonly property real fontScale: Math.max(0.70, Math.min(2.0, Math.min(scaleX, scaleY * 1.15)))

    property string storagePath: Quickshell.env("HOME") + "/.local/share/quickshell-notes/reminders.json"
    property string geomPath: {
        var xdg = Quickshell.env("XDG_STATE_HOME");
        return (xdg && xdg.length > 0 ? xdg : Quickshell.env("HOME") + "/.local/state") + "/desktop/notes/geometry.json";
    }

    // Palette: warm parchment, deep plum-black ink, wine red accents
    property color ink:        "#2c121e"
    property color wine:       "#8c2452"
    property color accent:     theme.primary ? theme.primary : "#f06fb4"

    // Fonts: Installed book serif, typewriter mono, and cursive calligraphy
    property string serifFont: "Cormorant Garamond, DejaVu Serif, serif"
    property string monoFont:  "Courier Prime, JetBrainsMono Nerd Font, monospace"
    property string handFont:  "TeX Gyre Chorus, cursive"

    // ───────────────────────── internal state ─────────────────────────
    property var    items: []
    property int    tab: 0                    // 0 today, 1 soon, 2 someday, 3 done
    property real   now: Date.now()
    property string dayKey: new Date().toDateString()
    property bool   ready: false

    property var shownItems: listFor(items, tab, dayKey)
    property var counts: countsFor(items, dayKey)

    // Dynamic adaptive pagination based on paper height and font scale
    property int curPage: 0
    readonly property int pageSize: Math.max(3, Math.min(10, Math.floor((root.cardHeight - (100 * root.fontScale)) / Math.max(30, 48 * root.fontScale))))
    readonly property int totalPages: Math.max(1, Math.ceil(shownItems.length / pageSize))
    property var displayedItems: pageSlice(shownItems, curPage, pageSize)
    property var oldPageItems: []
    property int flipDir: 1
    property bool flipping: false

    onShownItemsChanged: {
        if (curPage >= totalPages) curPage = Math.max(0, totalPages - 1);
        displayedItems = pageSlice(shownItems, curPage, pageSize);
    }

    onTabChanged: {
        curPage = 0;
        displayedItems = pageSlice(shownItems, 0, pageSize);
    }

    onPageSizeChanged: {
        if (curPage >= totalPages) curPage = Math.max(0, totalPages - 1);
        displayedItems = pageSlice(shownItems, curPage, pageSize);
    }

    function pageSlice(arr, p, sz) {
        var start = p * sz;
        return arr.slice(start, start + sz);
    }

    function turnPage(targetIdx, dir) {
        if (targetIdx === curPage || flipping || targetIdx < 0 || targetIdx >= totalPages) return;
        oldPageItems = displayedItems;
        flipDir = dir;
        curPage = targetIdx;
        displayedItems = pageSlice(shownItems, curPage, pageSize);
        flipping = true;
        flipAnimation.restart();
    }

    // ───────────────────────── helpers ─────────────────────────
    function mix(a, b, t) {
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t,
                       a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t);
    }
    function fade(c, alpha) { return Qt.rgba(c.r, c.g, c.b, alpha); }
    function clone(a) { return JSON.parse(JSON.stringify(a)); }
    function startOfDay(d) { var x = new Date(d); x.setHours(0, 0, 0, 0); return x.getTime(); }
    function endOfToday() { var d = new Date(); d.setHours(23, 59, 59, 999); return d.getTime(); }
    function tidy(s) {
        s = s.replace(/\s+/g, " ").trim();
        return s.length ? s.charAt(0).toUpperCase() + s.slice(1) : s;
    }

    function tabOf(it) {
        if (it.done) return 3;
        if (!it.due) return 2;
        return it.due <= endOfToday() ? 0 : 1;
    }
    function listFor(arr, t, key) {
        var out = [];
        for (var i = 0; i < arr.length; i++) if (tabOf(arr[i]) === t) out.push(arr[i]);
        out.sort(function (a, b) {
            if (!!a.pinned !== !!b.pinned) return a.pinned ? -1 : 1;
            var ad = a.due || 8.64e15, bd = b.due || 8.64e15;
            if (ad !== bd) return ad - bd;
            return a.id - b.id;
        });
        return out;
    }
    function countsFor(arr, key) {
        var c = [0, 0, 0, 0];
        for (var i = 0; i < arr.length; i++) c[tabOf(arr[i])]++;
        return c;
    }

    function urgency(due, nowMs, done) {
        if (!due || done) return 0;
        var h = (due - nowMs) / 3600000;
        if (h <= 0) return 1;
        if (h >= 48) return 0;
        return 0.9 * (1 - h / 48);
    }

    function dueText(ms, nowMs) {
        if (!ms) return "";
        var d = new Date(ms);
        if (ms < nowMs) {
            var mins = Math.floor((nowMs - ms) / 60000);
            if (mins < 1) return "now";
            if (mins < 60) return mins + "m";
            if (mins < 1440) return Math.floor(mins / 60) + "h";
            return Math.floor(mins / 1440) + "d";
        }
        var t = Qt.formatTime(d, "h:mm ap");
        var diff = Math.round((startOfDay(d) - startOfDay(nowMs)) / 86400000);
        if (diff === 0) return t;
        if (diff === 1) return "tmrw " + t;
        if (diff < 7) return Qt.formatDate(d, "ddd") + " " + t;
        return Qt.formatDate(d, "d MMM");
    }

    // ───────────────────────── quick-add parser ─────────────────────────
    function parseQuick(text) {
        var res = { title: "", note: "", due: 0, total: 0, pinned: false };
        var s = " " + text + " ";
        var m;

        var ni = s.indexOf("//");
        if (ni >= 0) {
            res.note = s.slice(ni + 2).trim();
            s = s.slice(0, ni) + " ";
        }

        m = s.match(/^\s*!\s*/);
        if (m) { res.pinned = true; s = " " + s.slice(m[0].length); }

        m = s.match(/\sx(\d+)(?=\s)/i);
        if (m) { res.total = Math.min(99, parseInt(m[1], 10)); s = s.replace(m[0], ""); }

        m = s.match(/\sin\s+(\d+)\s*(minutes?|mins?|m|hours?|hrs?|h|days?|d|weeks?|w)(?=\s)/i);
        if (m) {
            var n = parseInt(m[1], 10);
            var u = m[2].charAt(0).toLowerCase();
            var unit = u === "m" ? 60000 : u === "h" ? 3600000 : u === "d" ? 86400000 : 604800000;
            res.due = Date.now() + n * unit;
            s = s.replace(m[0], "");
            res.title = tidy(s);
            return res;
        }

        var hh = -1, mi = 0;
        m = s.match(/\s(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)(?=\s)/i);
        if (m) {
            hh = parseInt(m[1], 10) % 12;
            if (m[3].toLowerCase() === "pm") hh += 12;
            mi = m[2] ? parseInt(m[2], 10) : 0;
            s = s.replace(m[0], "");
        } else {
            m = s.match(/\s(?:at\s+)?(\d{1,2}):(\d{2})(?=\s)/);
            if (m && parseInt(m[1], 10) < 24 && parseInt(m[2], 10) < 60) {
                hh = parseInt(m[1], 10);
                mi = parseInt(m[2], 10);
                s = s.replace(m[0], "");
            }
        }

        var day = new Date();
        day.setHours(0, 0, 0, 0);
        var hadDay = false, isToday = false;
        m = s.match(/\s(today|tonight|tomorrow|tmrw?|(?:mon|tues?|wed(?:nes)?|thu(?:rs?)?|fri|sat(?:ur)?|sun)(?:day)?)(?=\s)/i);
        if (m) {
            hadDay = true;
            var w = m[1].toLowerCase();
            if (w === "today" || w === "tonight") {
                isToday = true;
                if (w === "tonight" && hh < 0) hh = 20;
            } else if (w === "tomorrow" || w.indexOf("tm") === 0) {
                day.setDate(day.getDate() + 1);
            } else {
                var names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];
                var diff = (names.indexOf(w.slice(0, 3)) - day.getDay() + 7) % 7;
                if (diff === 0) diff = 7;
                day.setDate(day.getDate() + diff);
            }
            s = s.replace(m[0], "");
        }

        if (hadDay || hh >= 0) {
            if (hh < 0) hh = isToday ? Math.min(23, Math.max(9, new Date().getHours() + 1)) : 9;
            day.setHours(hh, mi, 0, 0);
            if (!hadDay && day.getTime() < Date.now()) day.setDate(day.getDate() + 1);
            res.due = day.getTime();
        }

        res.title = tidy(s);
        return res;
    }

    // ───────────────────────── data operations ─────────────────────────
    function commit(arr) {
        items = arr;
        if (ready) store.setText(JSON.stringify(arr, null, 1));
    }
    function mutate(id, fn) {
        var a = clone(items);
        for (var i = 0; i < a.length; i++) {
            if (a[i].id === id) {
                if (fn(a[i]) === false) a.splice(i, 1);
                break;
            }
        }
        commit(a);
    }
    function addQuick(text) {
        var p = parseQuick(text);
        if (!p.title) return false;
        var it = {
            id: Date.now() + Math.floor(Math.random() * 1000),
            title: p.title, note: p.note, due: p.due,
            done: false, pinned: p.pinned,
            have: 0, total: p.total, notified: false
        };
        var a = clone(items);
        a.push(it);
        tab = tabOf(it);
        commit(a);
        return true;
    }
    function setDone(id, val) {
        mutate(id, function (it) {
            it.done = val;
            if (val) {
                it.doneAt = Date.now();
                if (it.total > 0) it.have = it.total;
            } else if (it.total > 0 && it.have >= it.total) {
                it.have = it.total - 1;
            }
        });
    }
    function bump(id) {
        mutate(id, function (it) { it.have = Math.min(it.total, it.have + 1); });
    }
    function remove(id) { mutate(id, function (it) { return false; }); }
    function clearDone() {
        var a = clone(items);
        var filtered = [];
        for (var i = 0; i < a.length; i++) {
            if (!a[i].done) filtered.push(a[i]);
        }
        commit(filtered);
    }

    function checkDue() {
        if (!ready) return;
        var a = clone(items), changed = false, t = Date.now();
        for (var i = 0; i < a.length; i++) {
            var it = a[i];
            if (!it.done && it.due && !it.notified && it.due <= t) {
                it.notified = true;
                changed = true;
                Quickshell.execDetached(["notify-send", "-a", "Reminders", "-u", "normal",
                                         it.title, it.note ? it.note : "due now"]);
            }
        }
        if (changed) commit(a);
    }

    // ───────────────────────── storage plumbing ─────────────────────────
    Process {
        id: mkdir
        command: ["bash", "-c", "mkdir -p \"$(dirname \"" + root.storagePath + "\")\" \"$(dirname \"" + root.geomPath + "\")\" && [ -f \"" + root.storagePath + "\" ] || echo '[]' > \"" + root.storagePath + "\"; [ -f \"" + root.geomPath + "\" ] || echo '{}' > \"" + root.geomPath + "\""]
        running: true
        onExited: root.ready = true
    }

    FileView {
        id: store
        path: root.ready ? root.storagePath : ""
        watchChanges: false
        onLoaded: {
            try {
                var a = JSON.parse(text());
                if (Array.isArray(a)) root.items = a;
            } catch (e) {}
        }
        onLoadFailed: error => {}
    }

    FileView {
        id: geomStore
        path: root.ready ? root.geomPath : ""
        watchChanges: false
        onLoaded: {
            try {
                var g = JSON.parse(text());
                if (g.width !== undefined && g.width >= 280) root.cardWidth = g.width;
                if (g.height !== undefined && g.height >= 240) root.cardHeight = g.height;
            } catch (e) {}
        }
        onLoadFailed: error => {}
    }

    Timer {
        id: geomSaveTimer
        interval: 400
        repeat: false
        onTriggered: {
            if (root.ready) {
                geomStore.setText(JSON.stringify({ width: root.cardWidth, height: root.cardHeight }, null, 1));
            }
        }
    }

    Timer {
        interval: 15000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.now = Date.now();
            var k = new Date().toDateString();
            if (k !== root.dayKey) root.dayKey = k;
            root.checkDue();
        }
    }

    IpcHandler {
        target: "notes"
        function toggle(): void { root.shown = !root.shown; }
        function show(): void { root.shown = true; }
        function hide(): void { root.shown = false; }
        function quickAdd(): void { root.quickModalOpen = true; }
        function add(text: string): void { root.addQuick(text); }
        function clearDone(): void { root.clearDone(); }
    }

    // ───────────────────────── Canvas Paper Rendering Helper ─────────────────────────
    function drawParchmentStack(ctx, w, h, seedBase) {
        var pad = 12;
        var sw = w - pad * 2;
        var sh = h - pad * 2;

        function drawDeckledPath(c, x, y, pw, ph, seed) {
            var s = seed;
            function rnd() {
                s = (s * 16807) % 2147483647;
                return (s / 2147483647) - 0.5;
            }
            var step = 8;
            c.beginPath();
            c.moveTo(x, y);

            // Top
            for (var px = x + step; px < x + pw - step; px += step) {
                c.lineTo(px, y + rnd() * 2.8);
            }
            c.lineTo(x + pw, y);

            // Right
            for (var py = y + step; py < y + ph - step; py += step) {
                c.lineTo(x + pw + rnd() * 2.8, py);
            }
            c.lineTo(x + pw, y + ph);

            // Bottom
            for (px = x + pw - step; px > x + step; px -= step) {
                c.lineTo(px, y + ph + rnd() * 3.2);
            }
            c.lineTo(x, y + ph);

            // Left
            for (py = y + ph - step; py > y + step; py -= step) {
                c.lineTo(x + rnd() * 2.8, py);
            }
            c.closePath();
        }

        // ── Stacked sheet 2 (bottom-most, askew +2.0°) ──
        ctx.save();
        ctx.translate(w / 2, h / 2);
        ctx.rotate(2.0 * Math.PI / 180);
        ctx.translate(-w / 2, -h / 2);

        drawDeckledPath(ctx, pad + 4, pad + 6, sw, sh, seedBase + 101);
        ctx.fillStyle = "#cbb299";
        ctx.fill();
        ctx.strokeStyle = "rgba(120, 80, 50, 0.25)";
        ctx.lineWidth = 0.8;
        ctx.stroke();
        ctx.restore();

        // ── Stacked sheet 1 (middle, askew -1.7°) ──
        ctx.save();
        ctx.translate(w / 2, h / 2);
        ctx.rotate(-1.7 * Math.PI / 180);
        ctx.translate(-w / 2, -h / 2);

        drawDeckledPath(ctx, pad - 3, pad + 3, sw, sh, seedBase + 203);
        ctx.fillStyle = "#dec4a8";
        ctx.fill();
        ctx.strokeStyle = "rgba(120, 80, 50, 0.22)";
        ctx.lineWidth = 0.8;
        ctx.stroke();
        ctx.restore();

        // ── Main top parchment sheet ──
        ctx.save();
        ctx.translate(w / 2, h / 2);
        ctx.rotate(-0.5 * Math.PI / 180);
        ctx.translate(-w / 2, -h / 2);

        // Drop shadow onto underlying sheets
        ctx.shadowColor = "rgba(40, 20, 15, 0.26)";
        ctx.shadowBlur = 10;
        ctx.shadowOffsetX = 2;
        ctx.shadowOffsetY = 4;

        drawDeckledPath(ctx, pad, pad, sw, sh, seedBase + 307);
        ctx.shadowColor = "transparent";

        // Base warm parchment gradient
        var g = ctx.createLinearGradient(pad, pad, pad + sw, pad + sh);
        g.addColorStop(0, "#f8eedb");
        g.addColorStop(0.5, "#f1e2c8");
        g.addColorStop(1, "#e6d1b6");
        ctx.fillStyle = g;
        ctx.fill();

        // Faint age vignette along the torn borders
        if (sw > 50 && sh > 50) {
            var cx = pad + sw / 2;
            var cy = pad + sh / 2;
            var r0 = Math.max(1, Math.min(sw, sh) * 0.32);
            var r1 = Math.max(r0 + 1, Math.max(sw, sh) * 0.72);
            var vg = ctx.createRadialGradient(cx, cy, r0, cx, cy, r1);
            vg.addColorStop(0, "rgba(0,0,0,0)");
            vg.addColorStop(1, "rgba(110, 65, 35, 0.18)");
            ctx.fillStyle = vg;
            ctx.fill();
        }

        // Micro fibers
        var sF = seedBase + 777;
        function rndF() { sF = (sF * 16807) % 2147483647; return (sF / 2147483647); }
        ctx.lineWidth = 0.5;
        for (var i = 0; i < 60; i++) {
            var fx = pad + 15 + rndF() * (sw - 30);
            var fy = pad + 15 + rndF() * (sh - 30);
            var fa = rndF() * Math.PI * 2;
            var flen = 4 + rndF() * 8;
            ctx.strokeStyle = rndF() > 0.5 ? "rgba(90, 50, 25, 0.05)" : "rgba(255, 255, 255, 0.12)";
            ctx.beginPath();
            ctx.moveTo(fx, fy);
            ctx.lineTo(fx + Math.cos(fa) * flen, fy + Math.sin(fa) * flen);
            ctx.stroke();
        }

        // Delicate deckled outline
        ctx.strokeStyle = "rgba(100, 55, 30, 0.30)";
        ctx.lineWidth = 0.8;
        ctx.stroke();

        // ── Authentic Forged Iron Nail (Top Center) ──
        var nx = pad + sw / 2;
        var ny = pad + 18;

        // Puncture depression
        ctx.fillStyle = "rgba(40, 20, 10, 0.30)";
        ctx.beginPath();
        ctx.ellipse(nx, ny + 1, 9, 8, 0, 0, Math.PI * 2);
        ctx.fill();

        // Downward-right directional shadow
        ctx.fillStyle = "rgba(30, 15, 8, 0.38)";
        ctx.beginPath();
        ctx.ellipse(nx + 3, ny + 5, 8, 7, 0.2, 0, Math.PI * 2);
        ctx.fill();

        // Chiseled iron nail head
        ctx.fillStyle = "#261512";
        ctx.beginPath();
        ctx.ellipse(nx, ny, 7.5, 7.5, 0, 0, Math.PI * 2);
        ctx.fill();

        ctx.strokeStyle = "#3e241e";
        ctx.lineWidth = 1;
        ctx.stroke();

        // Inner facet
        ctx.fillStyle = "#381f19";
        ctx.beginPath();
        ctx.ellipse(nx - 0.5, ny - 0.5, 4.5, 4.5, 0, 0, Math.PI * 2);
        ctx.fill();

        // Specular highlight
        ctx.fillStyle = "rgba(180, 155, 145, 0.75)";
        ctx.beginPath();
        ctx.arc(nx - 2, ny - 2, 1.4, 0, Math.PI * 2);
        ctx.fill();

        ctx.restore();
    }

    // ───────────────────────── Desktop Desk Window (Native Hyprland Window) ─────────────────────────
    // Operates as an actual window so SUPER + Z (drag) and SUPER + X / SUPER + mouse:273 (resize)
    // function naturally. Automatically kept lowered beneath active application windows via alter_zorder.
    FloatingWindow {
        id: deskWin
        title: "DeskNotes"
        visible: root.shown
        color: "transparent"
        implicitWidth: root.cardWidth
        implicitHeight: root.cardHeight
        width: root.cardWidth
        height: root.cardHeight

        onWidthChanged: {
            if (width >= 260 && Math.abs(root.cardWidth - width) > 1) {
                root.cardWidth = width;
                geomSaveTimer.restart();
            }
        }
        onHeightChanged: {
            if (height >= 220 && Math.abs(root.cardHeight - height) > 1) {
                root.cardHeight = height;
                geomSaveTimer.restart();
            }
        }

        Item {
            anchors.fill: parent

            // Procedurally rendered aged parchment stack with wrought iron nail
            Canvas {
                id: paperCanvas
                anchors.fill: parent
                Component.onCompleted: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    root.drawParchmentStack(ctx, width, height, 31415);
                }
            }

            // ───────────────────────── Writable Surface ─────────────────────────
            Item {
                id: contentArea
                anchors {
                    fill: parent
                    topMargin: Math.round(44 * Math.min(1.4, root.fontScale))
                    bottomMargin: Math.round(18 * Math.min(1.4, root.fontScale))
                    leftMargin: Math.round(24 * Math.min(1.4, root.fontScale))
                    rightMargin: Math.round(24 * Math.min(1.4, root.fontScale))
                }

                ColumnLayout {
                    anchors.fill: parent
                    spacing: Math.round(6 * root.fontScale)

                    // Header: Category Tabs
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Math.round(8 * root.fontScale)

                        Row {
                            spacing: Math.round(12 * root.fontScale)
                            Repeater {
                                model: ["TODAY", "SOON", "SOMEDAY", "DONE"]
                                delegate: Item {
                                    id: tabDeleg
                                    required property int index
                                    required property string modelData
                                    readonly property bool active: root.tab === index
                                    width: tabText.implicitWidth
                                    height: tabText.implicitHeight + 4

                                    Text {
                                        id: tabText
                                        anchors.centerIn: parent
                                        text: tabDeleg.modelData
                                        font.family: root.serifFont
                                        font.pixelSize: Math.max(10, Math.round(13 * root.fontScale))
                                        font.bold: tabDeleg.active
                                        font.letterSpacing: 1.1 * root.fontScale
                                        color: tabDeleg.active ? root.ink : root.fade(root.ink, 0.45)
                                    }

                                    Rectangle {
                                        anchors.bottom: parent.bottom
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        height: Math.max(1.2, 1.5 * root.fontScale)
                                        color: root.ink
                                        visible: tabDeleg.active
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -4
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.tab = tabDeleg.index
                                    }
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }

                    // Delicate ink line
                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: root.fade(root.ink, 0.18)
                    }

                    // ───────────────────────── Paginated Pages Surface ─────────────────────────
                    Item {
                        id: pageContainer
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true

                        // Mouse wheel page flipper
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.NoButton
                            onWheel: (wheel) => {
                                if (wheel.angleDelta.y < 0) {
                                    if (root.curPage < root.totalPages - 1) root.turnPage(root.curPage + 1, 1);
                                } else if (wheel.angleDelta.y > 0) {
                                    if (root.curPage > 0) root.turnPage(root.curPage - 1, -1);
                                }
                            }
                        }

                        // Active Page Items
                        Item {
                            id: activePage
                            anchors.fill: parent
                            opacity: root.flipping ? 0.75 : 1.0
                            scale: root.flipping ? 0.97 : 1.0
                            Behavior on opacity { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }
                            Behavior on scale { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }

                            Column {
                                anchors.fill: parent
                                spacing: Math.round(4 * root.fontScale)

                                Repeater {
                                    model: root.displayedItems
                                    delegate: Item {
                                        id: row
                                        required property var modelData
                                        readonly property var it: modelData
                                        readonly property bool done: !!it.done
                                        property bool striking: false
                                        readonly property color tone: root.mix(root.ink, root.wine, root.urgency(it.due, root.now, it.done))

                                        width: activePage.width
                                        implicitHeight: rowLayout.implicitHeight + Math.round(8 * root.fontScale)
                                        height: implicitHeight

                                        function finish() { striking = true; finishTimer.restart(); }
                                        Timer { id: finishTimer; interval: 280; onTriggered: root.setDone(row.it.id, true) }
                                        HoverHandler { id: hh }

                                        RowLayout {
                                            id: rowLayout
                                            anchors {
                                                left: parent.left
                                                right: parent.right
                                                top: parent.top
                                                topMargin: Math.round(3 * root.fontScale)
                                            }
                                            spacing: Math.round(8 * root.fontScale)

                                            // Diamond checkbox
                                            Item {
                                                Layout.alignment: Qt.AlignTop
                                                Layout.preferredWidth: Math.max(14, Math.round(16 * root.fontScale))
                                                Layout.preferredHeight: Math.max(16, Math.round(18 * root.fontScale))

                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    width: Math.max(7, Math.round(9 * root.fontScale))
                                                    height: width
                                                    rotation: 45
                                                    scale: gemArea.containsMouse ? 1.25 : 1
                                                    color: (row.done || row.striking) ? root.fade(root.ink, 0.45)
                                                           : (row.it.pinned ? row.tone : "transparent")
                                                    border.width: Math.max(1, 1.2 * root.fontScale)
                                                    border.color: row.tone
                                                }

                                                MouseArea {
                                                    id: gemArea
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: row.done ? root.setDone(row.it.id, false) : row.finish()
                                                }
                                            }

                                            // Task Title & Margin Note
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1

                                                Item {
                                                    Layout.fillWidth: true
                                                    implicitHeight: titleText.implicitHeight

                                                    Text {
                                                        id: titleText
                                                        width: parent.width
                                                        text: row.it.title
                                                        wrapMode: Text.WordWrap
                                                        font.family: root.serifFont
                                                        font.pixelSize: Math.max(12, Math.round(15 * root.fontScale))
                                                        color: row.tone
                                                        opacity: (row.done || row.striking) ? 0.45 : 1
                                                    }

                                                    // Animated ink strikethrough
                                                    Rectangle {
                                                        x: -2
                                                        y: titleText.font.pixelSize * 0.60
                                                        height: Math.max(1.2, 1.6 * root.fontScale)
                                                        radius: 1
                                                        rotation: -0.6
                                                        color: root.ink
                                                        opacity: 0.75
                                                        width: (row.done || row.striking)
                                                               ? Math.min(titleText.contentWidth, titleText.width) + 4 : 0
                                                        Behavior on width { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                                    }
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    visible: !!row.it.note
                                                    text: row.it.note ? row.it.note : ""
                                                    wrapMode: Text.WordWrap
                                                    font.family: root.handFont
                                                    font.pixelSize: Math.max(11, Math.round(14 * root.fontScale))
                                                    color: root.fade(root.ink, 0.70)
                                                }
                                            }

                                            // Due date & Progress Counter
                                            Row {
                                                Layout.alignment: Qt.AlignTop
                                                spacing: Math.round(8 * root.fontScale)

                                                Text {
                                                    visible: row.it.due > 0 && !row.done
                                                    text: root.dueText(row.it.due, root.now)
                                                    font.family: root.monoFont
                                                    font.pixelSize: Math.max(8, Math.round(10 * root.fontScale))
                                                    color: row.tone
                                                }

                                                Text {
                                                    visible: row.it.total > 0
                                                    text: row.it.have + "/" + row.it.total
                                                    font.family: root.monoFont
                                                    font.pixelSize: Math.max(9, Math.round(11 * root.fontScale))
                                                    font.bold: true
                                                    color: row.tone

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        anchors.margins: -4
                                                        enabled: !row.done
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            if (row.it.have + 1 >= row.it.total) row.finish();
                                                            else root.bump(row.it.id);
                                                        }
                                                    }
                                                }

                                                // Delete Button
                                                Text {
                                                    text: "✕"
                                                    font.pixelSize: Math.max(9, Math.round(11 * root.fontScale))
                                                    opacity: hh.hovered ? 0.7 : 0.0
                                                    color: delArea.containsMouse ? root.wine : root.fade(root.ink, 0.5)

                                                    MouseArea {
                                                        id: delArea
                                                        anchors.fill: parent
                                                        anchors.margins: -4
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: root.remove(row.it.id)
                                                    }
                                                }
                                            }
                                        }

                                        // Soft ink rule
                                        Rectangle {
                                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                            height: 1
                                            color: root.fade(root.ink, 0.10)
                                        }
                                    }
                                }
                            }

                            // Empty State
                            Text {
                                anchors.centerIn: parent
                                visible: root.displayedItems.length === 0
                                text: root.tab === 3 ? "No completed reminders" : "No reminders"
                                font.family: root.handFont
                                font.pixelSize: Math.max(14, Math.round(18 * root.fontScale))
                                color: root.fade(root.ink, 0.40)
                            }
                        }

                        // Outgoing Page (Physical sheet turning away, pivoted at top near the nail)
                        Item {
                            id: outgoingPage
                            anchors.fill: parent
                            visible: root.flipping
                            transformOrigin: Item.Top
                            property real angle: 0
                            property real slideX: 0
                            property real slideY: 0
                            property real sheetOpacity: 1.0

                            rotation: angle
                            x: slideX
                            y: slideY
                            opacity: sheetOpacity

                            Column {
                                anchors.fill: parent
                                spacing: Math.round(4 * root.fontScale)

                                Repeater {
                                    model: root.oldPageItems
                                    delegate: Item {
                                        required property var modelData
                                        width: outgoingPage.width
                                        implicitHeight: Math.round(34 * root.fontScale)
                                        height: implicitHeight

                                        RowLayout {
                                            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 4 }
                                            spacing: Math.round(8 * root.fontScale)

                                            Rectangle {
                                                width: Math.max(6, Math.round(8 * root.fontScale))
                                                height: width
                                                rotation: 45
                                                color: root.fade(root.ink, 0.4)
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.title
                                                font.family: root.serifFont
                                                font.pixelSize: Math.max(12, Math.round(15 * root.fontScale))
                                                color: root.fade(root.ink, 0.7)
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Rectangle {
                                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                            height: 1
                                            color: root.fade(root.ink, 0.10)
                                        }
                                    }
                                }
                            }
                        }

                        // Page Turn Motion Animation
                        ParallelAnimation {
                            id: flipAnimation
                            NumberAnimation {
                                target: outgoingPage
                                property: "slideX"
                                from: 0
                                to: root.flipDir > 0 ? (pageContainer.width + 40) : -(pageContainer.width + 40)
                                duration: Motion.heroMs
                                easing.type: Motion.heroEasing
                            }
                            NumberAnimation {
                                target: outgoingPage
                                property: "slideY"
                                from: 0
                                to: -20
                                duration: Motion.heroMs
                                easing.type: Motion.heroEasing
                            }
                            NumberAnimation {
                                target: outgoingPage
                                property: "angle"
                                from: 0
                                to: root.flipDir > 0 ? 16 : -16
                                duration: Motion.heroMs
                                easing.type: Motion.heroEasing
                            }
                            NumberAnimation {
                                target: outgoingPage
                                property: "sheetOpacity"
                                from: 1.0
                                to: 0.0
                                duration: Motion.heroMs
                                easing.type: Motion.heroEasing
                            }
                            onFinished: {
                                root.flipping = false;
                                outgoingPage.slideX = 0;
                                outgoingPage.slideY = 0;
                                outgoingPage.angle = 0;
                                outgoingPage.sheetOpacity = 1.0;
                                root.oldPageItems = [];
                            }
                        }
                    }

                    // ───────────────────────── Bottom Page Navigation ─────────────────────────
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Math.round(8 * root.fontScale)

                        // Page Counter
                        Text {
                            text: "Page " + (root.curPage + 1) + " / " + root.totalPages
                            font.family: root.monoFont
                            font.pixelSize: Math.max(9, Math.round(11 * root.fontScale))
                            color: root.fade(root.ink, 0.6)
                        }

                        // Page Turn Buttons (◀ / ▶)
                        Row {
                            spacing: Math.round(6 * root.fontScale)

                            Text {
                                text: "◀"
                                font.pixelSize: Math.max(10, Math.round(12 * root.fontScale))
                                opacity: root.curPage > 0 ? (prevMouse.containsMouse ? 1.0 : 0.65) : 0.20
                                color: root.ink

                                MouseArea {
                                    id: prevMouse
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    enabled: root.curPage > 0 && !root.flipping
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: root.turnPage(root.curPage - 1, -1)
                                }
                            }

                            Text {
                                text: "▶"
                                font.pixelSize: Math.max(10, Math.round(12 * root.fontScale))
                                opacity: root.curPage < root.totalPages - 1 ? (nextMouse.containsMouse ? 1.0 : 0.65) : 0.20
                                color: root.ink

                                MouseArea {
                                    id: nextMouse
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    enabled: root.curPage < root.totalPages - 1 && !root.flipping
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: root.turnPage(root.curPage + 1, 1)
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Clear Done (when in DONE tab)
                        Text {
                            visible: root.tab === 3 && root.shownItems.length > 0
                            text: "Clear all"
                            font.family: root.monoFont
                            font.pixelSize: Math.max(9, Math.round(10 * root.fontScale))
                            font.letterSpacing: 0.8
                            color: clearArea.containsMouse ? root.wine : root.fade(root.ink, 0.6)

                            MouseArea {
                                id: clearArea
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.clearDone()
                            }
                        }

                        // Quick Note Shortcut Hint / Trigger
                        Text {
                            visible: root.tab !== 3
                            text: "+ Memo (Super+I)"
                            font.family: root.serifFont
                            font.pixelSize: Math.max(10, Math.round(12 * root.fontScale))
                            font.italic: true
                            color: memoTriggerArea.containsMouse ? root.wine : root.fade(root.ink, 0.55)

                            MouseArea {
                                id: memoTriggerArea
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.quickModalOpen = true
                            }
                        }
                    }
                }
            }
        }
    }

    // ───────────────────────── Floating Quick Note Modal (Super + I) ─────────────────────────
    PanelWindow {
        id: quickModalWin
        visible: root.quickModalOpen
        color: root.quickModalOpen ? Qt.rgba(0, 0, 0, 0.45) : "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.quickModalOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        // Dismiss when clicking outside the memo sheet
        MouseArea {
            anchors.fill: parent
            onClicked: root.quickModalOpen = false
        }

        // Centered Floating Memo Card
        Item {
            id: memoCard
            width: 440
            height: 200
            anchors.centerIn: parent

            // Swallow clicks inside the card so it doesn't dismiss
            MouseArea {
                anchors.fill: parent
            }

            // Procedural torn paper stack
            Canvas {
                id: modalPaperCanvas
                anchors.fill: parent
                Component.onCompleted: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    root.drawParchmentStack(ctx, width, height, 9942);
                }
            }

            // Input Content Area
            Item {
                anchors {
                    fill: parent
                    topMargin: 42
                    bottomMargin: 20
                    leftMargin: 24
                    rightMargin: 24
                }

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 8

                    // Header
                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: "QUICK MEMO"
                            font.family: root.serifFont
                            font.pixelSize: 14
                            font.bold: true
                            font.letterSpacing: 1.5
                            color: root.ink
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            text: "✕"
                            font.pixelSize: 12
                            color: modalCloseArea.containsMouse ? root.wine : root.fade(root.ink, 0.5)

                            MouseArea {
                                id: modalCloseArea
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.quickModalOpen = false
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: root.fade(root.ink, 0.15)
                    }

                    // Input Field
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: 2
                        color: root.fade(root.ink, 0.04)
                        border.width: 1
                        border.color: root.fade(root.ink, 0.14)

                        TextInput {
                            id: memoInput
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            font.family: root.monoFont
                            font.pixelSize: 13
                            color: root.ink
                            selectionColor: root.accent
                            selectedTextColor: root.ink
                            clip: true
                            cursorDelegate: Rectangle { width: 1.5; color: root.ink }

                            Text {
                                visible: memoInput.text === ""
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Type reminder (e.g. read docs tomorrow 4pm)..."
                                font.family: root.monoFont
                                font.pixelSize: 12
                                color: root.fade(root.ink, 0.35)
                            }

                            Keys.onReturnPressed: {
                                if (text.trim() !== "") {
                                    root.addQuick(text);
                                    text = "";
                                    root.quickModalOpen = false;
                                }
                            }
                            Keys.onEscapePressed: {
                                text = "";
                                root.quickModalOpen = false;
                            }
                        }
                    }

                    // Footer Hint
                    Text {
                        Layout.alignment: Qt.AlignRight
                        text: "[Enter] Pin Note  •  [Esc] Discard"
                        font.family: root.monoFont
                        font.pixelSize: 10
                        color: root.fade(root.ink, 0.45)
                    }
                }
            }
        }

        // Auto-focus memo input when modal opens
        Connections {
            target: root
            function onQuickModalOpenChanged() {
                if (root.quickModalOpen) {
                    memoInput.text = "";
                    focusTimer.restart();
                }
            }
        }

        Timer {
            id: focusTimer
            interval: 50
            repeat: false
            onTriggered: memoInput.forceActiveFocus()
        }
    }
}
