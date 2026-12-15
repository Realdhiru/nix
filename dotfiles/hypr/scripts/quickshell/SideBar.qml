import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray

Variants {
    model: Quickshell.screens

    delegate: Component {
        PanelWindow {
            id: barWindow
            property bool isUnmappingForReload: false
            property bool holdingForHandoff: false
            readonly property bool wantsVisible: Config.topBarVisible && Config.topBarPosition === "left" && !barWindow.isUnmappingForReload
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
                    if (Config.topBarVisible && Config.topBarPosition !== "left" && barWindow.visible) {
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

            onVisibleChanged: {
                if (visible) {
                    barWindow.updateNativeWorkspaces();
                    barWindow.updateClock(new Date());
                }
            }
            required property var modelData
            screen: modelData

            Timer {
                id: sidebarReloadTimer
                interval: 100
                repeat: false
                onTriggered: Quickshell.reload(true)
            }

            IpcHandler {
                target: "sidebar"
                function forceReload() {
                    Config.prepareForReload();
                    sidebarReloadTimer.restart();
                }
                function queueReload() {
                    Config.prepareForReload();
                    sidebarReloadTimer.restart();
                }
                function refreshMusic() {
                    MusicState.refreshMusic();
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
            }

            anchors {
                top: true
                bottom: true
                left: true
                right: false
            }

            Scaler {
                id: scaler
                currentWidth: Screen.width
            }

            property real baseScale: scaler.baseScale

            function s(val) {
                return scaler.s(val);
            }

            property int barThickness: s(46)
            readonly property int barMargin: s(Config.barEdgeMargin)

            implicitWidth: barThickness
            implicitHeight: Screen.height
            margins { top: barWindow.barMargin; bottom: barWindow.barMargin; left: barWindow.barMargin; right: 0 }
            // Reserve the bar itself while leaving its visual edge margin
            // available to the normal Hyprland outer gap.
            exclusiveZone: barWindow.isUnmappingForReload ? 0 : barThickness
            color: "transparent"
            WlrLayershell.namespace: "quickshell"
            WlrLayershell.layer: WlrLayer.Top


            // Palette roles are contrast-safe (wallust/roles.awk), so the bar uses them as-is like the popups.
            function ensureBright(col) {
                if (!col) return Theme.subtext0;
                return col;
            }

            readonly property color accentColor: ensureBright((Config.barAccentColorSource && Theme[Config.barAccentColorSource]) ? Theme[Config.barAccentColorSource] : Theme.text)
            readonly property color wsActiveColor: ensureBright((Config.accentColorSource && Theme[Config.accentColorSource]) ? Theme[Config.accentColorSource] : Theme.primary)
            readonly property color brightColor: Theme.text
            readonly property color volColor: Theme.text
            readonly property color wifiColor: Theme.text

            readonly property color cardBg: Qt.rgba(Theme.base.r, Theme.base.g, Theme.base.b, Config.effectivePopupOpacity)
            readonly property color cardBorder: Config.isSolidMode
                ? Config.effectiveBorderColor
                : ((Config.borderWidth > 0 && Config.borderOpacity > 0)
                    ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, Config.borderOpacity)
                    : Qt.rgba(255, 255, 255, Config.glassSpecular))

            // ── Dynamic JSON Modules ──
            property var activeModules: ({
                "workspaces": true,
                "focus": true,
                "media": true,
                "timedate": true,
                "weather": true,
                "sysmon": true,
                "quickstatus": true,
                "tray": true,
                "record": true,
                "battery": true
            })

            function isModuleActive(name) {
                return activeModules[name] !== false;
            }

            // ── Startup Stabilization ──
            property bool isStartupReady: false
            Timer { interval: 10; running: true; onTriggered: barWindow.isStartupReady = true }

            // ── Clock & Date ──
            property string timeStr: ""
            property string fullDateStr: ""
            property string dayNumStr: ""
            property string monthStr: ""

            function updateClock(d) {
                let dt = d || new Date();
                barWindow.timeStr = Qt.formatDateTime(dt, "HH:mm");
                barWindow.fullDateStr = Qt.formatDateTime(dt, "dddd, MMMM dd");
                barWindow.dayNumStr = Qt.formatDateTime(dt, "dd");
                barWindow.monthStr = Qt.formatDateTime(dt, "MMM");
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

            // ── Recording state ──
            property bool isRecording: false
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

            // ── Battery / AC state (SysData singleton) ──
            readonly property bool isDesktop: !SysData.hasBattery
            readonly property int batCap: SysData.batCapacity
            readonly property bool isCharging: SysData.acOnline
            readonly property string batIcon: SysData.batIcon(SysData.batCapacity, SysData.acOnline)
            readonly property string iconFont: "JetBrainsMono Nerd Font, Iosevka Nerd Font, Symbols Nerd Font"

            // ── Workspaces Model & Native Bindings ──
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

            function updateNativeWorkspaces() {
                let focusedId = (Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id) ? Hyprland.focusedWorkspace.id : 1;
                let occupiedMap = {};
                let maxWs = 6;
                if (focusedId > maxWs) maxWs = focusedId;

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

            Component.onCompleted: {
                barWindow.updateClock(new Date());
                barWindow.updateNativeWorkspaces();
                barWindow.requestWsUpdate();
                barWindow.checkRecording();
                weatherRefreshProc.running = true;
                MusicState.parseMusicFile();
            }

            // ── Focused Window Tracking ──

            // ── Weather Data Process ──
            property var weatherData: null

            FileView {
                id: weatherFileView
                path: Caching.getCacheDir("weather") + "/weather.json"
                watchChanges: true
                onLoaded: barWindow.parseWeatherFile()
                onTextChanged: barWindow.parseWeatherFile()
                onFileChanged: {
                    weatherFileView.reload();
                    barWindow.parseWeatherFile();
                }
            }

            function parseWeatherFile() {
                let txt = (weatherFileView.text() || "").trim();
                if (txt !== "") {
                    try { barWindow.weatherData = JSON.parse(txt); } catch(e) {}
                }
            }

            Process {
                id: weatherRefreshProc
                command: ["bash", Config.qsScriptsDir + "/calendar/weather.sh", "--getdata"]
                running: false
            }

            // Periodic weather refresh is the systemd user timer weather-refresh (modules/home/quickshell.nix),
            // so it keeps running whether or not the shell is up.

            // Music/CAVA live in TopBar + MusicState singleton — this bar
            // shows no music UI by design (no aliases, no color helpers).

            // ── Hardware Backlight Service (udevadm events, zero polling) ──
            FileView {
                id: brightCurView
                path: Config.backlightDevice ? Config.backlightDevice + "/actual_brightness" : ""
                onLoadedChanged: barWindow.updateBrightness()
                onTextChanged: barWindow.updateBrightness()
            }

            FileView {
                id: brightMaxView
                path: Config.backlightDevice ? Config.backlightDevice + "/max_brightness" : ""
                onLoadedChanged: barWindow.updateBrightness()
            }

            Process {
                id: udevBriWatcher
                command: ["udevadm", "monitor", "--subsystem-match=backlight"]
                running: barWindow.visible
                stdout: SplitParser {
                    splitMarker: "\n"
                    onRead: (line) => {
                        brightCurView.reload();
                        brightMaxView.reload();
                        barWindow.updateBrightness();
                    }
                }
            }

            property int sysBrightness: 50
            property bool showBrightPct: false
            property bool brightFeedbackReady: false
            readonly property string brightIcon: sysBrightness >= 70 ? "󰃠" : (sysBrightness >= 30 ? "󰃟" : "󰃞")

            function updateBrightness() {
                let c = parseInt((brightCurView.text() || "").trim());
                let m = parseInt((brightMaxView.text() || "").trim());
                if (isNaN(c) || isNaN(m) || m <= 0) return;
                let pct = Math.round((c / m) * 100);
                if (pct === sysBrightness) return;
                sysBrightness = pct;
                if (brightFeedbackReady) {
                    showBrightPct = true;
                    brightPctTimer.restart();
                }
            }

            // Wheel brightness with fine steps at the low end: 5% steps
            // above 5, 1% steps from 5 down to 1, then 0.2% steps to 0
            // (5 → 4 → 3 → 2 → 1 → 0.8 → 0.6 → 0.4 → 0.2 → 0).
            // Absolute raw set (not relative) so rapid scrolls converge
            // instead of racing; udevadm re-syncs the display.
            function nudgeBrightness(dir) {
                let c = parseInt((brightCurView.text() || "").trim());
                let m = parseInt((brightMaxView.text() || "").trim());
                if (isNaN(c) || isNaN(m) || m <= 0) return;
                let cur = Math.round((c / m) * 1000) / 10;
                let next;
                if (dir > 0) {
                    if (cur >= 5) next = cur + 5;
                    else if (cur >= 1) next = cur + 1;
                    else next = cur + 0.2;
                } else {
                    if (cur > 5) next = cur - 5;
                    else if (cur > 1) next = cur - 1;
                    else if (cur > 0) next = cur - 0.2;
                    else next = 0;
                }
                next = Math.round(Math.max(0, Math.min(100, next)) * 10) / 10;
                let raw = Math.round((next / 100) * m);
                if (raw < 0) raw = 0;
                if (raw > m) raw = m;
                Quickshell.execDetached(["brightnessctl", "-q", "set", "" + raw]);
            }

            Timer {
                interval: 800
                running: true
                onTriggered: barWindow.brightFeedbackReady = true
            }

            Timer {
                id: brightPctTimer
                interval: 1200
                repeat: false
                onTriggered: barWindow.showBrightPct = false
            }

            // ── Audio / Volume Service ──
            // Track only the sink shown in the bar; tracking every node woke QuickShell on each stream update.
            PwObjectTracker {
                objects: [Pipewire.defaultAudioSink]
            }

            readonly property var currentAudioSink: Pipewire.defaultAudioSink
            readonly property int sysVolume: (currentAudioSink && currentAudioSink.audio) ? Math.round(currentAudioSink.audio.volume * 100) : 50
            readonly property bool isMuted: (currentAudioSink && currentAudioSink.audio) ? currentAudioSink.audio.muted : false
            property bool showVolPct: false
            property bool volFeedbackReady: false
            readonly property string volIcon: (isMuted || sysVolume === 0) ? "󰝟" : (sysVolume >= 60 ? "󰕾" : (sysVolume > 20 ? "󰖀" : "󰕿"))

            Timer {
                id: volInitDelay
                interval: 800
                running: true
                onTriggered: barWindow.volFeedbackReady = true
            }

            onSysVolumeChanged: {
                if (volFeedbackReady) {
                    showVolPct = true;
                    volPctTimer.restart();
                }
            }

            onIsMutedChanged: {
                if (volFeedbackReady) {
                    showVolPct = true;
                    volPctTimer.restart();
                }
            }

            Timer {
                id: volPctTimer
                interval: 1200
                repeat: false
                onTriggered: barWindow.showVolPct = false
            }

            // ── Main Content Wrapper ──
            Item {
                id: barContent
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: barWindow.barThickness

                // ── Top Zone: CAVA + Clock pinned to TOP ──
                Column {
                    id: topZone
                    anchors.top: parent.top
                    anchors.topMargin: barWindow.s(16)
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: barWindow.s(8)

                    // Clock / Date Card (Enlarged, roomy fonts, no blinking dot)
                    Rectangle {
                        id: centerBox
                        visible: barWindow.isModuleActive("timedate")
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: barWindow.barThickness
                        height: centerCol.implicitHeight + barWindow.s(24)
                        radius: barWindow.s(14)
                        color: barWindow.cardBg
                        border.width: Config.effectiveBorderWidth
                        border.color: clockMouse.containsMouse ? barWindow.accentColor : barWindow.cardBorder
                        Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        clip: true

                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                            z: -1
                        }

                        Column {
                            id: centerCol
                            anchors.centerIn: parent
                            spacing: barWindow.s(4)

                            // Hours (Enlarged to 19px JetBrains Mono Black, matching active workspace pill)
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: barWindow.timeStr.split(":")[0] || "00"
                                font.family: "JetBrains Mono"
                                font.pixelSize: barWindow.s(Typography.heading)
                                font.weight: Font.Black
                                color: barWindow.wsActiveColor
                            }

                            // Minutes (Enlarged to 19px JetBrains Mono Black, tinted white)
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: barWindow.timeStr.split(":")[1] || "00"
                                font.family: "JetBrains Mono"
                                font.pixelSize: barWindow.s(Typography.heading)
                                font.weight: Font.Black
                                color: Theme.text
                            }


                            // Day of Month (Enlarged to 14px, solid high-contrast white text)
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: barWindow.dayNumStr
                                font.family: "JetBrains Mono"
                                font.pixelSize: barWindow.s(Typography.body)
                                font.weight: Font.Black
                                color: Theme.text
                            }

                            // Month (Signature wallpaper accent, never washes out)
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: barWindow.monthStr
                                font.family: "JetBrains Mono"
                                font.pixelSize: barWindow.s(Typography.small)
                                font.weight: Font.Bold
                                color: Theme.subtext0
                            }
                        }

                        MouseArea {
                            id: clockMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Config.requestWidgetCommand("toggle", "calendar", "");
                            }
                        }
                    }
                }


                // ── Center Zone: Workspaces Capsule (pinned below clock) ──
                Rectangle {
                    id: workspacesBox
                    anchors.top: topZone.bottom
                    anchors.topMargin: barWindow.s(16)
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: barWindow.cardBg
                    radius: barWindow.s(14)
                    border.width: Config.effectiveBorderWidth
                    border.color: barWindow.cardBorder
                    Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                    Behavior on border.color { ColorAnimation { duration: Motion.moveMs } }
                    width: barWindow.barThickness
                    clip: true

                    // Anti-bleed base layer
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                        z: -1
                    }

                        property int visibleItemCount: {
                            let n = 0;
                            for (let i = 0; i < workspacesModel.count; i++) {
                                let st = workspacesModel.get(i).wsState;
                                if (st === "active" || st === "occupied") n++;
                            }
                            return Math.max(1, n);
                        }

                        // Max 10 workspaces clamped height per user requirement
                        property int clampedCount: Math.max(1, Math.min(visibleItemCount, 10))

                        height: barWindow.isModuleActive("workspaces")
                                ? (clampedCount * barWindow.s(32) + Math.max(0, clampedCount - 1) * barWindow.s(6) + barWindow.s(20))
                                : 0
                        Behavior on height { NumberAnimation { duration: barWindow.isStartupReady ? Motion.moveMs : 0; easing.type: Motion.moveEasing } }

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

                        visible: barWindow.isModuleActive("workspaces")
                        opacity: visible ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: Motion.moveMs } }

                        Flickable {
                            id: wsFlickable
                            anchors.fill: parent
                            anchors.topMargin: barWindow.s(10)
                            anchors.bottomMargin: barWindow.s(10)
                            contentWidth: width
                            contentHeight: wsLayout.height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            // Auto-scroll when active workspace index changes so active workspace is always in view
                            Connections {
                                target: workspacesModel
                                function onActiveIndexChanged() {
                                    if (workspacesBox.visibleItemCount <= 10) {
                                        wsFlickable.contentY = 0;
                                        return;
                                    }
                                    let activeItem = wsRepeater.itemAt(workspacesModel.activeIndex);
                                    if (!activeItem) return;
                                    let targetY = wsLayout.y + activeItem.y;
                                    let itemH = barWindow.s(32);
                                    if (targetY < wsFlickable.contentY) {
                                        wsFlickable.contentY = Math.max(0, targetY);
                                    } else if (targetY + itemH > wsFlickable.contentY + wsFlickable.height) {
                                        wsFlickable.contentY = Math.min(wsFlickable.contentHeight - wsFlickable.height, targetY + itemH - wsFlickable.height);
                                    }
                                }
                            }

                            Rectangle {
                                id: activeHighlight
                                x: (wsFlickable.width - barWindow.s(32)) / 2
                                width: barWindow.s(32)
                                radius: barWindow.s(10)
                                color: Qt.rgba(barWindow.wsActiveColor.r, barWindow.wsActiveColor.g, barWindow.wsActiveColor.b, 0.85)
                                z: 0

                                property var activePill: (workspacesModel.activeIndex >= 0 && workspacesModel.activeIndex < wsRepeater.count)
                                                         ? wsRepeater.itemAt(workspacesModel.activeIndex)
                                                         : null

                                property real targetTop: (activePill && activePill.height > 0) ? (wsLayout.y + activePill.y) : actualTop
                                property real targetHeight: (activePill && activePill.height > 0) ? activePill.height : actualHeight

                                property real actualTop: targetTop
                                property real actualHeight: targetHeight

                                Behavior on actualTop { NumberAnimation { duration: barWindow.isStartupReady ? Motion.moveMs : 0; easing.type: Motion.moveEasing } }
                                Behavior on actualHeight { NumberAnimation { duration: barWindow.isStartupReady ? Motion.moveMs : 0; easing.type: Motion.moveEasing } }

                                y: actualTop
                                height: actualHeight
                                opacity: (workspacesModel.count > 0 && activePill && activePill.visible) ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                            }

                            Column {
                                id: wsLayout
                                width: parent.width
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: wsFlickable.contentHeight > wsFlickable.height ? 0 : Math.round((wsFlickable.height - wsLayout.height) / 2)
                                spacing: barWindow.s(6)

                                Repeater {
                                    id: wsRepeater
                                    model: workspacesModel
                                    delegate: Rectangle {
                                        id: wsPill
                                        anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined

                                        property string stateLabel: model.wsState
                                        property string wsName: model.wsId
                                        property bool isItemVisible: (stateLabel === "active" || stateLabel === "occupied")
                                        visible: isItemVisible

                                        property bool isHovered: wsPillMouse.containsMouse

                                        property real targetHeight: isItemVisible ? barWindow.s(32) : 0
                                        height: targetHeight
                                        Behavior on targetHeight { NumberAnimation { duration: barWindow.isStartupReady ? Motion.moveMs : 0; easing.type: Motion.moveEasing } }

                                        width: isItemVisible ? barWindow.s(32) : 0
                                        radius: barWindow.s(10)

                                        color: isHovered ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.1) : (stateLabel === "occupied" ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.15) : "transparent")

                                        scale: isHovered && stateLabel !== "active" ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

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

                        // Mouse wheel: scroll Flickable if more than 10 workspaces; switch workspace if at edges or <= 10
                        MouseArea {
                            anchors.fill: parent
                            z: 2
                            propagateComposedEvents: true
                            property real lastWheelTime: 0
                            onWheel: (wheel) => {
                                if (wsFlickable.contentHeight > wsFlickable.height) {
                                    // Scroll Flickable smoothly
                                    let step = barWindow.s(38);
                                    if (wheel.angleDelta.y > 0) {
                                        wsFlickable.contentY = Math.max(0, wsFlickable.contentY - step);
                                    } else if (wheel.angleDelta.y < 0) {
                                        wsFlickable.contentY = Math.min(wsFlickable.contentHeight - wsFlickable.height, wsFlickable.contentY + step);
                                    }
                                } else {
                                    let now = Date.now();
                                    if (now - lastWheelTime < 50) return;
                                    lastWheelTime = now;
                                    if (wheel.angleDelta.y > 0) {
                                        Hyprland.dispatch("workspace", "e-1");
                                    } else if (wheel.angleDelta.y < 0) {
                                        Hyprland.dispatch("workspace", "e+1");
                                    }
                                }
                            }
                        }
                    }

                // ── Bottom Zone: System Tray, Sunset, Volume, Network, Battery (pinned to BOTTOM) ──
                Column {
                    id: bottomZone
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: barWindow.s(16)
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: barWindow.s(8)

                    // Recording Pill (Pinned above Tray)
                    Rectangle {
                        id: recButton
                        visible: barWindow.isModuleActive("record") && barWindow.isRecording
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: barWindow.barThickness
                        height: barWindow.isRecording ? barWindow.s(36) : 0
                        radius: barWindow.s(14)
                        color: barWindow.cardBg
                        border.width: Config.effectiveBorderWidth
                        border.color: recMouse.containsMouse ? barWindow.accentColor : barWindow.cardBorder
                        Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        opacity: barWindow.isRecording ? 1.0 : 0.0
                        clip: true

                        Behavior on height { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                        Behavior on opacity { NumberAnimation { duration: Motion.moveMs } }

                        // Anti-bleed base layer
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                            z: -1
                        }

                        Text {
                            anchors.centerIn: parent
                            text: ""
                            font.family: barWindow.iconFont
                            font.pixelSize: barWindow.s(Typography.subheading)
                            color: barWindow.accentColor

                            SequentialAnimation on opacity {
                                running: barWindow.isRecording && !recMouse.containsMouse
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.35; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                                NumberAnimation { to: 1.0; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                            }
                            SequentialAnimation on scale {
                                running: barWindow.isRecording && !recMouse.containsMouse
                                loops: Animation.Infinite
                                NumberAnimation { to: 1.15; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                                NumberAnimation { to: 1.0; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                            }
                        }

                        MouseArea {
                            id: recMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                barWindow.isRecording = false;
                                Quickshell.execDetached(["bash", "-c", Config.scriptsDir + "/record.sh"]);
                            }
                        }
                    }

                    // System Tray Card (Below Recording Pill)
                    Rectangle {
                        id: trayBox
                        property var filteredTrayItems: {
                            let raw = (SystemTray.items && SystemTray.items.values) ? SystemTray.items.values : [];
                            let res = [];
                            for (let i = 0; i < raw.length; i++) {
                                let item = raw[i];
                                if (!item) continue;
                                res.push(item);
                            }
                            return res;
                        }
                        visible: (barWindow.isModuleActive("tray") && filteredTrayItems.length > 0) || SysData.coffeeActive
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: barWindow.barThickness
                        height: visible ? (trayCol.implicitHeight + barWindow.s(12)) : 0
                        radius: barWindow.s(14)
                        color: barWindow.cardBg
                        border.width: Config.effectiveBorderWidth
                        border.color: barWindow.cardBorder
                        clip: false

                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                            z: -1
                        }

                        Column {
                            id: trayCol
                            anchors.centerIn: parent
                            spacing: barWindow.s(10)

                            Repeater {
                                model: trayBox.filteredTrayItems
                                delegate: Item {
                                    id: trayDelegateWrapper
                                    required property var modelData
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: barWindow.s(22)
                                    height: barWindow.s(22)

                                    Image {
                                        id: trayIconItem
                                        anchors.centerIn: parent
                                        width: barWindow.s(18)
                                        height: barWindow.s(18)
                                        source: trayDelegateWrapper.modelData.icon || ""
                                        fillMode: Image.PreserveAspectFit
                                        sourceSize: Qt.size(barWindow.s(18), barWindow.s(18))

                                        property bool isHovered: trayMouse.containsMouse
                                        opacity: isHovered ? 1.0 : 0.85
                                        scale: isHovered ? 1.15 : 1.0
                                        Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }
                                        Behavior on scale { NumberAnimation { duration: Motion.fadeMs } }

                                        QsMenuAnchor {
                                            id: menuAnchor
                                            anchor.window: barWindow
                                            anchor.item: trayIconItem
                                            menu: trayDelegateWrapper.modelData.menu
                                        }

                                        MouseArea {
                                            id: trayMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: (event) => {
                                                let md = trayDelegateWrapper.modelData;
                                                if (event.button === Qt.LeftButton) {
                                                    if (md.isMenuOnly || md.onlyMenu) {
                                                        menuAnchor.open();
                                                    } else if (typeof md.activate === "function") {
                                                        md.activate();
                                                    }
                                                } else if (event.button === Qt.MiddleButton) {
                                                    if (typeof md.secondaryActivate === "function") {
                                                        md.secondaryActivate();
                                                    }
                                                } else if (event.button === Qt.RightButton) {
                                                    if (md.menu) {
                                                        menuAnchor.open();
                                                    } else if (typeof md.contextMenu === "function") {
                                                        md.contextMenu(event.x, event.y);
                                                    } else {
                                                        md.activate();
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Coffee mode indicator inside tray box (click turns it off)
                            Item {
                                id: coffeeTrayItem
                                visible: SysData.coffeeActive
                                width: barWindow.s(22)
                                height: visible ? barWindow.s(22) : 0
                                anchors.horizontalCenter: parent.horizontalCenter

                                property bool isHovered: coffeeTrayMouse.containsMouse

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰅴"
                                    font.family: "JetBrainsMono Nerd Font, Iosevka Nerd Font"
                                    font.pixelSize: barWindow.s(Typography.title)
                                    color: coffeeTrayItem.isHovered ? barWindow.accentColor : Theme.text
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                                }

                                opacity: isHovered ? 1.0 : 0.8
                                scale: isHovered ? 1.15 : 1.0
                                Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }
                                Behavior on scale { NumberAnimation { duration: Motion.fadeMs } }

                                MouseArea {
                                    id: coffeeTrayMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        SysData.setCoffee(false);
                                    }
                                }
                            }
                        }
                    }

                    // Quick Actions Combined Card (3 icons: Brightness, Volume, WiFi - zero divider lines, clean direct layout)
                    Rectangle {
                        id: quickActionsBox
                        visible: true
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: barWindow.barThickness
                        height: barWindow.s(104)
                        radius: barWindow.s(14)
                        color: barWindow.cardBg
                        border.width: Config.effectiveBorderWidth
                        border.color: (sunsetMouse.containsMouse || volMouse.containsMouse || wifiMouse.containsMouse) ? barWindow.accentColor : barWindow.cardBorder
                        Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        clip: true

                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                            z: -1
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: barWindow.s(2)

                            // 1. Brightness / Sunset
                            Item {
                                width: barWindow.barThickness
                                height: barWindow.s(32)

                                Text {
                                    anchors.centerIn: parent
                                    text: barWindow.showBrightPct ? (barWindow.sysBrightness + "%") : barWindow.brightIcon
                                    font.family: barWindow.showBrightPct ? "JetBrains Mono" : barWindow.iconFont
                                    font.pixelSize: barWindow.showBrightPct ? barWindow.s(10.5) : barWindow.s(15)
                                    font.weight: barWindow.showBrightPct ? Font.Black : Font.Normal
                                    color: sunsetMouse.containsMouse ? Theme.text : barWindow.brightColor
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                                }

                                MouseArea {
                                    id: sunsetMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onClicked: mouse => {
                                        if (mouse.button === Qt.RightButton) {
                                            Quickshell.execDetached(["bash", Config.qsScriptsDir + "/sunset/toggle_sunset.sh"]);
                                        } else {
                                            Config.requestWidgetCommand("toggle", "sunset", "");
                                        }
                                    }
                                    onWheel: (wheel) => {
                                        if (wheel.angleDelta.y > 0) barWindow.nudgeBrightness(1);
                                        else if (wheel.angleDelta.y < 0) barWindow.nudgeBrightness(-1);
                                    }
                                }
                            }

                            // 2. Volume
                            Item {
                                width: barWindow.barThickness
                                height: barWindow.s(32)

                                Text {
                                    anchors.centerIn: parent
                                    text: barWindow.showVolPct ? (barWindow.isMuted ? "MUT" : barWindow.sysVolume + "%") : barWindow.volIcon
                                    font.family: barWindow.showVolPct ? "JetBrains Mono" : barWindow.iconFont
                                    font.pixelSize: barWindow.showVolPct ? barWindow.s(10.5) : barWindow.s(15)
                                    font.weight: barWindow.showVolPct ? Font.Black : Font.Normal
                                    color: volMouse.containsMouse ? Theme.text : barWindow.volColor
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                                }

                                MouseArea {
                                    id: volMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.RightButton) {
                                            Quickshell.execDetached(["bash", "-c", Config.scriptsDir + "/osd.sh vol-mute"]);
                                        } else {
                                            Config.requestWidgetCommand("toggle", "audio", "");
                                        }
                                    }
                                    onWheel: (wheel) => {
                                        if (wheel.angleDelta.y > 0) {
                                            Quickshell.execDetached(["bash", "-c", Config.scriptsDir + "/osd.sh vol-up"]);
                                        } else if (wheel.angleDelta.y < 0) {
                                            Quickshell.execDetached(["bash", "-c", Config.scriptsDir + "/osd.sh vol-down"]);
                                        }
                                    }
                                }
                            }

                            // 3. WiFi
                            Item {
                                width: barWindow.barThickness
                                height: barWindow.s(32)

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰤨"
                                    font.family: barWindow.iconFont
                                    font.pixelSize: barWindow.s(Typography.title)
                                    color: wifiMouse.containsMouse ? Theme.text : barWindow.wifiColor
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                                }

                                MouseArea {
                                    id: wifiMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Config.requestWidgetCommand("open", "network", "wifi")
                                }
                            }
                        }
                    }

                    // Battery Pill (Dynamic icon inside proportional inner pill)
                    Rectangle {
                        id: batBox
                        visible: barWindow.isModuleActive("battery")
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: barWindow.barThickness
                        height: barWindow.s(52)
                        radius: barWindow.s(14)
                        color: barWindow.cardBg
                        border.width: Config.effectiveBorderWidth
                        border.color: batMouse.containsMouse ? barWindow.accentColor : barWindow.cardBorder
                        Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        clip: true

                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                            z: -1
                        }

                        Text {
                            width: parent.width
                            height: parent.height
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: barWindow.s(-1)
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            visible: !batMouse.containsMouse
                            text: barWindow.isDesktop ? "" : barWindow.batIcon
                            font.family: barWindow.iconFont
                            font.pixelSize: barWindow.s(Typography.title)
                            color: Theme.text
                            Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                        }

                        // Hover: remaining runtime from native UPower telemetry
                        Text {
                            width: parent.width
                            height: parent.height
                            anchors.centerIn: parent
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            visible: batMouse.containsMouse && !barWindow.isDesktop
                            text: SysData.batRuntimeText
                            font.family: "JetBrains Mono Nerd Font, JetBrains Mono"
                            font.pixelSize: barWindow.s(Typography.small)
                            font.weight: Font.Bold
                            font.letterSpacing: -0.3
                            color: Theme.text
                        }

                        MouseArea {
                            id: batMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Config.requestWidgetCommand("toggle", "battery", "")
                        }
                    }
                }
            }
        }
    }
}
