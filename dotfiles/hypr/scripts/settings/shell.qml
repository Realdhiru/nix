import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Io
// Theme and Motion are symlinks to the shell components (Quickshell needs them inside the config folder).

// Settings window. Rows open the existing shell widgets through qs_manager.sh;
// a row never reimplements a control that a widget already owns.
ShellRoot {
    id: root

    Theme { id: theme }

    readonly property string manager: Quickshell.env("HOME") + "/.config/hypr/scripts/qs_manager.sh"

    // Each row: label, detail, and the widget name that qs_manager.sh toggles.
    readonly property var groups: [
        { name: "Devices", rows: [
            { label: "Display", detail: "Resolution, refresh rate and scale", widget: "monitors" },
            { label: "Sound", detail: "Output, input and volume", widget: "audio" },
            { label: "Bluetooth", detail: "Pair and manage devices", widget: "network" }
        ] },
        { name: "Connectivity", rows: [
            { label: "Wi-Fi and Ethernet", detail: "Networks and connections", widget: "network" }
        ] },
        { name: "Power", rows: [
            { label: "Battery and power", detail: "Charge, profile and power policy", widget: "battery" }
        ] },
        { name: "Appearance", rows: [
            { label: "Wallpaper", detail: "Choose wallpaper and palette source", widget: "wallpaper" },
            { label: "Night light", detail: "Warm colours after sunset", widget: "sunset" }
        ] },
        { name: "Productivity", rows: [
            { label: "Calendar and weather", detail: "Agenda and forecast", widget: "calendar" },
            { label: "Focus time", detail: "Time spent per window", widget: "focustime" },
            { label: "Clipboard", detail: "Clipboard history", widget: "clipboard" },
            { label: "Music", detail: "Playback and output route", widget: "music" }
        ] }
    ]

    property int selectedGroup: 0

    Process {
        id: opener
        property string widget: ""
        command: [root.manager, "toggle", widget]
    }

    function openWidget(name) {
        opener.widget = name;
        opener.command = [root.manager, "toggle", name];
        opener.running = true;
    }

    Window {
        id: win
        title: "Settings"
        width: 960
        height: 640
        visible: true
        color: theme.base

        Shortcut {
            sequence: "Escape"
            context: Qt.WindowShortcut
            onActivated: Qt.quit()
        }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Sidebar: categories
            Rectangle {
                Layout.preferredWidth: 220
                Layout.fillHeight: true
                color: theme.mantle

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 4

                    Text {
                        text: "Settings"
                        color: theme.text
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                        Layout.leftMargin: 8
                        Layout.bottomMargin: 12
                    }

                    Repeater {
                        model: root.groups
                        delegate: Rectangle {
                            required property int index
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            radius: 10
                            color: index === root.selectedGroup ? theme.surface0 : "transparent"
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs } }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                text: modelData.name
                                color: index === root.selectedGroup ? theme.text : theme.subtext0
                                font.pixelSize: 14
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.selectedGroup = index
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }

            // Content: rows of the selected category
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.margins: 24
                spacing: 8

                Text {
                    text: root.groups[root.selectedGroup].name
                    color: theme.text
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                    Layout.bottomMargin: 8
                }

                Repeater {
                    model: root.groups[root.selectedGroup].rows
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 64
                        radius: 12
                        color: rowArea.containsMouse ? theme.surface0 : theme.mantle
                        Behavior on color { ColorAnimation { duration: Motion.fadeMs } }

                        ColumnLayout {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 16
                            spacing: 2

                            Text {
                                text: modelData.label
                                color: theme.text
                                font.pixelSize: 15
                            }
                            Text {
                                text: modelData.detail
                                color: theme.subtext0
                                font.pixelSize: 12
                            }
                        }

                        Text {
                            anchors.right: parent.right
                            anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            text: "›"
                            color: theme.subtext1
                            font.pixelSize: 20
                        }

                        MouseArea {
                            id: rowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openWidget(modelData.widget)
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }
        }
    }
}
