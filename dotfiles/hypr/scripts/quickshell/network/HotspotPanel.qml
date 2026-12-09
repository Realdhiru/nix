import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../"

// Hotspot tab. Core circle (tap to switch), live stats, credentials, devices.
// Same tinted cards and gradient core as the other tabs; hotspot_ctl.sh does the work.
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
    readonly property color primary: Theme.primary
    readonly property color red: Theme.red
    readonly property color card: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.10)
    readonly property string ctl: Quickshell.env("HOME") + "/.config/hypr/scripts/quickshell/network/hotspot_ctl.sh"

    property bool running: false
    property bool busy: false
    property string savedName: ""
    property string savedPass: ""
    property string ip: ""
    property string band: ""
    property var clients: []
    property var blocked: []
    property string notice: ""
    property bool showPass: false

    function refresh() { statusProc.running = true; }

    function act(args, okText) {
        actProc.okText = okText || "Saved";
        actProc.command = [panel.ctl].concat(args);
        actProc.running = true;
    }

    function applyStatus(txt) {
        let d;
        try { d = JSON.parse(txt); } catch (e) { panel.flash("Could not read hotspot status"); return; }
        panel.running = d.running;
        panel.savedName = d.ssid;
        panel.savedPass = d.password;
        panel.ip = d.ip || "";
        panel.band = d.band || "";
        if (!nameField.activeFocus) nameField.text = d.ssid;
        if (!passField.activeFocus) passField.text = d.password;
        panel.clients = d.clients;
        panel.blocked = d.blocked;
    }

    function flash(text) {
        panel.notice = text;
        noticeTimer.restart();
    }

    function commitName() {
        const v = nameField.text;
        if (v !== "" && v !== panel.savedName) panel.act(["set-name", v], panel.running ? "Restarting hotspot" : "Saved");
    }
    function commitPass() {
        const v = passField.text;
        if (v !== "" && v !== panel.savedPass) panel.act(["set-pass", v], panel.running ? "Restarting hotspot" : "Saved");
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
        property string okText: "Saved"
        stdout: StdioCollector { id: actOut }
        stderr: StdioCollector { id: actErr }
        onExited: function (code) {
            if (code === 0) panel.flash(okText);
            else panel.flash(actErr.text.trim() !== "" ? actErr.text.trim() : "Could not complete that");
            panel.refresh();
        }
    }

    Process {
        id: power
        stderr: StdioCollector { id: powerErr }
        onExited: function (code) {
            panel.busy = false;
            if (code !== 0) panel.flash(powerErr.text.trim() !== "" ? powerErr.text.trim() : "Hotspot did not start");
            panel.refresh();
        }
    }

    Process { id: copyProc }

    Timer {
        id: noticeTimer
        interval: 2600
        repeat: false
        onTriggered: panel.notice = ""
    }

    // Small text action: dim until hovered.
    component TextBtn: Text {
        id: btn
        property color base: panel.subtext0
        property color hot: panel.text
        signal clicked()
        color: btnMa.containsMouse ? hot : base
        font.pixelSize: panel.s(Typography.small)
        Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
        MouseArea {
            id: btnMa
            anchors.fill: parent
            anchors.margins: -panel.s(6)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
    }

    // Tinted card shared by every block below the core.
    component Card: Rectangle {
        Layout.fillWidth: true
        radius: panel.s(14)
        color: panel.card
    }

    // One editable line: label on the left, value, trailing actions.
    component FieldRow: Item {
        id: fr
        property string label: ""
        property alias field: input
        property alias trailing: trail.data
        Layout.fillWidth: true
        Layout.preferredHeight: panel.s(48)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: panel.s(16)
            anchors.rightMargin: panel.s(16)
            spacing: panel.s(12)
            Text {
                Layout.preferredWidth: panel.s(76)
                text: fr.label
                color: panel.subtext0
                font.pixelSize: panel.s(Typography.small)
            }
            TextInput {
                id: input
                Layout.fillWidth: true
                verticalAlignment: TextInput.AlignVCenter
                color: panel.text
                selectionColor: panel.surface1
                selectedTextColor: panel.text
                font.pixelSize: panel.s(Typography.body)
                clip: true
                selectByMouse: true
            }
            RowLayout { id: trail; spacing: panel.s(12) }
        }
    }

    Flickable {
        id: scroller
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: col
            width: scroller.width
            spacing: panel.s(12)

            // Core: tap to switch on or off
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: panel.s(168)

                Rectangle {
                    id: core
                    anchors.centerIn: parent
                    width: panel.s(150)
                    height: width
                    radius: width / 2
                    scale: coreMa.pressed ? 0.97 : 1.0
                    Behavior on scale { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop {
                            position: 0.0
                            color: panel.running ? Qt.lighter(panel.accent, 1.15) : Qt.rgba(panel.primary.r, panel.primary.g, panel.primary.b, 0.28)
                            Behavior on color { ColorAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                        }
                        GradientStop {
                            position: 1.0
                            color: panel.running ? panel.accent : Qt.rgba(panel.primary.r, panel.primary.g, panel.primary.b, 0.28)
                            Behavior on color { ColorAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                        }
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: panel.s(4)
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: String.fromCodePoint(0xF0003)
                            font.family: Theme.fontMono
                            font.pixelSize: panel.s(40)
                            color: panel.running ? Theme.on_accent : panel.text
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: panel.busy ? (panel.running ? "Stopping" : "Starting") : (panel.running ? "On" : "Off")
                            font.pixelSize: panel.s(Typography.body)
                            font.weight: Font.DemiBold
                            color: panel.running ? Theme.on_accent : panel.text
                        }
                    }

                    MouseArea {
                        id: coreMa
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        enabled: !panel.busy
                        onClicked: {
                            panel.busy = true;
                            power.command = ["systemctl", panel.running ? "stop" : "start", "wifi-hotspot.service"];
                            power.running = true;
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: panel.savedName !== "" ? panel.savedName : "Hotspot"
                color: panel.text
                elide: Text.ElideRight
                font.pixelSize: panel.s(Typography.title)
                font.weight: Font.DemiBold
            }
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: panel.running ? "Sharing this connection" : "Tap the circle to share this connection"
                color: panel.subtext0
                font.pixelSize: panel.s(Typography.small)
            }

            // Live stats
            RowLayout {
                Layout.fillWidth: true
                spacing: panel.s(10)
                Repeater {
                    model: [
                        { k: "Band", v: panel.running && panel.band !== "" ? panel.band : "-" },
                        { k: "Address", v: panel.running && panel.ip !== "" ? panel.ip : "-" },
                        { k: "Devices", v: String(panel.clients.length) }
                    ]
                    delegate: Card {
                        required property var modelData
                        Layout.preferredHeight: panel.s(54)
                        Layout.preferredWidth: 1
                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 0
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.k
                                color: panel.subtext0
                                font.pixelSize: panel.s(Typography.caption)
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.v
                                color: panel.text
                                font.pixelSize: panel.s(Typography.small)
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                }
            }

            // Credentials: Enter or leaving the field applies
            Card {
                Layout.preferredHeight: credCol.implicitHeight
                ColumnLayout {
                    id: credCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 0

                    FieldRow {
                        label: "Name"
                        Component.onCompleted: field.editingFinished.connect(panel.commitName)
                    }
                    FieldRow {
                        label: "Password"
                        field.font.family: Theme.fontMono
                        field.echoMode: panel.showPass ? TextInput.Normal : TextInput.Password
                        Component.onCompleted: field.editingFinished.connect(panel.commitPass)
                        trailing: [
                            TextBtn {
                                text: panel.showPass ? "Hide" : "Show"
                                onClicked: panel.showPass = !panel.showPass
                            },
                            TextBtn {
                                text: "Copy"
                                onClicked: {
                                    copyProc.command = ["wl-copy", panel.savedPass];
                                    copyProc.running = true;
                                    panel.flash("Password copied");
                                }
                            }
                        ]
                    }
                }
            }

            // Connected devices
            Text {
                Layout.leftMargin: panel.s(4)
                text: "Connected devices"
                color: panel.subtext0
                font.pixelSize: panel.s(Typography.caption)
            }
            Card {
                Layout.preferredHeight: devCol.implicitHeight + panel.s(8)
                ColumnLayout {
                    id: devCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: panel.s(4)
                    spacing: 0

                    Text {
                        visible: panel.clients.length === 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: panel.s(48)
                        verticalAlignment: Text.AlignVCenter
                        leftPadding: panel.s(16)
                        text: panel.running ? "No devices connected" : "Turn the hotspot on to see devices"
                        color: panel.subtext0
                        font.pixelSize: panel.s(Typography.small)
                    }
                    Repeater {
                        model: panel.clients
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: panel.s(52)
                            Layout.leftMargin: panel.s(16)
                            Layout.rightMargin: panel.s(16)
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
                                    text: (modelData.ip !== "" ? modelData.ip + "  " : "") + modelData.mac
                                    color: panel.subtext0
                                    elide: Text.ElideRight
                                    font.family: Theme.fontMono
                                    font.pixelSize: panel.s(Typography.caption)
                                }
                            }
                            TextBtn { text: "Disconnect"; onClicked: panel.act(["kick", modelData.mac], "Disconnected") }
                            TextBtn { text: "Block"; base: panel.red; hot: panel.red; opacity: 0.8; onClicked: panel.act(["block", modelData.mac], "Blocked") }
                        }
                    }
                }
            }

            // Blocked devices
            Text {
                visible: panel.blocked.length > 0
                Layout.leftMargin: panel.s(4)
                text: "Blocked"
                color: panel.subtext0
                font.pixelSize: panel.s(Typography.caption)
            }
            Card {
                visible: panel.blocked.length > 0
                Layout.preferredHeight: panel.blocked.length > 0 ? blockedCol.implicitHeight + panel.s(8) : 0
                ColumnLayout {
                    id: blockedCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: panel.s(4)
                    spacing: 0
                    Repeater {
                        model: panel.blocked
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: panel.s(44)
                            Layout.leftMargin: panel.s(16)
                            Layout.rightMargin: panel.s(16)
                            Text {
                                Layout.fillWidth: true
                                text: modelData
                                color: panel.subtext0
                                elide: Text.ElideRight
                                font.family: Theme.fontMono
                                font.pixelSize: panel.s(Typography.small)
                            }
                            TextBtn { text: "Unblock"; base: panel.accent; hot: panel.text; onClicked: panel.act(["unblock", modelData], "Unblocked") }
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.preferredHeight: panel.s(18)
                horizontalAlignment: Text.AlignHCenter
                text: panel.notice
                color: panel.subtext0
                elide: Text.ElideRight
                font.pixelSize: panel.s(Typography.caption)
            }
        }
    }
}
