import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../"

FocusScope {
    id: root
    focus: true

    property real layoutWidth: 320
    property real layoutHeight: 462
    width: layoutWidth
    height: layoutHeight

    Scaler {
        id: scaler
        currentWidth: Screen.width
    }
    function s(val) { return scaler.s(val); }

    readonly property color base: Theme.base
    readonly property color mantle: Theme.mantle
    readonly property color crust: Theme.crust
    readonly property color surface0: Theme.surface0
    readonly property color surface1: Theme.surface1
    readonly property color surface2: Theme.surface2
    readonly property color text: Theme.text
    readonly property color subtext0: Theme.subtext0
    readonly property color overlay0: Theme.overlay0
    readonly property color primary: Theme.primary
    readonly property color yellow: Theme.yellow

    // State properties
    property int currentTemp: 6500
    property int currentGamma: 100
    property int currentSat: 100
    property int currentGrain: 0
    property int currentCrt: 0
    property bool isActive: false
    property int currentBlur: 33
    property int selectedControl: 0 // 0 = Temp, 1 = Gamma, 2 = Saturation, 3 = Grain, 4 = CRT, 5 = Blur
    readonly property string blurCtl: Config.qsScriptsDir + "/../blur_ctl.sh"

    function setBlur(v) {
        root.currentBlur = Math.max(0, Math.min(100, v));
        blurSetter.command = ["bash", root.blurCtl, "set", String(root.currentBlur)];
        blurSetter.running = true;
    }
    Process { id: blurSetter }
    Process {
        id: blurReader
        command: ["bash", root.blurCtl, "get"]
        stdout: StdioCollector { onStreamFinished: { let v = parseInt(text); if (!isNaN(v)) root.currentBlur = v; } }
    }

    function showWidget() {
        root.forceActiveFocus();
        root.reloadState();
        blurReader.running = true;
    }

    Component.onCompleted: root.showWidget()

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
            root.selectedControl = (root.selectedControl + 1) % 6;
            event.accepted = true;
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
            root.selectedControl = (root.selectedControl + 5) % 6;
            event.accepted = true;
        } else if (event.key === Qt.Key_Left) {
            if (root.selectedControl === 0) {
                let nextTemp = Math.min(6500, root.currentTemp + 50);
                root.applyBackend(nextTemp, root.currentGamma, root.currentSat, root.currentGrain, root.currentCrt);
            } else if (root.selectedControl === 1) {
                let nextGamma = Math.max(50, root.currentGamma - 2);
                root.applyBackend(root.currentTemp, nextGamma, root.currentSat, root.currentGrain, root.currentCrt);
            } else if (root.selectedControl === 2) {
                let nextSat = Math.max(0, root.currentSat - 2);
                root.applyBackend(root.currentTemp, root.currentGamma, nextSat, root.currentGrain, root.currentCrt);
            } else if (root.selectedControl === 3) {
                let nextGrain = Math.max(0, root.currentGrain - 2);
                root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, nextGrain, root.currentCrt);
            } else if (root.selectedControl === 4) {
                let nextCrt = Math.max(0, root.currentCrt - 2);
                root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, root.currentGrain, nextCrt);
            } else if (root.selectedControl === 5) {
                root.setBlur(root.currentBlur - 2);
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Right) {
            if (root.selectedControl === 0) {
                let nextTemp = Math.max(1000, root.currentTemp - 50);
                root.applyBackend(nextTemp, root.currentGamma, root.currentSat, root.currentGrain, root.currentCrt);
            } else if (root.selectedControl === 1) {
                let nextGamma = Math.min(100, root.currentGamma + 2);
                root.applyBackend(root.currentTemp, nextGamma, root.currentSat, root.currentGrain, root.currentCrt);
            } else if (root.selectedControl === 2) {
                let nextSat = Math.min(100, root.currentSat + 2);
                root.applyBackend(root.currentTemp, root.currentGamma, nextSat, root.currentGrain, root.currentCrt);
            } else if (root.selectedControl === 3) {
                let nextGrain = Math.min(100, root.currentGrain + 2);
                root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, nextGrain, root.currentCrt);
            } else if (root.selectedControl === 4) {
                let nextCrt = Math.min(100, root.currentCrt + 2);
                root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, root.currentGrain, nextCrt);
            } else if (root.selectedControl === 5) {
                root.setBlur(root.currentBlur + 2);
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_1) {
            if (root.selectedControl === 0) root.applyBackend(6500, root.currentGamma, root.currentSat, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 1) root.applyBackend(root.currentTemp, 50, root.currentSat, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 2) root.applyBackend(root.currentTemp, root.currentGamma, 0, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 3) root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, 0, root.currentCrt);
            else if (root.selectedControl === 4) root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, root.currentGrain, 0);
            else if (root.selectedControl === 5) root.setBlur(0);
            event.accepted = true;
        } else if (event.key === Qt.Key_2) {
            if (root.selectedControl === 0) root.applyBackend(4500, root.currentGamma, root.currentSat, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 1) root.applyBackend(root.currentTemp, 70, root.currentSat, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 2) root.applyBackend(root.currentTemp, root.currentGamma, 33, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 3) root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, 25, root.currentCrt);
            else if (root.selectedControl === 4) root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, root.currentGrain, 25);
            else if (root.selectedControl === 5) root.setBlur(33);
            event.accepted = true;
        } else if (event.key === Qt.Key_3) {
            if (root.selectedControl === 0) root.applyBackend(3000, root.currentGamma, root.currentSat, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 1) root.applyBackend(root.currentTemp, 85, root.currentSat, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 2) root.applyBackend(root.currentTemp, root.currentGamma, 66, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 3) root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, 50, root.currentCrt);
            else if (root.selectedControl === 4) root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, root.currentGrain, 50);
            else if (root.selectedControl === 5) root.setBlur(66);
            event.accepted = true;
        } else if (event.key === Qt.Key_4) {
            if (root.selectedControl === 0) root.applyBackend(1500, root.currentGamma, root.currentSat, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 1) root.applyBackend(root.currentTemp, 100, root.currentSat, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 2) root.applyBackend(root.currentTemp, root.currentGamma, 100, root.currentGrain, root.currentCrt);
            else if (root.selectedControl === 3) root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, 100, root.currentCrt);
            else if (root.selectedControl === 4) root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, root.currentGrain, 100);
            else if (root.selectedControl === 5) root.setBlur(100);
            event.accepted = true;
        } else if (event.key === Qt.Key_R || event.key === Qt.Key_0) {
            root.resetAll();
            event.accepted = true;
        }
    }

    property string stateFile: Caching.stateJsonFile

    property bool applyInFlight: false
    property var pendingSunset: null
    readonly property bool isUserInteracting: (tempSlider && tempSlider.pressed) || (gammaSlider && gammaSlider.pressed) || (satSlider && satSlider.pressed) || (grainSlider && grainSlider.pressed) || (crtSlider && crtSlider.pressed)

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
            if (d.sat !== undefined) root.currentSat = d.sat;
            if (d.grain !== undefined) root.currentGrain = d.grain;
            if (d.crt !== undefined) root.currentCrt = d.crt;
            if (d.active !== undefined) root.isActive = d.active;
        } catch(e) {}
    }

    // Backend Synchronizer with single-flight pending pattern & zero-animation held updates
    function applyBackend(t, g, s, gr, crt) {
        if (t !== undefined) root.currentTemp = Math.round(t);
        if (g !== undefined) root.currentGamma = Math.round(g);
        if (s !== undefined) root.currentSat = Math.round(s);
        if (gr !== undefined) root.currentGrain = Math.round(gr);
        if (crt !== undefined) root.currentCrt = Math.round(crt);

        let isDefault = (root.currentTemp === 6500 && root.currentGamma === 100 && root.currentSat === 100 && root.currentGrain === 0 && root.currentCrt === 0);
        root.isActive = !isDefault;

        if (isDefault) {
            applyDebounceTimer.stop();
            root.resetAll();
            return;
        }

        let payload = {
            temp: root.currentTemp,
            gamma: root.currentGamma,
            sat: root.currentSat,
            grain: root.currentGrain,
            crt: root.currentCrt
        };

        root.pendingSunset = payload;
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
        let p = data || {
            temp: root.currentTemp,
            gamma: root.currentGamma,
            sat: root.currentSat,
            grain: root.currentGrain,
            crt: root.currentCrt
        };

        root.applyInFlight = true;

        let script = `
            bash "${Config.qsScriptsDir}/state_ctl.sh" sunset ${p.temp} ${p.gamma} ${p.sat} ${p.grain} ${p.crt} true
            bash "${Config.qsScriptsDir}/restore_state.sh" --sunset-only
        `;

        sunsetProcess.command = ["bash", "-c", script];
        sunsetProcess.running = true;
    }

    function resetAll() {
        applyDebounceTimer.stop();
        root.pendingSunset = null;
        root.applyInFlight = false;
        root.currentTemp = 6500;
        root.currentGamma = 100;
        root.currentSat = 100;
        root.currentGrain = 0;
        root.currentCrt = 0;
        root.isActive = false;

        let script = `
            bash "${Config.qsScriptsDir}/state_ctl.sh" sunset 6500 100 100 0 0 false
            bash "${Config.qsScriptsDir}/restore_state.sh" --sunset-only
        `;

        Quickshell.execDetached(["bash", "-c", script]);
    }

    // Outer Glass Container with Anti-Bleed Frost Layering
    Rectangle {
        id: bgCard
        anchors.fill: parent
        radius: root.s(20)
        color: Qt.rgba(root.base.r, root.base.g, root.base.b, Config.effectivePopupOpacity)
        border.width: Config.effectiveBorderWidth
        border.color: Config.effectiveBorderColor
        clip: true

        // Subtle anti-bleed base layer
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Qt.rgba(root.crust.r, root.crust.g, root.crust.b, Config.antiBleedOpacity)
            z: -1
        }


        ColumnLayout {
            anchors.fill: parent
            anchors.margins: root.s(12)
            spacing: root.s(8)

            // 1. TEMPERATURE CARD
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(64)
                radius: root.s(14)
                color: root.selectedControl === 0 ? Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.75) : Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.60)
                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                border.width: 0
                border.color: "transparent"

                MouseArea {
                    anchors.fill: parent
                    z: -1
                    onClicked: {
                        root.selectedControl = 0;
                        root.forceActiveFocus();
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: root.s(10)
                    spacing: root.s(6)

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.s(8)

                        Rectangle {
                            width: root.s(6)
                            height: root.s(6)
                            radius: root.s(4)
                            color: root.selectedControl === 0 ? root.primary : Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.4)
                            Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                            border.width: 0
                        }

                        Text {
                            text: "Color Temperature (Warmth)"
                            font.family: "JetBrains Mono"
                            font.pixelSize: root.s(Typography.small)
                            font.weight: Font.DemiBold
                            color: root.text
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            width: tempValText.implicitWidth + root.s(12)
                            height: root.s(18)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.35)
                            border.width: 0

                            Text {
                                id: tempValText
                                anchors.centerIn: parent
                                text: `${root.currentTemp}K`
                                font.family: "JetBrains Mono"
                                font.pixelSize: root.s(Typography.small)
                                font.weight: Font.Bold
                                color: root.text
                            }
                        }
                    }

                    Slider {
                        id: tempSlider
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.s(20)
                        focusPolicy: Qt.NoFocus
                        from: 6500
                        to: 1000
                        stepSize: 50
                        value: root.currentTemp

                        onPressedChanged: {
                            if (pressed) {
                                root.selectedControl = 0;
                                root.forceActiveFocus();
                            } else {
                                root.flushPendingBackend();
                            }
                        }
                        onMoved: root.applyBackend(value, root.currentGamma, root.currentSat, root.currentGrain, root.currentCrt)

                        background: Rectangle {
                            x: tempSlider.leftPadding
                            y: tempSlider.topPadding + (tempSlider.availableHeight - height) / 2
                            width: tempSlider.availableWidth
                            height: root.s(6)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.6)
                            border.width: 0

                            Rectangle {
                                width: tempSlider.visualPosition * parent.width
                                height: parent.height
                                radius: root.s(4)
                                color: root.primary
                                border.width: 0
                            }
                        }

                        handle: Rectangle {
                            x: tempSlider.leftPadding + tempSlider.visualPosition * (tempSlider.availableWidth - width)
                            y: tempSlider.topPadding + (tempSlider.availableHeight - height) / 2
                            width: root.s(16)
                            height: root.s(16)
                            radius: root.s(8)
                            color: tempSlider.pressed ? root.primary : root.text
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            border.width: 0
                        }
                    }
                }
            }

            // 2. GAMMA CARD
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(64)
                radius: root.s(14)
                color: root.selectedControl === 1 ? Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.75) : Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.60)
                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                border.width: 0
                border.color: "transparent"

                MouseArea {
                    anchors.fill: parent
                    z: -1
                    onClicked: {
                        root.selectedControl = 1;
                        root.forceActiveFocus();
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: root.s(10)
                    spacing: root.s(6)

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.s(8)

                        Rectangle {
                            width: root.s(6)
                            height: root.s(6)
                            radius: root.s(4)
                            color: root.selectedControl === 1 ? root.primary : Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.4)
                            Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                            border.width: 0
                        }

                        Text {
                            text: "Display Gamma (Brightness)"
                            font.family: "JetBrains Mono"
                            font.pixelSize: root.s(Typography.small)
                            font.weight: Font.DemiBold
                            color: root.text
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            width: gammaValText.implicitWidth + root.s(12)
                            height: root.s(18)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.35)
                            border.width: 0

                            Text {
                                id: gammaValText
                                anchors.centerIn: parent
                                text: `${root.currentGamma}%`
                                font.family: "JetBrains Mono"
                                font.pixelSize: root.s(Typography.small)
                                font.weight: Font.Bold
                                color: root.text
                            }
                        }
                    }

                    Slider {
                        id: gammaSlider
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.s(20)
                        focusPolicy: Qt.NoFocus
                        from: 50
                        to: 100
                        stepSize: 1
                        value: root.currentGamma

                        onPressedChanged: {
                            if (pressed) {
                                root.selectedControl = 1;
                                root.forceActiveFocus();
                            } else {
                                root.flushPendingBackend();
                            }
                        }
                        onMoved: root.applyBackend(root.currentTemp, value, root.currentSat, root.currentGrain, root.currentCrt)

                        background: Rectangle {
                            x: gammaSlider.leftPadding
                            y: gammaSlider.topPadding + (gammaSlider.availableHeight - height) / 2
                            width: gammaSlider.availableWidth
                            height: root.s(6)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.6)
                            border.width: 0

                            Rectangle {
                                width: gammaSlider.visualPosition * parent.width
                                height: parent.height
                                radius: root.s(4)
                                color: root.primary
                                border.width: 0
                            }
                        }

                        handle: Rectangle {
                            x: gammaSlider.leftPadding + gammaSlider.visualPosition * (gammaSlider.availableWidth - width)
                            y: gammaSlider.topPadding + (gammaSlider.availableHeight - height) / 2
                            width: root.s(16)
                            height: root.s(16)
                            radius: root.s(8)
                            color: gammaSlider.pressed ? root.primary : root.text
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            border.width: 0
                        }
                    }
                }
            }

            // 3. SATURATION / GRAYSCALE CARD
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(64)
                radius: root.s(14)
                color: root.selectedControl === 2 ? Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.75) : Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.60)
                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                border.width: 0
                border.color: "transparent"

                MouseArea {
                    anchors.fill: parent
                    z: -1
                    onClicked: {
                        root.selectedControl = 2;
                        root.forceActiveFocus();
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: root.s(10)
                    spacing: root.s(6)

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.s(8)

                        Rectangle {
                            width: root.s(6)
                            height: root.s(6)
                            radius: root.s(4)
                            color: root.selectedControl === 2 ? root.primary : Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.4)
                            Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                            border.width: 0
                        }

                        Text {
                            text: "Saturation & Grayscale"
                            font.family: "JetBrains Mono"
                            font.pixelSize: root.s(Typography.small)
                            font.weight: Font.DemiBold
                            color: root.text
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            width: satValText.implicitWidth + root.s(12)
                            height: root.s(18)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.35)
                            border.width: 0

                            Text {
                                id: satValText
                                anchors.centerIn: parent
                                text: `${root.currentSat}%`
                                font.family: "JetBrains Mono"
                                font.pixelSize: root.s(Typography.small)
                                font.weight: Font.Bold
                                color: root.text
                            }
                        }
                    }

                    Slider {
                        id: satSlider
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.s(20)
                        focusPolicy: Qt.NoFocus
                        from: 0
                        to: 100
                        stepSize: 1
                        value: root.currentSat

                        onPressedChanged: {
                            if (pressed) {
                                root.selectedControl = 2;
                                root.forceActiveFocus();
                            } else {
                                root.flushPendingBackend();
                            }
                        }
                        onMoved: root.applyBackend(root.currentTemp, root.currentGamma, value, root.currentGrain, root.currentCrt)

                        background: Rectangle {
                            x: satSlider.leftPadding
                            y: satSlider.topPadding + (satSlider.availableHeight - height) / 2
                            width: satSlider.availableWidth
                            height: root.s(6)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.6)
                            border.width: 0

                            Rectangle {
                                width: satSlider.visualPosition * parent.width
                                height: parent.height
                                radius: root.s(4)
                                color: root.primary
                                border.width: 0
                            }
                        }

                        handle: Rectangle {
                            x: satSlider.leftPadding + satSlider.visualPosition * (satSlider.availableWidth - width)
                            y: satSlider.topPadding + (satSlider.availableHeight - height) / 2
                            width: root.s(16)
                            height: root.s(16)
                            radius: root.s(8)
                            color: satSlider.pressed ? root.primary : root.text
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            border.width: 0
                        }
                    }
                }
            }

            // 4. PAPER GRAIN CARD
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(64)
                radius: root.s(14)
                color: root.selectedControl === 3 ? Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.55) : Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.38)
                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                border.width: 0
                border.color: "transparent"

                MouseArea {
                    anchors.fill: parent
                    z: -1
                    onClicked: {
                        root.selectedControl = 3;
                        root.forceActiveFocus();
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: root.s(10)
                    spacing: root.s(6)

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.s(8)

                        Rectangle {
                            width: root.s(6)
                            height: root.s(6)
                            radius: root.s(4)
                            color: root.selectedControl === 3 ? root.primary : Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.4)
                            Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                            border.width: 0
                        }

                        Text {
                            text: "Paper Film Grain"
                            font.family: "JetBrains Mono"
                            font.pixelSize: root.s(Typography.small)
                            font.weight: Font.DemiBold
                            color: root.text
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            width: grainValText.implicitWidth + root.s(12)
                            height: root.s(18)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.35)
                            border.width: 0

                            Text {
                                id: grainValText
                                anchors.centerIn: parent
                                text: `${root.currentGrain}%`
                                font.family: "JetBrains Mono"
                                font.pixelSize: root.s(Typography.small)
                                font.weight: Font.Bold
                                color: root.text
                            }
                        }
                    }

                    Slider {
                        id: grainSlider
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.s(20)
                        focusPolicy: Qt.NoFocus
                        from: 0
                        to: 100
                        stepSize: 1
                        value: root.currentGrain

                        onPressedChanged: {
                            if (pressed) {
                                root.selectedControl = 3;
                                root.forceActiveFocus();
                            } else {
                                root.flushPendingBackend();
                            }
                        }
                        onMoved: root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, value, root.currentCrt)

                        background: Rectangle {
                            x: grainSlider.leftPadding
                            y: grainSlider.topPadding + (grainSlider.availableHeight - height) / 2
                            width: grainSlider.availableWidth
                            height: root.s(6)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.6)
                            border.width: 0

                            Rectangle {
                                width: grainSlider.visualPosition * parent.width
                                height: parent.height
                                radius: root.s(4)
                                color: root.primary
                                border.width: 0
                            }
                        }

                        handle: Rectangle {
                            x: grainSlider.leftPadding + grainSlider.visualPosition * (grainSlider.availableWidth - width)
                            y: grainSlider.topPadding + (grainSlider.availableHeight - height) / 2
                            width: root.s(16)
                            height: root.s(16)
                            radius: root.s(8)
                            color: grainSlider.pressed ? root.primary : root.text
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            border.width: 0
                        }
                    }
                }
            }

            // 5. CRT CURVATURE CARD
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(64)
                radius: root.s(14)
                color: root.selectedControl === 4 ? Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.55) : Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.38)
                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                border.width: 0
                border.color: "transparent"

                MouseArea {
                    anchors.fill: parent
                    z: -1
                    onClicked: {
                        root.selectedControl = 4;
                        root.forceActiveFocus();
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: root.s(10)
                    spacing: root.s(6)

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.s(8)

                        Rectangle {
                            width: root.s(6)
                            height: root.s(6)
                            radius: root.s(4)
                            color: root.selectedControl === 4 ? root.primary : Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.4)
                            Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                            border.width: 0
                        }

                        Text {
                            text: "CRT Window Curvature"
                            font.family: "JetBrains Mono"
                            font.pixelSize: root.s(Typography.small)
                            font.weight: Font.DemiBold
                            color: root.text
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            width: crtValText.implicitWidth + root.s(12)
                            height: root.s(18)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.35)
                            border.width: 0

                            Text {
                                id: crtValText
                                anchors.centerIn: parent
                                text: `${root.currentCrt}%`
                                font.family: "JetBrains Mono"
                                font.pixelSize: root.s(Typography.small)
                                font.weight: Font.Bold
                                color: root.text
                            }
                        }
                    }

                    Slider {
                        id: crtSlider
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.s(20)
                        focusPolicy: Qt.NoFocus
                        from: 0
                        to: 100
                        stepSize: 1
                        value: root.currentCrt

                        onPressedChanged: {
                            if (pressed) {
                                root.selectedControl = 4;
                                root.forceActiveFocus();
                            } else {
                                root.flushPendingBackend();
                            }
                        }
                        onMoved: root.applyBackend(root.currentTemp, root.currentGamma, root.currentSat, root.currentGrain, value)

                        background: Rectangle {
                            x: crtSlider.leftPadding
                            y: crtSlider.topPadding + (crtSlider.availableHeight - height) / 2
                            width: crtSlider.availableWidth
                            height: root.s(6)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.6)
                            border.width: 0

                            Rectangle {
                                width: crtSlider.visualPosition * parent.width
                                height: parent.height
                                radius: root.s(4)
                                color: root.primary
                                border.width: 0
                            }
                        }

                        handle: Rectangle {
                            x: crtSlider.leftPadding + crtSlider.visualPosition * (crtSlider.availableWidth - width)
                            y: crtSlider.topPadding + (crtSlider.availableHeight - height) / 2
                            width: root.s(16)
                            height: root.s(16)
                            radius: root.s(8)
                            color: crtSlider.pressed ? root.primary : root.text
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            border.width: 0
                        }
                    }
                }
            }

            // 6. BLUR CARD (all windows, widgets, terminal, lockscreen)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(64)
                radius: root.s(14)
                color: root.selectedControl === 5 ? Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.55) : Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.38)
                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                border.width: 0
                border.color: "transparent"

                MouseArea {
                    anchors.fill: parent
                    z: -1
                    onClicked: {
                        root.selectedControl = 5;
                        root.forceActiveFocus();
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: root.s(10)
                    spacing: root.s(6)

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: root.s(8)

                        Rectangle {
                            width: root.s(6)
                            height: root.s(6)
                            radius: root.s(4)
                            color: root.selectedControl === 5 ? root.primary : Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.4)
                            Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                            border.width: 0
                        }

                        Text {
                            text: "Blur"
                            font.family: "JetBrains Mono"
                            font.pixelSize: root.s(Typography.small)
                            font.weight: Font.DemiBold
                            color: root.text
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            width: blurValText.implicitWidth + root.s(12)
                            height: root.s(18)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.35)
                            border.width: 0

                            Text {
                                id: blurValText
                                anchors.centerIn: parent
                                text: `${root.currentBlur}%`
                                font.family: "JetBrains Mono"
                                font.pixelSize: root.s(Typography.small)
                                font.weight: Font.Bold
                                color: root.text
                            }
                        }
                    }

                    Slider {
                        id: blurSlider
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.s(20)
                        focusPolicy: Qt.NoFocus
                        from: 0
                        to: 100
                        stepSize: 1
                        value: root.currentBlur

                        onPressedChanged: {
                            if (pressed) {
                                root.selectedControl = 5;
                                root.forceActiveFocus();
                            } else {
                                root.forceActiveFocus();
                            }
                        }
                        onMoved: root.setBlur(Math.round(value))

                        background: Rectangle {
                            x: blurSlider.leftPadding
                            y: blurSlider.topPadding + (blurSlider.availableHeight - height) / 2
                            width: blurSlider.availableWidth
                            height: root.s(6)
                            radius: root.s(4)
                            color: Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.6)
                            border.width: 0

                            Rectangle {
                                width: blurSlider.visualPosition * parent.width
                                height: parent.height
                                radius: root.s(4)
                                color: root.primary
                                border.width: 0
                            }
                        }

                        handle: Rectangle {
                            x: blurSlider.leftPadding + blurSlider.visualPosition * (blurSlider.availableWidth - width)
                            y: blurSlider.topPadding + (blurSlider.availableHeight - height) / 2
                            width: root.s(16)
                            height: root.s(16)
                            radius: root.s(8)
                            color: blurSlider.pressed ? root.primary : root.text
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            border.width: 0
                        }
                    }
                }
            }
        }
    }
}
