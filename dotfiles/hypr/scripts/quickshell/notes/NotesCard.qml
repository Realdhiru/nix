// NotesCard.qml  --  tactile torn-paper reminder desk card for Quickshell (Hyprland)
//
// Drop this file next to your Shell.qml and add `NotesCard {}` to it.
//
//   qs ipc call notes toggle            show / hide
//   qs ipc call notes quickAdd          open + focus the input (bind this to a key)
//   qs ipc call notes add "aws course fri 6pm x5 // module 3"
//   qs ipc call notes clearDone         clear all completed tasks
//
// Quick-add syntax (all parts optional):
//   !            pin it                      "! pay rent tomorrow 9am"
//   today / tomorrow / fri / tonight          day
//   6pm / 18:30 / at 6:30pm                   time
//   in 3 days / in 2h / in 30m                relative
//   x5                                        counter, shows 0/5 and fills as you click it
//   // text                                   margin note under the title

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import ".."

Scope {
    id: root

    Theme { id: theme }

    // ───────────────────────── public settings ─────────────────────────
    property bool   shown: true
    property real   cardWidth: 500
    property real   cardHeight: 400
    property real   posX: -1
    property real   posY: -1

    property string layerNamespace: "qs-notes"
    property string storagePath: Quickshell.env("HOME") + "/.local/share/quickshell-notes/reminders.json"
    property string geomPath: {
        var xdg = Quickshell.env("XDG_STATE_HOME");
        return (xdg && xdg.length > 0 ? xdg : Quickshell.env("HOME") + "/.local/state") + "/desktop/notes/geometry.json";
    }

    // Palette: deep plum-black ink and wine red accents
    property color ink:        "#2a0e1c"
    property color wine:       "#8c2452"
    property color accent:     theme.primary ? theme.primary : "#f06fb4"

    property string monoFont:  "Courier Prime, JetBrainsMono Nerd Font, monospace"
    property string serifFont: "Cormorant, Cormorant Garamond, Libre Baskerville, Noto Serif, serif"
    property string handFont:  "Caveat, Kalam, cursive"

    // ───────────────────────── internal state ─────────────────────────
    property var    items: []
    property int    tab: 0                    // 0 today, 1 soon, 2 someday, 3 done
    property real   now: Date.now()
    property string dayKey: new Date().toDateString()
    property bool   ready: false
    property bool   adding: false

    property var shownItems: listFor(items, tab, dayKey)
    property var counts: countsFor(items, dayKey)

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
            if (mins < 1) return "due now";
            if (mins < 60) return mins + "m overdue";
            if (mins < 1440) return Math.floor(mins / 60) + "h overdue";
            return Math.floor(mins / 1440) + "d overdue";
        }
        var t = Qt.formatTime(d, "h:mm ap");
        var diff = Math.round((startOfDay(d) - startOfDay(nowMs)) / 86400000);
        if (diff === 0) return "today " + t;
        if (diff === 1) return "tomorrow " + t;
        if (diff < 7) return Qt.formatDate(d, "ddd") + " " + t;
        return Qt.formatDate(d, "d MMM") + " " + t;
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

        // "in 3 days", "in 2h", "in 30 min"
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

        // time of day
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

        // day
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

    function previewText(s) {
        if (s.trim() === "")
            return "e.g. call mom tomorrow 6pm   ·   x3 counter   ·   ! pin   ·   // note";
        var p = parseQuick(s);
        if (!p.title) return "…";
        var out = p.title;
        if (p.due) out += "  ·  " + dueText(p.due, Date.now());
        if (p.total) out += "  ·  0/" + p.total;
        if (p.pinned) out += "  ·  pinned";
        return out;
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
    function setPinned(id, val) { mutate(id, function (it) { it.pinned = val; }); }
    function snooze(id) {
        mutate(id, function (it) { it.due = Date.now() + 3600000; it.notified = false; });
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

    function saveGeometry() {
        if (!ready) return;
        var data = {
            x: paperSheet.x,
            y: paperSheet.y,
            width: paperSheet.width,
            height: paperSheet.height
        };
        geomStore.setText(JSON.stringify(data));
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
                if (g.x !== undefined && g.x >= 0) root.posX = g.x;
                if (g.y !== undefined && g.y >= 0) root.posY = g.y;
                if (g.width !== undefined && g.width >= 360) root.cardWidth = g.width;
                if (g.height !== undefined && g.height >= 280) root.cardHeight = g.height;
            } catch (e) {}
        }
        onLoadFailed: error => {}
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
        function toggle(): void { root.shown = !root.shown; if (!root.shown) root.adding = false; }
        function show(): void { root.shown = true; }
        function hide(): void { root.shown = false; root.adding = false; }
        function quickAdd(): void { root.shown = true; root.adding = true; }
        function add(text: string): void { root.addQuick(text); }
        function clearDone(): void { root.clearDone(); }
    }

    // ───────────────────────── fullscreen layer-shell host ─────────────────────────
    PanelWindow {
        id: win
        visible: root.shown || paperSheet.opacity > 0.01
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        // Only clicks inside paperSheet are captured; outside clicks pass straight to desktop
        mask: Region { item: paperSheet }

        WlrLayershell.namespace: root.layerNamespace
        WlrLayershell.layer: root.adding ? WlrLayer.Top : WlrLayer.Bottom
        WlrLayershell.keyboardFocus: root.adding ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        readonly property real barClearanceLeft: (Config.topBarPosition === "left" && Config.topBarVisible) ? 58 : 18
        readonly property real barClearanceTop: (Config.topBarPosition !== "left" && Config.topBarVisible) ? 58 : 18
        readonly property real maxX: Math.max(barClearanceLeft, win.width - paperSheet.width - 18)
        readonly property real maxY: Math.max(barClearanceTop, win.height - paperSheet.height - 18)
        readonly property real defaultX: Math.max(barClearanceLeft, win.width - root.cardWidth - 40)
        readonly property real defaultY: Math.max(barClearanceTop, 80)

        // ───────────────────────── Pinned Authentic Torn-Paper Desk Sheet ─────────────────────────
        Item {
            id: paperSheet
            x: (root.posX >= 0 && root.posX <= win.maxX) ? Math.max(win.barClearanceLeft, root.posX) : win.defaultX
            y: (root.posY >= 0 && root.posY <= win.maxY) ? Math.max(win.barClearanceTop, root.posY) : win.defaultY
            width: root.cardWidth
            height: root.cardHeight

            opacity: root.shown ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }

            // Authentic torn-paper texture with stacked deckled pages and iron nail
            Image {
                id: paperBg
                anchors.fill: parent
                source: Qt.resolvedUrl("paper_stack.png")
                fillMode: Image.Stretch
                smooth: true
                mipmap: true
            }

            // Top Drag Handle across nail and upper deckled region
            MouseArea {
                id: dragHeader
                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                }
                height: parent.height * 0.28
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                drag.target: paperSheet
                drag.minimumX: win.barClearanceLeft
                drag.maximumX: win.maxX
                drag.minimumY: win.barClearanceTop
                drag.maximumY: win.maxY

                onReleased: {
                    root.posX = paperSheet.x;
                    root.posY = paperSheet.y;
                    root.saveGeometry();
                }
            }

            // Bottom-Right Corner Resize Grip
            Item {
                id: resizeCorner
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                width: 32
                height: 32
                z: 60

                MouseArea {
                    id: resizeArea
                    anchors.fill: parent
                    cursorShape: Qt.SizeFDiagCursor
                    property real startX: 0
                    property real startY: 0
                    property real startW: 0
                    property real startH: 0

                    onPressed: function(mouse) {
                        startX = mouse.x;
                        startY = mouse.y;
                        startW = paperSheet.width;
                        startH = paperSheet.height;
                    }

                    onPositionChanged: function(mouse) {
                        if (pressed) {
                            var newW = Math.max(380, Math.min(win.width - paperSheet.x - 20, startW + (mouse.x - startX)));
                            var newH = Math.max(300, Math.min(win.height - paperSheet.y - 20, startH + (mouse.y - startY)));
                            paperSheet.width = newW;
                            paperSheet.height = newH;
                        }
                    }

                    onReleased: {
                        root.cardWidth = paperSheet.width;
                        root.cardHeight = paperSheet.height;
                        root.saveGeometry();
                    }
                }
            }

            // ───────────────────────── Writable Surface on Top Parchment Page ─────────────────────────
            Item {
                id: contentArea
                anchors {
                    left: parent.left
                    leftMargin: parent.width * 0.16
                    right: parent.right
                    rightMargin: parent.width * 0.14
                    top: parent.top
                    topMargin: parent.height * 0.28
                    bottom: parent.bottom
                    bottomMargin: parent.height * 0.10
                }

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 8

                    // Header Row: Category Tabs, Clear Done Action, and Close Button
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Row {
                            spacing: 12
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
                                        font.family: root.monoFont
                                        font.pixelSize: 11
                                        font.bold: tabDeleg.active
                                        font.letterSpacing: 1.1
                                        color: tabDeleg.active ? root.ink : root.fade(root.ink, 0.45)
                                    }

                                    Rectangle {
                                        anchors.bottom: parent.bottom
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        height: 1.5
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

                        // Clear Done Button (only visible on DONE tab when tasks exist)
                        Text {
                            visible: root.tab === 3 && root.shownItems.length > 0
                            text: "Clear all"
                            font.family: root.monoFont
                            font.pixelSize: 10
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

                        // Close Button (✕)
                        Text {
                            text: "✕"
                            font.pixelSize: 12
                            color: closeArea.containsMouse ? root.wine : root.fade(root.ink, 0.45)

                            MouseArea {
                                id: closeArea
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.shown = false
                            }
                        }
                    }

                    // Delicate ink divider
                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: root.fade(root.ink, 0.22)
                    }

                    // Task List
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        ListView {
                            id: listView
                            anchors.fill: parent
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: root.shownItems

                            delegate: Item {
                                id: row
                                required property var modelData
                                readonly property var it: modelData
                                readonly property bool done: !!it.done
                                property bool striking: false
                                readonly property color tone: root.mix(root.ink, root.wine, root.urgency(it.due, root.now, it.done))

                                width: ListView.view ? ListView.view.width : 0
                                implicitHeight: rowLayout.implicitHeight + 14
                                height: implicitHeight

                                function finish() { striking = true; finishTimer.restart(); }

                                Timer { id: finishTimer; interval: Motion.heroMs; onTriggered: root.setDone(row.it.id, true) }
                                HoverHandler { id: hh }

                                RowLayout {
                                    id: rowLayout
                                    anchors {
                                        left: parent.left
                                        right: parent.right
                                        top: parent.top
                                        topMargin: 6
                                    }
                                    spacing: 8

                                    // Diamond checkbox marker
                                    Item {
                                        Layout.alignment: Qt.AlignTop
                                        Layout.preferredWidth: 16
                                        Layout.preferredHeight: 18

                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 9; height: 9
                                            rotation: 45
                                            scale: gemArea.containsMouse ? 1.25 : 1
                                            color: (row.done || row.striking) ? root.fade(root.ink, 0.45)
                                                   : (row.it.pinned ? row.tone : "transparent")
                                            border.width: 1.2
                                            border.color: row.tone
                                            Behavior on scale { NumberAnimation { duration: Motion.fadeMs } }
                                        }

                                        MouseArea {
                                            id: gemArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: row.done ? root.setDone(row.it.id, false) : row.finish()
                                        }
                                    }

                                    // Task Title & Note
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
                                                font.pixelSize: 16
                                                color: row.tone
                                                opacity: (row.done || row.striking) ? 0.45 : 1
                                                Behavior on opacity { NumberAnimation { duration: Motion.enterMs } }
                                            }

                                            // Animated ink strikethrough
                                            Rectangle {
                                                x: -2
                                                y: titleText.font.pixelSize * 0.60
                                                height: 1.6
                                                radius: 1
                                                rotation: -0.6
                                                color: root.ink
                                                opacity: 0.75
                                                width: (row.done || row.striking)
                                                       ? Math.min(titleText.contentWidth, titleText.width) + 4 : 0
                                                Behavior on width { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            visible: !!row.it.note
                                            text: row.it.note ? row.it.note : ""
                                            wrapMode: Text.WordWrap
                                            font.family: root.handFont
                                            font.pixelSize: 14
                                            color: root.fade(root.ink, 0.65)
                                        }
                                    }

                                    // Due date and Sub-goal Counter
                                    Row {
                                        Layout.alignment: Qt.AlignTop
                                        spacing: 8

                                        Text {
                                            visible: row.it.due > 0 && !row.done
                                            text: root.dueText(row.it.due, root.now)
                                            font.family: root.monoFont
                                            font.pixelSize: 10
                                            color: row.tone
                                        }

                                        Text {
                                            visible: row.it.total > 0
                                            text: row.it.have + "/" + row.it.total
                                            font.family: root.monoFont
                                            font.pixelSize: 12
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
                                            font.pixelSize: 11
                                            opacity: hh.hovered ? 0.7 : 0.0
                                            color: delArea.containsMouse ? root.wine : root.fade(root.ink, 0.5)
                                            Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }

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

                                // Soft divider line
                                Rectangle {
                                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                    height: 1
                                    color: root.fade(root.ink, 0.12)
                                }
                            }
                        }

                        // Clean Minimal Empty State
                        Text {
                            anchors.centerIn: parent
                            visible: root.shownItems.length === 0
                            text: root.tab === 3 ? "No completed reminders" : "No reminders"
                            font.family: root.handFont
                            font.pixelSize: 18
                            color: root.fade(root.ink, 0.40)
                        }
                    }

                    // "+ Add reminder" Row
                    Rectangle {
                        id: addBand
                        Layout.fillWidth: true
                        implicitHeight: root.adding ? 68 : 30
                        Behavior on implicitHeight { NumberAnimation { duration: Motion.exitMs; easing.type: Motion.heroEasing } }
                        radius: 2
                        color: root.fade(root.ink, 0.06)
                        border.width: 1
                        border.color: root.fade(root.ink, 0.10)
                        clip: true

                        Connections {
                            target: root
                            function onAddingChanged() { if (root.adding) inputField.forceActiveFocus(); }
                        }

                        Text {
                            visible: !root.adding
                            anchors.verticalCenter: parent.verticalCenter
                            x: 10
                            text: "+  Add reminder"
                            font.family: root.serifFont
                            font.pixelSize: 14
                            color: root.fade(root.ink, 0.55)
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: !root.adding
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.adding = true
                        }

                        Column {
                            visible: root.adding
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            TextInput {
                                id: inputField
                                width: parent.width
                                font.family: root.monoFont
                                font.pixelSize: 13
                                color: root.ink
                                selectionColor: root.accent
                                selectedTextColor: root.ink
                                clip: true
                                cursorDelegate: Rectangle { width: 2; color: root.ink }
                                onAccepted: {
                                    if (text.trim() === "") { root.adding = false; return; }
                                    if (root.addQuick(text)) text = "";
                                    root.adding = false;
                                }
                                Keys.onEscapePressed: { text = ""; root.adding = false; }
                                Text {
                                    visible: inputField.text === ""
                                    text: "aws course fri 6pm x5 // notes"
                                    font: inputField.font
                                    color: root.fade(root.ink, 0.30)
                                }
                            }

                            Text {
                                width: parent.width
                                text: root.previewText(inputField.text)
                                elide: Text.ElideRight
                                font.family: root.handFont
                                font.pixelSize: 14
                                color: inputField.text === "" ? root.fade(root.ink, 0.40) : root.wine
                            }
                        }
                    }
                }
            }
        }
    }
}
