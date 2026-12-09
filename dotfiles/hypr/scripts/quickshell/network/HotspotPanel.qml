import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../"

// Hotspot tab content, inside the network widget. Everything is inline: on/off,
// name, password, connected devices and blocked devices. hotspot_ctl.sh does the work.
Item {
    id: panel
    focus: true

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
    readonly property color base: Theme.base
    readonly property string ctl: Quickshell.env("HOME") + "/.config/hypr/scripts/quickshell/network/hotspot_ctl.sh"

    // State from hotspot_ctl.sh status
    property bool running: false
    property string savedName: ""
    property string savedPass: ""
    property var clients: []
    property var blocked: []
    property string notice: ""
    property bool showPass: true
    property bool devicesOpen: false
    property bool blockedOpen: false

    readonly property bool nameDirty: nameField.text !== savedName
    readonly property bool passDirty: passField.text !== savedPass

    function refresh() {
        statusProc.running = true;
    }

    function act(args) {
        actProc.command = [panel.ctl].concat(args);
        actProc.running = true;
    }

    function applyStatus(txt) {
        let d;
        try { d = JSON.parse(txt); } catch (e) { panel.notice = "Could not read hotspot status"; return; }
        panel.running = d.running;
        panel.savedName = d.ssid;
        panel.savedPass = d.password;
        // Keep what the user is typing; only fill the fields when they are untouched.
        if (!nameField.activeFocus && !nameDirtyLocal()) nameField.text = d.ssid;
        if (!passField.activeFocus && !passDirtyLocal()) passField.text = d.password;
        panel.clients = d.clients;
        panel.blocked = d.blocked;
    }
    function nameDirtyLocal() { return nameField.text !== "" && nameField.text !== panel.savedName; }
    function passDirtyLocal() { return passField.text !== "" && passField.text !== panel.savedPass; }

    function flash(text) {
        panel.notice = text;
        noticeTimer.restart();
    }

    Component.onCompleted: refresh()

    Process {
        id: statusProc
        command: [panel.ctl, "status"]
        stdout: StdioCollector { id: statusOut }
        onExited: function (code) {
            if (code === 0) panel.applyStatus(statusOut.text);
            else panel.flash("Hotspot status unavailable");
        }
    }

    Process {
        id: actProc
        stdout: StdioCollector { id: actOut }
        stderr: StdioCollector { id: actErr }
        onExited: function (code) {
            if (code === 0) panel.flash("Saved");
            else panel.flash(actErr.text.trim() !== "" ? actErr.text.trim() : "Could not complete that");
            panel.refresh();
        }
    }

    Process {
        id: power
        onExited: function () { panel.refresh(); }
    }

    Timer {
        id: noticeTimer
        interval: 2600
        repeat: false
        onTriggered: panel.notice = ""
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: panel.s(14)

        // Header: state and switch
        RowLayout {
            Layout.fillWidth: true
            spacing: panel.s(12)

            ColumnLayout {
                spacing: 0
                Text {
                    text: "Hotspot"
                    color: panel.text
                    font.pixelSize: panel.s(Typography.heading)
                    font.weight: Font.DemiBold
                }
                Text {
                    text: panel.running ? ("Sharing as " + panel.savedName) : "Off"
                    color: panel.running ? panel.accent : panel.subtext0
                    font.pixelSize: panel.s(Typography.small)
                }
            }

            Item { Layout.fillWidth: true }

            // Switch: a track with a knob that slides between off and on.
            Rectangle {
                id: track
                Layout.preferredWidth: panel.s(46)
                Layout.preferredHeight: panel.s(26)
                radius: height / 2
                color: panel.running ? panel.accent : panel.surface1
                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                Rectangle {
                    width: parent.height - panel.s(6)
                    height: width
                    radius: width / 2
                    y: panel.s(3)
                    x: panel.running ? parent.width - width - panel.s(3) : panel.s(3)
                    color: panel.running ? panel.base : panel.text
                    Behavior on x { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        power.command = ["systemctl", panel.running ? "stop" : "start", "wifi-hotspot.service"];
                        power.running = true;
                    }
                }
            }
        }

        // Network name
        Text {
            text: "Network name"
            color: panel.subtext0
            font.pixelSize: panel.s(Typography.caption)
            font.weight: Font.DemiBold
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: panel.s(10)

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: panel.s(38)
                radius: panel.s(12)
                color: nameField.activeFocus ? panel.surface1 : panel.surface0
                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.moveEasing } }

                TextInput {
                    id: nameField
                    anchors.fill: parent
                    anchors.leftMargin: panel.s(14)
                    anchors.rightMargin: panel.s(14)
                    verticalAlignment: TextInput.AlignVCenter
                    color: panel.text
                    selectionColor: panel.surface1
                    selectedTextColor: panel.text
                    font.pixelSize: panel.s(Typography.body)
                    clip: true
                    onAccepted: if (panel.nameDirty) panel.act(["set-name", text])
                }
            }

            Rectangle {
                Layout.preferredHeight: panel.s(38)
                Layout.preferredWidth: panel.s(76)
                radius: panel.s(12)
                color: panel.nameDirty ? panel.accent : panel.surface0
                opacity: panel.nameDirty ? 1 : 0.5
                Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }
                Text {
                    anchors.centerIn: parent
                    text: "Save"
                    color: panel.nameDirty ? panel.base : panel.subtext0
                    font.pixelSize: panel.s(Typography.small)
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: panel.nameDirty
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.act(["set-name", nameField.text])
                }
            }
        }

        // Password
        Text {
            text: "Password"
            color: panel.subtext0
            font.pixelSize: panel.s(Typography.caption)
            font.weight: Font.DemiBold
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: panel.s(10)

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: panel.s(38)
                radius: panel.s(12)
                color: passField.activeFocus ? panel.surface1 : panel.surface0
                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.moveEasing } }

                TextInput {
                    id: passField
                    anchors.fill: parent
                    anchors.leftMargin: panel.s(14)
                    anchors.rightMargin: panel.s(14)
                    verticalAlignment: TextInput.AlignVCenter
                    color: panel.text
                    selectionColor: panel.surface1
                    selectedTextColor: panel.text
                    font.family: Theme.fontMono
                    font.pixelSize: panel.s(Typography.body)
                    clip: true
                    echoMode: panel.showPass ? TextInput.Normal : TextInput.Password
                    onAccepted: if (panel.passDirty) panel.act(["set-pass", text])
                }
            }

            Text {
                text: panel.showPass ? "Hide" : "Show"
                color: panel.subtext0
                font.pixelSize: panel.s(Typography.small)
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -panel.s(6)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.showPass = !panel.showPass
                }
            }

            Rectangle {
                Layout.preferredHeight: panel.s(38)
                Layout.preferredWidth: panel.s(76)
                radius: panel.s(12)
                color: panel.passDirty ? panel.accent : panel.surface0
                opacity: panel.passDirty ? 1 : 0.5
                Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }
                Text {
                    anchors.centerIn: parent
                    text: "Save"
                    color: panel.passDirty ? panel.base : panel.subtext0
                    font.pixelSize: panel.s(Typography.small)
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: panel.passDirty
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.act(["set-pass", passField.text])
                }
            }
        }

        // Connected devices: a tap opens the list (fresh from hotspot_ctl) with actions per device.
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: panel.s(40)
            radius: panel.s(12)
            color: "transparent"

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: panel.s(4)
                anchors.rightMargin: panel.s(4)
                Text {
                    text: "Connected devices"
                    color: panel.text
                    font.pixelSize: panel.s(Typography.body)
                    font.weight: Font.DemiBold
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: panel.clients.length
                    color: panel.subtext0
                    font.pixelSize: panel.s(Typography.small)
                }
                Text {
                    text: panel.devicesOpen ? "⌃" : "⌄"
                    color: panel.subtext0
                    font.pixelSize: panel.s(Typography.body)
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    panel.devicesOpen = !panel.devicesOpen;
                    if (panel.devicesOpen) panel.refresh();
                }
            }
        }

        Item {
            id: devicesBox
            Layout.fillWidth: true
            clip: true
            implicitHeight: panel.devicesOpen ? devicesCol.implicitHeight : 0
            Behavior on implicitHeight { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

            ColumnLayout {
                id: devicesCol
                width: parent.width
                spacing: panel.s(8)

                Text {
                    visible: panel.clients.length === 0
                    text: panel.running ? "No devices connected" : "Turn the hotspot on to see devices"
                    color: panel.subtext0
                    font.pixelSize: panel.s(Typography.small)
                }

                Repeater {
                    model: panel.clients
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: panel.s(12)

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
                                font.pixelSize: panel.s(Typography.caption)
                            }
                        }
                        Text {
                            text: "Disconnect"
                            color: panel.text
                            font.pixelSize: panel.s(Typography.small)
                            MouseArea { anchors.fill: parent; anchors.margins: -panel.s(6); cursorShape: Qt.PointingHandCursor; onClicked: panel.act(["kick", modelData.mac]) }
                        }
                        Text {
                            text: "Block"
                            color: panel.red
                            font.pixelSize: panel.s(Typography.small)
                            MouseArea { anchors.fill: parent; anchors.margins: -panel.s(6); cursorShape: Qt.PointingHandCursor; onClicked: panel.act(["block", modelData.mac]) }
                        }
                    }
                }

                // Blocked devices, shown under the connected list
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: panel.s(34)
                    radius: panel.s(10)
                    color: "transparent"
                    visible: panel.blocked.length > 0
                    RowLayout {
                        anchors.fill: parent
                        Text {
                            text: "Blocked devices"
                            color: panel.subtext0
                            font.pixelSize: panel.s(Typography.small)
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: panel.blocked.length
                            color: panel.subtext0
                            font.pixelSize: panel.s(Typography.small)
                        }
                    }
                }
                Repeater {
                    model: panel.blocked
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            text: modelData
                            color: panel.subtext0
                            elide: Text.ElideRight
                            font.family: Theme.fontMono
                            font.pixelSize: panel.s(Typography.caption)
                        }
                        Text {
                            text: "Unblock"
                            color: panel.accent
                            font.pixelSize: panel.s(Typography.small)
                            MouseArea { anchors.fill: parent; anchors.margins: -panel.s(6); cursorShape: Qt.PointingHandCursor; onClicked: panel.act(["unblock", modelData]) }
                        }
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }

        Text {
            Layout.fillWidth: true
            text: panel.notice
            visible: panel.notice !== ""
            color: panel.text
            elide: Text.ElideRight
            font.pixelSize: panel.s(Typography.caption)
        }
    }
}
