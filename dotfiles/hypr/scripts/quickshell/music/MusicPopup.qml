import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import "../"
import "."
import Qt.labs.folderlistmodel

FocusScope {
    id: root
    focus: true

    property real layoutWidth
    property real layoutHeight
    width: layoutWidth
    height: layoutHeight

    function showWidget() {
        root.forceActiveFocus();
        root.lastEqUpdate = 0;
        root.syncFromMusicState();
        MusicState.refreshMusic();
        eqFileView.reload();
        root.parseEqFile();
    }

    onVisibleChanged: {
        if (visible) {
            root.showWidget();
        } else {
            root.undoEq();
        }
    }
    Component.onDestruction: if (root.eqData && root.eqData.pending) Quickshell.execDetached(["bash", Config.qsScriptsDir + "/music/equalizer.sh", "undo"])



    // Equalizer bars are split into pages: the 10 bands, then one page per effect group
    // from effects.json.
    property var fxDefs: []
    readonly property var eqPages: {
        var lbl = ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"];
        var bands = [];
        for (var i = 0; i < 10; i++)
            bands.push({ kind: "band", idx: i + 1, lbl: lbl[i], name: lbl[i] + " Hz", unit: "dB", from: -12, to: 12, step: 1 });
        var pages = [{ name: "Bands", bars: bands }], at = {};
        for (var j = 0; j < fxDefs.length; j++) {
            var d = fxDefs[j];
            if (at[d.group] === undefined) { at[d.group] = pages.length; pages.push({ name: d.group, bars: [] }); }
            pages[at[d.group]].bars.push({ kind: "fx", id: d.id, lbl: d.short, name: d.label, unit: d.unit,
                                           from: d.min, to: d.max, step: d.step, def: d.def, auto: d.auto === true });
        }
        return pages;
    }
    property int eqPage: 0
    readonly property var eqPageBars: eqPage < eqPages.length ? eqPages[eqPage].bars : []

    // Keyboard cursor: Left/Right pick a bar, Up/Down change it. Fades after a moment idle.
    property int eqSel: 0
    property bool eqKeyActive: false
    Timer { id: eqKeyIdle; interval: 2500; onTriggered: root.eqKeyActive = false }

    function barValue(bar) {
        if (!root.eqData) return bar.kind === "band" ? 0 : bar.def;
        if (bar.kind === "band") {
            var b = Number(root.eqData["b" + bar.idx]);
            return isNaN(b) ? 0 : b;
        }
        var v = root.eqData.fx ? Number(root.eqData.fx[bar.id]) : NaN;
        return isNaN(v) ? bar.def : v;
    }
    function barText(bar, v) {
        if (bar.auto && v <= bar.from) return "Auto";
        var dec = (String(bar.step).split(".")[1] || "").length;
        var u = bar.kind === "band" || bar.unit === "" ? "" : (bar.unit === "%" ? "%" : " " + bar.unit);
        return (bar.kind === "band" && v > 0 ? "+" : "") + v.toFixed(dec) + u;
    }

    // equalizer.sh commands run one at a time, in order; a newer value for the bar at the
    // end of the queue replaces it, so dragging never piles up work.
    property var eqQueue: []
    function eqEnqueue(key, args) {
        var q = root.eqQueue.slice();
        if (q.length > 0 && q[q.length - 1].key === key) q[q.length - 1] = { key: key, args: args };
        else q.push({ key: key, args: args });
        root.eqQueue = q;
        root.eqPump();
    }
    function eqPump() {
        if (eqProc.running || root.eqQueue.length === 0) return;
        var next = root.eqQueue[0];
        root.eqQueue = root.eqQueue.slice(1);
        eqProc.command = ["bash", Config.qsScriptsDir + "/music/equalizer.sh"].concat(next.args);
        eqProc.running = true;
    }
    Process { id: eqProc; onExited: root.eqPump() }

    // Change one bar (drag or key). Sounds immediately; stays a draft until Apply.
    function setBar(bar, v) {
        var val = bar.kind === "band" ? Math.round(v) : Number(Number(v).toFixed(3));
        if (val === root.barValue(bar) && root.eqData && root.eqData.preset === "Custom") return;
        var temp = Object.assign({}, root.eqData);
        temp.preset = "Custom";
        temp.pending = true;
        if (bar.kind === "band") {
            temp["b" + bar.idx] = val;
            root.eqEnqueue("b" + bar.idx, ["set_band", String(bar.idx), String(val)]);
        } else {
            temp.fx = Object.assign({}, temp.fx);
            temp.fx[bar.id] = val;
            root.eqEnqueue("fx" + bar.id, ["set_fx", bar.id, String(val)]);
        }
        root.eqData = temp;
        root.lastEqUpdate = Date.now();
    }
    function nudgeBar(dir) {
        var bar = root.eqPageBars[root.eqSel];
        if (!bar) return;
        root.setBar(bar, Math.max(bar.from, Math.min(bar.to, root.barValue(bar) + dir * bar.step)));
    }
    function moveSel(dir) {
        var n = root.eqPageBars.length, s = root.eqSel + dir;
        if (s >= n && root.eqPage < root.eqPages.length - 1) { root.eqPage++; s = 0; }
        else if (s < 0 && root.eqPage > 0) { root.eqPage--; s = root.eqPageBars.length - 1; }
        root.eqSel = Math.max(0, Math.min(root.eqPageBars.length - 1, s));
    }
    function setPage(p) {
        root.eqPage = Math.max(0, Math.min(root.eqPages.length - 1, p));
        root.eqSel = 0;
    }

    // Edits are a draft: Apply saves them as Custom, Undo (or closing the widget) drops them.
    function applyEq() {
        if (!root.eqData || !root.eqData.pending) return;
        var temp = Object.assign({}, root.eqData);
        var bands = [];
        for (var i = 1; i <= 10; i++) bands.push(Number(temp["b" + i]) || 0);
        temp.custom = { bands: bands, fx: Object.assign({}, temp.fx) };
        temp.preset = "Custom";
        temp.pending = false;
        root.eqData = temp;
        root.lastEqUpdate = Date.now();
        root.triggerEqLightning();
        root.eqEnqueue("save", ["save"]);
    }
    function undoEq() {
        if (!root.eqData || !root.eqData.pending) return;
        root.lastEqUpdate = 0;
        root.eqEnqueue("undo", ["undo"]);
    }

    readonly property var eqPresetNames: ["Off", "Stage", "Bass", "Karaoke", "Custom"]
    // Tab / Shift+Tab cycle the modes (wraps). Left/Right/Up/Down edit the bars, 1-5 pick a mode.
    function cyclePreset(dir) {
        var n = eqPresetNames.length;
        var cur = eqPresetNames.indexOf(root.eqData ? root.eqData.preset : "Off");
        if (cur < 0) cur = 0;
        root.applyPresetOptimistically(eqPresetNames[(cur + dir + n) % n]);
    }


    function setKaraokeLevel(level) {
        var lvl = Math.max(1, Math.min(3, level));
        var temp = Object.assign({}, root.eqData);
        temp.karaoke_level = lvl;
        temp.preset = "Karaoke";
        temp.fx = root.presetFx("Karaoke", lvl);
        var kCurve = root.presetCurve("Karaoke", lvl) || [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        for (var i = 0; i < 10; i++) {
            temp["b" + (i + 1)] = kCurve[i];
        }
        temp.pending = false;
        root.eqData = temp;
        root.lastEqUpdate = Date.now();
        root.execCmd(`${Config.qsScriptsDir}/music/equalizer.sh karaoke-level ${lvl}`);
        root.triggerEqLightning();
    }

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Escape) {
            Config.requestWidgetCommand("close", "", "");
            event.accepted = true;
        } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            root.cyclePreset(event.key === Qt.Key_Tab ? 1 : -1);
            event.accepted = true;
        } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_5) {
            root.applyPresetOptimistically(root.eqPresetNames[event.key - Qt.Key_1]);
            event.accepted = true;
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right
                   || event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            root.eqKeyActive = true;
            eqKeyIdle.restart();
            if (event.key === Qt.Key_Left) root.moveSel(-1);
            else if (event.key === Qt.Key_Right) root.moveSel(1);
            else root.nudgeBar(event.key === Qt.Key_Up ? 1 : -1);
            event.accepted = true;
        } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
            root.setPage(root.eqPage + (event.key === Qt.Key_PageDown ? 1 : -1));
            root.eqKeyActive = true;
            eqKeyIdle.restart();
            event.accepted = true;
        }
    }

    Scaler {
        id: scaler
        currentWidth: Screen.width
    }

    function s(val) {
        return scaler.s(val);
    }


    readonly property color base: Theme.base
    readonly property color surface0: Theme.surface0
    readonly property color surface1: Theme.surface1
    readonly property color surface2: Theme.surface2
    readonly property color overlay0: Theme.overlay0
    readonly property color overlay1: Theme.overlay1
    readonly property color overlay2: Theme.overlay2
    readonly property color text: Theme.text
    readonly property color subtext0: Theme.subtext0
    readonly property color subtext1: Theme.subtext1
    readonly property color blue: Theme.blue
    readonly property color sapphire: Theme.sapphire
    readonly property color lavender: Theme.lavender
    readonly property color mauve: Theme.mauve
    readonly property color pink: Theme.pink
    readonly property color red: Theme.red
    readonly property color yellow: Theme.yellow
    readonly property color primary: Theme.primary

    property var musicData: {
        "title": "Loading...", "artist": "", "status": "Stopped", "percent": 0,
        "lengthStr": "00:00", "positionStr": "00:00", "timeStr": "--:-- / --:--",
        "source": "Offline", "playerName": "", "blur": "", "grad": "",
        "textColor": Theme.text.toString(), "deviceIcon": "󰓃", "deviceName": "Speaker",
        "artUrl": ""
    }

    property var eqData: {
        "b1": 0, "b2": 0, "b3": 0, "b4": 0, "b5": 0,
        "b6": 0, "b7": 0, "b8": 0, "b9": 0, "b10": 0,
        "preset": "Off", "pending": false
    }

    property bool userIsSeeking: false

    // Colour ramp for the record: wallpaper palette tokens only, sorted darkest to brightest so the
    // image reads in light and dark palettes alike.
    function _lum(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b; }
    readonly property var accentStops: [Theme.crust, Theme.surface1, Theme.overlay0, Theme.overlay1, Theme.subtext0, Theme.blue, Theme.mauve, Theme.text, Theme.base]
        .slice().sort(function (a, b) { return _lum(a) - _lum(b); })
    // Track info and timeline show only while something is playing or paused.
    readonly property bool hasMedia: !!musicData && (musicData.status === "Playing" || musicData.status === "Paused")
    property bool userToggledPlay: false
    property real lastEqUpdate: 0

    Component.onCompleted: {
        root.syncFromMusicState();
    }

    StackView.onActivated: {
        eqFileView.reload();
        root.parseEqFile();
    }

    property real flowOffset: 0
    NumberAnimation on flowOffset {
        from: 0; to: 1.0
        duration: 8000 
        loops: Animation.Infinite
        running: root.visible && Config.animationsEnabled
    }

    property real globalOrbitAngle: 0
    NumberAnimation on globalOrbitAngle {
        from: 0; to: Math.PI * 2
        duration: 90000
        loops: Animation.Infinite
        running: root.visible && Config.animationsEnabled
    }

    property real eqLightningProgress: 0.0
    property real eqLightningFade: 1.0 

    SequentialAnimation {
        id: eqLightningAnim
        running: false
        ScriptAction { script: { root.eqLightningFade = 0.0; root.eqLightningProgress = 0.0; } }
        NumberAnimation {
            target: root; property: "eqLightningProgress";
            from: 0.0; to: Math.max(1, root.eqPageBars.length);
            duration: Motion.heroMs; 
            easing.type: Motion.heroEasing
        }
        PauseAnimation { duration: Motion.staggerMs * 2 } 
        NumberAnimation {
            target: root; property: "eqLightningFade";
            from: 0.0; to: 1.0;
            duration: Motion.introMs; 
            easing.type: Motion.introEasing
        }
        ScriptAction { script: { root.eqLightningProgress = 0.0; } }
    }

    function triggerEqLightning() {
        eqLightningAnim.restart();
    }

    property string lastMusicStatus: "Stopped"
    onMusicDataChanged: {
        if (musicData && musicData.status && musicData.status !== lastMusicStatus) {
            if (musicData.status === "Playing") {
                playPulse.trigger();
            }
            lastMusicStatus = musicData.status;
        }
    }

    property real introMain: 1.0
    property real introCover: 1.0
    property real introText: 1.0
    property real introControls: 1.0
    property real introSeparator: 1.0
    property real introEqHeader: 1.0
    property real introEqSliders: 1.0
    property real introPresets: 1.0

    // Staggered intro animation disabled to eliminate opening jitter and pop-in lag.
    ParallelAnimation {
        running: false

        NumberAnimation { target: root; property: "introMain"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }

        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 1 }
            NumberAnimation { target: root; property: "introCover"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.heroEasing }
        }

        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 2 }
            NumberAnimation { target: root; property: "introText"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
        }

        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 2 }
            NumberAnimation { target: root; property: "introControls"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.heroEasing }
        }

        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 3 }
            NumberAnimation { target: root; property: "introSeparator"; from: 0; to: 1.0; duration: Motion.heroMs; easing.type: Motion.heroEasing }
        }

        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 4 }
            NumberAnimation { target: root; property: "introEqHeader"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
        }

        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 4 }
            NumberAnimation { target: root; property: "introEqSliders"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
        }

        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 6 }
            NumberAnimation { target: root; property: "introPresets"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.heroEasing }
        }
    }

    property color dynamicTextColor: {
        if (root.musicData && root.musicData.textColor) {
            var c = String(root.musicData.textColor).trim();
            var match = c.match(/^(#[0-9a-fA-F]{6})/);
            if (match) return match[1];
        }
        return root.text;
    }

    function execCmd(cmdStr) {
        Quickshell.execDetached(["bash", "-c", cmdStr]);
    }

    // Effect values: effects.json defaults, overridden by the preset or the saved Custom.
    function presetFx(name, level) {
        var fx = {};
        for (var i = 0; i < root.fxDefs.length; i++) fx[root.fxDefs[i].id] = root.fxDefs[i].def;
        if (name === "Custom") {
            var c = root.eqData ? root.eqData.custom : null;
            return Object.assign(fx, c && c.fx ? c.fx : {});
        }
        try {
            var p = JSON.parse(presetsFile.text())[name === "Karaoke" ? "Karaoke" + (level || 1) : name];
            for (var k in p) if (k !== "bands") fx[k] = p[k];
        } catch (e) {}
        return fx;
    }

    function applyPresetOptimistically(presetName) {
        var curve;
        if (presetName === "Custom") {
            var cb = root.eqData && root.eqData.custom ? root.eqData.custom.bands : null;
            curve = [];
            for (var j = 0; j < 10; j++) curve.push((cb && cb[j]) || 0);
        } else {
            curve = root.presetCurve(presetName, root.eqData ? root.eqData.karaoke_level : 1);
        }
        if (curve) {
            var temp = Object.assign({}, root.eqData);
            for (var i = 0; i < 10; i++) {
                temp["b" + (i + 1)] = curve[i];
            }
            temp.preset = presetName;
            temp.pending = false;
            temp.fx = root.presetFx(presetName, root.eqData ? root.eqData.karaoke_level : 1);
            root.eqData = temp;

            root.lastEqUpdate = Date.now();

            root.triggerEqLightning();
            root.pendingPreset = presetName;
            presetDebounceTimer.restart();
        }
    }

    property string pendingPreset: ""
    Timer {
        id: presetDebounceTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (root.pendingPreset) {
                root.execCmd(`${Config.qsScriptsDir}/music/equalizer.sh preset ${root.pendingPreset}`);
            }
        }
    }

    Timer {
        id: seekDebounceTimer
        interval: 2500
        onTriggered: root.userIsSeeking = false
    }

    Timer {
        id: playDebounceTimer
        interval: 1500
        onTriggered: root.userToggledPlay = false
    }

    function syncFromMusicState() {
        let newData = MusicState.musicData;
        if (!newData) return;
        let merged = Object.assign({
            "title": "Not Playing", "artist": "", "status": "Stopped", "percent": 0,
            "length": 1, "position": 0,
            "lengthStr": "00:00", "positionStr": "00:00", "timeStr": "00:00 / 00:00",
            "source": "Offline", "playerName": "", "blur": "", "grad": "",
            "textColor": Theme.text.toString(), "deviceIcon": "󰓃", "deviceName": "Speaker",
            "artUrl": ""
        }, newData);
        if (root.userToggledPlay && root.musicData) {
            merged.status = root.musicData.status;
        }
        if (root.userIsSeeking && root.musicData) {
            merged.percent = root.musicData.percent;
        }
        root.musicData = merged;
    }

    Connections {
        target: MusicState
        function onMusicDataChanged() {
            root.syncFromMusicState();
        }
    }

    function parseEqFile() {
        if (Date.now() - root.lastEqUpdate < 400) return;
        let outStr = (eqFileView.text() || "").trim();
        if (outStr.length === 0) return;
        try {
            var parsed = JSON.parse(outStr);
            var changed = false;
            if (root.eqData.preset !== parsed.preset || root.eqData.pending !== parsed.pending || root.eqData.karaoke_level !== parsed.karaoke_level) {
                changed = true;
            } else if (JSON.stringify(root.eqData.fx) !== JSON.stringify(parsed.fx)) {
                changed = true;
            } else {
                for (var b = 1; b <= 10; b++) {
                    if (root.eqData["b" + b] !== parsed["b" + b]) {
                        changed = true;
                        break;
                    }
                }
            }
            if (changed) {
                root.eqData = parsed;
            }
        } catch(e) {}
    }

    // Preset curves come from presets.json (shared with equalizer.sh).
    FileView { id: presetsFile; path: Config.qsScriptsDir + "/music/presets.json"; printErrors: false }
    FileView {
        id: effectsFile
        path: Config.qsScriptsDir + "/music/effects.json"
        printErrors: false
        onLoaded: { try { root.fxDefs = JSON.parse(effectsFile.text()); } catch (e) {} }
    }
    function presetCurve(name, level) {
        try {
            var all = JSON.parse(presetsFile.text());
            var p = all[name === "Karaoke" ? "Karaoke" + (level || 1) : (name === "Flat" ? "Off" : name)];
            return p ? p.bands : null;
        } catch (e) { return null; }
    }

    FileView {
        id: eqFileView
        path: Caching.getStateDir("music") + "/eq_state.json"
        watchChanges: true
        printErrors: false // absent until the EQ is first changed; flat EQ is the default
        onLoadedChanged: root.parseEqFile()
        onTextChanged: root.parseEqFile()
        onFileChanged: {
            eqFileView.reload();
            root.parseEqFile();
        }
    }

    Item {
        id: mainWrapper
        anchors.fill: parent

        scale: 0.92 + (0.08 * root.introMain)
        opacity: root.introMain
        transform: Translate { y: root.s(15) * (1 - root.introMain)  }

        // Anti-bleed base (sits behind innerBg)
        Rectangle {
            anchors.fill: innerBg
            radius: innerBg.radius
            color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
            z: -1
        }

        Rectangle {
            id: innerBg
            anchors.fill: parent
            anchors.margins: 0
            clip: true
            color: Qt.rgba(root.base.r, root.base.g, root.base.b, Config.effectivePopupOpacity)
            border.width: Config.effectiveBorderWidth
            border.color: Config.effectiveBorderColor
            radius: root.s(10)


            layer.enabled: true

            Rectangle {
                id: innerBgMask
                anchors.fill: parent
                radius: root.s(10)
                visible: false

                layer.enabled: true
            }

            Item {
                id: bgEffectsLayer
                anchors.fill: parent

                layer.enabled: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: innerBgMask
                }

                Rectangle {
                    width: parent.width * 0.8; height: width; radius: width / 2
                    x: (parent.width / 2 - width / 2) + Math.cos(root.globalOrbitAngle * 2) * root.s(150)
                    y: (parent.height / 2 - height / 2) + Math.sin(root.globalOrbitAngle * 2) * root.s(100)

                    opacity: root.musicData.status === "Playing" ? 0.08 : (root.musicData.status === "Paused" ? 0.04 : 0.0)
                    color: root.musicData.status === "Playing" ? root.mauve : root.surface2
                    Behavior on color { ColorAnimation { duration: Motion.introMs } }
                    Behavior on opacity { NumberAnimation { duration: Motion.introMs } }
                }

                Rectangle {
                    width: parent.width * 0.9; height: width; radius: width / 2
                    x: (parent.width / 2 - width / 2) + Math.sin(root.globalOrbitAngle * 1.5) * root.s(-150)
                    y: (parent.height / 2 - height / 2) + Math.cos(root.globalOrbitAngle * 1.5) * root.s(-100)

                    opacity: root.musicData.status === "Playing" ? 0.08 : (root.musicData.status === "Paused" ? 0.02 : 0.0)
                    color: root.musicData.status === "Playing" ? root.primary : root.surface1
                    Behavior on color { ColorAnimation { duration: Motion.introMs } }
                    Behavior on opacity { NumberAnimation { duration: Motion.introMs } }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: root.s(20)
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.s(300)
                    spacing: root.s(25)

                    Item {
                        Layout.preferredWidth: root.s(300)
                        Layout.preferredHeight: root.s(300)
                        Layout.alignment: Qt.AlignVCenter

                        opacity: root.introCover
                        transform: Translate { x: root.s(-40) * (1 - root.introCover); y: root.s(10) * (1 - root.introCover) }

                        scale: root.musicData.status === "Playing" ? 1.0 : 0.90
                        Behavior on scale { enabled: root.visible; NumberAnimation { duration: Motion.introMs; easing.type: Motion.heroEasing } }

                        // Soft glow in the palette's mid tone, behind the disc (blurred).
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width * 1.3
                            height: width
                            radius: width / 2
                            color: root.accentStops[Math.floor(root.accentStops.length / 2)]
                            opacity: root.musicData.status === "Playing" ? 0.45 : 0.2
                            Behavior on color { ColorAnimation { duration: Motion.heroMs } }
                            Behavior on opacity { NumberAnimation { duration: Motion.heroMs } }
                            layer.enabled: true
                            layer.effect: MultiEffect {
                                blurEnabled: true
                                blurMax: 48
                                blur: 1.0
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: root.s(150)
                            color: Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.4)     // glass: the widget shows through
                            border.width: root.s(4)
                            border.color: root.musicData.status === "Playing" ? root.mauve : root.overlay0
                            Behavior on border.color { ColorAnimation { duration: Motion.heroMs } }

                            Rectangle {
                                z: -1
                                anchors.centerIn: parent
                                width: parent.width + root.s(20)
                                height: parent.height + root.s(20)
                                radius: width / 2
                                color: root.mauve
                                opacity: root.musicData.status === "Playing" ? 0.5 : 0.0
                                Behavior on opacity { NumberAnimation { duration: Motion.heroMs } }
                                layer.enabled: opacity > 0.01
                                layer.effect: MultiEffect {
                                    blurEnabled: true
                                    blurMax: 32
                                    blur: 1.0
                                }
                            }

                            Item {
                                anchors.fill: parent
                                anchors.margins: root.s(4)
                                // Record: the user's animations. GIFs, videos and pictures from the animations folder
                                // (Config.animationsDir, default ~/Pictures/animations) are shown in the circle, each
                                // looping without a seam (see AnimChannel.qml). Click for the next one, right click for
                                // the previous; the change is a pixel dissolve spreading out from the click.
                                Item {
                                    id: disc
                                    anchors.fill: parent

                                    property var clips: []                  // [{ kind, path }]
                                    property var found: []                  // the scan in progress
                                    property int idx: -1                    // clip shown by channel A
                                    property bool flip: false               // which channel object is A
                                    property bool changing: false
                                    property int pendingIdx: -1
                                    property real blend: 0
                                    property real hoverV: 0
                                    property vector2d target: Qt.vector2d(0, 0)
                                    property vector2d mouse: Qt.vector2d(0, 0)
                                    property vector2d clickPos: Qt.vector2d(0, 0)
                                    property real speed: 0
                                    property bool genOn: false              // the generated interlude is on show (or fading in)
                                    property real genMix: 0                 // 0..1, fade between the clips and the interlude
                                    property int genTheme: 0
                                    property int lastGen: -1
                                    property real clickT: 20                // seconds since the last click, for the interlude
                                    property real time: 0                   // seconds; only advances while something needs it (stills, the fallback)
                                    property real style: 0                  // transition of the change in progress
                                    property real angle: 0
                                    property var styleBag: []
                                    readonly property bool needClock: root.visible && Config.animationsEnabled && (clips.length === 0 || genMix > 0.001 || chanA.kind === "image" || (changing && chanB.kind === "image"))
                                    readonly property AnimChannel chanA: flip ? chY : chX
                                    readonly property AnimChannel chanB: flip ? chX : chY
                                    readonly property real dpr: Math.max(1, Screen.devicePixelRatio)
                                    readonly property int texSize: Math.max(128, Math.min(1024, Math.round(Math.min(width, height) * dpr * 1.5)))
                                    readonly property var wallPalette: {
                                        var P = Theme.primary;
                                        var grey = P.hslSaturation < 0.08 || P.hslHue < 0;
                                        var h = grey ? 0 : P.hslHue;
                                        var sat = grey ? 0 : Math.max(0.38, Math.min(0.85, P.hslSaturation));
                                        var L = [0.09, 0.22, 0.38, 0.56, 0.76, 0.94], S = [0.75, 0.9, 1.0, 1.0, 0.85, 0.5], D = [-0.025, -0.012, 0.0, 0.01, 0.02, 0.03];
                                        var pal = [];
                                        for (var i = 0; i < 6; i++) pal.push(Qt.hsla(((h + D[i]) % 1 + 1) % 1, sat * S[i], L[i], 1));
                                        var hd = function (a, b) { var d = Math.abs(a - b); return Math.min(d, 1 - d); };
                                        var toks = [Theme.red, Theme.pink, Theme.mauve, Theme.blue, Theme.sapphire, Theme.lavender];
                                        var best = null, bestScore = 0.12, second = null, secondScore = 0.12;
                                        for (var j = 0; j < toks.length; j++) {
                                            var tk = toks[j];
                                            if (tk.hslHue < 0 || tk.hslSaturation < 0.25) continue;
                                            var score = tk.hslSaturation * Math.min(1, hd(tk.hslHue, h) / 0.12);
                                            if (score > bestScore) { second = best; secondScore = bestScore; best = tk; bestScore = score; }
                                            else if (score > secondScore && best && hd(tk.hslHue, best.hslHue) > 0.05) { second = tk; secondScore = score; }
                                        }
                                        var acc1 = best ? Qt.hsla(best.hslHue, Math.max(0.5, best.hslSaturation), 0.58, 1) : (grey ? pal[4] : Qt.hsla((h + 0.08) % 1, sat, 0.62, 1));
                                        var acc2 = second ? Qt.hsla(second.hslHue, Math.max(0.45, second.hslSaturation), 0.7, 1) : (grey ? pal[3] : Qt.hsla(((h - 0.08) + 1) % 1, sat * 0.8, 0.7, 1));
                                        return { pal: pal, a1: acc1, a2: acc2 };
                                    }

                                    Behavior on hoverV { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                                    AnimChannel { id: chX; active: root.visible && !(disc.genOn && disc.genMix > 0.99) && (disc.chanA === chX || disc.changing); onFailed: disc.dropClip(path) }
                                    AnimChannel { id: chY; active: root.visible && !(disc.genOn && disc.genMix > 0.99) && (disc.chanA === chY || disc.changing); onFailed: disc.dropClip(path) }

                                    function indexOfPath(p) {
                                        for (var i = 0; i < clips.length; i++) if (clips[i].path === p) return i;
                                        return -1;
                                    }
                                    function open(i) {
                                        var c = clips[i];
                                        chanA.kind = c.kind;
                                        chanA.bg = c.bg;
                                        chanA.path = c.path;
                                        idx = i;
                                        MusicState.discClip = c.path;
                                    }
                                    // Take a new list of clips: keep what is playing if it is still there, otherwise show the saved
                                    // clip (from before the widget was closed) or the first one.
                                    function adopt(list) {
                                        clips = list;
                                        if (list.length === 0) { chanA.path = ""; idx = -1; genOn = false; genMix = 0; return; }
                                        if (idx < 0 || chanA.path === "") {
                                            var s = indexOfPath(MusicState.discClip);
                                            open(s >= 0 ? s : 0);
                                        } else {
                                            var j = indexOfPath(chanA.path);
                                            if (j >= 0) idx = j; else change(0, Qt.vector2d(0, 0), true);       // the clip on show is gone: move on to another
                                        }
                                    }
                                    function dropClip(p) {
                                        if (p === "") return;
                                        var keep = clips.filter(function (c) { return c.path !== p; });
                                        var wasChanging = changing && chanB.path === p;
                                        if (wasChanging) { changing = false; blendAnim.stop(); blend = 0; chanB.path = ""; }
                                        if (chanA.path === p) { chanA.path = ""; idx = -1; }
                                        adopt(keep);
                                    }
                                    function finishChange() {
                                        var old = chanA;
                                        flip = !flip;
                                        idx = pendingIdx;
                                        blend = 0;
                                        changing = false;
                                        old.path = "";                       // frees the old clip's players
                                        MusicState.discClip = chanA.path;
                                    }
                                    function nextStyle() {
                                        if (styleBag.length === 0) {
                                            var b = [0, 1, 2];
                                            for (var j = b.length - 1; j > 0; j--) { var k = Math.floor(Math.random() * (j + 1)); var t = b[j]; b[j] = b[k]; b[k] = t; }
                                            if (b[b.length - 1] === style) { var s = b[0]; b[0] = b[b.length - 1]; b[b.length - 1] = s; }
                                            styleBag = b;
                                        }
                                        var bag = styleBag.slice();
                                        style = bag.pop();
                                        styleBag = bag;
                                        angle = Math.random() * 6.2831853;
                                    }
                                    function change(i, uv, force) {
                                        if (idx < 0 || (!force && clips.length < 2)) return;
                                        nextStyle();
                                        if (changing) { blendAnim.stop(); finishChange(); }
                                        var c = clips[i];
                                        chanB.kind = c.kind;
                                        chanB.bg = c.bg;
                                        chanB.path = c.path;
                                        pendingIdx = i;
                                        clickPos = uv;
                                        changing = true;
                                        if (chanB.ready) blendAnim.restart();       // otherwise it starts the moment the clip is ready
                                    }
                                    // The cycle is the user's clips in order, then one generated interlude, then the first clip again.
                                    function step(delta, uv) {
                                        var n = clips.length;
                                        if (n === 0) return;
                                        var cur = genOn ? n : idx;
                                        var next = ((cur + delta) % (n + 1) + (n + 1)) % (n + 1);
                                        if (next === n) enterGen(uv); else if (genOn) leaveGen(next); else change(next, uv);
                                    }
                                    function enterGen(uv) {
                                        if (changing) { blendAnim.stop(); finishChange(); }
                                        var t = Math.floor(Math.random() * 8);
                                        if (t === lastGen) t = (t + 1 + Math.floor(Math.random() * 7)) % 8;
                                        lastGen = t; genTheme = t;
                                        clickPos = uv; clickT = 20;
                                        genOn = true;
                                        genAnim.to = 1; genAnim.restart();
                                    }
                                    function leaveGen(next) {
                                        open(next);
                                        genOn = false;
                                        genAnim.to = 0; genAnim.restart();
                                    }
                                    NumberAnimation { id: genAnim; target: disc; property: "genMix"; duration: Motion.heroMs * 3; easing.type: Motion.fadeEasing }

                                    NumberAnimation {
                                        id: blendAnim
                                        target: disc; property: "blend"
                                        from: 0; to: 1
                                        duration: Motion.heroMs * 3
                                        easing.type: Motion.fadeEasing
                                        onFinished: disc.finishChange()
                                    }
                                    Connections {
                                        target: disc.chanB
                                        function onReadyChanged() { if (disc.changing && disc.chanB.ready && !blendAnim.running) blendAnim.restart(); }
                                    }

                                    // Scan on every open (nothing polls). GIFs are converted once to cached videos by animations.sh;
                                    // a clip is listed as soon as it is ready.
                                    Process {
                                        id: scan
                                        running: false
                                        command: ["bash", Config.qsScriptsDir + "/music/animations.sh", Config.animationsDir]
                                        onStarted: disc.found = []
                                        stdout: SplitParser {
                                            onRead: (line) => {
                                                var k = line.indexOf("|"), k2 = line.lastIndexOf("|");
                                                if (k <= 0 || k2 <= k) return;
                                                var f = disc.found.slice();
                                                f.push({ kind: line.slice(0, k), path: line.slice(k + 1, k2), bg: line.slice(k2 + 1) });
                                                disc.found = f;
                                                // Show something at once on the first run; later runs wait for the saved clip.
                                                if (disc.idx < 0 && (MusicState.discClip === "" || f[f.length - 1].path === MusicState.discClip)) disc.adopt(f);
                                            }
                                        }
                                        onExited: disc.adopt(disc.found)
                                    }

                                    function startScan() { if (root.visible && !scan.running) scan.running = true; }
                                    Component.onCompleted: startScan()

                                    // Files added to or removed from the folder are picked up at once: the list is rescanned (new GIFs
                                    // are converted in the background) and, if the clip on show is gone, the record moves on to another.
                                    FolderListModel {
                                        id: dirWatch
                                        folder: "file://" + Config.animationsDir
                                        showDirs: false
                                        nameFilters: ["*.gif", "*.mp4", "*.webm", "*.mkv", "*.mov", "*.m4v", "*.png", "*.jpg", "*.jpeg", "*.webp", "*.bmp", "*.GIF", "*.MP4", "*.PNG", "*.JPG", "*.JPEG", "*.WEBP"]
                                        onCountChanged: rescan.restart()
                                    }
                                    Timer { id: rescan; interval: Motion.settleMs; onTriggered: disc.startScan() }
                                    FrameAnimation {
                                        running: disc.needClock
                                        property real acc: 0
                                        onTriggered: { acc += frameTime; if (acc < 1 / 60) return; disc.time += acc; if (disc.clickT < 20) disc.clickT += acc; acc = 0; }
                                    }

                                    // The cursor is smoothed and only drives a slight parallax; the clock runs only while it moves.
                                    FrameAnimation {
                                        running: disc.hoverV > 0.01 || disc.speed > 0.01
                                        onTriggered: {
                                            var k = 1 - Math.exp(-frameTime * 9);
                                            var mx = disc.mouse.x + (disc.target.x - disc.mouse.x) * k;
                                            var my = disc.mouse.y + (disc.target.y - disc.mouse.y) * k;
                                            var dist = Math.sqrt(Math.pow(disc.target.x - mx, 2) + Math.pow(disc.target.y - my, 2));
                                            disc.speed += (Math.min(1, dist * 6) - disc.speed) * k;
                                            disc.mouse = Qt.vector2d(mx, my);
                                        }
                                    }
                                    Connections {
                                        target: root
                                        function onVisibleChanged() { if (!root.visible) disc.hoverV = 0; else disc.startScan(); }
                                    }

                                    ShaderEffect {
                                        id: pixelDisc
                                        anchors.fill: parent
                                        opacity: 1.0 - disc.genMix
                                        visible: disc.genMix < 0.999
                                        property real blend: disc.blend
                                        property real res: disc.texSize
                                        property real hover: disc.hoverV
                                        property real aspectA: disc.chanA.aspect
                                        property real aspectB: disc.chanB.aspect
                                        property real paletteMix: 1.0
                                        property real pixelCells: 140                  // pixel grid across the disc
                                        property real time: disc.time
                                        property real style: disc.style
                                        property real angle: disc.angle
                                        property real stillA: disc.chanA.kind === "image" ? 1 : 0
                                        property real stillB: disc.chanB.kind === "image" ? 1 : 0
                                        property real fallback: disc.clips.length === 0 ? 1 : 0
                                        property real playing: root.musicData.status === "Playing" ? 1 : 0
                                        property real keyA: disc.chanA.key
                                        property real keyB: disc.chanB.key
                                        property real lightTheme: (0.299 * root.base.r + 0.587 * root.base.g + 0.114 * root.base.b) > 0.5 ? 1 : 0
                                        property color p0: disc.wallPalette.pal[0]
                                        property color p1: disc.wallPalette.pal[1]
                                        property color p2: disc.wallPalette.pal[2]
                                        property color p3: disc.wallPalette.pal[3]
                                        property color p4: disc.wallPalette.pal[4]
                                        property color p5: disc.wallPalette.pal[5]
                                        property vector2d click: disc.clickPos
                                        property vector4d contentA: disc.chanA.content
                                        property vector4d contentB: disc.chanB.content
                                        property color ring: Theme.primary
                                        property var texA: disc.chanA.texMain
                                        property var texB: disc.chanB.texMain
                                        fragmentShader: Qt.resolvedUrl("pixel_disc.frag.qsb")
                                        layer.enabled: true
                                        layer.textureSize: Qt.size(disc.texSize, disc.texSize)
                                        layer.smooth: true
                                    }

                                    // The generated interlude (generated.frag): plays once after the last clip, follows the mouse.
                                    ShaderEffect {
                                        id: genDisc
                                        anchors.fill: parent
                                        opacity: disc.genMix
                                        visible: disc.genMix > 0.001
                                        property real time: disc.time
                                        property real theme: disc.genTheme
                                        property real theme2: disc.genTheme
                                        property real blend: 0
                                        property real hover: disc.hoverV
                                        property real clickT: disc.clickT
                                        property real res: disc.texSize
                                        property real speed: disc.speed
                                        property real aspectA: 1
                                        property real aspectB: 1
                                        property vector2d mouse: disc.mouse
                                        property vector2d click: disc.clickPos
                                        property vector4d tr0: Qt.vector4d(0, 0, 0, 0)
                                        property vector4d tr1: Qt.vector4d(0, 0, 0, 0)
                                        property vector4d tr2: Qt.vector4d(0, 0, 0, 0)
                                        property vector4d tr3: Qt.vector4d(0, 0, 0, 0)
                                        property vector4d tr4: Qt.vector4d(0, 0, 0, 0)
                                        property vector4d tr5: Qt.vector4d(0, 0, 0, 0)
                                        property vector4d tr6: Qt.vector4d(0, 0, 0, 0)
                                        property vector4d tr7: Qt.vector4d(0, 0, 0, 0)
                                        property color p0: disc.wallPalette.pal[0]
                                        property color p1: disc.wallPalette.pal[1]
                                        property color p2: disc.wallPalette.pal[2]
                                        property color p3: disc.wallPalette.pal[3]
                                        property color p4: disc.wallPalette.pal[4]
                                        property color p5: disc.wallPalette.pal[5]
                                        property color a1: disc.wallPalette.a1
                                        property color a2: disc.wallPalette.a2
                                        fragmentShader: Qt.resolvedUrl("generated.frag.qsb")
                                        layer.enabled: true
                                        layer.textureSize: Qt.size(disc.texSize, disc.texSize)
                                        layer.smooth: true
                                    }

                                    // Nothing in the folder yet: the shader draws a music note; a small hint says where clips go.
                                    Text {
                                        visible: disc.clips.length === 0
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: parent.height * 0.1
                                        text: "Add GIFs, videos or pictures to " + Config.animationsDir.replace(Config.homeDir, "~")
                                        color: root.overlay1
                                        font.family: "JetBrains Mono"
                                        font.pixelSize: root.s(Typography.caption)
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: disc.clips.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        function uvOf(mx, my) { return Qt.vector2d(mx / width * 2 - 1, my / height * 2 - 1); }
                                        onEntered: { disc.target = uvOf(mouseX, mouseY); if (disc.hoverV < 0.01) disc.mouse = disc.target; disc.hoverV = 1; }
                                        onExited: disc.hoverV = 0
                                        onPositionChanged: (m) => {
                                            var uv = uvOf(m.x, m.y);
                                            disc.target = uv; disc.hoverV = 1;
                                        }
                                        onClicked: (m) => { var uv = uvOf(m.x, m.y); if (disc.genOn) { disc.clickPos = uv; disc.clickT = 0; } disc.step(m.button === Qt.RightButton ? -1 : 1, uv); }
                                    }
                                }

                            }

                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: root.s(15)

                        ColumnLayout {
                            visible: !root.hasMedia
                            Layout.alignment: Qt.AlignVCenter
                            Layout.fillWidth: true
                            spacing: root.s(6)

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "󰎈"
                                color: root.mauve
                                font.family: "Iosevka Nerd Font"
                                font.pixelSize: root.s(48)
                            }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: "Nothing playing"
                                color: root.text
                                font.family: "JetBrains Mono"
                                font.pixelSize: root.s(Typography.heading)
                                font.bold: true
                            }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: "Start a player to see it here"
                                color: root.overlay2
                                font.family: "JetBrains Mono"
                                font.pixelSize: root.s(Typography.body)
                            }
                        }

                        ColumnLayout {
                            visible: root.hasMedia
                            spacing: root.s(6)
                            opacity: root.introText
                            transform: Translate { x: root.s(30) * (1 - root.introText) }

                            Item {
                                id: titleClipRect
                                Layout.fillWidth: true
                                Layout.preferredHeight: root.s(28)
                                clip: true

                                property int marqueeSpacing: root.s(60)
                                readonly property bool overflows: titleTextMain.implicitWidth > width

                                Item {
                                    id: marqueeContainer
                                    height: parent.height

                                    Row {
                                        spacing: titleClipRect.marqueeSpacing
                                        Text {
                                            id: titleTextMain
                                            text: root.musicData.title
                                            color: root.dynamicTextColor
                                            font.family: "JetBrains Mono"
                                            font.pixelSize: root.s(Typography.heading)
                                            font.bold: true
                                            Behavior on color { ColorAnimation { duration: Motion.heroMs } }
                                        }
                                        Text {
                                            id: titleTextClone
                                            text: root.musicData.title
                                            color: root.dynamicTextColor
                                            font.family: "JetBrains Mono"
                                            font.pixelSize: root.s(Typography.heading)
                                            font.bold: true
                                            visible: titleClipRect.overflows
                                        }
                                    }

                                    SequentialAnimation on x {
                                        id: titleAnim
                                        loops: Animation.Infinite
                                        running: root.visible && titleClipRect.overflows && Config.animationsEnabled
                                        onStopped: marqueeContainer.x = 0

                                        PauseAnimation { duration: 3000 }

                                        NumberAnimation {
                                            from: 0
                                            to: -(titleTextMain.implicitWidth + titleClipRect.marqueeSpacing)
                                            duration: (titleTextMain.implicitWidth + titleClipRect.marqueeSpacing) * 25
                                        }

                                        PropertyAction { target: marqueeContainer; property: "x"; value: 0 }
                                    }
                                }
                            }

                            Text {
                                text: root.musicData.artist ? "BY " + root.musicData.artist : ""
                                color: root.subtext0
                                font.family: "JetBrains Mono"
                                font.pixelSize: root.s(Typography.body)
                                font.bold: true
                                elide: Text.ElideRight
                                maximumLineCount: 1 
                                Layout.fillWidth: true
                                Layout.preferredHeight: root.s(20)
                            }
                            RowLayout {
                                spacing: root.s(10)
                                Rectangle {
                                    id: devicePill
                                    color: devicePillMa.containsMouse ? Qt.rgba(root.mauve.r, root.mauve.g, root.mauve.b, 0.20) : Qt.rgba(root.text.r, root.text.g, root.text.b, 0.1)
                                    radius: root.s(4)
                                    Layout.preferredHeight: root.s(24)
                                    Layout.preferredWidth: pillContent.width + root.s(20)

                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs } }

                                    RowLayout {
                                        id: pillContent
                                        anchors.centerIn: parent
                                        spacing: root.s(6)
                                        Text { text: root.musicData.deviceIcon || "󰓃"; color: root.mauve; font.family: "Iosevka Nerd Font"; font.pixelSize: root.s(Typography.body) }
                                        Text { text: root.musicData.deviceName || "Speaker"; color: devicePillMa.containsMouse ? root.text : root.overlay2; font.family: "JetBrains Mono"; font.pixelSize: root.s(Typography.small); font.bold: true }
                                    }

                                    MouseArea {
                                        id: devicePillMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.execCmd("bash " + Config.qsScriptsDir + "/music/cycle_audio_sink.sh");
                                            refreshDeviceTimer.restart();
                                        }
                                    }

                                    Timer {
                                        id: refreshDeviceTimer
                                        interval: 150
                                        onTriggered: MusicState.refreshMusic()
                                    }
                                }
                                Text {
                                    text: "VIA " + (root.musicData.source || "Offline")
                                    color: root.overlay2 
                                    font.family: "JetBrains Mono"
                                    font.pixelSize: root.s(Typography.small)
                                    font.bold: true
                                    font.italic: true
                                }
                            }
                        }

                        ColumnLayout {
                            visible: root.hasMedia
                            Layout.fillWidth: true
                            spacing: root.s(5)
                            opacity: root.introControls
                            transform: Translate { x: root.s(20) * (1 - root.introControls); y: root.s(10) * (1 - root.introControls) }

                            Slider {
                                id: progBar
                                Layout.fillWidth: true
                                Layout.preferredHeight: root.s(20)
                                focusPolicy: Qt.NoFocus
                                from: 0; to: 100

                                // Progress follows the animated playback position (MusicState.livePercent).
                                Connections {
                                    target: MusicState
                                    function onLivePercentChanged() {
                                        if (!progBar.pressed && !root.userIsSeeking) progBar.value = MusicState.livePercent;
                                    }
                                }
                                Component.onCompleted: progBar.value = MusicState.livePercent

                                onPressedChanged: {
                                    if (pressed) {
                                        root.userIsSeeking = true;
                                        seekDebounceTimer.stop();
                                    } else {
                                        MusicState.setPosition(value / 100 * MusicState.liveLenSecs);

                                        var safePlayer = root.musicData.playerName ? root.musicData.playerName : "";
                                        root.execCmd(`${Config.qsScriptsDir}/music/player_control.sh seek ${value.toFixed(2)} ${root.musicData.length} "${safePlayer}"`);

                                        seekDebounceTimer.restart();
                                    }
                                }

                                background: Item {
                                    x: progBar.leftPadding
                                    y: progBar.topPadding + (progBar.availableHeight - root.s(12)) / 2
                                    width: progBar.availableWidth
                                    height: root.s(12)

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: root.s(8)
                                        color: Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.7)

                                        layer.enabled: true
                                        layer.effect: MultiEffect {
                                            shadowEnabled: true
                                            shadowColor: Theme.crust
                                            shadowOpacity: 0.9
                                            shadowBlur: 0.5
                                            shadowVerticalOffset: 1
                                        }
                                    }

                                    Item {
                                        width: progBar.handle.x - progBar.leftPadding + (progBar.handle.width / 2)
                                        height: parent.height

                                        layer.enabled: true
                                        layer.effect: MultiEffect {
                                            maskEnabled: true
                                            maskSource: sliderFillMask
                                        }

                                        Rectangle {
                                            id: sliderFillMask
                                            width: parent.width
                                            height: parent.height
                                            radius: root.s(8)
                                            visible: false
                                            layer.enabled: true
                                        }

                                        Rectangle {
                                            width: root.s(2000)
                                            height: parent.height
                                            x: -(root.flowOffset * root.s(1000))
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0000; color: Qt.lighter(root.primary, 1.2); Behavior on color { ColorAnimation { duration: Motion.introMs } } }
                                                GradientStop { position: 0.1666; color: Qt.lighter(root.primary, 1.15); Behavior on color { ColorAnimation { duration: Motion.introMs } } }
                                                GradientStop { position: 0.3333; color: Qt.lighter(root.mauve, 1.15); Behavior on color { ColorAnimation { duration: Motion.introMs } } }
                                                GradientStop { position: 0.5000; color: Qt.lighter(root.primary, 1.2); Behavior on color { ColorAnimation { duration: Motion.introMs } } }
                                                GradientStop { position: 0.6666; color: Qt.lighter(root.primary, 1.15); Behavior on color { ColorAnimation { duration: Motion.introMs } } }
                                                GradientStop { position: 0.8333; color: Qt.lighter(root.mauve, 1.15); Behavior on color { ColorAnimation { duration: Motion.introMs } } }
                                                GradientStop { position: 1.0000; color: Qt.lighter(root.primary, 1.2); Behavior on color { ColorAnimation { duration: Motion.introMs } } }
                                            }
                                        }
                                    }
                                }

                                handle: Rectangle {
                                    x: progBar.leftPadding + progBar.visualPosition * (progBar.availableWidth - width)
                                    y: progBar.topPadding + (progBar.availableHeight - height) / 2
                                    implicitWidth: root.s(18)
                                    implicitHeight: root.s(18)
                                    width: root.s(18); height: root.s(18)
                                    radius: root.s(10); color: root.text
                                    scale: progBar.pressed ? 1.3 : 1.0
                                    Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.heroEasing } }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: MusicState.livePositionStr || "00:00"; color: root.overlay2; font.family: "JetBrains Mono"; font.bold: true; font.pixelSize: root.s(Typography.body) }
                                Item { Layout.fillWidth: true }
                                Text { text: root.musicData.lengthStr || "00:00"; color: root.overlay2; font.family: "JetBrains Mono"; font.bold: true; font.pixelSize: root.s(Typography.body) }
                            }
                        }

                        RowLayout {
                            visible: root.hasMedia
                            Layout.alignment: Qt.AlignHCenter
                            spacing: root.s(20)
                            opacity: root.introControls
                            transform: Translate { y: root.s(20) * (1 - root.introControls) }

                            // Seek -10s
                            MouseArea {
                                width: root.s(30); height: root.s(30)
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.execCmd("playerctl position 10-")
                                Text { anchors.centerIn: parent; text: "󰑎"; color: parent.pressed ? root.text : root.overlay2; font.family: "Iosevka Nerd Font"; font.pixelSize: root.s(Typography.heading) }
                            }

                            MouseArea {
                                width: root.s(30); height: root.s(30)
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.execCmd("playerctl previous")
                                Text { anchors.centerIn: parent; text: ""; color: parent.pressed ? root.text : root.overlay2; font.family: "Iosevka Nerd Font"; font.pixelSize: root.s(Typography.display) }
                            }
                            MouseArea {
                                id: playPauseBtn
                                width: root.s(50); height: root.s(50)
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.userToggledPlay = true;
                                    playDebounceTimer.restart();
                                    var temp = Object.assign({}, root.musicData);
                                    temp.status = (temp.status === "Playing" ? "Paused" : "Playing");
                                    root.musicData = temp;
                                    root.execCmd(Config.qsScriptsDir + "/music/player_control.sh play-pause");
                                }

                                Rectangle {
                                    id: playPulse
                                    anchors.centerIn: parent
                                    width: parent.width
                                    height: parent.height
                                    radius: width / 2
                                    color: root.mauve
                                    opacity: 0
                                    scale: 1

                                    NumberAnimation {
                                        id: playPulseScaleAnim
                                        target: playPulse
                                        property: "scale"
                                        from: 1.0; to: 1.8
                                        duration: Motion.heroMs
                                        easing.type: Motion.heroEasing
                                    }
                                    NumberAnimation {
                                        id: playPulseFadeAnim
                                        target: playPulse
                                        property: "opacity"
                                        from: 0.5; to: 0.0
                                        duration: Motion.heroMs
                                        easing.type: Motion.heroEasing
                                    }

                                    function trigger() {
                                        playPulseScaleAnim.restart();
                                        playPulseFadeAnim.restart();
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: root.musicData.status === "Playing" ? "" : ""
                                    color: parent.pressed ? root.pink : root.mauve
                                    font.family: "Iosevka Nerd Font"
                                    font.pixelSize: root.s(42)
                                    scale: parent.pressed ? 0.8 : 1.0
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                                    Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.heroEasing } }
                                }
                            }
                            MouseArea {
                                width: root.s(30); height: root.s(30)
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.execCmd("playerctl next")
                                Text { anchors.centerIn: parent; text: ""; color: parent.pressed ? root.text : root.overlay2; font.family: "Iosevka Nerd Font"; font.pixelSize: root.s(Typography.display) }
                            }

                            // Seek +10s
                            MouseArea {
                                width: root.s(30); height: root.s(30)
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.execCmd("playerctl position 10+")
                                Text { anchors.centerIn: parent; text: "󰑋"; color: parent.pressed ? root.text : root.overlay2; font.family: "Iosevka Nerd Font"; font.pixelSize: root.s(Typography.heading) }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.s(2)
                    Layout.topMargin: root.s(20)
                    Layout.bottomMargin: root.s(20)
                    color: Qt.rgba(root.text.r, root.text.g, root.text.b, 0.1)
                    radius: root.s(1)

                    opacity: root.introSeparator
                    transform: Translate { y: root.s(15) * (1 - root.introSeparator) }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: root.s(15)

                    RowLayout {
                        Layout.fillWidth: true
                        opacity: root.introEqHeader
                        transform: Translate { y: root.s(15) * (1 - root.introEqHeader) }

                        Row {
                            Layout.fillWidth: true
                            spacing: root.s(18)
                            Repeater {
                                model: root.eqPages
                                delegate: Text {
                                    text: modelData.name
                                    color: root.eqPage === index ? root.mauve : root.overlay1
                                    font.family: "JetBrains Mono"; font.bold: true
                                    font.pixelSize: root.s(root.eqPage === index ? Typography.title : Typography.body)
                                    Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.setPage(index) }
                                }
                            }
                        }
                        Text {
                            text: (root.eqData.preset === "Karaoke") ? "Karaoke " + (root.eqData.karaoke_level || 1) + "/3" : (root.eqData.preset || "Off")
                            color: root.subtext0; font.family: "JetBrains Mono"; font.pixelSize: root.s(Typography.body); font.bold: true
                            Layout.rightMargin: root.s(15)
                        }
                        Row {
                            visible: root.eqData.pending === true
                            spacing: root.s(16)
                            Text {
                                text: "Undo"
                                color: root.overlay1
                                font.family: "JetBrains Mono"; font.pixelSize: root.s(Typography.body); font.bold: true
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.undoEq(); root.triggerEqLightning(); } }
                            }
                            Text {
                                text: "Apply"
                                color: root.mauve
                                font.family: "JetBrains Mono"; font.pixelSize: root.s(Typography.body); font.bold: true
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.applyEq() }
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.s(180)

                        Row {
                            id: eqSliderRow
                            anchors.fill: parent
                            z: 1 

                            readonly property real colW: width / Math.max(1, root.eqPageBars.length)

                            Repeater {
                                model: root.eqPageBars
                                delegate: Item {
                                    id: sliderDelegate
                                    width: eqSliderRow.colW
                                    height: eqSliderRow.height

                                    opacity: root.introEqSliders
                                    transform: Translate {
                                        y: root.s(30) * (1 - root.introEqSliders) + (index * root.s(8) * (1 - root.introEqSliders))
                                    }

                                    property real dist: root.eqLightningProgress - index
                                    property real hitPulse: dist >= 0 && dist < 1.0 ? Math.sin((dist) * Math.PI) : 0.0

                                    property real trackPulse: 0.0
                                    property real ringPulse: 0.0
                                    property real flashFade: 0.0
                                    property bool hasFired: false

                                    onDistChanged: {
                                        if (dist <= 0.05) {
                                            hasFired = false;
                                        } else if (dist > 0.4 && !hasFired) {
                                            hasFired = true;
                                            trackPulseAnim.restart();
                                            ringPulseAnim.restart();
                                            flashFadeAnim.restart();
                                        }
                                    }

                                    SequentialAnimation {
                                        id: trackPulseAnim
                                        NumberAnimation { target: sliderDelegate; property: "trackPulse"; from: 0.0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
                                    }
                                    SequentialAnimation {
                                        id: ringPulseAnim
                                        NumberAnimation { target: sliderDelegate; property: "ringPulse"; from: 1.0; to: 0.0; duration: Motion.introMs; easing.type: Motion.introEasing }
                                    }
                                    SequentialAnimation {
                                        id: flashFadeAnim
                                        NumberAnimation { target: sliderDelegate; property: "flashFade"; from: 1.0; to: 0.0; duration: Motion.introMs; easing.type: Motion.introEasing }
                                    }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        spacing: root.s(5)
                                        Slider {
                                            id: eqSlider
                                            Layout.fillHeight: true
                                            Layout.alignment: Qt.AlignHCenter
                                            orientation: Qt.Vertical
                                            focusPolicy: Qt.NoFocus
                                            from: modelData.from; to: modelData.to
                                            stepSize: modelData.step

                                            Component.onCompleted: value = root.barValue(modelData)
                                            Connections {
                                                target: root
                                                function onEqDataChanged() {
                                                    if (!eqSlider.pressed) eqSlider.value = root.barValue(modelData);
                                                }
                                            }

                                            Behavior on value {
                                                enabled: !eqSlider.pressed
                                                NumberAnimation {
                                                    duration: Motion.settleMs
                                                    easing.type: Motion.settleEasing
                                                }
                                            }

                                            onValueChanged: if (pressed) root.setBar(modelData, value)


                                            background: Rectangle {
                                                id: trackBg
                                                x: eqSlider.leftPadding + (eqSlider.availableWidth - width) / 2
                                                y: eqSlider.topPadding
                                                implicitWidth: root.s(10)
                                                implicitHeight: root.s(150)
                                                width: root.s(10); height: eqSlider.availableHeight
                                                radius: root.s(4);

                                                color: Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.7)

                                                layer.enabled: true
                                                layer.effect: MultiEffect {
                                                    id: trackEffect
                                                    shadowEnabled: true
                                                    shadowColor: Theme.crust
                                                    shadowOpacity: 0.9
                                                    shadowBlur: 0.5
                                                    shadowVerticalOffset: 1
                                                }

                                                Rectangle {
                                                    z: -1
                                                    anchors.centerIn: parent
                                                    width: parent.width + root.s(20) + sliderDelegate.ringPulse * root.s(40)
                                                    height: parent.height + root.s(20) + sliderDelegate.ringPulse * root.s(60)
                                                    radius: parent.radius + root.s(10) + sliderDelegate.ringPulse * root.s(20)
                                                    color: "transparent"
                                                    border.color: root.mauve
                                                    border.width: root.s(2) + sliderDelegate.ringPulse * root.s(4)
                                                    opacity: sliderDelegate.ringPulse * 0.8 * (1.0 - root.eqLightningFade)

                                                    layer.enabled: opacity > 0.01 // blur only while the pulse is visible
                                                    layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: 1.0 }
                                                }

                                                Item {
                                                    width: parent.width
                                                    height: (1 - eqSlider.visualPosition) * parent.height
                                                    y: eqSlider.visualPosition * parent.height

                                                    layer.enabled: true
                                                    layer.effect: MultiEffect {
                                                        maskEnabled: true
                                                        maskSource: eqFillMask
                                                    }

                                                    Rectangle {
                                                        id: eqFillMask
                                                        anchors.fill: parent
                                                        radius: root.s(4)
                                                        visible: false
                                                        layer.enabled: true
                                                    }

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        color: root.primary

                                                        Rectangle {
                                                            anchors.fill: parent
                                                            opacity: sliderDelegate.flashFade
                                                            gradient: Gradient {
                                                                orientation: Gradient.Vertical
                                                                GradientStop { position: 0.0; color: root.mauve }
                                                                GradientStop { position: 0.5; color: root.primary }
                                                                GradientStop { position: 1.0; color: "transparent" }
                                                            }
                                                        }

                                                        Rectangle {
                                                            width: parent.width
                                                            height: root.s(80) 
                                                            y: (sliderDelegate.trackPulse * (parent.height + height)) - height
                                                            opacity: Math.sin(sliderDelegate.trackPulse * Math.PI) * 2.0 * (1.0 - root.eqLightningFade)

                                                            gradient: Gradient {
                                                                orientation: Gradient.Vertical
                                                                GradientStop { position: 0.0; color: "transparent" }
                                                                GradientStop { position: 0.2; color: root.primary }
                                                                GradientStop { position: 0.5; color: root.text } 
                                                                GradientStop { position: 0.8; color: root.mauve }
                                                                GradientStop { position: 1.0; color: "transparent" }
                                                            }

                                                            layer.enabled: opacity > 0.01
                                                            layer.effect: MultiEffect {
                                                                shadowEnabled: true; shadowColor: root.primary; shadowBlur: 1.0; shadowOpacity: 1.0
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            handle: Rectangle {
                                                x: eqSlider.leftPadding + (eqSlider.availableWidth - width) / 2
                                                y: eqSlider.topPadding + eqSlider.visualPosition * (eqSlider.availableHeight - height)
                                                implicitWidth: root.s(18)
                                                implicitHeight: root.s(18)
                                                width: root.s(18); height: root.s(18)
                                                radius: root.s(10); color: root.text

                                                property var catColors: [root.mauve, root.pink, root.lavender, root.mauve, root.primary]

                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    width: parent.width + root.s(36) * sliderDelegate.hitPulse 
                                                    height: width
                                                    radius: width / 2
                                                    color: parent.catColors[index % parent.catColors.length]
                                                    opacity: sliderDelegate.hitPulse * (1.0 - root.eqLightningFade)
                                                    layer.enabled: opacity > 0.01 // blur only while the pulse is visible
                                                    layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: 1.0 }
                                                }

                                                scale: 1.0 + (sliderDelegate.hitPulse * 0.4 * (1.0 - root.eqLightningFade))
                                            }
                                        }
                                        Text {
                                            text: modelData.lbl
                                            color: root.eqKeyActive && root.eqSel === index ? root.mauve : root.overlay1
                                            font.family: "JetBrains Mono"
                                            font.pixelSize: root.s(Typography.caption)
                                            font.bold: true
                                            Layout.alignment: Qt.AlignHCenter
                                            Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                        }
                                        Text {
                                            text: root.barText(modelData, root.barValue(modelData))
                                            color: root.eqKeyActive && root.eqSel === index ? root.mauve : root.subtext0
                                            font.family: "JetBrains Mono"
                                            font.pixelSize: root.s(Typography.caption)
                                            Layout.alignment: Qt.AlignHCenter
                                            Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                        }
                                    }
                                }
                            }
                        }

                        Canvas {
                            id: lightningCanvas
                            anchors.fill: parent
                            opacity: 1.0 - root.eqLightningFade
                            z: 0 

                            renderTarget: Canvas.FramebufferObject

                            layer.enabled: true
                            layer.effect: MultiEffect {
                                shadowEnabled: true
                                shadowColor: root.mauve
                                shadowBlur: 1.0 
                                shadowOpacity: 0.6
                                shadowVerticalOffset: 0
                                shadowHorizontalOffset: 0
                            }

                            Timer {
                                interval: 16 
                                running: root.eqLightningFade < 1.0 && root.eqLightningProgress > 0.0
                                repeat: true
                                onTriggered: lightningCanvas.requestPaint()
                            }

                            onPaint: {
                                var ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);

                                if (root.eqLightningProgress <= 0.0 || root.eqLightningFade >= 1.0) return;
                                if (root.eqPage !== 0) return;

                                var time = Date.now() / 1000;
                                var maxIdx = root.eqLightningProgress; 

                                ctx.lineJoin = "round";
                                ctx.lineCap = "round";

                                var pts = [];
                                for (var i = 1; i <= 10; i++) {
                                    var val = root.eqData["b" + i] !== undefined ? Number(root.eqData["b" + i]) : 0;
                                    var norm = 1.0 - ((val + 12) / 24);

                                    var py = root.s(10) + norm * (height - root.s(35));
                                    var px = (i - 0.5) * eqSliderRow.colW;
                                    pts.push({ x: px, y: py });
                                }

                                for (var s = 0; s < 4; s++) {
                                    ctx.beginPath();
                                    ctx.moveTo(pts[0].x, pts[0].y);

                                    for (var i = 0; i < pts.length - 1; i++) {
                                        if (i > maxIdx) break; 

                                        var p1 = pts[i];
                                        var p2 = pts[i+1];

                                        var fraction = 1.0;
                                        if (maxIdx < i + 1) {
                                            fraction = maxIdx - i;
                                        }

                                        var steps = s === 3 ? 6 : 8; 
                                        for (var j = 1; j <= steps; j++) {
                                            var t = j / steps;
                                            if (t > fraction) t = fraction;

                                            var cx = p1.x + (p2.x - p1.x) * t;
                                            var cy = p1.y + (p2.y - p1.y) * t;

                                            var envelope = Math.sin(t * Math.PI);

                                            var noiseAmpX = s === 3 ? 1.0 : (4 - s) * 4;
                                            var noiseAmpY = s === 3 ? 1.0 : (4 - s) * 5;

                                            var sepWaveX = (s < 2) ? Math.sin(time * 3 + i + j + s) * root.s(10) * envelope : 0;
                                            var sepWaveY = (s < 2) ? Math.cos(time * 2.5 + i - j - s) * root.s(15) * envelope : 0;

                                            var noiseX = Math.sin(time * (10+s) + i + j) * Math.cos(time * 8 - i + j) * noiseAmpX * envelope * (1 - root.eqLightningFade);
                                            var noiseY = Math.cos(time * (9-s) + i - j) * Math.sin(time * 7 + i - j) * noiseAmpY * envelope * (1 - root.eqLightningFade);

                                            ctx.lineTo(cx + sepWaveX + noiseX, cy + sepWaveY + noiseY);

                                            if (t === fraction) break;
                                        }
                                    }

                                    if (s === 0) { 
                                        ctx.lineWidth = root.s(20);
                                        ctx.strokeStyle = root.mauve;
                                        ctx.globalAlpha = 0.2;
                                    } else if (s === 1) { 
                                        ctx.lineWidth = root.s(8);
                                        ctx.strokeStyle = root.pink;
                                        ctx.globalAlpha = 0.45;
                                    } else if (s === 2) { 
                                        ctx.lineWidth = root.s(3.5);
                                        ctx.strokeStyle = root.lavender;
                                        ctx.globalAlpha = 0.85;
                                    } else if (s === 3) { 
                                        ctx.lineWidth = root.s(1.0);
                                        ctx.strokeStyle = Theme.text;
                                        ctx.globalAlpha = 0.1;
                                    }

                                    ctx.stroke();
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.s(10)

                        opacity: root.introPresets
                        transform: Translate { y: root.s(20) * (1 - root.introPresets) }

                        Repeater {
                            model: ["Off", "Stage", "Bass", "Karaoke", "Custom"]
                            delegate: PresetButton { name: modelData }
                        }
                    }
                }
            }
        }
    }

    component PresetButton : Rectangle {
        property string name: ""
        Layout.fillWidth: true
        Layout.preferredHeight: root.s(32)
        radius: root.s(8)

        property bool isActivePreset: {
            if (!root.eqData || !root.eqData.preset) return false;
            return root.eqData.preset === name;
        }
        property bool isHovered: hoverMa.containsMouse

        color: isActivePreset ? root.mauve : (isHovered ? root.surface1 : Qt.rgba(root.base.r, root.base.g, root.base.b, 0.75))
        scale: isHovered && !isActivePreset ? 1.05 : 1.0

        Behavior on color { ColorAnimation { duration: Motion.moveMs } }
        Behavior on scale { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.heroEasing } }

        Text {
            anchors.centerIn: parent
            text: parent.name
            color: parent.isActivePreset ? root.base : (parent.isHovered ? root.text : root.subtext0)
            font.family: "JetBrains Mono"
            font.pixelSize: root.s(Typography.small)
            font.bold: true
            Behavior on color { ColorAnimation { duration: Motion.moveMs } }
        }

        MouseArea {
            id: hoverMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton && parent.name === "Karaoke") {
                    var curLvl = (root.eqData && root.eqData.karaoke_level) ? root.eqData.karaoke_level : 1;
                    root.setKaraokeLevel((curLvl % 3) + 1);
                } else if (mouse.button === Qt.LeftButton) {
                    root.applyPresetOptimistically(parent.name);
                }
            }
        }
    }
}
