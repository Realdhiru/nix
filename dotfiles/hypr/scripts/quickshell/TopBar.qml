import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Variants {
    model: Quickshell.screens

    delegate: Component {
        PanelWindow {
            id: barWindow
            // Staggered position-switch handoff: when this bar loses its
            // edge, stay mapped briefly so the incoming bar's space
            // reservation lands first (correct-edge motion), then release.
            // Without this, the outgoing top strip and incoming left strip
            // animate as one top-originated move.
            property bool isUnmappingForReload: false
            property bool holdingForHandoff: false
            readonly property bool wantsVisible: Config.topBarVisible && Config.topBarPosition !== "left" && !barWindow.isUnmappingForReload
            visible: wantsVisible || holdingForHandoff

            Timer {
                id: handoffTimer
                interval: 80
                repeat: false
                onTriggered: barWindow.holdingForHandoff = false
            }

            Connections {
                target: Config
                function onTopBarPositionChanged() {
                    if (Config.topBarVisible && Config.topBarPosition === "left" && barWindow.visible) {
                        barWindow.holdingForHandoff = true;
                        handoffTimer.restart();
                    } else {
                        barWindow.holdingForHandoff = false;
                        handoffTimer.stop();
                    }
                }
                function onPrepareForReload() {
                    barWindow.holdingForHandoff = false;
                    handoffTimer.stop();
                    barWindow.isUnmappingForReload = true;
                }
            }

            Timer {
                id: topbarReloadTimer
                interval: 100
                repeat: false
                onTriggered: Quickshell.reload(true)
            }

            IpcHandler {
                target: "topbar"
                function forceReload() {
                    Config.prepareForReload();
                    topbarReloadTimer.restart();
                }
                function queueReload() {
                    Config.prepareForReload();
                    topbarReloadTimer.restart();
                }
                function toggleUpdate() {
                    barWindow.forceUpdateShow = !barWindow.forceUpdateShow
                }
                function toggle() {
                    Config.topBarVisible = !Config.topBarVisible;
                }
                function hide() {
                    Config.topBarVisible = false;
                }
                function show() {
                    Config.topBarVisible = true;
                }
                function setPosition(pos: string): void {
                    Config.setTopBarPosition(pos);
                }
            }


            required property var modelData
            screen: modelData

            anchors {
                top: true
                left: true
                right: true
            }

            Scaler {
                id: scaler
                currentWidth: Screen.width
            }

            property real baseScale: scaler.baseScale

            function s(val) {
                return scaler.s(val);
            }

            property int barHeight: s(46)
            readonly property int barMargin: s(Config.barEdgeMargin)

            implicitHeight: barHeight
            implicitWidth: Screen.width
            margins { top: barWindow.barMargin; bottom: 0; left: barWindow.barMargin; right: barWindow.barMargin }
            // Reserve the bar itself while leaving its visual edge margin
            // available to the normal Hyprland outer gap.
            exclusiveZone: barWindow.isUnmappingForReload ? 0 : barHeight
            color: "transparent"

            // Palette roles are contrast-safe (wallust/roles.awk), so the bar uses them as-is like the popups.
            function ensureBright(col) {
                if (!col) return Theme.subtext0;
                return col;
            }

            readonly property color accentColor: ensureBright((Config.barAccentColorSource && Theme[Config.barAccentColorSource]) ? Theme[Config.barAccentColorSource] : Theme.text)
            readonly property color wsActiveColor: ensureBright((Config.accentColorSource && Theme[Config.accentColorSource]) ? Theme[Config.accentColorSource] : Theme.primary)

            readonly property color pillBg: {
                let baseCol = Config.topbarColorSource === "glass" ? Theme.base : (Theme[Config.topbarColorSource] || Theme.surface1);
                return Qt.rgba(baseCol.r, baseCol.g, baseCol.b, Config.topbarPillOpacity);
            }

            readonly property color pillBgHover: {
                let baseCol = Config.topbarColorSource === "glass" ? Theme.base : (Theme[Config.topbarColorSource] || Theme.surface0);
                return Qt.rgba(baseCol.r, baseCol.g, baseCol.b, Config.topbarPillHoverOpacity);
            }

            readonly property color pillBorder: Config.isSolidMode ? Config.effectiveBorderColor : ((Config.borderWidth > 0 && Config.borderOpacity > 0) ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, Config.borderOpacity) : "transparent")

            readonly property color pillBorderHover: Config.isSolidMode ? Qt.rgba(Theme.surface2.r, Theme.surface2.g, Theme.surface2.b, 0.60) : ((Config.borderWidth > 0 && Config.borderOpacity > 0) ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, Config.borderOpacity * 2) : "transparent")

            property bool isRecording: false

            property bool updateAvailable: false
            property bool forceUpdateShow: false

            FileView {
                id: recFileView
                path: Caching.recPidFile
                watchChanges: true
                onLoadedChanged: barWindow.checkRecording()
                onTextChanged: barWindow.checkRecording()
                onFileChanged: {
                    recFileView.reload();
                    barWindow.checkRecording();
                }
            }

            function checkRecording() {
                let txt = (recFileView.text() || "").trim();
                barWindow.isRecording = (txt.length > 0);
            }

            FileView {
                id: updateFileView
                path: Caching.getCacheDir('updater') + "/update_pending"
                watchChanges: true
                onLoadedChanged: barWindow.updateAvailable = updateFileView.loaded
                onTextChanged: barWindow.updateAvailable = updateFileView.loaded
                onFileChanged: {
                    updateFileView.reload();
                    barWindow.updateAvailable = updateFileView.loaded;
                }
            }

            readonly property bool isDesktop: !SysData.hasBattery

            property bool isStartupReady: false
            Timer { interval: 10; running: true; onTriggered: barWindow.isStartupReady = true }

            property bool startupCascadeFinished: false
            Timer { interval: 300; running: true; onTriggered: barWindow.startupCascadeFinished = true }

            // Render rightContent immediately; live telemetry is bound reactively to SysData

            property string timeStr: ""
            property string fullDateStr: ""
            property int typeInIndex: 0
            property string dateStr: fullDateStr.substring(0, typeInIndex)

            readonly property string batPercent: SysData.batCapacity + "%"
            // Battery/AC: single authoritative source = SysData singleton's
            // always-on udevadm event watcher. TopBar no longer runs its own
            // duplicate batteryPoller/batteryWaiter pair.
            property bool acOnline: SysData.acOnline
            property string batIcon: SysData.batIcon(SysData.batCapacity, SysData.acOnline)

            ListModel {
                id: workspacesModel
                property int activeIndex: 0
                ListElement { wsId: "1"; wsState: "active" }
                ListElement { wsId: "2"; wsState: "empty" }
                ListElement { wsId: "3"; wsState: "empty" }
                ListElement { wsId: "4"; wsState: "empty" }
                ListElement { wsId: "5"; wsState: "empty" }
                ListElement { wsId: "6"; wsState: "empty" }
                ListElement { wsId: "7"; wsState: "empty" }
                ListElement { wsId: "8"; wsState: "empty" }
                ListElement { wsId: "9"; wsState: "empty" }
                ListElement { wsId: "10"; wsState: "empty" }
            }

            // ── Shared music/cava telemetry (MusicState singleton, sole owner) ──
            // Live aliases — not copies. MusicState owns the MPRIS followers,
            // music_info.sh, json watcher, cava, and timers; this bar only reads.
            property var musicData: MusicState.musicData
            property var cavaBars: MusicState.cavaBars
            readonly property bool isMediaActive: MusicState.isMediaActive
            readonly property bool isSpotify: MusicState.isSpotify
            readonly property string displayTitle: MusicState.displayTitle
            readonly property string displayTime: MusicState.displayTime
            readonly property bool hasVisibleMedia: MusicState.hasVisibleMedia

            function cavaBarColor(barIndex, barCount, segIndex, segCount) {
                let mode = Config.cavaGradient || "soft";
                let topColor = barWindow.wsActiveColor;
                let t = (segCount <= 1) ? 1.0 : (segIndex / (segCount - 1));

                if (mode === "soft") {
                    // Soft monochromatic luminescence: gentle 0.35 tint at base rising to full 1.0 radiance at peaks
                    let alpha = 0.35 + (0.65 * t);
                    return Qt.rgba(topColor.r, topColor.g, topColor.b, alpha);
                }

                let bottomColor = topColor;
                if (mode === "warm") {
                    bottomColor = (Theme.peach && Theme.peach !== Theme.surface0) ? Theme.peach : (Theme.mauve || topColor);
                } else if (mode === "ivory") {
                    bottomColor = Theme.subtext0 || Theme.text;
                } else if (mode === "sapphire") {
                    bottomColor = (Theme.sapphire && Theme.sapphire !== Theme.surface0) ? Theme.sapphire : (Theme.blue || Theme.subtext0);
                } else if (Theme[mode]) {
                    bottomColor = Theme[mode];
                }

                return Qt.rgba(
                    Math.max(0.0, Math.min(1.0, bottomColor.r + (topColor.r - bottomColor.r) * t)),
                    Math.max(0.0, Math.min(1.0, bottomColor.g + (topColor.g - bottomColor.g) * t)),
                    Math.max(0.0, Math.min(1.0, bottomColor.b + (topColor.b - bottomColor.b) * t)),
                    1.0
                );
            }

            property int batCap: parseInt(barWindow.batPercent) || 0
            property bool isCharging: barWindow.acOnline

            function updateNativeWorkspaces() {
                let focusedId = (Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id) ? Hyprland.focusedWorkspace.id : 1;
                let occupiedMap = {};
                let maxWs = 6;
                if (focusedId > maxWs) maxWs = focusedId;

                // 1. Authoritative scan of live toplevel windows
                if (Hyprland.toplevels && Hyprland.toplevels.values) {
                    let tls = Hyprland.toplevels.values;
                    for (let i = 0; i < tls.length; i++) {
                        let tl = tls[i];
                        let w = (tl && tl.workspace) ? tl.workspace.id : 0;
                        if (w > 0) {
                            occupiedMap[w] = true;
                            if (w > maxWs) maxWs = w;
                        }
                    }
                }

                // 2. Discover occupied workspaces from workspace models
                if (Hyprland.workspaces && Hyprland.workspaces.values) {
                    let values = Hyprland.workspaces.values;
                    for (let i = 0; i < values.length; i++) {
                        let ws = values[i];
                        if (ws && ws.id > 0) {
                            let winCount = 0;
                            if (ws.lastIpcObject && ws.lastIpcObject.windows !== undefined) {
                                winCount = ws.lastIpcObject.windows;
                            } else if (ws.toplevels && ws.toplevels.values) {
                                winCount = ws.toplevels.values.length;
                            } else if (ws.windows !== undefined) {
                                winCount = ws.windows;
                            }
                            if (winCount > 0) {
                                occupiedMap[ws.id] = true;
                                if (ws.id > maxWs) maxWs = ws.id;
                            }
                        }
                    }
                }

                let newActive = -1;
                let totalWs = Math.max(10, maxWs);

                while (workspacesModel.count < totalWs) {
                    let nextId = (workspacesModel.count + 1).toString();
                    workspacesModel.append({ "wsId": nextId, "wsState": "empty" });
                }
                while (workspacesModel.count > totalWs) {
                    workspacesModel.remove(workspacesModel.count - 1);
                }

                for (let i = 1; i <= totalWs; i++) {
                    let st = (i === focusedId) ? "active" : (occupiedMap[i] ? "occupied" : "empty");
                    let idx = i - 1;
                    if (workspacesModel.get(idx).wsState !== st) {
                        workspacesModel.setProperty(idx, "wsState", st);
                    }
                    if (i === focusedId) newActive = idx;
                }

                if (newActive !== -1 && workspacesModel.activeIndex !== newActive) {
                    workspacesModel.activeIndex = newActive;
                }
            }

            Timer {
                id: wsDebounceTimer
                interval: 16
                repeat: false
                onTriggered: barWindow.updateNativeWorkspaces()
            }

            function requestWsUpdate() {
                if (!wsDebounceTimer.running) {
                    wsDebounceTimer.start();
                }
            }

            Connections {
                target: Hyprland
                function onFocusedWorkspaceChanged() { barWindow.updateNativeWorkspaces(); }
                function onActiveToplevelChanged() { barWindow.requestWsUpdate(); }
                function onRawEvent(name, data) {
                    if (name === "workspace" || name === "createworkspace" || name === "destroyworkspace"
                        || name === "focusedmon" || name === "moveworkspace" || name === "moveworkspacev2"
                        || name === "openwindow" || name === "closewindow" || name === "movewindow" || name === "movewindowv2"
                        || name === "renameworkspace") {
                        barWindow.requestWsUpdate();
                    }
                }
            }

            Connections {
                target: Hyprland.workspaces
                function onValuesChanged() { barWindow.requestWsUpdate(); }
            }

            Connections {
                target: Hyprland.toplevels
                function onValuesChanged() { barWindow.requestWsUpdate(); }
            }

            Timer {
                id: wsStartupSyncTimer
                interval: 100
                running: false
                repeat: false
                onTriggered: barWindow.updateNativeWorkspaces()
            }

            Component.onCompleted: {
                barWindow.updateClock(new Date());
                barWindow.updateNativeWorkspaces();
                barWindow.requestWsUpdate();
                wsStartupSyncTimer.start();
                barWindow.checkRecording();
            }

            // (Music pipeline lives in MusicState singleton — sole owner.)

            // (1s interpolation lives in MusicState singleton.)

            // (Drift timer + MPRIS followers live in MusicState singleton.)

            // (Cava process lives in MusicState singleton.)

            // NOTE: the old audioPoller/networkPoller/btPoller fetch-wait
            // chains (pw-mon / nmcli monitor / dbus-monitor) were removed:
            // their state properties had no UI consumers. Live volume and
            // brightness feedback is the osd.sh → notification → NotifTicker
            // OSD path; network/bluetooth popups own their own fetchers.

            function updateClock(d) {
                let dt = d || new Date();
                barWindow.timeStr = Qt.formatDateTime(dt, "HH:mm");
                barWindow.fullDateStr = Qt.formatDateTime(dt, "dddd, MMMM dd");
                if (barWindow.typeInIndex >= barWindow.fullDateStr.length) {
                    barWindow.typeInIndex = barWindow.fullDateStr.length;
                }
            }

            onVisibleChanged: {
                if (visible) updateClock(new Date());
            }

            // Wall-clock precision handles suspend/resume; Config.wakeUp() forces an immediate sync on wake.
            SystemClock {
                id: sysClock
                precision: SystemClock.Minutes
                enabled: barWindow.visible
                onDateChanged: barWindow.updateClock(sysClock.date)
            }

            Connections {
                target: Config
                function onWakeUp() { barWindow.updateClock(new Date()); }
            }

            // Typewriter: one character every 40 ms, driven by an animation (no timer).
            NumberAnimation {
                id: typewriterAnim
                target: barWindow
                property: "typeInIndex"
                to: barWindow.fullDateStr.length
                duration: Config.animationsEnabled ? Math.max(1, barWindow.fullDateStr.length - barWindow.typeInIndex) * 40 : 1
                easing.type: Motion.flowEasing
                running: barWindow.isStartupReady && barWindow.typeInIndex < barWindow.fullDateStr.length
            }

            Item {
                anchors.fill: parent

                Row {
                    id: globalCenterContainer
                    anchors.centerIn: parent
                    spacing: barWindow.s(6)
                    height: barWindow.barHeight

                    Rectangle {
                        id: workspacesBox
                        color: Qt.rgba(Theme.base.r, Theme.base.g, Theme.base.b, Config.effectivePopupOpacity)
                        radius: barWindow.s(14)
                        border.width: Config.effectiveBorderWidth
                        border.color: Config.isSolidMode ? barWindow.pillBorder : (Config.borderWidth > 0 ? barWindow.pillBorder : Qt.rgba(1, 1, 1, Config.glassSpecular))
                        Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                        Behavior on border.color { ColorAnimation { duration: Motion.moveMs } }
                        height: barWindow.barHeight
                        clip: true

                        // Anti-bleed base layer
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                            z: -1
                        }


                        width: workspacesModel.count > 0 ? wsLayout.implicitWidth + barWindow.s(20) : 0

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.NoButton
                        }

                        function toKanji(num) {
                            let n = parseInt(num);
                            if (isNaN(n) || n <= 0) return num;

                            let kanjiNums = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"];
                            let ten = "十";

                            if (n < 10) return kanjiNums[n];

                            let tensDigit = Math.floor(n / 10);
                            let onesDigit = n % 10;

                            let tensPrefix = (tensDigit > 1) ? kanjiNums[tensDigit] : "";
                            let onesSuffix = kanjiNums[onesDigit];

                            return tensPrefix + ten + onesSuffix;
                        }

                        property bool limitActive: false

                        visible: width > 0 || opacity > 0
                        opacity: workspacesModel.count > 0 ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Motion.settleMs } }

                        Rectangle {
                            id: activeHighlight
                            y: (workspacesBox.height - barWindow.s(32)) / 2
                            height: barWindow.s(32)
                            radius: barWindow.s(10)
                            color: Qt.rgba(barWindow.wsActiveColor.r, barWindow.wsActiveColor.g, barWindow.wsActiveColor.b, 0.85)
                            z: 0

                            property var activePill: (workspacesModel.activeIndex >= 0 && workspacesModel.activeIndex < wsRepeater.count)
                                                     ? wsRepeater.itemAt(workspacesModel.activeIndex)
                                                     : null

                            property real targetLeft: (activePill && activePill.width > 0) ? (wsLayout.x + activePill.x) : actualLeft
                            property real targetWidth: (activePill && activePill.width > 0) ? activePill.width : actualWidth

                            property real actualLeft: targetLeft
                            property real actualWidth: targetWidth

                            Behavior on actualLeft { NumberAnimation { id: leftAnim; duration: barWindow.isStartupReady ? Motion.moveMs : 0; easing.type: Motion.moveEasing } }
                            Behavior on actualWidth { NumberAnimation { id: widthAnim; duration: barWindow.isStartupReady ? Motion.moveMs : 0; easing.type: Motion.moveEasing } }

                            x: actualLeft
                            width: actualWidth
                            opacity: (workspacesModel.count > 0 && activePill && activePill.visible) ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                        }

                        Row {
                            id: wsLayout
                            anchors.centerIn: parent
                            spacing: barWindow.s(6)

                            Repeater {
                                id: wsRepeater
                                model: workspacesModel
                                delegate: Rectangle {
                                    id: wsPill

                                    property string stateLabel: model.wsState
                                    property string wsName: model.wsId
                                    property bool isItemVisible: !isLimited && (stateLabel === "active" || stateLabel === "occupied")

                                    property bool isLimited: workspacesBox.limitActive && index >= 6
                                    visible: isItemVisible

                                    property bool isHovered: wsPillMouse.containsMouse

                                    property real targetWidth: isItemVisible ? barWindow.s(32) : 0
                                    width: targetWidth
                                    Behavior on targetWidth { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                                    height: isItemVisible ? barWindow.s(32) : 0
                                    radius: barWindow.s(10)

                                    color: isHovered ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.1) : (stateLabel === "occupied" ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.15) : "transparent")

                                    scale: isHovered && stateLabel !== "active" ? 1.08 : 1.0
                                    Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                                    opacity: isItemVisible ? 1 : 0

                                    Behavior on opacity { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: wsPill.isItemVisible ? workspacesBox.toKanji(wsName) : ""
                                        font.family: "Noto Sans CJK JP, JetBrains Mono"
                                        font.pixelSize: barWindow.s(Typography.body)
                                        font.weight: stateLabel === "active" ? Font.Black : (stateLabel === "occupied" ? Font.Bold : Font.Medium)
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter

                                        color: index === workspacesModel.activeIndex ? Theme.crust : (isHovered ? Theme.text : (stateLabel === "occupied" ? Theme.text : Theme.subtext1))

                                        Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                                    }

                                    MouseArea {
                                        id: wsPillMouse
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        anchors.fill: parent
                                        enabled: wsPill.isItemVisible
                                        onClicked: (event) => {
                                            Hyprland.dispatch("workspace", wsName);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        id: mediaBox
                        color: Qt.rgba(Theme.base.r, Theme.base.g, Theme.base.b, Config.effectivePopupOpacity)
                        radius: barWindow.s(14)
                        border.width: Config.effectiveBorderWidth
                        border.color: Config.isSolidMode ? barWindow.pillBorder : (Config.borderWidth > 0 ? barWindow.pillBorder : Qt.rgba(1, 1, 1, Config.glassSpecular))
                        Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                        Behavior on border.color { ColorAnimation { duration: Motion.moveMs } }
                        height: barWindow.barHeight
                        clip: true

                        // Anti-bleed base layer
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                            z: -1
                        }


                        readonly property bool activeNow: barWindow.musicData.status === "Playing" && barWindow.hasVisibleMedia
                        width: activeNow ? infoLayout.implicitWidth + barWindow.s(24) : 0
                        Behavior on width { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                        visible: width > 0
                        opacity: activeNow ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                        MouseArea {
                            id: mediaInfoMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: (event) => {
                                if (event.button === Qt.RightButton) {
                                    Config.requestWidgetCommand("toggle", "audio", "")
                                } else {
                                    Config.requestWidgetCommand("toggle", "music", "")
                                }
                            }


                            property real lastWheelTime: 0
                            onWheel: (wheel) => {
                                let now = Date.now();
                                if (now - lastWheelTime < 50) return;
                                lastWheelTime = now;
                                if (wheel.angleDelta.y > 0) {
                                    Quickshell.execDetached(["bash", "-c", Config.scriptsDir + "/osd.sh vol-up"]);
                                } else if (wheel.angleDelta.y < 0) {
                                    Quickshell.execDetached(["bash", "-c", Config.scriptsDir + "/osd.sh vol-down"]);
                                }
                            }
                        }

                        Item {
                            id: mediaLayoutContainer
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: barWindow.s(12)
                            height: parent.height
                            width: infoLayout.implicitWidth
                            opacity: parent.activeNow ? 1.0 : 0.0
                            Behavior on opacity { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                                Row {
                                    id: infoLayout
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: barWindow.s(10)

                                    scale: mediaInfoMouse.containsMouse ? 1.02 : 1.0
                                    Behavior on scale { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                                    Item {
                                         id: cavaVisualizer
                                         anchors.verticalCenter: parent.verticalCenter
                                         readonly property int barCount: 8
                                         readonly property int segCount: 8
                                         readonly property real barW: barWindow.s(8)
                                         readonly property real barGap: barWindow.s(2)
                                         readonly property real segH: barWindow.s(2)
                                         readonly property real segGap: barWindow.s(1)
                                         readonly property real maxBarH: segCount * (segH + segGap) - segGap
                                         readonly property real fullWidth: barCount * barW + (barCount - 1) * barGap

                                         readonly property bool activeNow: barWindow.musicData.status === "Playing"
                                         width: activeNow ? fullWidth : 0
                                         height: maxBarH
                                         visible: width > 0
                                         opacity: activeNow ? 1.0 : 0.0
                                         Behavior on width { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                         Behavior on opacity { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                                         Repeater {
                                             model: cavaVisualizer.barCount
                                             delegate: Item {
                                                 id: barCol
                                                 required property int index
                                                 width: cavaVisualizer.barW
                                                 height: cavaVisualizer.maxBarH
                                                 x: index * (cavaVisualizer.barW + cavaVisualizer.barGap)
                                                 anchors.bottom: parent.bottom

                                                 property int rawVal: barWindow.cavaBars[index] || 0
                                                 property int activeSegs: Math.round((rawVal / 100) * cavaVisualizer.segCount)

                                                 Repeater {
                                                     model: cavaVisualizer.segCount
                                                     delegate: Rectangle {
                                                         id: segRect
                                                         required property int index
                                                         width: cavaVisualizer.barW
                                                         height: cavaVisualizer.segH
                                                         radius: barWindow.s(0.5)
                                                         anchors.bottom: parent.bottom
                                                         anchors.bottomMargin: index * (cavaVisualizer.segH + cavaVisualizer.segGap)

                                                         property bool isLit: index < barCol.activeSegs
                                                         visible: isLit
                                                         opacity: 1.0

                                                         color: barWindow.cavaBarColor(barCol.index, cavaVisualizer.barCount, index, cavaVisualizer.segCount)
                                                     }
                                                 }
                                             }
                                         }
                                    }
                                    Column {
                                        id: mediaInfoColumn
                                        spacing: barWindow.s(2)
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(timeMetrics.width + barWindow.s(6), barWindow.s(90))

                                        TextMetrics {
                                            id: titleMetrics
                                            font: titleText.font
                                            text: barWindow.displayTitle
                                        }
                                        TextMetrics {
                                            id: timeMetrics
                                            font: timeText.font
                                            text: barWindow.displayTime
                                        }

                                        Item {
                                            id: titleClipRect
                                            width: parent.width
                                            height: titleText.implicitHeight
                                            clip: true

                                            property int marqueeSpacing: barWindow.s(30)
                                            property bool isOver: titleText.implicitWidth > width

                                            Item {
                                                id: marqueeContainer
                                                height: parent.height

                                                Row {
                                                    spacing: titleClipRect.marqueeSpacing
                                                    Text {
                                                        id: titleText
                                                        text: barWindow.displayTitle
                                                        font.family: "JetBrains Mono"
                                                        font.weight: Font.Black
                                                        font.pixelSize: barWindow.s(Typography.small)
                                                        color: Theme.text

                                                        onTextChanged: {
                                                            marqueeContainer.x = 0;
                                                            if (implicitWidth > titleClipRect.width) {
                                                                titleAnim.restart();
                                                            } else {
                                                                titleAnim.stop();
                                                            }
                                                        }
                                                    }
                                                    Text {
                                                        id: titleTextClone
                                                        text: barWindow.displayTitle
                                                        font.family: "JetBrains Mono"
                                                        font.weight: Font.Black
                                                        font.pixelSize: barWindow.s(Typography.small)
                                                        color: Theme.text
                                                        visible: titleClipRect.isOver
                                                    }
                                                }

                                                SequentialAnimation on x {
                                                    id: titleAnim
                                                    // Reveal twice, then rest: an endless marquee keeps the bar
                                                    // repainting every frame (defeats VFR, costs battery).
                                                    loops: 2
                                                    running: titleClipRect.isOver && Config.animationsEnabled

                                                    PauseAnimation { duration: Motion.marqueePauseMs }

                                                    NumberAnimation {
                                                        from: 0
                                                        to: -(titleText.implicitWidth + titleClipRect.marqueeSpacing)
                                                        duration: (titleText.implicitWidth + titleClipRect.marqueeSpacing) * Motion.marqueeMsPerPx
                                                    }

                                                    PropertyAction { target: marqueeContainer; property: "x"; value: 0 }
                                                }
                                            }
                                        }

                                        Text {
                                            id: timeText
                                            text: barWindow.displayTime
                                            font.family: "JetBrains Mono"
                                            font.weight: Font.Bold
                                            font.pixelSize: barWindow.s(Typography.caption)
                                            color: Theme.text
                                            width: parent.width
                                            elide: Text.ElideRight
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                    }
                                }
                            }
                        }



                        Rectangle {
                            id: centerBox
                            property bool isHovered: centerMouse.containsMouse
                            property bool notifActive: NotifTicker.tickerVisible
                            color: Qt.rgba(Theme.base.r, Theme.base.g, Theme.base.b, Config.effectivePopupOpacity)
                            radius: barWindow.s(14)
                            border.width: Config.effectiveBorderWidth
                            border.color: Config.isSolidMode ? (isHovered ? barWindow.pillBorderHover : barWindow.pillBorder) : (Config.borderWidth > 0 ? (isHovered ? barWindow.pillBorderHover : barWindow.pillBorder) : Qt.rgba(1, 1, 1, Config.glassSpecular))
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                            Behavior on border.color { ColorAnimation { duration: Motion.fadeMs } }

                            // Anti-bleed base layer
                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                                z: -1
                            }

                        height: barWindow.barHeight
                        Behavior on height { NumberAnimation { duration: barWindow.isStartupReady ? Motion.moveMs : 0; easing.type: Motion.moveEasing } }
                        width: (centerBox.notifActive ? notifLayout.implicitWidth : centerLayout.implicitWidth) + barWindow.s(36)
                        Behavior on width {
                            NumberAnimation {
                                duration: barWindow.isStartupReady ? (centerBox.notifActive ? Motion.enterMs : Motion.exitMs) : 0
                                easing.type: centerBox.notifActive ? Motion.enterEasing : Motion.exitEasing
                            }
                        }
                        clip: true
                        opacity: 1

                        scale: isHovered ? 1.03 : 1.0
                        Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                        MouseArea {
                            id: centerMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            enabled: !centerBox.notifActive || (NotifTicker.tickerNotif && NotifTicker.tickerNotif.actionsJson === "[]")
                            onClicked: (event) => {
                                if (centerBox.notifActive) {
                                    if (event.button === Qt.RightButton) {
                                        if (NotifTicker.tickerNotif) NotifTicker.dismiss(NotifTicker.tickerNotif.uid);
                                    } else {
                                        NotifTicker.invokeDefault();
                                    }
                                } else {
                                    Config.requestWidgetCommand("toggle", "calendar", "")
                                }

                            }
                        }

                        RowLayout {
                            id: centerLayout
                            anchors.centerIn: parent
                            spacing: barWindow.s(12)
                            opacity: !centerBox.notifActive ? 1.0 : 0.0
                            Behavior on opacity {
                                NumberAnimation {
                                    duration: !centerBox.notifActive ? Motion.enterMs : Motion.exitMs
                                    easing.type: !centerBox.notifActive ? Motion.enterEasing : Motion.exitEasing
                                }
                            }

                            RowLayout {
                                spacing: 0
                                Layout.alignment: Qt.AlignVCenter

                                Text {
                                    text: barWindow.timeStr.split(':')[0] || "00"
                                    renderType: Text.NativeRendering
                                    font.family: "JetBrains Mono"
                                    font.pixelSize: barWindow.s(Typography.subheading)
                                    font.weight: Font.Black
                                    color: barWindow.wsActiveColor
                                }

                                Text {
                                    text: ":"
                                    renderType: Text.NativeRendering
                                    font.family: "JetBrains Mono"
                                    font.pixelSize: barWindow.s(Typography.subheading)
                                    font.weight: Font.Black
                                    color: Theme.subtext1
                                    opacity: 0.45
                                }

                                Text {
                                    text: barWindow.timeStr.split(':')[1] || "00"
                                    renderType: Text.NativeRendering
                                    font.family: "JetBrains Mono"
                                    font.pixelSize: barWindow.s(Typography.subheading)
                                    font.weight: Font.Black
                                    color: Theme.text
                                }
                            }

                            ColumnLayout {
                                spacing: 0
                                Layout.alignment: Qt.AlignVCenter

                                Text {
                                    text: barWindow.dateStr.split(',')[0] || ""
                                    renderType: Text.NativeRendering
                                    font.family: "JetBrains Mono"
                                    font.pixelSize: barWindow.s(Typography.caption)
                                    font.weight: Font.Black
                                    color: Theme.subtext0
                                    horizontalAlignment: Text.AlignLeft
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: (barWindow.dateStr.split(',')[1] || "").trim()
                                    renderType: Text.NativeRendering
                                    font.family: "JetBrains Mono"
                                    font.pixelSize: barWindow.s(Typography.caption)
                                    font.weight: Font.Bold
                                    color: Theme.subtext1
                                    horizontalAlignment: Text.AlignLeft
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        RowLayout {
                            id: notifLayout
                            anchors.centerIn: parent
                            spacing: barWindow.s(10)
                            opacity: centerBox.notifActive ? 1.0 : 0.0
                            Behavior on opacity {
                                NumberAnimation {
                                    duration: centerBox.notifActive ? Motion.enterMs : Motion.exitMs
                                    easing.type: centerBox.notifActive ? Motion.enterEasing : Motion.exitEasing
                                }
                            }

                            transform: Translate {
                                x: centerBox.notifActive ? 0 : barWindow.s(-24)
                                Behavior on x {
                                    NumberAnimation {
                                        duration: centerBox.notifActive ? Motion.enterMs : Motion.exitMs
                                        easing.type: centerBox.notifActive ? Motion.enterEasing : Motion.exitEasing
                                    }
                                }
                            }

                            property var n: NotifTicker.tickerNotif
                            property var actionArray: {
                                try { return n && n.actionsJson ? JSON.parse(n.actionsJson) : []; }
                                catch (e) { return []; }
                            }

                            property bool isOsd: n && n.appName === "System" && (n.summary === "Volume" || n.summary === "Brightness" || n.summary === "Microphone")

                            RowLayout {
                                visible: !notifLayout.isOsd
                                spacing: barWindow.s(10)

                                Image {
                                    Layout.alignment: Qt.AlignVCenter
                                    visible: notifLayout.n && notifLayout.n.iconPath !== ""
                                    source: notifLayout.n && notifLayout.n.iconPath !== "" ? (notifLayout.n.iconPath.indexOf("/") !== -1 ? notifLayout.n.iconPath : "image://icon/" + notifLayout.n.iconPath) : ""
                                    sourceSize: Qt.size(barWindow.s(20), barWindow.s(20))
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }

                                Text {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: notifLayout.n ? notifLayout.n.appName : ""
                                    font.family: "JetBrains Mono"
                                    font.weight: Font.Bold
                                    font.pixelSize: barWindow.s(Typography.caption)
                                    color: Theme.subtext0
                                }
                                Text {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: "\u2022"
                                    font.pixelSize: barWindow.s(Typography.caption)
                                    color: Theme.subtext1
                                }
                                Text {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: notifLayout.n ? notifLayout.n.summary : ""
                                    font.family: "JetBrains Mono"
                                    font.weight: Font.Bold
                                    font.pixelSize: barWindow.s(Typography.body)
                                    color: Theme.text
                                }
                                Text {
                                    Layout.alignment: Qt.AlignVCenter
                                    visible: text !== ""
                                    text: notifLayout.n ? notifLayout.n.body : ""
                                    font.family: "JetBrains Mono"
                                    font.weight: Font.Medium
                                    font.pixelSize: barWindow.s(Typography.body)
                                    color: Theme.subtext0
                                }

                                RowLayout {
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: barWindow.s(6)
                                    visible: notifLayout.actionArray.length > 0

                                    Repeater {
                                        model: notifLayout.actionArray
                                        delegate: Rectangle {
                                            height: barWindow.s(24)
                                            width: actLabel.implicitWidth + barWindow.s(14)
                                            radius: barWindow.s(8)
                                            property bool isPrimary: index === 0
                                            color: isPrimary ? (actMa.containsMouse ? Qt.lighter(barWindow.wsActiveColor, 1.15) : barWindow.wsActiveColor) : (actMa.containsMouse ? Qt.rgba(barWindow.wsActiveColor.r, barWindow.wsActiveColor.g, barWindow.wsActiveColor.b, 0.30) : Qt.rgba(barWindow.wsActiveColor.r, barWindow.wsActiveColor.g, barWindow.wsActiveColor.b, 0.15))
                                            Behavior on color { ColorAnimation { duration: Motion.fadeMs } }

                                            Text {
                                                id: actLabel
                                                anchors.centerIn: parent
                                                text: modelData.text || "Action"
                                                font.family: "JetBrains Mono"
                                                font.weight: Font.Bold
                                                font.pixelSize: barWindow.s(Typography.caption)
                                                color: isPrimary ? Theme.crust : Theme.text
                                            }

                                            MouseArea {
                                                id: actMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: NotifTicker.invokeAction(modelData.id)
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    height: barWindow.s(22)
                                    width: barWindow.s(22)
                                    radius: barWindow.s(10)
                                    color: closeMa.containsMouse ? Qt.rgba(barWindow.wsActiveColor.r, barWindow.wsActiveColor.g, barWindow.wsActiveColor.b, 0.20) : "transparent"
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: "󰅖"
                                        font.family: "Iosevka Nerd Font"
                                        font.pixelSize: barWindow.s(Typography.small)
                                        color: closeMa.containsMouse ? Theme.red : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.5)
                                        Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                                    }

                                    MouseArea {
                                        id: closeMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (notifLayout.n) {
                                                NotifTicker.dismiss(notifLayout.n.uid);
                                            }
                                        }
                                    }
                                }
                            }

                                Item {
                                    id: osdContainer
                                    visible: notifLayout.isOsd
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitWidth: osdRowLayout.implicitWidth
                                    implicitHeight: osdRowLayout.implicitHeight

                                    RowLayout {
                                        id: osdRowLayout
                                        anchors.fill: parent
                                        spacing: barWindow.s(16)

                                        Text {
                                            Layout.alignment: Qt.AlignVCenter
                                            font.family: "Iosevka Nerd Font"
                                            font.pixelSize: barWindow.s(Typography.subheading)
                                            color: Theme.text
                                            text: {
                                                if (!notifLayout.n) return "";
                                                if (notifLayout.n.summary === "Volume") {
                                                    if (notifLayout.n.body.indexOf("Muted") !== -1 || notifLayout.n.body === "Muted") return "󰝟";
                                                    return "󰕾";
                                                }
                                                if (notifLayout.n.summary === "Brightness") return "󰃠";
                                                if (notifLayout.n.summary === "Microphone") {
                                                    if (notifLayout.n.body.indexOf("Muted") !== -1 || notifLayout.n.body === "Muted") return "󰍭";
                                                    return "󰍬";
                                                }
                                                return "";
                                            }
                                        }

                                    Item {
                                        id: sliderContainer
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.preferredWidth: barWindow.s(200)
                                        Layout.preferredHeight: barWindow.s(8)
                                        readonly property bool hasPct: notifLayout.n && !isNaN(parseInt(notifLayout.n.body))
                                        visible: hasPct
                                        
                                        property bool isMuted: notifLayout.n && (notifLayout.n.body.indexOf("Muted") !== -1 || notifLayout.n.body === "Muted")

                                        property real pct: {
                                            if (!notifLayout.n) return 0;
                                            let v = parseInt(notifLayout.n.body);
                                            return isNaN(v) ? 0 : Math.max(0, Math.min(100, v)) / 100.0;
                                        }
                                        
                                        // Track background
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: height / 2
                                            color: Theme.surface1
                                        }
                                        
                                        // Fill container (for smooth progress animation)
                                        Item {
                                            anchors.fill: parent
                                            
                                            property real fillW: sliderContainer.pct > 0 ? Math.max(parent.height, sliderContainer.pct * parent.width) : 0
                                            Behavior on fillW { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                            
                                            Rectangle {
                                                width: parent.fillW
                                                height: parent.height
                                                radius: height / 2
                                                color: sliderContainer.isMuted ? Theme.subtext1 : barWindow.wsActiveColor
                                                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                            }
                                        }
                                    }

                                    Text {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: notifLayout.n ? notifLayout.n.body : ""
                                        font.family: "JetBrains Mono"
                                        font.weight: Font.Bold
                                        font.pixelSize: barWindow.s(Typography.body)
                                        color: Theme.text
                                    }
                                }

                                MouseArea {
                                    id: osdMouse
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (notifLayout.n) {
                                            if (notifLayout.n.summary === "Brightness") {
                                                Config.requestWidgetCommand("toggle", "quickactions", "")
                                            }
                                        }
                                    }
                                }
                            }
                        }

                    }


                    Row {
                        id: rightContent
                        spacing: barWindow.s(4)

                        Rectangle {
                            height: barWindow.barHeight
                            radius: barWindow.s(14)
                            border.width: Config.effectiveBorderWidth
                            border.color: Config.isSolidMode ? barWindow.pillBorder : (Config.borderWidth > 0 ? barWindow.pillBorder : Qt.rgba(1, 1, 1, Config.glassSpecular))
                            color: Qt.rgba(Theme.base.r, Theme.base.g, Theme.base.b, Config.effectivePopupOpacity)
                            clip: true
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                            Behavior on border.color { ColorAnimation { duration: Motion.fadeMs } }

                            // Anti-bleed base layer
                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                                z: -1
                            }

                            width: sysLayout.implicitWidth + barWindow.s(20)

                            Row {
                                id: sysLayout
                                anchors.centerIn: parent
                                spacing: barWindow.s(8)

                                property int pillHeight: barWindow.s(34)

                                Rectangle {
                                    id: sysBatPill
                                    property bool isHovered: batMouse.containsMouse
                                    color: isHovered ? Qt.rgba(Theme.surface2.r, Theme.surface2.g, Theme.surface2.b, 0.80) : Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, 0.65)
                                    radius: barWindow.s(10); height: sysLayout.pillHeight;
                                    clip: true

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: barWindow.s(10)
                                        opacity: 1.0
                                        color: Qt.rgba(barWindow.wsActiveColor.r, barWindow.wsActiveColor.g, barWindow.wsActiveColor.b, 0.85)
                                    }

                                    property real targetWidth: barWindow.isDesktop ? barWindow.s(34) : batLayoutRow.implicitWidth + barWindow.s(24)
                                    width: targetWidth
                                    Behavior on width { NumberAnimation { duration: (Config.animationsEnabled && barWindow.isStartupReady) ? Motion.heroMs : 0; easing.type: Motion.moveEasing } }

                                    scale: isHovered ? 1.05 : 1.0
                                    Behavior on scale { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                    Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                                    opacity: 1

                                    Row {
                                        id: batLayoutRow
                                        anchors.centerIn: parent
                                        spacing: barWindow.s(6)
                                        Text { anchors.verticalCenter: parent.verticalCenter; text: barWindow.isDesktop ? "" : barWindow.batIcon; font.family: "Iosevka Nerd Font"; font.pixelSize: barWindow.isDesktop ? barWindow.s(18) : barWindow.s(16); color: Theme.crust; Behavior on color { ColorAnimation { duration: Motion.settleMs } } }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: !barWindow.isDesktop
                                            text: sysBatPill.isHovered && SysData.batRuntimeText !== "" ? SysData.batRuntimeText : barWindow.batPercent
                                            font.family: "JetBrains Mono"
                                            font.pixelSize: barWindow.s(Typography.body)
                                            font.weight: Font.Black
                                            color: Theme.crust
                                            Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                        }
                                    }
                                    MouseArea {
                                        id: batMouse; hoverEnabled: true; anchors.fill: parent;
                                        onClicked: (event) => {
                                            Config.requestWidgetCommand("toggle", "battery", "")
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            id: recButton
                            property bool isHovered: recMouse.containsMouse

                            color: isHovered ? barWindow.pillBgHover : barWindow.pillBg
                            radius: barWindow.s(14)
                            border.width: Config.effectiveBorderWidth
                            border.color: Config.isSolidMode ? (isHovered ? barWindow.pillBorderHover : barWindow.pillBorder) : (Config.borderWidth > 0 ? (isHovered ? barWindow.pillBorderHover : barWindow.pillBorder) : Qt.rgba(1, 1, 1, Config.glassSpecular))
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                            Behavior on border.color { ColorAnimation { duration: Motion.fadeMs } }

                            // Anti-bleed base layer
                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                                z: -1
                            }

                            property real targetWidth: barWindow.isRecording ? barWindow.barHeight : 0
                            width: targetWidth
                            height: barWindow.barHeight

                            visible: width > 0 || opacity > 0
                            opacity: barWindow.isRecording ? 1.0 : 0.0
                            clip: true

                            Behavior on width { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                            Behavior on opacity { NumberAnimation { duration: Motion.settleMs } }

                            scale: isHovered ? 1.05 : 1.0
                            Behavior on scale { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                            Text {
                                id: recIcon
                                anchors.centerIn: parent
                                text: ""
                                font.family: "Iosevka Nerd Font"
                                font.pixelSize: barWindow.s(Typography.heading)
                                color: barWindow.wsActiveColor

                                SequentialAnimation on opacity {
                                    running: barWindow.isRecording && !recButton.isHovered
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 0.3; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                                    NumberAnimation { to: 1.0; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                                }
                                SequentialAnimation on scale {
                                    running: barWindow.isRecording && !recButton.isHovered
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 1.15; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                                    NumberAnimation { to: 1.0; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                                }
                            }

                            MouseArea {
                                id: recMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: (event) => {
                                    barWindow.isRecording = false;
                                    Quickshell.execDetached(["bash", "-c", Config.scriptsDir + "/record.sh"]);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
