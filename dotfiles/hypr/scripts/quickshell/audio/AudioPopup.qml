import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../"

// Audio widget: the output you hear, other real outputs, the microphone,
// apps that are playing, and media players. Devices come from the PipeWire
// model; output switching goes through music/route_output.sh so the
// equalizer stays in the path.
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

    // Outputs that can play right now, from route_output.sh list (plugged-in ports, connected Bluetooth).
    property var usable: []
    property bool usableReady: false
    Process {
        id: usableProc
        command: ["bash", root.routeScript, "list"]
        stdout: StdioCollector {
            onStreamFinished: { root.usable = (this.text || "").split("\n").filter(s => s.length > 0); root.usableReady = true; }
        }
    }

    function refreshUsable() {
        usableProc.running = false;
        usableProc.running = true;
    }

    onAllNodesChanged: refreshUsable()

    readonly property var outputs: allNodes.filter(n => n.isSink && !n.isStream && n.audio && root.usable.indexOf(n.name) !== -1)
    readonly property var microphones: allNodes.filter(n => !n.isSink && !n.isStream && n.audio && /^(alsa|bluez)_input\./.test(n.name))
    readonly property var activeMicrophone: {
        let def = Pipewire.defaultAudioSource;
        if (def) {
            let match = microphones.find(n => n.id === def.id);
            if (match) return match;
        }
        return microphones.length > 0 ? microphones[0] : null;
    }
    readonly property var apps: allNodes.filter(n => n.isStream && !n.isSink && n.audio)

    // The output the equalizer currently feeds.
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

    // Size the window to the content (Main uses this instead of the fixed registry height).
    // Real content height: implicitHeight can lag behind delegates that are still laying out,
    // so take the larger of it and the measured children.
    readonly property real contentH: Math.max(column.implicitHeight, column.childrenRect.height)
    readonly property real targetMasterHeight: Math.min(
        root.layoutHeight > 0 ? root.layoutHeight : 640,
        root.contentH + root.s(40))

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
        if (!delayGetProc.running) delayGetProc.running = true;
    }

    function applyDelayMs(ms) {
        let clamped = Math.max(0, Math.min(root.maxDelayMs, Math.round(ms / 10) * 10));
        root.delayMs = clamped;
        if (delaySetProc.running) {
            root._pendingDelayMs = clamped;
            return;
        }
        delaySetProc.command = ["bash", root.routeScript, "delay", "set", clamped.toString()];
        delaySetProc.running = true;
    }

    // Multi-output broadcast (pw-broadcast, Super+F6) as a toggle here too.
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

    // Escape closes the widget. Arrow keys deliberately do nothing here.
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
                spacing: root.s(10)

                // ── Toolbar Header ──
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.s(6)

                    Text {
                        Layout.fillWidth: true
                        text: "Audio"
                        color: Theme.text
                        font.family: Theme.fontMono
                        font.pixelSize: root.s(Typography.display)
                        font.weight: Font.DemiBold
                    }

                    // Multi-output broadcast toggle
                    Rectangle {
                        implicitWidth: multiLbl.implicitWidth + root.s(18)
                        implicitHeight: root.s(26)
                        radius: root.s(8)
                        color: root.broadcastOn
                            ? Qt.alpha(Theme.green, 0.22)
                            : (multiMa.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.12) : Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity)))
                        border.width: root.s(1)
                        border.color: root.broadcastOn ? Theme.green : Qt.alpha(Theme.surface2, 0.45)
                        Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                        Text {
                            id: multiLbl
                            anchors.centerIn: parent
                            text: "Multi"
                            color: root.broadcastOn ? Theme.green : Theme.subtext1
                            font.family: Theme.fontMono
                            font.pixelSize: root.s(Typography.caption)
                            font.weight: root.broadcastOn ? Font.Bold : Font.Normal
                        }

                        MouseArea {
                            id: multiMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleBroadcast()
                        }
                    }

                    // Audio recovery action
                    Rectangle {
                        implicitWidth: recoverLbl.implicitWidth + root.s(18)
                        implicitHeight: root.s(26)
                        radius: root.s(8)
                        color: recoverMouse.containsMouse
                            ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.12)
                            : Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity))
                        border.width: root.s(1)
                        border.color: Qt.alpha(Theme.surface2, 0.45)
                        Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                        Text {
                            id: recoverLbl
                            anchors.centerIn: parent
                            text: "Fix"
                            color: recoverMouse.containsMouse ? Theme.text : Theme.subtext1
                            font.family: Theme.fontMono
                            font.pixelSize: root.s(Typography.caption)
                        }

                        MouseArea {
                            id: recoverMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Quickshell.execDetached([Config.scriptsDir + "/fix_audio.sh"])
                        }
                    }
                }

                // ── Output Card ──
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: outputCol.implicitHeight + root.s(20)
                    radius: root.s(12)
                    color: Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity))
                    border.width: root.s(1)
                    border.color: Qt.alpha(Theme.surface1, 0.5)

                    ColumnLayout {
                        id: outputCol
                        anchors.fill: parent
                        anchors.margins: root.s(10)
                        spacing: root.s(4)

                        Text {
                            text: "OUTPUT"
                            color: Theme.overlay2
                            font.family: Theme.fontMono
                            font.pixelSize: root.s(Typography.caption)
                            font.weight: Font.DemiBold
                            font.letterSpacing: root.s(1)
                        }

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
                            font.pixelSize: root.s(Typography.body)
                        }
                    }
                }

                // ── Microphone Card ──
                Rectangle {
                    visible: root.activeMicrophone !== null
                    Layout.fillWidth: true
                    implicitHeight: micCol.implicitHeight + root.s(20)
                    radius: root.s(12)
                    color: Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity))
                    border.width: root.s(1)
                    border.color: Qt.alpha(Theme.surface1, 0.5)

                    ColumnLayout {
                        id: micCol
                        anchors.fill: parent
                        anchors.margins: root.s(10)
                        spacing: root.s(4)

                        Text {
                            text: "MICROPHONE"
                            color: Theme.overlay2
                            font.family: Theme.fontMono
                            font.pixelSize: root.s(Typography.caption)
                            font.weight: Font.DemiBold
                            font.letterSpacing: root.s(1)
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

                // ── Sync & Delay Card ──
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: syncCol.implicitHeight + root.s(20)
                    radius: root.s(12)
                    color: Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity))
                    border.width: root.s(1)
                    border.color: Qt.alpha(Theme.surface1, 0.5)

                    ColumnLayout {
                        id: syncCol
                        anchors.fill: parent
                        anchors.margins: root.s(10)
                        spacing: root.s(6)

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                Layout.fillWidth: true
                                text: "SYNC & DELAY"
                                color: Theme.overlay2
                                font.family: Theme.fontMono
                                font.pixelSize: root.s(Typography.caption)
                                font.weight: Font.DemiBold
                                font.letterSpacing: root.s(1)
                            }

                            Text {
                                visible: root.delayMs > 0
                                text: "reset"
                                color: resetDelayMa.containsMouse ? Theme.text : Theme.blue
                                font.family: Theme.fontMono
                                font.pixelSize: root.s(Typography.caption)

                                MouseArea {
                                    id: resetDelayMa
                                    anchors.fill: parent
                                    anchors.margins: -root.s(4)
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.applyDelayMs(0)
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: root.s(10)

                            Text {
                                text: "Delay"
                                color: root.delayMs > 0 ? Theme.text : Theme.subtext0
                                font.family: Theme.fontMono
                                font.pixelSize: root.s(Typography.body)
                            }

                            VolSlider {
                                id: delaySlider
                                Layout.fillWidth: true
                                px: scaler.baseScale
                                value: root.delayMs / root.maxDelayMs
                                onMoved: (v) => root.delayMs = Math.round((v * root.maxDelayMs) / 10) * 10
                                onReleased: (v) => root.applyDelayMs(v * root.maxDelayMs)
                            }

                            Text {
                                Layout.preferredWidth: root.s(62)
                                horizontalAlignment: Text.AlignRight
                                text: root.delayMs + " ms"
                                color: root.delayMs > 0 ? Theme.blue : Theme.subtext0
                                font.family: Theme.fontMono
                                font.pixelSize: root.s(Typography.body)
                                font.weight: root.delayMs > 0 ? Font.DemiBold : Font.Normal
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: "Holds audio for late video (0 ms = off). Making live audio earlier isn't possible in PipeWire."
                            color: Theme.overlay1
                            font.family: Theme.fontMono
                            font.pixelSize: root.s(Typography.caption)
                        }
                    }
                }

                // ── Apps Playing Card ──
                Rectangle {
                    visible: root.apps.length > 0
                    Layout.fillWidth: true
                    implicitHeight: appsCol.implicitHeight + root.s(20)
                    radius: root.s(12)
                    color: Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity))
                    border.width: root.s(1)
                    border.color: Qt.alpha(Theme.surface1, 0.5)

                    ColumnLayout {
                        id: appsCol
                        anchors.fill: parent
                        anchors.margins: root.s(10)
                        spacing: root.s(4)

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

                // ── Media Players Card ──
                Rectangle {
                    visible: root.players.length > 0
                    Layout.fillWidth: true
                    implicitHeight: mediaCol.implicitHeight + root.s(20)
                    radius: root.s(12)
                    color: Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Math.max(0.35, Config.effectiveCardOpacity))
                    border.width: root.s(1)
                    border.color: Qt.alpha(Theme.surface1, 0.5)

                    ColumnLayout {
                        id: mediaCol
                        anchors.fill: parent
                        anchors.margins: root.s(10)
                        spacing: root.s(8)

                        Text {
                            text: "MEDIA"
                            color: Theme.overlay2
                            font.family: Theme.fontMono
                            font.pixelSize: root.s(Typography.caption)
                            font.weight: Font.DemiBold
                            font.letterSpacing: root.s(1)
                        }

                        Repeater {
                            model: root.players
                            delegate: ColumnLayout {
                                id: playerDelegate
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: root.s(4)

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: root.s(10)

                                    Text {
                                        Layout.fillWidth: true
                                        text: playerDelegate.modelData.name + "  ·  " + playerDelegate.modelData.status
                                        elide: Text.ElideRight
                                        color: Theme.text
                                        font.family: Theme.fontMono
                                        font.pixelSize: root.s(Typography.body)
                                        font.weight: Font.DemiBold
                                    }

                                    Repeater {
                                        model: [
                                            { label: "⏮", action: "previous" },
                                            { label: playerDelegate.modelData.status === "Playing" ? "⏸" : "▶", action: "play-pause" },
                                            { label: "⏭", action: "next" }
                                        ]
                                        delegate: Text {
                                            required property var modelData
                                            text: modelData.label
                                            color: btnMouse.containsMouse ? Theme.text : Theme.subtext0
                                            font.family: Theme.fontMono
                                            font.pixelSize: root.s(Typography.subheading)

                                            MouseArea {
                                                id: btnMouse
                                                anchors.fill: parent
                                                anchors.margins: -root.s(4)
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.playerAction(playerDelegate.modelData.name, modelData.action)
                                            }
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    visible: playerDelegate.modelData.title !== ""
                                    text: playerDelegate.modelData.title + (playerDelegate.modelData.artist ? "  —  " + playerDelegate.modelData.artist : "")
                                    elide: Text.ElideRight
                                    color: Theme.subtext1
                                    font.family: Theme.fontMono
                                    font.pixelSize: root.s(Typography.caption)
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: root.s(10)

                                    VolSlider {
                                        Layout.fillWidth: true
                                        px: scaler.baseScale
                                        value: playerDelegate.modelData.volume
                                        onMoved: (v) => root.playerVolume(playerDelegate.modelData.name, v)
                                        onReleased: (v) => root.playerVolume(playerDelegate.modelData.name, v)
                                    }

                                    Text {
                                        Layout.preferredWidth: root.s(48)
                                        horizontalAlignment: Text.AlignRight
                                        text: Math.round(playerDelegate.modelData.volume * 100) + "%"
                                        color: Theme.subtext0
                                        font.family: Theme.fontMono
                                        font.pixelSize: root.s(Typography.caption)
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
