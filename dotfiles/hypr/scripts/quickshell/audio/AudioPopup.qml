import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../"

// Audio Control Center widget: equal action tiles (Multi, Fix audio, Delay),
// unified full-width output/mic volume bars, active app streams, and compact
// two-line MPRIS player controls.
FocusScope {
    id: root
    focus: true

    property real layoutWidth
    property real layoutHeight
    width: layoutWidth
    height: targetMasterHeight

    Scaler {
        id: scaler
        currentWidth: Screen.width
    }

    function s(val) { return scaler.s(val); }

    readonly property string routeScript: Config.qsScriptsDir + "/music/route_output.sh"

    // ── PipeWire model ──────────────────────────────────────────────
    readonly property var allNodes: Pipewire.nodes.values

    PwObjectTracker {
        objects: root.allNodes
    }

    property var usable: []
    property bool usableReady: false
    Process {
        id: usableProc
        command: ["bash", root.routeScript, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                let next = (this.text || "").split("\n").filter(s => s.length > 0);
                if (next.join("\n") !== root.usable.join("\n")) root.usable = next;
                root.usableReady = true;
                root.syncNodeLists();
            }
        }
    }

    function refreshUsable() {
        usableProc.running = false;
        usableProc.running = true;
    }

    function sameNodeIds(a, b) {
        if (a.length !== b.length) return false;
        for (let i = 0; i < a.length; i++) {
            if (!a[i] || !b[i] || a[i].id !== b[i].id) return false;
        }
        return true;
    }

    property var outputs: []
    property var microphones: []
    property var apps: []

    // Keep stable array references unless node IDs actually change, so Repeaters
    // don't tear down/recreate (and jump the popup height) when cast_delay cycles.
    function syncNodeLists() {
        let all = root.allNodes || [];
        let nextOut = all.filter(n => n.isSink && !n.isStream && n.audio && root.usable.indexOf(n.name) !== -1);
        let nextMic = all.filter(n => !n.isSink && !n.isStream && n.audio && /^(alsa|bluez)_input\./.test(n.name));
        let nextApps = all.filter(n => n.isStream && !n.isSink && n.audio
            && !/^(output\.cast_delay|input\.cast_delay|effect_output\.)/.test(n.name || ""));
        if (!sameNodeIds(root.outputs, nextOut)) root.outputs = nextOut;
        if (!sameNodeIds(root.microphones, nextMic)) root.microphones = nextMic;
        if (!sameNodeIds(root.apps, nextApps)) root.apps = nextApps;
    }

    onAllNodesChanged: {
        syncNodeLists();
        // Only re-probe usable sinks if non-cast_delay sink set might have changed.
        if (!delaySetProc.running) refreshUsable();
    }

    readonly property var activeMicrophone: {
        let def = Pipewire.defaultAudioSource;
        if (def) {
            let match = microphones.find(n => n.id === def.id);
            if (match) return match;
        }
        return microphones.length > 0 ? microphones[0] : null;
    }

    property string routedName: ""

    Process {
        id: currentProc
        command: ["bash", root.routeScript, "current"]
        stdout: StdioCollector {
            onStreamFinished: root.routedName = (this.text || "").trim()
        }
    }

    function refreshRouted() {
        currentProc.running = false;
        currentProc.running = true;
    }

    function useOutput(name) {
        Quickshell.execDetached(["bash", root.routeScript, "set", name]);
        routeDelay.restart();
    }

    Timer {
        id: routeDelay
        interval: 300
        onTriggered: root.refreshRouted()
    }

    // ── MPRIS players (playerctl) ──────────────────────────────────
    property var players: []

    function parsePlayers(text) {
        let list = [];
        const lines = text.split("\n");
        for (let i = 0; i < lines.length; i++) {
            const f = lines[i].split("\t");
            if (f.length < 5 || f[0] === "") continue;
            list.push({ name: f[0], status: f[1], title: f[2], artist: f[3], volume: parseFloat(f[4]) || 0 });
        }
        root.players = list;
    }

    function refreshPlayers() {
        playersProc.running = false;
        playersProc.running = true;
    }

    function cleanPlayerName(name) {
        if (!name) return "";
        let base = name.replace(/\.instance.*$/, "");
        if (base === base.toLowerCase() && base.length > 3)
            return base.charAt(0).toUpperCase() + base.slice(1);
        return base;
    }

    function playerAction(name, action) {
        Quickshell.execDetached(["playerctl", "-p", name, action]);
        refreshDelay.restart();
    }

    function playerVolume(name, v) {
        Quickshell.execDetached(["playerctl", "-p", name, "volume", v.toFixed(2)]);
    }

    Process {
        id: playersProc
        command: ["bash", "-c",
            "for p in $(playerctl -l 2>/dev/null); do " +
            "printf '%s\\t%s\\t%s\\t%s\\t%s\\n' \"$p\" " +
            "\"$(playerctl -p \"$p\" status 2>/dev/null)\" " +
            "\"$(playerctl -p \"$p\" metadata title 2>/dev/null)\" " +
            "\"$(playerctl -p \"$p\" metadata artist 2>/dev/null)\" " +
            "\"$(playerctl -p \"$p\" volume 2>/dev/null)\"; done"]
        stdout: StdioCollector {
            onStreamFinished: root.parsePlayers(this.text || "")
        }
    }

    // Live status changes; runs only while the widget is open.
    Process {
        running: root.visible
        command: ["playerctl", "-a", "--follow", "metadata", "--format", "{{status}}"]
        stdout: SplitParser {
            onRead: root.refreshPlayers()
        }
    }

    Timer {
        id: refreshDelay
        interval: 300
        onTriggered: root.refreshPlayers()
    }

    property real introMain: 1.0

    NumberAnimation {
        id: openAnim
        target: root
        property: "introMain"
        from: 0
        to: 1.0
        duration: Motion.introMs
        easing.type: Motion.introEasing
    }

    function showWidget() {
        root.forceActiveFocus();
        root.refreshRouted();
        root.refreshUsable();
        root.refreshPlayers();
        root.refreshBroadcast();
        root.refreshDelay();
        root.introMain = 0;
        openAnim.restart();
    }

    readonly property real contentH: Math.max(column.implicitHeight, column.childrenRect.height)
    readonly property real targetMasterHeight: Math.min(
        root.layoutHeight > 0 ? root.layoutHeight : 640,
        root.contentH + root.s(36))

    // ── Cast audio delay (inline pw-loopback via route_output.sh) ──
    readonly property int maxDelayMs: 2000
    property int delayMs: 0
    property int _pendingDelayMs: -1

    Process {
        id: delayGetProc
        command: ["bash", root.routeScript, "delay", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                let n = parseInt((this.text || "").trim(), 10);
                root.delayMs = isNaN(n) ? 0 : Math.max(0, Math.min(root.maxDelayMs, n));
            }
        }
    }

    Process {
        id: delaySetProc
        onExited: {
            if (root._pendingDelayMs >= 0) {
                let next = root._pendingDelayMs;
                root._pendingDelayMs = -1;
                root.applyDelayMs(next);
            } else {
                root.refreshDelay();
            }
        }
    }

    function refreshDelay() {
        if (!delayGetProc.running && !delaySetProc.running && !delayCoalesce.running)
            delayGetProc.running = true;
    }

    Timer {
        id: delayCoalesce
        interval: 180
        repeat: false
        onTriggered: {
            if (delaySetProc.running) {
                root._pendingDelayMs = root.delayMs;
                return;
            }
            delaySetProc.command = ["bash", root.routeScript, "delay", "set", root.delayMs.toString()];
            delaySetProc.running = true;
        }
    }

    function applyDelayMs(ms) {
        let clamped = Math.max(0, Math.min(root.maxDelayMs, Math.round(ms / 10) * 10));
        root.delayMs = clamped;
        delayCoalesce.restart();
    }

    // ── Multi-output broadcast (pw-broadcast) ──
    property bool broadcastOn: false
    readonly property string broadcastScript: Config.scriptsDir + "/pw-broadcast"

    Process {
        id: broadcastStateProc
        command: ["sh", "-c", "test -f \"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/pw_broadcast_active\" && echo on || echo off"]
        stdout: StdioCollector {
            onStreamFinished: root.broadcastOn = (this.text || "").trim() === "on"
        }
    }

    function refreshBroadcast() {
        broadcastStateProc.running = false;
        broadcastStateProc.running = true;
    }

    function toggleBroadcast() {
        Quickshell.execDetached(["bash", root.broadcastScript, "toggle"]);
        broadcastDelay.restart();
    }

    Timer {
        id: broadcastDelay
        interval: 400
        onTriggered: root.refreshBroadcast()
    }

    onVisibleChanged: {
        if (visible) {
            root.forceActiveFocus();
            root.refreshRouted();
            root.refreshUsable();
            root.refreshPlayers();
            root.refreshBroadcast();
            root.refreshDelay();
        }
    }

    Component.onDestruction: {
        delayGetProc.running = false;
        delaySetProc.running = false;
    }

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Escape) {
            Config.requestWidgetCommand("close", "", "");
            event.accepted = true;
        }
    }

    // ── Layout ─────────────────────────────────────────────────────
    Item {
        id: mainWrapper
        anchors.fill: parent

        scale: 0.92 + (0.08 * root.introMain)
        opacity: root.introMain
        transform: Translate { y: root.s(15) * (1 - root.introMain) }

        Rectangle {
            anchors.fill: parent
            radius: root.s(20)
            color: Qt.rgba(Theme.base.r, Theme.base.g, Theme.base.b, Config.effectivePopupOpacity)
            border.width: Config.effectiveBorderWidth
            border.color: Config.effectiveBorderColor
        }

        Flickable {
            id: flick
            anchors.fill: parent
            anchors.margins: root.s(18)
            contentWidth: width
            contentHeight: root.contentH
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: column
                width: flick.width
                spacing: root.s(12)

                // ── Title ──
                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: root.s(2)
                    text: "Audio"
                    color: Theme.text
                    font.family: Theme.fontMono
                    font.pixelSize: root.s(Typography.display)
                    font.weight: Font.DemiBold
                }

                // ── Controls Row: single-baseline All outputs toggle + Delay segmented stepper ──
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.s(10)

                    // Compact All outputs toggle (content-sized, clear on/off state)
                    Rectangle {
                        implicitWidth: multiRow.implicitWidth + root.s(30)
                        implicitHeight: root.s(50)
                        radius: root.s(12)
                        scale: multiMa.pressed ? 0.97 : 1.0
                        color: root.broadcastOn
                            ? Qt.alpha(Theme.primary, 0.18)
                            : (multiMa.containsMouse ? Qt.alpha(Theme.surface1, 0.85) : Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity)))
                        border.width: root.s(1)
                        border.color: root.broadcastOn ? Theme.primary : (multiMa.containsMouse ? Qt.alpha(Theme.surface2, 0.8) : Qt.alpha(Theme.surface1, 0.5))
                        Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                        RowLayout {
                            id: multiRow
                            anchors.centerIn: parent
                            spacing: root.s(8)

                            Rectangle {
                                width: root.s(8)
                                height: root.s(8)
                                radius: width / 2
                                color: root.broadcastOn ? Theme.primary : "transparent"
                                border.width: root.s(1.4)
                                border.color: root.broadcastOn ? Theme.primary : Theme.overlay1
                                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                                Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            }

                            Text {
                                text: "Multi sinks"
                                color: root.broadcastOn ? Theme.primary : Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: root.s(Typography.body)
                                font.weight: Font.DemiBold
                            }
                        }

                        MouseArea {
                            id: multiMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleBroadcast()
                        }
                    }

                    // Delay card: label on left, single unified segmented stepper on right
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: root.s(50)
                        radius: root.s(12)
                        color: root.delayMs > 0
                            ? Qt.alpha(Theme.primary, 0.14)
                            : Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity))
                        border.width: root.s(1)
                        border.color: root.delayMs > 0 ? Qt.alpha(Theme.primary, 0.65) : Qt.alpha(Theme.surface1, 0.5)
                        Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: root.s(14)
                            anchors.rightMargin: root.s(10)
                            spacing: root.s(10)

                            Text {
                                Layout.fillWidth: true
                                text: "Output delay"
                                color: root.delayMs > 0 ? Theme.primary : Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: root.s(Typography.body)
                                font.weight: Font.DemiBold
                            }

                            Rectangle {
                                implicitWidth: stepperRow.implicitWidth
                                implicitHeight: root.s(32)
                                radius: height / 2
                                color: Qt.alpha(Theme.mantle, 0.65)
                                border.width: root.s(1)
                                border.color: root.delayMs > 0 ? Qt.alpha(Theme.primary, 0.45) : Qt.alpha(Theme.surface2, 0.55)

                                RowLayout {
                                    id: stepperRow
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 0

                                    Item {
                                        implicitWidth: root.s(32)
                                        implicitHeight: root.s(32)

                                        Text {
                                            anchors.centerIn: parent
                                            text: "−"
                                            color: root.delayMs > 0 ? (delayMinusMa.containsMouse ? Theme.text : Theme.subtext1) : Theme.overlay0
                                            font.family: Theme.fontMono
                                            font.pixelSize: root.s(Typography.title)
                                            font.weight: Font.Bold
                                        }

                                        MouseArea {
                                            id: delayMinusMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: root.delayMs > 0
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: (m) => root.applyDelayMs(root.delayMs - ((m.modifiers & Qt.ShiftModifier) ? 200 : 50))
                                        }
                                    }

                                    Rectangle {
                                        implicitWidth: root.s(1)
                                        implicitHeight: root.s(14)
                                        color: Qt.alpha(Theme.surface2, 0.55)
                                    }

                                    Item {
                                        implicitWidth: root.s(74)
                                        implicitHeight: root.s(32)

                                        Text {
                                            anchors.centerIn: parent
                                            text: root.delayMs + " ms"
                                            color: root.delayMs > 0 ? Theme.primary : Theme.subtext0
                                            font.family: Theme.fontMono
                                            font.pixelSize: root.s(Typography.body)
                                            font.weight: root.delayMs > 0 ? Font.DemiBold : Font.Normal
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: root.delayMs > 0 ? Qt.PointingHandCursor : Qt.SizeVerCursor
                                            onClicked: if (root.delayMs > 0) root.applyDelayMs(0)
                                            onWheel: (w) => root.applyDelayMs(root.delayMs + (w.angleDelta.y > 0 ? 10 : -10))
                                        }
                                    }

                                    Rectangle {
                                        implicitWidth: root.s(1)
                                        implicitHeight: root.s(14)
                                        color: Qt.alpha(Theme.surface2, 0.55)
                                    }

                                    Item {
                                        implicitWidth: root.s(32)
                                        implicitHeight: root.s(32)

                                        Text {
                                            anchors.centerIn: parent
                                            text: "+"
                                            color: root.delayMs < root.maxDelayMs ? (delayPlusMa.containsMouse ? Theme.text : Theme.subtext1) : Theme.overlay0
                                            font.family: Theme.fontMono
                                            font.pixelSize: root.s(Typography.title)
                                            font.weight: Font.Bold
                                        }

                                        MouseArea {
                                            id: delayPlusMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: root.delayMs < root.maxDelayMs
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: (m) => root.applyDelayMs(root.delayMs + ((m.modifiers & Qt.ShiftModifier) ? 200 : 50))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Unified Devices Card (Output + Mic, full-width bars) ──
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: devCol.implicitHeight + root.s(24)
                    radius: root.s(12)
                    color: Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity))
                    border.width: root.s(1)
                    border.color: Qt.alpha(Theme.surface1, 0.5)

                    ColumnLayout {
                        id: devCol
                        anchors.fill: parent
                        anchors.margins: root.s(12)
                        spacing: root.s(8)

                        Repeater {
                            model: root.outputs
                            delegate: AudioNodeRow {
                                required property var modelData
                                Layout.fillWidth: true
                                px: scaler.baseScale
                                node: modelData
                                isActive: modelData.name === root.routedName
                                onActivated: root.useOutput(modelData.name)
                            }
                        }

                        Text {
                            visible: root.usableReady && root.outputs.length === 0
                            text: "No output device connected"
                            color: Theme.overlay1
                            font.family: Theme.fontMono
                            font.pixelSize: root.s(Typography.small)
                        }

                        Rectangle {
                            visible: root.activeMicrophone !== null
                            Layout.fillWidth: true
                            implicitHeight: root.s(1)
                            color: Qt.alpha(Theme.surface1, 0.55)
                        }

                        Repeater {
                            model: root.activeMicrophone ? [root.activeMicrophone] : []
                            delegate: AudioNodeRow {
                                required property var modelData
                                Layout.fillWidth: true
                                px: scaler.baseScale
                                node: modelData
                                isActive: true
                                isSource: true
                                selectable: false
                            }
                        }
                    }
                }

                // ── Apps Playing Card ──
                Rectangle {
                    visible: root.apps.length > 0
                    Layout.fillWidth: true
                    implicitHeight: appsCol.implicitHeight + root.s(24)
                    radius: root.s(12)
                    color: Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity))
                    border.width: root.s(1)
                    border.color: Qt.alpha(Theme.surface1, 0.5)

                    ColumnLayout {
                        id: appsCol
                        anchors.fill: parent
                        anchors.margins: root.s(12)
                        spacing: root.s(8)

                        Text {
                            text: "APPS PLAYING"
                            color: Theme.overlay2
                            font.family: Theme.fontMono
                            font.pixelSize: root.s(Typography.caption)
                            font.weight: Font.DemiBold
                            font.letterSpacing: root.s(1)
                        }

                        Repeater {
                            model: root.apps
                            delegate: AudioNodeRow {
                                required property var modelData
                                Layout.fillWidth: true
                                px: scaler.baseScale
                                node: modelData
                                selectable: false
                            }
                        }
                    }
                }

                // ── Media Players Card (2 compact lines per player) ──
                Rectangle {
                    visible: root.players.length > 0
                    Layout.fillWidth: true
                    implicitHeight: mediaCol.implicitHeight + root.s(24)
                    radius: root.s(12)
                    color: Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity))
                    border.width: root.s(1)
                    border.color: Qt.alpha(Theme.surface1, 0.5)

                    ColumnLayout {
                        id: mediaCol
                        anchors.fill: parent
                        anchors.margins: root.s(12)
                        spacing: root.s(8)

                        Repeater {
                            model: root.players
                            delegate: ColumnLayout {
                                id: playerDelegate
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                spacing: root.s(5)

                                Rectangle {
                                    visible: playerDelegate.index > 0
                                    Layout.fillWidth: true
                                    Layout.bottomMargin: root.s(3)
                                    implicitHeight: root.s(1)
                                    color: Qt.alpha(Theme.surface1, 0.55)
                                }

                                // Line 1: App · Status + elided title
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: root.s(6)

                                    Text {
                                        text: root.cleanPlayerName(playerDelegate.modelData.name)
                                        color: Theme.text
                                        font.family: Theme.fontMono
                                        font.pixelSize: root.s(Typography.title)
                                        font.weight: Font.DemiBold
                                    }

                                    Text {
                                        text: "·"
                                        color: Theme.overlay1
                                        font.family: Theme.fontMono
                                        font.pixelSize: root.s(Typography.body)
                                    }

                                    Text {
                                        text: playerDelegate.modelData.status
                                        color: playerDelegate.modelData.status === "Playing" ? Theme.primary : Theme.overlay1
                                        font.family: Theme.fontMono
                                        font.pixelSize: root.s(Typography.small)
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        visible: playerDelegate.modelData.title !== ""
                                        text: playerDelegate.modelData.title + (playerDelegate.modelData.artist ? " — " + playerDelegate.modelData.artist : "")
                                        elide: Text.ElideRight
                                        horizontalAlignment: Text.AlignRight
                                        color: Theme.subtext0
                                        font.family: Theme.fontMono
                                        font.pixelSize: root.s(Typography.small)
                                    }
                                }

                                // Line 2: Transport controls inline with volume slider
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: root.s(6)

                                    Repeater {
                                        model: [
                                            { label: "⏮", action: "previous", primary: false },
                                            { label: playerDelegate.modelData.status === "Playing" ? "⏸" : "▶", action: "play-pause", primary: true },
                                            { label: "⏭", action: "next", primary: false }
                                        ]
                                        delegate: Rectangle {
                                            id: ctrlBtn
                                            required property var modelData
                                            width: modelData.primary ? root.s(32) : root.s(26)
                                            height: width
                                            radius: width / 2
                                            scale: btnMouse.pressed ? 0.92 : 1.0
                                            color: modelData.primary
                                                ? (playerDelegate.modelData.status === "Playing"
                                                    ? Qt.alpha(Theme.primary, btnMouse.containsMouse ? 0.34 : 0.22)
                                                    : Qt.alpha(Theme.surface1, btnMouse.containsMouse ? 0.95 : 0.72))
                                                : (btnMouse.containsMouse ? Qt.alpha(Theme.surface1, 0.72) : "transparent")
                                            border.width: modelData.primary ? root.s(1) : 0
                                            border.color: playerDelegate.modelData.status === "Playing"
                                                ? Qt.alpha(Theme.primary, 0.65)
                                                : Qt.alpha(Theme.surface2, 0.7)
                                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                                            Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                                            Text {
                                                anchors.centerIn: parent
                                                text: ctrlBtn.modelData.label
                                                color: ctrlBtn.modelData.primary && playerDelegate.modelData.status === "Playing"
                                                    ? Theme.primary
                                                    : (btnMouse.containsMouse ? Theme.text : Theme.subtext1)
                                                font.family: Theme.fontMono
                                                font.pixelSize: ctrlBtn.modelData.primary ? root.s(Typography.body) : root.s(Typography.small)
                                            }

                                            MouseArea {
                                                id: btnMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.playerAction(playerDelegate.modelData.name, ctrlBtn.modelData.action)
                                            }
                                        }
                                    }

                                    Item { Layout.preferredWidth: root.s(8) }

                                    Text {
                                        text: "Vol"
                                        color: Theme.overlay1
                                        font.family: Theme.fontMono
                                        font.pixelSize: root.s(Typography.small)
                                    }

                                    VolSlider {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: root.s(4)
                                        Layout.alignment: Qt.AlignVCenter
                                        px: scaler.baseScale
                                        value: playerDelegate.modelData.volume
                                        onMoved: (v) => root.playerVolume(playerDelegate.modelData.name, v)
                                        onReleased: (v) => root.playerVolume(playerDelegate.modelData.name, v)
                                    }

                                    Text {
                                        Layout.preferredWidth: root.s(46)
                                        horizontalAlignment: Text.AlignRight
                                        text: Math.round(playerDelegate.modelData.volume * 100) + "%"
                                        color: Theme.subtext0
                                        font.family: Theme.fontMono
                                        font.pixelSize: root.s(Typography.body)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
