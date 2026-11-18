import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import ".."

PanelWindow {
    id: quickNoteWindow

    WlrLayershell.namespace: "qs-quicknote-modal"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: isVisible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    NotesData { id: notesData }
    Theme { id: theme }

    property bool isVisible: false

    visible: isVisible || modalWrapper.opacity > 0.0

    function show() {
        isVisible = true;
        noteInput.text = "";
        noteInput.forceActiveFocus();
    }

    function hide() {
        isVisible = false;
        noteInput.text = "";
    }

    function toggle() {
        if (isVisible) {
            hide();
        } else {
            show();
        }
    }

    IpcHandler {
        target: "quicknote"
        function open() { quickNoteWindow.show(); }
        function close() { quickNoteWindow.hide(); }
        function toggle() { quickNoteWindow.toggle(); }
    }

    Shortcut {
        sequence: "Escape"
        enabled: quickNoteWindow.isVisible
        onActivated: quickNoteWindow.hide()
    }

    Item {
        id: modalWrapper
        anchors.fill: parent
        opacity: quickNoteWindow.isVisible ? 1.0 : 0.0

        Behavior on opacity {
            NumberAnimation {
                duration: Motion.fadeMs
                easing.type: Motion.fadeEasing
            }
        }

        // Click outside scrim dismisses
        MouseArea {
            anchors.fill: parent
            onClicked: quickNoteWindow.hide()
        }

        // Floating Torn Slip Card
        Rectangle {
            id: card
            width: 380
            height: 175
            anchors.centerIn: parent
            radius: 4
            clip: true

            color: theme.isLightMode 
                ? Qt.tint("#fbf6ea", Qt.rgba(theme.yellow.r, theme.yellow.g, theme.yellow.b, 0.08))
                : Qt.tint(theme.surface0, Qt.rgba(theme.yellow.r, theme.yellow.g, theme.yellow.b, 0.04))

            border.color: theme.isLightMode 
                ? Qt.rgba(theme.overlay0.r, theme.overlay0.g, theme.overlay0.b, 0.35)
                : Qt.rgba(theme.surface2.r, theme.surface2.g, theme.surface2.b, 0.50)
            border.width: 1

            scale: quickNoteWindow.isVisible ? 1.0 : 0.94
            Behavior on scale {
                NumberAnimation {
                    duration: Motion.enterMs
                    easing.type: Motion.enterEasing
                }
            }

            // Stop click bubbling
            MouseArea {
                anchors.fill: parent
            }

            // Soft Drop Shadow
            Rectangle {
                anchors.fill: parent
                anchors.margins: -4
                y: 6
                radius: parent.radius + 2
                color: "#000000"
                opacity: theme.isLightMode ? 0.22 : 0.50
                z: -1
            }

            // Ragged Torn Top Edge
            Row {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 5
                clip: true

                Repeater {
                    model: Math.ceil(card.width / 14) + 1
                    Rectangle {
                        width: 14
                        height: 7
                        rotation: 45
                        y: -4
                        color: theme.isLightMode ? "#ebdcc2" : theme.surface1
                        opacity: 0.75
                    }
                }
            }

            // Forged Nail at top center
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 4
                width: 14
                height: 14

                Rectangle {
                    width: 9
                    height: 9
                    radius: 2
                    rotation: 12
                    anchors.centerIn: parent
                    color: theme.isLightMode ? "#2a221b" : theme.surface2
                    border.color: theme.isLightMode ? "#42372d" : theme.surface1
                    border.width: 1

                    Rectangle {
                        width: 2.5
                        height: 2.5
                        radius: 1
                        color: "#8a7b73"
                        opacity: 0.70
                        x: 1.5
                        y: 1.5
                    }
                }
            }

            // Header Bar
            Item {
                id: cardHeader
                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                }
                height: 38

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 14
                        rightMargin: 12
                    }

                    Text {
                        text: "Inscribe Note"
                        font.family: theme.fontUi
                        font.pixelSize: 12
                        font.bold: true
                        color: theme.isLightMode ? "#28170c" : theme.text
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        width: 16
                        height: 16
                        radius: 8
                        color: closeBtnMouse.containsMouse 
                            ? (theme.isLightMode ? "#ebdcc2" : theme.surface1)
                            : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            font.pixelSize: 9
                            color: theme.isLightMode ? "#471818" : theme.subtext0
                        }

                        MouseArea {
                            id: closeBtnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: quickNoteWindow.hide()
                        }
                    }
                }

                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 1
                    color: theme.isLightMode 
                        ? Qt.rgba(theme.overlay0.r, theme.overlay0.g, theme.overlay0.b, 0.15)
                        : Qt.rgba(theme.surface1.r, theme.surface1.g, theme.surface1.b, 0.35)
                }
            }

            // Inscription Input Field
            Rectangle {
                id: inputWrapper
                anchors {
                    top: cardHeader.bottom
                    bottom: cardFooter.top
                    left: parent.left
                    right: parent.right
                    margins: 10
                }
                radius: 4
                color: theme.isLightMode ? "#fffdf8" : theme.mantle
                border.color: theme.isLightMode 
                    ? Qt.rgba(theme.overlay0.r, theme.overlay0.g, theme.overlay0.b, 0.22)
                    : Qt.rgba(theme.surface1.r, theme.surface1.g, theme.surface1.b, 0.40)
                border.width: 1

                TextInput {
                    id: noteInput
                    anchors.fill: parent
                    anchors.margins: 8
                    font.family: theme.fontUi
                    font.pixelSize: 12
                    color: theme.isLightMode ? "#24170f" : theme.text
                    selectByMouse: true

                    Text {
                        anchors.fill: parent
                        visible: !noteInput.text && !noteInput.activeFocus
                        text: "Inscribe your thought here..."
                        font.family: theme.fontUi
                        font.pixelSize: 12
                        font.italic: true
                        color: theme.isLightMode ? "#8c7965" : theme.overlay0
                    }

                    onAccepted: {
                        if (text.trim().length > 0) {
                            notesData.addNote(text.trim());
                            quickNoteWindow.hide();
                        }
                    }

                    Keys.onEscapePressed: {
                        quickNoteWindow.hide();
                    }
                }
            }

            // Footer
            Item {
                id: cardFooter
                anchors {
                    bottom: parent.bottom
                    left: parent.left
                    right: parent.right
                }
                height: 28

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 12
                        rightMargin: 12
                    }

                    Text {
                        text: "↵ Enter to pin • Esc to cancel"
                        font.family: theme.fontMono
                        font.pixelSize: 9
                        color: theme.isLightMode ? "#6b543f" : theme.subtext1
                        Layout.fillWidth: true
                    }
                }
            }
        }
    }
}
