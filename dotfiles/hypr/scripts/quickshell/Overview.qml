import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

// Niri-style workspace overview: one vertical card per workspace on each
// monitor, each card showing live previews of its windows at their real
// geometry. Toggled through IPC target "overview" (see overview.sh).
Scope {
    id: root
    property bool open: false
    property int tick: 0

    readonly property var refreshEvents: [
        "workspace", "createworkspace", "destroyworkspace", "moveworkspace",
        "openwindow", "closewindow", "movewindow", "movewindowv2",
        "changefloatingmode", "fullscreen", "activewindow"
    ]

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (root.refreshEvents.indexOf(event.name) !== -1) root.tick++;
        }
    }

    onOpenChanged: tick++

    IpcHandler {
        target: "overview"

        function toggle(): void { root.open = !root.open; }
        function open(): void { root.open = true; }
        function close(): void { root.open = false; }
    }

    Variants {
        model: Quickshell.screens

        delegate: Component {
            PanelWindow {
                id: win
                required property var modelData
                screen: modelData

                color: "transparent"
                anchors { top: true; bottom: true; left: true; right: true }
                exclusiveZone: -1
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.namespace: "qs-overview"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
                visible: root.open || content.opacity > 0.01

                Theme { id: mocha }

                readonly property var hm: Hyprland.monitorFor(win.screen)
                readonly property real cardW: Math.round(win.width * 0.38)
                readonly property real k: cardW / win.width
                readonly property real cardH: Math.round(win.height * k)

                readonly property var entries: {
                    root.tick;
                    if (!hm) return [];
                    const wss = Hyprland.workspaces.values;
                    const tls = Hyprland.toplevels.values;
                    let out = [];
                    for (let i = 0; i < wss.length; i++) {
                        const ws = wss[i];
                        if (!ws || ws.id <= 0 || !ws.monitor || ws.monitor.name !== hm.name) continue;
                        let tiles = [];
                        for (let j = 0; j < tls.length; j++) {
                            const t = tls[j];
                            if (!t || !t.wayland || !t.workspace || t.workspace.id !== ws.id) continue;
                            const ipc = t.lastIpcObject || {};
                            const at = ipc.at || [0, 0];
                            const sz = ipc.size || [0, 0];
                            tiles.push({
                                tl: t,
                                x: (at[0] - hm.x) * win.k,
                                y: (at[1] - hm.y) * win.k,
                                w: sz[0] * win.k,
                                h: sz[1] * win.k
                            });
                        }
                        out.push({
                            id: ws.id,
                            active: !!hm.activeWorkspace && hm.activeWorkspace.id === ws.id,
                            tiles: tiles
                        });
                    }
                    out.sort((a, b) => a.id - b.id);
                    return out;
                }

                Connections {
                    target: root
                    function onOpenChanged() {
                        if (root.open) keyCatcher.forceActiveFocus();
                    }
                }

                Item {
                    id: content
                    anchors.fill: parent
                    opacity: root.open ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing }
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: mocha.crust
                        opacity: 0.82
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.open = false
                    }

                    Item {
                        id: keyCatcher
                        anchors.fill: parent
                        focus: true
                        Keys.onEscapePressed: root.open = false
                    }

                    ListView {
                        id: list
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.topMargin: 48
                        anchors.bottomMargin: 48
                        width: win.cardW
                        spacing: 24
                        clip: true
                        model: win.entries

                        delegate: Item {
                            required property var modelData
                            width: list.width
                            height: win.cardH

                            Rectangle {
                                anchors.fill: parent
                                radius: 14
                                clip: true
                                color: modelData.active ? mocha.surface1 : mocha.surface0

                                Repeater {
                                    model: modelData.tiles
                                    delegate: Rectangle {
                                        required property var modelData
                                        x: modelData.x
                                        y: modelData.y
                                        width: modelData.w
                                        height: modelData.h
                                        radius: 6
                                        clip: true
                                        color: mocha.base

                                        ScreencopyView {
                                            id: preview
                                            anchors.fill: parent
                                            captureSource: modelData.tl.wayland
                                            live: true
                                            paintCursor: false
                                        }

                                        Text {
                                            visible: !preview.hasContent
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            text: modelData.tl.title
                                            color: mocha.subtext0
                                            font.family: mocha.fontMono
                                            font.pixelSize: 13
                                            elide: Text.ElideRight
                                            wrapMode: Text.NoWrap
                                        }
                                    }
                                }

                                Text {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.margins: 12
                                    text: modelData.id
                                    color: mocha.text
                                    font.family: mocha.fontMono
                                    font.pixelSize: 16
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        Hyprland.dispatch("workspace", String(modelData.id));
                                        root.open = false;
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
