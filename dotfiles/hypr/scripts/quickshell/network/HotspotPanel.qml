import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../"

// Hotspot tab. A compact card: status and switch, then rows that open small
// panels (credentials, connected devices, blocked devices). hotspot_ctl.sh does the work.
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

    property bool running: false
    property string savedName: ""
    property string savedPass: ""
    property string ip: ""
    property string band: ""
    property var clients: []
    property var blocked: []
    property string notice: ""
    property bool showPass: true
    property bool credsOpen: false
    property bool devicesOpen: false
    property bool blockedOpen: false

    readonly property bool nameDirty: nameField.text !== "" && nameField.text !== savedName
    readonly property bool passDirty: passField.text !== "" && passField.text !== savedPass

    function refresh() { statusProc.running = true; }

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
        panel.ip = d.ip || "";
        panel.band = d.band || "";
        // Fill the fields only when the user is not editing them.
        if (!nameField.activeFocus) nameField.text = d.ssid;
        if (!passField.activeFocus) passField.text = d.password;
        panel.clients = d.clients;
        panel.blocked = d.blocked;
    }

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

    // One row of the card: label, value, chevron. Tapping toggles its panel.
    component CardRow: Rectangle {
        id: row
        property string label: ""
        property string value: ""
        property bool open: false
        property bool show: true
        signal tapped()
        visible: show
        Layout.fillWidth: true
        Layout.preferredHeight: row.show ? panel.s(46) : 0
        radius: panel.s(12)
        color: rowMa.containsMouse ? panel.surface0 : "transparent"
        Behavior on color { ColorAnimation { duration: Motion.fadeMs } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: panel.s(14)
            anchors.rightMargin: panel.s(14)
            spacing: panel.s(10)
            Text {
                text: row.label
                color: panel.text
                font.pixelSize: panel.s(Typography.body)
            }
            Item { Layout.fillWidth: true }
            Text {
                text: row.value
                color: panel.subtext0
                elide: Text.ElideRight
                font.pixelSize: panel.s(Typography.small)
            }
            Text {
                text: row.open ? "⌃" : "⌄"
                color: panel.subtext0
                font.pixelSize: panel.s(Typography.body)
            }
        }
        MouseArea {
            id: rowMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.tapped()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: panel.s(10)

        // Header: name, status line, switch
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: panel.s(64)
            radius: panel.s(16)
            color: Qt.rgba(panel.surface0.r, panel.surface0.g, panel.surface0.b, 0.55)

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: panel.s(16)
                anchors.rightMargin: panel.s(16)
                spacing: panel.s(12)

                ColumnLayout {
                    spacing: 0
                    Text {
                        text: panel.savedName !== "" ? panel.savedName : "Hotspot"
                        color: panel.text
                        font.pixelSize: panel.s(Typography.title)
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: panel.running
                            ? ("ON · " + panel.clients.length + " device" + (panel.clients.length === 1 ? "" : "s"))
                            : "OFF"
                        color: panel.running ? panel.accent : panel.subtext0
                        font.pixelSize: panel.s(Typography.caption)
                        font.weight: Font.DemiBold
                    }
                }

                Item { Layout.fillWidth: true }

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
        }

        // Card rows
        CardRow {
            label: "Credentials"
            value: panel.savedName
            open: panel.credsOpen
            onTapped: panel.credsOpen = !panel.credsOpen
        }

        // Credentials box: compact, expands under its row.
        Item {
            id: credsBox
            Layout.fillWidth: true
            clip: true
            implicitHeight: panel.credsOpen ? credsCol.implicitHeight + panel.s(8) : 0
            Behavior on implicitHeight { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

            ColumnLayout {
                id: credsCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: panel.s(10)
                spacing: panel.s(8)

                Text {
                    text: "Network name"
                    color: panel.subtext0
                    font.pixelSize: panel.s(Typography.caption)
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: panel.s(8)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: panel.s(34)
                        radius: panel.s(10)
                        color: nameField.activeFocus ? panel.surface1 : panel.surface0
                        Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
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
                            onAccepted: if (panel.nameDirty) panel.act(["set-name", text])
                        }
                    }
                }

                Text {
                    text: "Password"
                    color: panel.subtext0
                    font.pixelSize: panel.s(Typography.caption)
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: panel.s(8)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: panel.s(34)
                        radius: panel.s(10)
                        color: passField.activeFocus ? panel.surface1 : panel.surface0
                        Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                        TextInput {
                            id: passField
                            anchors.fill: parent
                            anchors.leftMargin: panel.s(12)
                            anchors.rightMargin: panel.s(12)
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
                        MouseArea { anchors.fill: parent; anchors.margins: -panel.s(6); cursorShape: Qt.PointingHandCursor; onClicked: panel.showPass = !panel.showPass }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    Text {
                        visible: panel.nameDirty || panel.passDirty
                        text: "Save"
                        color: panel.accent
                        font.pixelSize: panel.s(Typography.small)
                        font.weight: Font.DemiBold
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -panel.s(6)
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (panel.nameDirty) panel.act(["set-name", nameField.text]);
                                else if (panel.passDirty) panel.act(["set-pass", passField.text]);
                            }
                        }
                    }
                }
            }
        }

        CardRow {
            label: "Connected devices"
            value: String(panel.clients.length)
            open: panel.devicesOpen
            onTapped: {
                panel.devicesOpen = !panel.devicesOpen;
                if (panel.devicesOpen) panel.refresh();
            }
        }

        Item {
            id: devicesBox
            Layout.fillWidth: true
            clip: true
            implicitHeight: panel.devicesOpen ? devicesCol.implicitHeight + panel.s(8) : 0
            Behavior on implicitHeight { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

            ColumnLayout {
                id: devicesCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: panel.s(10)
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
            }
        }

        CardRow {
            label: "Blocked devices"
            value: String(panel.blocked.length)
            open: panel.blockedOpen
            show: panel.blocked.length > 0
            onTapped: panel.blockedOpen = !panel.blockedOpen
        }

        Item {
            id: blockedBox
            Layout.fillWidth: true
            clip: true
            implicitHeight: panel.blockedOpen && panel.blocked.length > 0 ? blockedCol.implicitHeight + panel.s(8) : 0
            Behavior on implicitHeight { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

            ColumnLayout {
                id: blockedCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: panel.s(10)
                spacing: panel.s(8)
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
            visible: panel.notice !== ""
            text: panel.notice
            color: panel.subtext0
            elide: Text.ElideRight
            font.pixelSize: panel.s(Typography.caption)
        }
    }
}
