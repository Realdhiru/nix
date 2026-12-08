import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../"

// Hotspot settings: name, password, connected devices, blocked devices.
// Every change goes through hotspot_ctl.sh; the widget only shows what it returns.
FocusScope {
    id: root
    focus: true

    property real layoutWidth: 560
    property real layoutHeight: 640
    width: layoutWidth
    height: layoutHeight

    Scaler {
        id: scaler
        currentWidth: Screen.width
    }
    function s(val) { return scaler.s(val); }

    Theme { id: _theme }
    readonly property color base: _theme.base
    readonly property color crust: _theme.crust
    readonly property color surface0: _theme.surface0
    readonly property color surface1: _theme.surface1
    readonly property color text: _theme.text
    readonly property color subtext0: _theme.subtext0
    readonly property color overlay0: _theme.overlay0
    readonly property color accent: _theme.accent
    readonly property color red: _theme.red

    readonly property string ctlScript: Quickshell.env("HOME") + "/.config/hypr/scripts/quickshell/network/hotspot_ctl.sh"

    property bool running: false
    property string ssid: ""
    property string password: ""
    property var clients: []
    property var blocked: []
    property bool busy: false
    property string notice: ""
    property bool showPassword: false

    function refresh() {
        loader.command = [root.ctlScript, "status"];
        loader.running = true;
    }

    function act(args) {
        if (root.busy) return;
        root.busy = true;
        actor.command = [root.ctlScript].concat(args);
        actor.running = true;
    }

    function applyStatus(text) {
        let data;
        try {
            data = JSON.parse(text);
        } catch (e) {
            root.notice = "Could not read hotspot status";
            return;
        }
        root.running = data.running;
        root.ssid = data.ssid;
        root.password = data.password;
        root.clients = data.clients;
        root.blocked = data.blocked;
    }

    function showNotice(text) {
        root.notice = text;
        noticeTimer.restart();
    }

    Component.onCompleted: {
        root.refresh();
        nameField.forceActiveFocus();
    }

    Process {
        id: loader
        stdout: StdioCollector {
            id: loadOut
        }
        onExited: function (code) {
            if (code === 0) root.applyStatus(loadOut.text);
            else root.showNotice("Hotspot status unavailable");
        }
    }

    Process {
        id: actor
        stdout: StdioCollector {
            id: actOut
        }
        stderr: StdioCollector {
            id: actErr
        }
        onExited: function (code) {
            root.busy = false;
            if (code === 0) {
                root.showNotice("Saved");
            } else {
                let msg = actErr.text.trim();
                root.showNotice(msg !== "" ? msg : "Could not complete that");
            }
            root.refresh();
        }
    }

    Timer {
        id: noticeTimer
        interval: 2600
        repeat: false
        onTriggered: root.notice = ""
    }

    Rectangle {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: Math.min(parent.height, contentCol.implicitHeight + root.s(32))
        radius: root.s(14)
        color: Qt.rgba(root.base.r, root.base.g, root.base.b, Config.effectivePopupOpacity)
        border.color: Config.effectiveBorderColor
        border.width: Config.effectiveBorderWidth
        clip: true

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Qt.rgba(root.crust.r, root.crust.g, root.crust.b, Config.antiBleedOpacity)
            z: -1
        }

        ColumnLayout {
            id: contentCol
            anchors.fill: parent
            anchors.margins: root.s(16)
            spacing: root.s(12)

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: root.s(10)

                Text {
                    text: "Hotspot"
                    color: root.text
                    font.pixelSize: root.s(20)
                    font.weight: Font.DemiBold
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: root.running ? "On" : "Off"
                    color: root.running ? root.accent : root.subtext0
                    font.pixelSize: root.s(13)
                }

                Text {
                    text: "Refresh"
                    color: root.subtext0
                    font.pixelSize: root.s(13)
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -root.s(4)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.refresh()
                    }
                }
            }

            // Network name
            Text {
                text: "Network name"
                color: root.subtext0
                font.pixelSize: root.s(11)
                font.weight: Font.DemiBold
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: root.s(8)

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.s(36)
                    radius: root.s(10)
                    color: Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.45)

                    TextInput {
                        id: nameField
                        anchors.fill: parent
                        anchors.leftMargin: root.s(12)
                        anchors.rightMargin: root.s(12)
                        verticalAlignment: TextInput.AlignVCenter
                        color: root.text
                        selectionColor: root.surface1
                        selectedTextColor: root.text
                        font.pixelSize: root.s(14)
                        clip: true
                        text: root.ssid
                        onAccepted: root.act(["set-name", text])
                    }
                }

                Text {
                    text: "Save"
                    color: root.accent
                    font.pixelSize: root.s(13)
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -root.s(6)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.act(["set-name", nameField.text])
                    }
                }
            }

            // Password
            Text {
                text: "Password"
                color: root.subtext0
                font.pixelSize: root.s(11)
                font.weight: Font.DemiBold
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: root.s(8)

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.s(36)
                    radius: root.s(10)
                    color: Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.45)

                    TextInput {
                        id: passField
                        anchors.fill: parent
                        anchors.leftMargin: root.s(12)
                        anchors.rightMargin: root.s(12)
                        verticalAlignment: TextInput.AlignVCenter
                        color: root.text
                        selectionColor: root.surface1
                        selectedTextColor: root.text
                        font.pixelSize: root.s(14)
                        clip: true
                        echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                        text: root.password
                        onAccepted: root.act(["set-pass", text])
                    }
                }

                Text {
                    text: root.showPassword ? "Hide" : "Show"
                    color: root.subtext0
                    font.pixelSize: root.s(13)
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -root.s(6)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.showPassword = !root.showPassword
                    }
                }

                Text {
                    text: "Save"
                    color: root.accent
                    font.pixelSize: root.s(13)
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -root.s(6)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.act(["set-pass", passField.text])
                    }
                }
            }

            // Devices
            Text {
                text: "Connected devices  " + root.clients.length
                color: root.subtext0
                font.pixelSize: root.s(11)
                font.weight: Font.DemiBold
                Layout.topMargin: root.s(4)
            }

            Repeater {
                model: root.clients
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: root.s(10)

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        Text {
                            Layout.fillWidth: true
                            text: modelData.name !== "" ? modelData.name : modelData.mac
                            color: root.text
                            elide: Text.ElideRight
                            font.pixelSize: root.s(13)
                        }
                        Text {
                            Layout.fillWidth: true
                            text: (modelData.ip !== "" ? modelData.ip + "   " : "") + modelData.mac
                            color: root.subtext0
                            elide: Text.ElideRight
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: root.s(11)
                        }
                    }

                    Text {
                        text: "Disconnect"
                        color: root.subtext0
                        font.pixelSize: root.s(12)
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -root.s(6)
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.act(["kick", modelData.mac])
                        }
                    }

                    Text {
                        text: "Block"
                        color: root.red
                        font.pixelSize: root.s(12)
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -root.s(6)
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.act(["block", modelData.mac])
                        }
                    }
                }
            }

            Text {
                visible: root.clients.length === 0
                text: root.running ? "No devices connected" : "Turn the hotspot on to see devices"
                color: root.subtext0
                font.pixelSize: root.s(13)
            }

            // Blocked devices
            Text {
                visible: root.blocked.length > 0
                text: "Blocked devices  " + root.blocked.length
                color: root.subtext0
                font.pixelSize: root.s(11)
                font.weight: Font.DemiBold
                Layout.topMargin: root.s(4)
            }

            Repeater {
                model: root.blocked
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: root.s(10)

                    Text {
                        Layout.fillWidth: true
                        text: modelData
                        color: root.subtext0
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: root.s(12)
                    }

                    Text {
                        text: "Unblock"
                        color: root.accent
                        font.pixelSize: root.s(12)
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -root.s(6)
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.act(["unblock", modelData])
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                text: root.notice !== "" ? root.notice : "Enter saves a field    Esc closes"
                color: root.notice !== "" ? root.text : root.subtext0
                elide: Text.ElideRight
                font.pixelSize: root.s(11)
            }
        }
    }
}
