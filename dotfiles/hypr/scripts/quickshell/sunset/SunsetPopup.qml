import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../"

FocusScope {
    id: root
    focus: true

    property real layoutWidth: 540
    property real layoutHeight: 400
    width: layoutWidth
    height: layoutHeight

    Scaler {
        id: scaler
        currentWidth: Screen.width
    }
    function s(val) { return scaler.s(val); }

    // Persistent state (backed by state.json)
    property int currentTemp: 6500
    property int currentGamma: 100
    property int currentShadows: 0
    property int currentMidtones: 0
    property int currentHighlights: 0
    property int currentSat: 100
    property int currentBlur: 33
    property int currentCrt: 0
    property int currentScanlines: 0
    property int currentChroma: 0
    property int currentGrille: 0
    property int currentGrain: 0
    property int currentVignette: 0
    property int currentStereo3d: 0
    property bool isActive: false

    // Independent compositor toggles backed by modes.json (outside Reset and On/Off shader bypass)
    property bool transparencyOn: true
    property bool transparencyLocked: false
    property bool animationsOn: true
    property bool animationsLocked: false
    property bool gamingOn: false
    readonly property string modeCtl: Config.qsScriptsDir + "/../mode_ctl.sh"

    // Remembers last active value when a label toggles a slider off, and last full snapshot on Reset
    property var savedRowValues: ({})
    property var savedResetState: null

    // 0..6 COLOR (+ Blur), 7..13 EFFECTS (+ Vignette, 3D)
    property int selectedControl: 0
    property int activeDragIdx: -1
    readonly property bool isUserInteracting: root.activeDragIdx >= 0 && root.activeDragIdx !== 6
    readonly property bool anySunsetModified: (
        root.currentTemp !== 6500 || root.currentGamma !== 100 ||
        root.currentShadows !== 0 || root.currentMidtones !== 0 || root.currentHighlights !== 0 ||
        root.currentSat !== 100 || root.currentCrt !== 0 || root.currentScanlines !== 0 ||
        root.currentChroma !== 0 || root.currentGrille !== 0 || root.currentGrain !== 0 ||
        root.currentVignette !== 0 || root.currentStereo3d !== 0
    )
    readonly property var defaultValues: [6500, 100, 0, 0, 0, 100, 33, 0, 0, 0, 0, 0, 0, 0]
    readonly property string blurCtl: Config.qsScriptsDir + "/../blur_ctl.sh"

    property real introMain: 1.0
    NumberAnimation {
        id: openAnim
        target: root
        property: "introMain"
        from: 0.0
        to: 1.0
        duration: Motion.introMs
        easing.type: Motion.introEasing
    }

    function setBlur(v) {
        root.currentBlur = Math.max(0, Math.min(100, Math.round(v)));
        blurSetter.command = ["bash", root.blurCtl, "set", String(root.currentBlur)];
        blurSetter.running = true;
    }

    Process { id: blurSetter }
    Process {
        id: blurReader
        command: ["bash", root.blurCtl, "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                let v = parseInt(text);
                if (!isNaN(v)) root.currentBlur = v;
            }
        }
    }

    function showWidget() {
        root.forceActiveFocus();
        root.reloadState();
        root.reloadModes();
        blurReader.running = true;
        if (Config.animationsEnabled) {
            root.introMain = 0.0;
            openAnim.restart();
        } else {
            root.introMain = 1.0;
        }
    }

    Component.onCompleted: root.showWidget()

    function valueForRow(idx) {
        const vals = [
            root.currentTemp, root.currentGamma, root.currentShadows, root.currentMidtones,
            root.currentHighlights, root.currentSat, root.currentBlur, root.currentCrt,
            root.currentScanlines, root.currentChroma, root.currentGrille, root.currentGrain,
            root.currentVignette, root.currentStereo3d
        ];
        return vals[idx];
    }

    function clearSavedRow(idx) {
        if (root.savedRowValues[idx] !== undefined) {
            let next = Object.assign({}, root.savedRowValues);
            delete next[idx];
            root.savedRowValues = next;
        }
    }

    function applyRowValue(idx, val, keepSaved) {
        if (!keepSaved) {
            root.clearSavedRow(idx);
            if (idx !== 6) root.savedResetState = null;
        }
        if (idx === 6) { root.setBlur(val); return; }
        let p = {
            temp: root.currentTemp,
            gamma: root.currentGamma,
            shadows: root.currentShadows,
            midtones: root.currentMidtones,
            highlights: root.currentHighlights,
            sat: root.currentSat,
            crt: root.currentCrt,
            scanlines: root.currentScanlines,
            chroma: root.currentChroma,
            grille: root.currentGrille,
            grain: root.currentGrain,
            vignette: root.currentVignette,
            stereo3d: root.currentStereo3d
        };
        if (idx === 0) p.temp = val;
        else if (idx === 1) p.gamma = val;
        else if (idx === 2) p.shadows = val;
        else if (idx === 3) p.midtones = val;
        else if (idx === 4) p.highlights = val;
        else if (idx === 5) p.sat = val;
        else if (idx === 7) p.crt = val;
        else if (idx === 8) p.scanlines = val;
        else if (idx === 9) p.chroma = val;
        else if (idx === 10) p.grille = val;
        else if (idx === 11) p.grain = val;
        else if (idx === 12) p.vignette = val;
        else if (idx === 13) p.stereo3d = val;
        root.applyPayload(p);
    }

    function toggleRow(idx) {
        let cur = Math.round(root.valueForRow(idx));
        let def = Math.round(root.defaultValues[idx]);
        if (cur !== def) {
            let next = Object.assign({}, root.savedRowValues);
            next[idx] = cur;
            root.savedRowValues = next;
            root.applyRowValue(idx, def, true);
        } else if (root.savedRowValues[idx] !== undefined && Math.round(root.savedRowValues[idx]) !== def) {
            let restore = root.savedRowValues[idx];
            root.clearSavedRow(idx);
            root.applyRowValue(idx, restore, true);
        }
    }

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
            root.selectedControl = (root.selectedControl + 1) % 14;
            event.accepted = true;
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
            root.selectedControl = (root.selectedControl + 13) % 14;
            event.accepted = true;
        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
            let dir = event.key === Qt.Key_Right ? 1 : -1;
            let idx = root.selectedControl;
            if (idx === 0) root.applyRowValue(0, Math.max(1000, Math.min(6500, root.currentTemp - dir * 50)));
            else if (idx === 1) root.applyRowValue(1, Math.max(50, Math.min(150, root.currentGamma + dir * 2)));
            else if (idx === 2) root.applyRowValue(2, Math.max(-100, Math.min(100, root.currentShadows + dir * 2)));
            else if (idx === 3) root.applyRowValue(3, Math.max(-100, Math.min(100, root.currentMidtones + dir * 2)));
            else if (idx === 4) root.applyRowValue(4, Math.max(-100, Math.min(100, root.currentHighlights + dir * 2)));
            else if (idx === 5) root.applyRowValue(5, Math.max(0, Math.min(150, root.currentSat + dir * 2)));
            else if (idx === 6) root.applyRowValue(6, Math.max(0, Math.min(100, root.currentBlur + dir * 2)));
            else if (idx === 7) root.applyRowValue(7, Math.max(0, Math.min(100, root.currentCrt + dir * 2)));
            else if (idx === 8) root.applyRowValue(8, Math.max(0, Math.min(100, root.currentScanlines + dir * 2)));
            else if (idx === 9) root.applyRowValue(9, Math.max(0, Math.min(100, root.currentChroma + dir * 2)));
            else if (idx === 10) root.applyRowValue(10, Math.max(0, Math.min(100, root.currentGrille + dir * 2)));
            else if (idx === 11) root.applyRowValue(11, Math.max(0, Math.min(100, root.currentGrain + dir * 2)));
            else if (idx === 12) root.applyRowValue(12, Math.max(0, Math.min(100, root.currentVignette + dir * 2)));
            else if (idx === 13) root.applyRowValue(13, Math.max(0, Math.min(100, root.currentStereo3d + dir * 2)));
            event.accepted = true;
        } else if (event.key === Qt.Key_1) {
            const p1 = [6500, 50, -100, -100, -100, 0, 0, 0, 0, 0, 0, 0, 0, 0];
            root.applyRowValue(root.selectedControl, p1[root.selectedControl]);
            event.accepted = true;
        } else if (event.key === Qt.Key_2) {
            const p2 = [4500, 75, -50, -50, -50, 50, 33, 25, 25, 25, 25, 25, 25, 25];
            root.applyRowValue(root.selectedControl, p2[root.selectedControl]);
            event.accepted = true;
        } else if (event.key === Qt.Key_3) {
            const p3 = [3000, 125, 50, 50, 50, 100, 66, 50, 50, 50, 50, 50, 50, 50];
            root.applyRowValue(root.selectedControl, p3[root.selectedControl]);
            event.accepted = true;
        } else if (event.key === Qt.Key_4) {
            const p4 = [1500, 150, 100, 100, 100, 150, 100, 100, 100, 100, 100, 100, 100, 100];
            root.applyRowValue(root.selectedControl, p4[root.selectedControl]);
            event.accepted = true;
        } else if (event.key === Qt.Key_R || event.key === Qt.Key_0) {
            root.toggleReset();
            event.accepted = true;
        }
    }

    property string stateFile: Caching.stateJsonFile
    property bool applyInFlight: false
    property var pendingSunset: null

    Timer {
        id: applyDebounceTimer
        interval: 35
        repeat: false
        onTriggered: {
            if (root.pendingSunset !== null) {
                let next = root.pendingSunset;
                root.pendingSunset = null;
                root.doApplyBackend(next);
            }
        }
    }

    Process {
        id: sunsetProcess
        running: false
        onExited: (code) => {
            root.applyInFlight = false;
            if (root.pendingSunset !== null) {
                let next = root.pendingSunset;
                root.pendingSunset = null;
                root.doApplyBackend(next);
            }
        }
    }

    FileView {
        id: stateFileView
        path: root.stateFile
        watchChanges: true
        onTextChanged: root.parseStateJson(stateFileView.text())
        onFileChanged: {
            stateFileView.reload();
            root.parseStateJson(stateFileView.text());
        }
    }

    FileView {
        id: modesFileView
        path: Caching.modesJsonFile
        watchChanges: true
        onLoadedChanged: root.parseModesJson(modesFileView.text())
        onTextChanged: root.parseModesJson(modesFileView.text())
        onFileChanged: {
            modesFileView.reload();
            root.parseModesJson(modesFileView.text());
        }
    }

    property var pendingModeCmds: []
    Process {
        id: modeSetter
        onExited: {
            if (root.pendingModeCmds.length > 0) {
                let next = root.pendingModeCmds.slice();
                let cmd = next.shift();
                root.pendingModeCmds = next;
                modeSetter.command = cmd;
                modeSetter.running = true;
            } else {
                root.reloadModes();
            }
        }
    }

    function enqueueModeCmd(cmd) {
        if (modeSetter.running) {
            let next = root.pendingModeCmds.slice();
            next.push(cmd);
            root.pendingModeCmds = next;
        } else {
            modeSetter.command = cmd;
            modeSetter.running = true;
        }
    }

    function reloadModes() {
        modesFileView.reload();
        root.parseModesJson(modesFileView.text());
    }

    function parseModesJson(txt) {
        if (!txt || txt.trim() === "") return;
        try {
            let m = JSON.parse(txt.trim());
            let act = m.active || {};
            let comp = m.computed || {};
            let wpKill = act["wallpaper-kill"] === true;
            let saver = act["power-saver"] === true;
            root.transparencyLocked = wpKill || saver;
            root.animationsLocked = saver;
            root.transparencyOn = comp.opacity_solid !== true;
            root.animationsOn = comp.animations !== false;
            root.gamingOn = act.gaming === true;
        } catch(e) {}
    }

    function toggleTransparency() {
        if (root.transparencyLocked) return;
        let nextSolid = root.transparencyOn;
        root.transparencyOn = !nextSolid;
        root.enqueueModeCmd(["bash", root.modeCtl, "opt", "opacity_solid", nextSolid ? "true" : "false"]);
    }

    function toggleAnimations() {
        if (root.animationsLocked) return;
        let nextAnim = !root.animationsOn;
        root.animationsOn = nextAnim;
        root.enqueueModeCmd(["bash", root.modeCtl, "opt", "animations", nextAnim ? "true" : "false"]);
    }

    function toggleGaming() {
        let nextGame = !root.gamingOn;
        root.gamingOn = nextGame;
        root.enqueueModeCmd(["bash", root.modeCtl, "set", "gaming", nextGame ? "true" : "false"]);
    }

    function reloadState() {
        stateFileView.reload();
        parseStateJson(stateFileView.text());
    }

    function parseStateJson(txt) {
        if (!txt || txt.trim() === "" || root.isUserInteracting || root.applyInFlight) return;
        try {
            let full = JSON.parse(txt.trim());
            let d = full.sunset || full;
            if (d.temp !== undefined) root.currentTemp = d.temp;
            if (d.gamma !== undefined) root.currentGamma = d.gamma;
            if (d.shadows !== undefined) root.currentShadows = d.shadows;
            if (d.midtones !== undefined) root.currentMidtones = d.midtones;
            if (d.highlights !== undefined) root.currentHighlights = d.highlights;
            if (d.sat !== undefined) root.currentSat = d.sat;
            if (d.crt !== undefined) root.currentCrt = d.crt;
            if (d.scanlines !== undefined) root.currentScanlines = d.scanlines;
            if (d.chroma !== undefined) root.currentChroma = d.chroma;
            if (d.grille !== undefined) root.currentGrille = d.grille;
            if (d.grain !== undefined) root.currentGrain = d.grain;
            if (d.vignette !== undefined) root.currentVignette = d.vignette;
            if (d.stereo3d !== undefined) root.currentStereo3d = d.stereo3d;
            if (d.active !== undefined) root.isActive = d.active;
        } catch(e) {}
    }

    function currentSnapshot() {
        return {
            temp: root.currentTemp,
            gamma: root.currentGamma,
            shadows: root.currentShadows,
            midtones: root.currentMidtones,
            highlights: root.currentHighlights,
            sat: root.currentSat,
            crt: root.currentCrt,
            scanlines: root.currentScanlines,
            chroma: root.currentChroma,
            grille: root.currentGrille,
            grain: root.currentGrain,
            vignette: root.currentVignette,
            stereo3d: root.currentStereo3d,
            active: root.isActive
        };
    }

    function toggleAllEffects() {
        if (!root.isActive && !root.anySunsetModified) return;
        applyDebounceTimer.stop();
        root.pendingSunset = null;
        root.isActive = !root.isActive;
        let p = root.currentSnapshot();
        root.doApplyBackend(p);
    }

    function toggleReset() {
        if (root.anySunsetModified) {
            root.savedResetState = root.currentSnapshot();
            root.resetAll(true, true);
        } else if (root.savedResetState !== null) {
            let restore = root.savedResetState;
            root.savedResetState = null;
            root.applyPayload(restore, restore.active);
            root.flushPendingBackend();
        }
    }

    function applyPayload(p, forceActive) {
        root.currentTemp = Math.round(p.temp);
        root.currentGamma = Math.round(p.gamma);
        root.currentShadows = Math.round(p.shadows);
        root.currentMidtones = Math.round(p.midtones);
        root.currentHighlights = Math.round(p.highlights);
        root.currentSat = Math.round(p.sat);
        root.currentCrt = Math.round(p.crt);
        root.currentScanlines = Math.round(p.scanlines);
        root.currentChroma = Math.round(p.chroma);
        root.currentGrille = Math.round(p.grille);
        root.currentGrain = Math.round(p.grain);
        root.currentVignette = Math.round(p.vignette);
        root.currentStereo3d = Math.round(p.stereo3d);

        let isDefault = !root.anySunsetModified;
        root.isActive = (forceActive !== undefined) ? (!!forceActive && !isDefault) : !isDefault;
        if (isDefault) {
            applyDebounceTimer.stop();
            root.resetAll(true, true);
            return;
        }

        root.pendingSunset = root.currentSnapshot();
        if (!root.applyInFlight && !applyDebounceTimer.running) {
            applyDebounceTimer.start();
        }
    }

    function flushPendingBackend() {
        applyDebounceTimer.stop();
        if (root.pendingSunset !== null) {
            let next = root.pendingSunset;
            root.pendingSunset = null;
            root.doApplyBackend(next);
        }
    }

    function doApplyBackend(data) {
        let p = data || root.currentSnapshot();
        let act = p.active ? "true" : "false";

        root.applyInFlight = true;
        let script = `
            bash "${Config.qsScriptsDir}/state_ctl.sh" sunset ${p.temp} ${p.gamma} ${p.sat} ${p.grain} ${p.crt} ${act} ${p.shadows} ${p.midtones} ${p.highlights} ${p.scanlines} ${p.chroma} ${p.grille} ${p.vignette} ${p.stereo3d}
            bash "${Config.qsScriptsDir}/restore_state.sh" --sunset-only
        `;
        sunsetProcess.command = ["bash", "-c", script];
        sunsetProcess.running = true;
    }

    function resetAll(keepSaved, keepReset) {
        applyDebounceTimer.stop();
        root.pendingSunset = null;
        root.applyInFlight = false;
        if (!keepSaved) root.savedRowValues = ({});
        if (!keepReset) root.savedResetState = null;
        root.currentTemp = 6500;
        root.currentGamma = 100;
        root.currentShadows = 0;
        root.currentMidtones = 0;
        root.currentHighlights = 0;
        root.currentSat = 100;
        root.currentCrt = 0;
        root.currentScanlines = 0;
        root.currentChroma = 0;
        root.currentGrille = 0;
        root.currentGrain = 0;
        root.currentVignette = 0;
        root.currentStereo3d = 0;
        root.isActive = false;

        let script = `
            bash "${Config.qsScriptsDir}/state_ctl.sh" sunset 6500 100 100 0 0 false 0 0 0 0 0 0 0 0
            bash "${Config.qsScriptsDir}/restore_state.sh" --sunset-only
        `;
        Quickshell.execDetached(["bash", "-c", script]);
    }

    component ModeToggle: Item {
        id: mt
        property string label: ""
        property bool active: false
        property bool locked: false
        signal toggled()

        Layout.preferredWidth: mtRow.implicitWidth
        Layout.preferredHeight: mtRow.implicitHeight
        opacity: mt.locked ? 0.45 : 1.0
        Behavior on opacity { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

        RowLayout {
            id: mtRow
            spacing: root.s(6)

            Rectangle {
                width: root.s(7)
                height: root.s(7)
                radius: width / 2
                color: mt.active ? Theme.primary : "transparent"
                border.width: root.s(1.3)
                border.color: mt.active ? Theme.primary : Theme.overlay1
                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
            }

            Text {
                text: mt.label
                font.family: Theme.fontMono
                font.pixelSize: root.s(Typography.caption)
                font.weight: Font.Medium
                color: mt.locked
                    ? Theme.overlay1
                    : (mtMa.containsMouse || mt.active ? Theme.text : Theme.subtext0)
                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
            }
        }

        MouseArea {
            id: mtMa
            anchors.fill: parent
            anchors.margins: root.s(-5)
            hoverEnabled: !mt.locked
            cursorShape: mt.locked ? Qt.ArrowCursor : Qt.PointingHandCursor
            onClicked: if (!mt.locked) mt.toggled()
        }
    }

    component EffectRow: Item {
        id: row
        property int controlIndex: 0
        property string label: ""
        property real value: 0
        property real fromVal: 0
        property real toVal: 100
        property real stepSize: 1
        property real defaultVal: 0
        property real displayOffset: 0
        property string unitSuffix: "%"
        property bool bipolar: false

        readonly property bool isSelected: root.selectedControl === row.controlIndex
        readonly property bool isModified: Math.round(row.value) !== Math.round(row.defaultVal)
        readonly property bool isBypassed: !root.isActive && row.controlIndex !== 6
        readonly property bool hasSaved: root.savedRowValues[row.controlIndex] !== undefined && Math.round(root.savedRowValues[row.controlIndex]) !== Math.round(row.defaultVal)
        opacity: row.isBypassed ? 0.45 : 1.0
        Behavior on opacity { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
        readonly property real norm: {
            let span = row.toVal - row.fromVal;
            if (span === 0) return 0;
            return Math.max(0, Math.min(1, (row.value - row.fromVal) / span));
        }

        property real displayNorm: norm
        Behavior on displayNorm {
            enabled: root.activeDragIdx !== row.controlIndex && root.visible
            NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing }
        }

        Layout.fillWidth: true
        Layout.preferredHeight: root.s(36)

        function valFromPos(p) {
            let clamped = Math.max(0, Math.min(1, p));
            let raw = row.fromVal + clamped * (row.toVal - row.fromVal);
            let stepped = Math.round(raw / row.stepSize) * row.stepSize;
            let lo = Math.min(row.fromVal, row.toVal);
            let hi = Math.max(row.fromVal, row.toVal);
            return Math.max(lo, Math.min(hi, stepped));
        }

        Rectangle {
            anchors.left: parent.left
            anchors.leftMargin: root.s(-7)
            anchors.verticalCenter: parent.verticalCenter
            width: root.s(2)
            height: root.s(20)
            radius: width / 2
            color: Theme.primary
            opacity: row.isSelected ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: root.s(3)

            RowLayout {
                Layout.fillWidth: true
                spacing: root.s(6)

                Text {
                    text: row.label
                    font.family: Theme.fontMono
                    font.pixelSize: root.s(Typography.small)
                    font.weight: Font.Medium
                    color: row.isSelected || row.isModified || labelMa.containsMouse
                        ? Theme.text
                        : (!row.isModified && row.hasSaved ? Qt.alpha(Theme.primary, 0.85) : Theme.subtext0)
                    Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                    MouseArea {
                        id: labelMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: row.isModified || row.hasSaved ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            root.selectedControl = row.controlIndex;
                            root.forceActiveFocus();
                            if (row.isModified || row.hasSaved) root.toggleRow(row.controlIndex);
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: {
                        let v = Math.round(row.value + row.displayOffset);
                        return (row.bipolar && v > 0 ? "+" : "") + v + row.unitSuffix;
                    }
                    font.family: Theme.fontMono
                    font.pixelSize: root.s(Typography.small)
                    font.weight: Font.DemiBold
                    color: row.isModified ? Theme.primary : Qt.alpha(Theme.subtext0, 0.82)
                    Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(15)

                Rectangle {
                    id: track
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: root.s(4)
                    radius: height / 2
                    color: Qt.alpha(Theme.surface2, 0.85)
                }

                Rectangle {
                    anchors.verticalCenter: track.verticalCenter
                    x: row.bipolar ? Math.min(0.5, row.displayNorm) * track.width : 0
                    width: row.bipolar ? Math.abs(row.displayNorm - 0.5) * track.width : track.width * row.displayNorm
                    height: track.height
                    radius: height / 2
                    color: row.isModified ? Theme.primary : Qt.alpha(Theme.subtext0, 0.55)
                    Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                }

                Rectangle {
                    visible: row.bipolar
                    anchors.verticalCenter: track.verticalCenter
                    x: track.width * 0.5 - 0.5
                    width: 1
                    height: root.s(8)
                    color: Qt.alpha(Theme.subtext0, 0.65)
                }

                Rectangle {
                    width: root.s(10)
                    height: width
                    radius: width / 2
                    anchors.verticalCenter: track.verticalCenter
                    x: Math.max(0, Math.min(track.width - width, track.width * row.displayNorm - width / 2))
                    color: root.activeDragIdx === row.controlIndex
                        ? Theme.text
                        : (row.isModified || row.isSelected ? Theme.primary : Theme.subtext0)
                    scale: root.activeDragIdx === row.controlIndex ? 1.25 : (trackMa.containsMouse ? 1.12 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                    Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                }

                MouseArea {
                    id: trackMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    preventStealing: true

                    onPressed: (m) => {
                        root.selectedControl = row.controlIndex;
                        root.activeDragIdx = row.controlIndex;
                        root.forceActiveFocus();
                        root.applyRowValue(row.controlIndex, row.valFromPos(m.x / width));
                    }
                    onPositionChanged: (m) => {
                        if (root.activeDragIdx === row.controlIndex) {
                            root.applyRowValue(row.controlIndex, row.valFromPos(m.x / width));
                        }
                    }
                    onReleased: {
                        if (root.activeDragIdx === row.controlIndex) {
                            root.activeDragIdx = -1;
                            if (row.controlIndex !== 6) root.flushPendingBackend();
                        }
                    }
                    onCanceled: {
                        if (root.activeDragIdx === row.controlIndex) root.activeDragIdx = -1;
                    }
                    onWheel: (w) => {
                        root.selectedControl = row.controlIndex;
                        let step = w.angleDelta.y > 0 ? 0.02 : -0.02;
                        root.applyRowValue(row.controlIndex, row.valFromPos(row.norm + step));
                        if (row.controlIndex !== 6) root.flushPendingBackend();
                    }
                }
            }
        }
    }

    Item {
        anchors.fill: parent
        opacity: root.introMain
        scale: 0.96 + 0.04 * root.introMain

        Rectangle {
            id: bgCard
            anchors.fill: parent
            radius: root.s(20)
            color: Qt.rgba(Theme.base.r, Theme.base.g, Theme.base.b, Config.isSolidMode ? Config.effectivePopupOpacity : Math.max(Config.effectivePopupOpacity, 0.58))
            border.width: Config.effectiveBorderWidth
            border.color: Config.effectiveBorderColor
            clip: true

            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                z: -1
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: root.s(18)
                anchors.rightMargin: root.s(18)
                anchors.topMargin: root.s(14)
                anchors.bottomMargin: root.s(14)
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.s(22)

                    Text {
                        text: "Effects"
                        font.family: Theme.fontMono
                        font.pixelSize: root.s(Typography.title)
                        font.weight: Font.DemiBold
                        color: Theme.text
                    }

                    Item { Layout.fillWidth: true }

                    Item {
                        readonly property bool canClick: root.isActive || root.anySunsetModified
                        Layout.preferredWidth: powerRow.implicitWidth
                        Layout.preferredHeight: powerRow.implicitHeight
                        opacity: canClick ? 1.0 : 0.45
                        Behavior on opacity { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                        RowLayout {
                            id: powerRow
                            spacing: root.s(6)

                            Rectangle {
                                width: root.s(7)
                                height: root.s(7)
                                radius: width / 2
                                color: root.isActive ? Theme.primary : "transparent"
                                border.width: root.s(1.3)
                                border.color: root.isActive ? Theme.primary : Theme.overlay1
                                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                                Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            }

                            Text {
                                text: root.isActive ? "On" : "Off"
                                font.family: Theme.fontMono
                                font.pixelSize: root.s(Typography.caption)
                                font.weight: Font.Medium
                                color: (powerMa.containsMouse && parent.parent.canClick) || root.isActive
                                    ? Theme.text
                                    : Theme.subtext0
                                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            }
                        }

                        MouseArea {
                            id: powerMa
                            anchors.fill: parent
                            anchors.margins: root.s(-6)
                            hoverEnabled: parent.canClick
                            cursorShape: parent.canClick ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: if (parent.canClick) root.toggleAllEffects()
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: root.s(11)
                        Layout.leftMargin: root.s(10)
                        Layout.rightMargin: root.s(10)
                        color: Qt.alpha(Theme.surface1, 0.35)
                    }

                    Text {
                        readonly property bool canUndoReset: !root.anySunsetModified && root.savedResetState !== null
                        readonly property bool canClick: root.anySunsetModified || canUndoReset
                        text: canUndoReset ? "Restore" : "Reset"
                        font.family: Theme.fontMono
                        font.pixelSize: root.s(Typography.caption)
                        font.weight: Font.Medium
                        color: canUndoReset
                            ? (resetMa.containsMouse ? Theme.text : Qt.alpha(Theme.primary, 0.85))
                            : (root.anySunsetModified
                                ? (resetMa.containsMouse ? Theme.primary : Theme.subtext0)
                                : Qt.alpha(Theme.overlay1, 0.45))
                        Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                        MouseArea {
                            id: resetMa
                            anchors.fill: parent
                            anchors.margins: root.s(-6)
                            hoverEnabled: parent.canClick
                            cursorShape: parent.canClick ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: if (parent.canClick) root.toggleReset()
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    Layout.topMargin: root.s(8)
                    Layout.bottomMargin: root.s(8)
                    color: Qt.alpha(Theme.surface1, 0.35)
                }

                // Independent compositor toggles (never reset by Reset or bypassed by On/Off)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.s(18)
                    spacing: root.s(18)

                    ModeToggle {
                        label: "Transparency"
                        active: root.transparencyOn
                        locked: root.transparencyLocked
                        onToggled: root.toggleTransparency()
                    }
                    ModeToggle {
                        label: "Animations"
                        active: root.animationsOn
                        locked: root.animationsLocked
                        onToggled: root.toggleAnimations()
                    }
                    ModeToggle {
                        label: "Gaming"
                        active: root.gamingOn
                        locked: false
                        onToggled: root.toggleGaming()
                    }

                    Item { Layout.fillWidth: true }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    Layout.topMargin: root.s(8)
                    Layout.bottomMargin: root.s(10)
                    color: Qt.alpha(Theme.surface1, 0.35)
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: root.s(14)

                    // Left: clean tone controls (+ Blur)
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.alignment: Qt.AlignTop
                        spacing: root.s(4)

                        Text {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.s(13)
                            Layout.bottomMargin: root.s(2)
                            text: "COLOR"
                            font.family: Theme.fontMono
                            font.pixelSize: root.s(Typography.caption)
                            font.weight: Font.Medium
                            color: Theme.subtext0
                        }

                        EffectRow { controlIndex: 0; label: "Warmth";     value: root.currentTemp;       fromVal: 6500; toVal: 1000; stepSize: 50; defaultVal: 6500; unitSuffix: "K" }
                        EffectRow { controlIndex: 1; label: "Gamma";      value: root.currentGamma;      fromVal: 50;   toVal: 150;  stepSize: 1;  defaultVal: 100;  displayOffset: -100; unitSuffix: "%"; bipolar: true }
                        EffectRow { controlIndex: 2; label: "Shadows";    value: root.currentShadows;    fromVal: -100; toVal: 100;  stepSize: 1;  defaultVal: 0;    unitSuffix: "%"; bipolar: true }
                        EffectRow { controlIndex: 3; label: "Midtones";   value: root.currentMidtones;   fromVal: -100; toVal: 100;  stepSize: 1;  defaultVal: 0;    unitSuffix: "%"; bipolar: true }
                        EffectRow { controlIndex: 4; label: "Highlights"; value: root.currentHighlights; fromVal: -100; toVal: 100;  stepSize: 1;  defaultVal: 0;    unitSuffix: "%"; bipolar: true }
                        EffectRow { controlIndex: 5; label: "Saturation"; value: root.currentSat;        fromVal: 0;    toVal: 150;  stepSize: 1;  defaultVal: 100;  unitSuffix: "%" }
                        EffectRow { controlIndex: 6; label: "Blur";       value: root.currentBlur;       fromVal: 0;    toVal: 100;  stepSize: 1;  defaultVal: 33;   unitSuffix: "%" }
                    }

                    Rectangle {
                        Layout.preferredWidth: 1
                        Layout.fillHeight: true
                        color: Qt.alpha(Theme.surface1, 0.30)
                    }

                    // Right: optional stylized / degrading passes, each independent
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.alignment: Qt.AlignTop
                        spacing: root.s(4)

                        Text {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.s(13)
                            Layout.bottomMargin: root.s(2)
                            text: "EFFECTS"
                            font.family: Theme.fontMono
                            font.pixelSize: root.s(Typography.caption)
                            font.weight: Font.Medium
                            color: Theme.subtext0
                        }

                        EffectRow { controlIndex: 7;  label: "CRT Curve"; value: root.currentCrt;       fromVal: 0; toVal: 100; stepSize: 1; defaultVal: 0; unitSuffix: "%" }
                        EffectRow { controlIndex: 8;  label: "Scanlines"; value: root.currentScanlines; fromVal: 0; toVal: 100; stepSize: 1; defaultVal: 0; unitSuffix: "%" }
                        EffectRow { controlIndex: 9;  label: "Chroma";    value: root.currentChroma;    fromVal: 0; toVal: 100; stepSize: 1; defaultVal: 0; unitSuffix: "%" }
                        EffectRow { controlIndex: 10; label: "Grille";    value: root.currentGrille;    fromVal: 0; toVal: 100; stepSize: 1; defaultVal: 0; unitSuffix: "%" }
                        EffectRow { controlIndex: 11; label: "Grain";     value: root.currentGrain;     fromVal: 0; toVal: 100; stepSize: 1; defaultVal: 0; unitSuffix: "%" }
                        EffectRow { controlIndex: 12; label: "Vignette";  value: root.currentVignette;  fromVal: 0; toVal: 100; stepSize: 1; defaultVal: 0; unitSuffix: "%" }
                        EffectRow { controlIndex: 13; label: "3D";        value: root.currentStereo3d;  fromVal: 0; toVal: 100; stepSize: 1; defaultVal: 0; unitSuffix: "%" }
                    }
                }
            }
        }
    }
}
