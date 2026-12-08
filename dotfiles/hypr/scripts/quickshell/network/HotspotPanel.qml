import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../"

// Hotspot management page inside the network widget. Opened with M on the
// hotspot tab or Super+Shift+H. Every change goes through hotspot_ctl.sh.
Item {
    id: panel
    focus: true

    signal back()

    Scaler {
        id: scaler
        currentWidth: Screen.width
    }
    function s(val) { return scaler.s(val); }

    readonly property color text: Theme.text
    readonly property color subtext0: Theme.subtext0
    readonly property color surface0: Theme.surface0
    readonly property color surface1: Theme.surface1
    readonly property color accent: Theme.accent
    readonly property color red: Theme.red
    readonly property string ctlScript: Quickshell.env("HOME") + "/.config/hypr/scripts/quickshell/network/hotspot_ctl.sh"

    property bool running: false
    property string ssid: ""
    property string password: ""
    property var clients: []
    property var blocked: []
    property bool busy: false
    property string notice: ""
    property bool showPassword: false

    // Entrance: the page rises and fades in, the same motion as the widget's other pages.
    opacity: 0
    y: s(12)
    Component.onCompleted: {
        opacity = 1;
        y = 0;
        refresh();
        nameField.forceActiveFocus();
    }
    Behavior on opacity { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
    Behavior on y { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

    Keys.onEscapePressed: (event) => { panel.back(); event.accepted = true; }

    function refresh() {
        loader.command = [panel.ctlScript, "status"];
        loader.running = true;
    }

    function act(args) {
        if (panel.busy) return;
        panel.busy = true;
        actor.command = [panel.ctlScript].concat(args);
        actor.running = true;
    }

    function applyStatus(text) {
        let data;
        try {
            data = JSON.parse(text);
        } catch (e) {
            panel.notice = "Could not read hotspot status";
            return;
        }
        panel.running = data.running;
        panel.ssid = data.ssid;
        panel.password = data.password;
        panel.clients = data.clients;
        panel.blocked = data.blocked;
    }

    function showNotice(text) {
        panel.notice = text;
        noticeTimer.restart();
    }

    Process {
        id: loader
        stdout: StdioCollector { id: loadOut }
        onExited: function (code) {
            if (code === 0) panel.applyStatus(loadOut.text);
            else panel.showNotice("Hotspot status unavailable");
        }
    }

    Process {
        id: actor
        stdout: StdioCollector { id: actOut }
        stderr: StdioCollector { id: actErr }
        onExited: function (code) {
            panel.busy = false;
            if (code === 0) panel.showNotice("Saved");
            else {
                let msg = actErr.text.trim();
                panel.showNotice(msg !== "" ? msg : "Could not complete that");
            }
            panel.refresh();
        }
    }

    Timer {
        id: noticeTimer
        interval: 2600
        repeat: false
        onTriggered: panel.notice = ""
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: panel.s(18)
        spacing: panel.s(12)

        RowLayout {
            Layout.fillWidth: true
            spacing: panel.s(10)

            Text {
                text: "Back"
                color: panel.subtext0
                font.pixelSize: panel.s(Typography.body)
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -panel.s(6)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.back()
                }
            }

            Text {
                text: "Hotspot"
                color: panel.text
                font.pixelSize: panel.s(Typography.subheading)
                font.weight: Font.DemiBold
            }

            Item { Layout.fillWidth: true }

            Text {
                text: panel.running ? "On" : "Off"
                color: panel.running ? panel.accent : panel.subtext0
                font.pixelSize: panel.s(Typography.body)
            }

            Text {
                text: "Refresh"
                color: panel.subtext0
                font.pixelSize: panel.s(Typography.body)
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -panel.s(6)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.refresh()
                }
            }
        }

        Text {
            text: "Network name"
            color: panel.subtext0
            font.pixelSize: panel.s(Typography.small)
            font.weight: Font.DemiBold
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: panel.s(10)

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: panel.s(36)
                radius: panel.s(10)
                color: Qt.rgba(panel.surface0.r, panel.surface0.g, panel.surface0.b, 0.45)

                TextInput {
                    id: nameField
                    anchors.fill: parent
                    anchors.leftMargin: panel.s(12)
                    anchors.rightMargin: panel.s(12)
                    verticalAlignment: TextInput.AlignVCenter
                    color: panel.text
                    selectionColor: panel.surface1
                    selectedTextColor: panel.text
                    font.pixelSize: panel.s(Typography.body)
                    clip: true
                    text: panel.ssid
                    onAccepted: panel.act(["set-name", text])
                }
            }

            Text {
                text: "Save"
                color: panel.accent
                font.pixelSize: panel.s(Typography.body)
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -panel.s(6)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.act(["set-name", nameField.text])
                }
            }
        }

        Text {
            text: "Password"
            color: panel.subtext0
            font.pixelSize: panel.s(Typography.small)
            font.weight: Font.DemiBold
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: panel.s(10)

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: panel.s(36)
                radius: panel.s(10)
                color: Qt.rgba(panel.surface0.r, panel.surface0.g, panel.surface0.b, 0.45)

                TextInput {
                    id: passField
                    anchors.fill: parent
                    anchors.leftMargin: panel.s(12)
                    anchors.rightMargin: panel.s(12)
                    verticalAlignment: TextInput.AlignVCenter
                    color: panel.text
                    selectionColor: panel.surface1
                    selectedTextColor: panel.text
                    font.pixelSize: panel.s(Typography.body)
                    clip: true
                    echoMode: panel.showPassword ? TextInput.Normal : TextInput.Password
                    text: panel.password
                    onAccepted: panel.act(["set-pass", text])
                }
            }

            Text {
                text: panel.showPassword ? "Hide" : "Show"
                color: panel.subtext0
                font.pixelSize: panel.s(Typography.body)
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -panel.s(6)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.showPassword = !panel.showPassword
                }
            }

            Text {
                text: "Save"
                color: panel.accent
                font.pixelSize: panel.s(Typography.body)
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -panel.s(6)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.act(["set-pass", passField.text])
                }
            }
        }

        Text {
            text: "Connected devices  " + panel.clients.length
            color: panel.subtext0
            font.pixelSize: panel.s(Typography.small)
            font.weight: Font.DemiBold
            Layout.topMargin: panel.s(4)
        }

        Repeater {
            model: panel.clients
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: panel.s(10)

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    Text {
                        Layout.fillWidth: true
                        text: modelData.name !== "" ? modelData.name : modelData.mac
                        color: panel.text
                        elide: Text.ElideRight
                        font.pixelSize: panel.s(Typography.body)
                    }
                    Text {
                        Layout.fillWidth: true
                        text: (modelData.ip !== "" ? modelData.ip + "   " : "") + modelData.mac
                        color: panel.subtext0
                        elide: Text.ElideRight
                        font.family: Theme.fontMono
                        font.pixelSize: panel.s(Typography.small)
                    }
                }

                Text {
                    text: "Disconnect"
                    color: panel.subtext0
                    font.pixelSize: panel.s(Typography.small)
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -panel.s(6)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: panel.act(["kick", modelData.mac])
                    }
                }

                Text {
                    text: "Block"
                    color: panel.red
                    font.pixelSize: panel.s(Typography.small)
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -panel.s(6)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: panel.act(["block", modelData.mac])
                    }
                }
            }
        }

        Text {
            visible: panel.clients.length === 0
            text: panel.running ? "No devices connected" : "Turn the hotspot on to see devices"
            color: panel.subtext0
            font.pixelSize: panel.s(Typography.body)
        }

        Text {
            visible: panel.blocked.length > 0
            text: "Blocked devices  " + panel.blocked.length
            color: panel.subtext0
            font.pixelSize: panel.s(Typography.small)
            font.weight: Font.DemiBold
            Layout.topMargin: panel.s(4)
        }

        Repeater {
            model: panel.blocked
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: panel.s(10)

                Text {
                    Layout.fillWidth: true
                    text: modelData
                    color: panel.subtext0
                    font.family: Theme.fontMono
                    font.pixelSize: panel.s(Typography.small)
                }

                Text {
                    text: "Unblock"
                    color: panel.accent
                    font.pixelSize: panel.s(Typography.small)
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -panel.s(6)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: panel.act(["unblock", modelData])
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }

        Text {
            Layout.fillWidth: true
            text: panel.notice !== "" ? panel.notice : "Enter saves a field    Esc goes back"
            color: panel.notice !== "" ? panel.text : panel.subtext0
            elide: Text.ElideRight
            font.pixelSize: panel.s(Typography.small)
        }
    }
}
