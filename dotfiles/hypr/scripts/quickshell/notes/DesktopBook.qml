import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import ".."

Variants {
    id: bookVariants
    model: Quickshell.screens

    delegate: Component {
        PanelWindow {
            id: bookWindow
            required property var modelData
            screen: modelData

            WlrLayershell.namespace: "qs-desktop-notes"
            WlrLayershell.layer: WlrLayer.Bottom
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            mask: Region { item: paperSheet }

            NotesData { id: notesData }
            Theme { id: theme }

            IpcHandler {
                target: "desktopnotes"
                function toggle() { notesData.toggleVisible(); }
                function next() { notesData.nextPage(); }
                function prev() { notesData.prevPage(); }
                function reload() { notesData.Component.onCompleted(); }
            }

            // Boundary constraints ensuring notes never overlap system bars
            readonly property real barClearanceLeft: (Config.topBarPosition === "left" && Config.topBarVisible) ? 58 : 18
            readonly property real barClearanceTop: (Config.topBarPosition !== "left" && Config.topBarVisible) ? 58 : 18
            readonly property real maxX: Math.max(barClearanceLeft, bookWindow.screen.width - paperSheet.width - 18)
            readonly property real maxY: Math.max(barClearanceTop, bookWindow.screen.height - paperSheet.height - 18)

            // -----------------------------------------------------------------
            // Pinned Torn-Page Desk Sheet
            // -----------------------------------------------------------------
            Item {
                id: paperSheet

                // Local geometry properties decoupled from live file-reloads during dragging
                property real posX: {
                    if (notesData.posX >= 0 && notesData.posX <= maxX) {
                        return Math.max(barClearanceLeft, notesData.posX);
                    }
                    return Math.max(barClearanceLeft, bookWindow.screen.width - width - 36);
                }
                property real posY: {
                    if (notesData.posY >= 0 && notesData.posY <= maxY) {
                        return Math.max(barClearanceTop, notesData.posY);
                    }
                    return barClearanceTop + 14;
                }

                x: posX
                y: posY
                width: Math.max(270, Math.min(480, notesData.noteWidth > 0 ? notesData.noteWidth : 330))
                height: Math.max(280, Math.min(620, notesData.noteHeight > 0 ? notesData.noteHeight : 420))

                visible: notesData.isBookVisible
                opacity: visible ? 1.0 : 0.0

                Behavior on opacity {
                    NumberAnimation {
                        duration: Motion.fadeMs
                        easing.type: Motion.fadeEasing
                    }
                }

                // -------------------------------------------------------------
                // Collected Bundles Underneath (Stacked Torn Pages)
                // -------------------------------------------------------------
                // Deepest Under-Sheet (Rotated -3.5 deg)
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 4
                    x: -6
                    y: 4
                    rotation: -3.5
                    radius: 4
                    visible: notesData.totalPages >= 2
                    color: theme.isLightMode ? "#e3d3b6" : theme.crust
                    border.color: theme.isLightMode ? "#c7b494" : theme.surface1
                    border.width: 1
                    opacity: 0.70
                    z: -2
                }

                // Middle Under-Sheet (Rotated +2.2 deg)
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    x: 5
                    y: 3
                    rotation: 2.2
                    radius: 4
                    visible: notesData.totalPages >= 1
                    color: theme.isLightMode ? "#eee0c8" : theme.mantle
                    border.color: theme.isLightMode ? "#d4c3a7" : theme.surface2
                    border.width: 1
                    opacity: 0.85
                    z: -1
                }

                // Soft Ambient Wall Drop Shadow
                Rectangle {
                    anchors.fill: mainPaper
                    anchors.margins: -4
                    y: 6
                    radius: mainPaper.radius + 2
                    color: "#000000"
                    opacity: theme.isLightMode ? 0.18 : 0.45
                    z: -1
                }

                // -------------------------------------------------------------
                // Active Front Torn-Page Canvas
                // -------------------------------------------------------------
                Rectangle {
                    id: mainPaper
                    anchors.fill: parent
                    radius: 4
                    clip: true

                    color: theme.isLightMode 
                        ? Qt.tint("#fbf6ea", Qt.rgba(theme.yellow.r, theme.yellow.g, theme.yellow.b, 0.08))
                        : Qt.tint(theme.surface0, Qt.rgba(theme.yellow.r, theme.yellow.g, theme.yellow.b, 0.04))

                    border.color: theme.isLightMode 
                        ? Qt.rgba(theme.overlay0.r, theme.overlay0.g, theme.overlay0.b, 0.28)
                        : Qt.rgba(theme.surface2.r, theme.surface2.g, theme.surface2.b, 0.45)
                    border.width: 1

                    // ---------------------------------------------------------
                    // Ragged / Torn Perforated Top Edge
                    // ---------------------------------------------------------
                    Row {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 6
                        clip: true

                        Repeater {
                            model: Math.ceil(mainPaper.width / 14) + 1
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

                    // Subtle horizontal ruled lines
                    Column {
                        anchors.fill: parent
                        anchors.topMargin: 52
                        spacing: 27

                        Repeater {
                            model: 22
                            Rectangle {
                                width: mainPaper.width
                                height: 1
                                color: theme.isLightMode 
                                    ? Qt.rgba(theme.overlay0.r, theme.overlay0.g, theme.overlay0.b, 0.12)
                                    : Qt.rgba(theme.surface1.r, theme.surface1.g, theme.surface1.b, 0.32)
                            }
                        }
                    }

                    // Vertical rose margin line
                    Rectangle {
                        x: 28
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 1
                        color: theme.isLightMode 
                            ? Qt.rgba(theme.red.r, theme.red.g, theme.red.b, 0.35)
                            : Qt.rgba(theme.peach.r, theme.peach.g, theme.peach.b, 0.22)
                    }

                    // ---------------------------------------------------------
                    // Header Bar (Window Drag Area & Controls)
                    // ---------------------------------------------------------
                    Item {
                        id: headerArea
                        anchors {
                            top: parent.top
                            left: parent.left
                            right: parent.right
                        }
                        height: 48

                        // Drag Area across header
                        MouseArea {
                            id: dragArea
                            anchors.fill: parent
                            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            drag.target: paperSheet
                            drag.minimumX: bookWindow.barClearanceLeft
                            drag.maximumX: bookWindow.maxX
                            drag.minimumY: bookWindow.barClearanceTop
                            drag.maximumY: bookWindow.maxY

                            onReleased: {
                                notesData.setGeom(paperSheet.x, paperSheet.y, paperSheet.width, paperSheet.height);
                            }
                        }

                        // Title & Date
                        RowLayout {
                            anchors {
                                left: parent.left
                                leftMargin: 36
                                right: headerButtons.left
                                rightMargin: 6
                                verticalCenter: parent.verticalCenter
                            }
                            spacing: 6

                            TextInput {
                                id: titleInput
                                Layout.fillWidth: true
                                text: notesData.activePage ? notesData.activePage.title : "Desk Scrapbook"
                                font.family: theme.fontUi
                                font.pixelSize: 13
                                font.bold: true
                                color: theme.isLightMode ? "#28170c" : theme.text
                                selectByMouse: true
                                onAccepted: {
                                    notesData.setTitle(titleInput.text);
                                    focus = false;
                                }
                            }
                        }

                        // Action Controls (Page flip, Add, Close)
                        RowLayout {
                            id: headerButtons
                            anchors {
                                right: parent.right
                                rightMargin: 8
                                verticalCenter: parent.verticalCenter
                            }
                            spacing: 2

                            // Prev Page
                            Rectangle {
                                width: 18
                                height: 18
                                radius: 3
                                color: prevMouse.containsMouse ? (theme.isLightMode ? "#ebdcc2" : theme.surface1) : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "◀"
                                    font.pixelSize: 8
                                    color: theme.isLightMode ? "#3a2517" : theme.subtext0
                                }

                                MouseArea {
                                    id: prevMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: notesData.prevPage()
                                }
                            }

                            // Page Counter
                            Text {
                                text: (notesData.activePageIndex + 1) + "/" + notesData.totalPages
                                font.family: theme.fontMono
                                font.pixelSize: 9
                                font.bold: true
                                color: theme.isLightMode ? "#4a3220" : theme.subtext0
                            }

                            // Next Page
                            Rectangle {
                                width: 18
                                height: 18
                                radius: 3
                                color: nextMouse.containsMouse ? (theme.isLightMode ? "#ebdcc2" : theme.surface1) : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "▶"
                                    font.pixelSize: 8
                                    color: theme.isLightMode ? "#3a2517" : theme.subtext0
                                }

                                MouseArea {
                                    id: nextMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: notesData.nextPage()
                                }
                            }

                            // Quick Add Inscription (+)
                            Rectangle {
                                width: 18
                                height: 18
                                radius: 3
                                color: addMouse.containsMouse ? (theme.isLightMode ? "#ebdcc2" : theme.surface1) : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "✚"
                                    font.pixelSize: 9
                                    color: theme.isLightMode ? "#3a2517" : theme.subtext0
                                }

                                MouseArea {
                                    id: addMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        let p = Qt.createQmlObject('import Quickshell.Io; Process {}', bookWindow);
                                        p.command = ["quickshell", "ipc", "-p", Quickshell.env("HOME") + "/.config/hypr/scripts/quickshell/Shell.qml", "call", "quicknote", "open"];
                                        p.running = true;
                                    }
                                }
                            }

                            // Close / Hide Button (✕)
                            Rectangle {
                                width: 18
                                height: 18
                                radius: 3
                                color: closeMouse.containsMouse ? (theme.isLightMode ? "#e0bebe" : theme.surface1) : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "✕"
                                    font.pixelSize: 9
                                    color: theme.isLightMode ? "#5a1d1d" : theme.red
                                }

                                MouseArea {
                                    id: closeMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: notesData.toggleVisible()
                                }
                            }
                        }
                    }

                    // ---------------------------------------------------------
                    // Note Entries (Pure Notes — No Checkboxes)
                    // ---------------------------------------------------------
                    ListView {
                        id: itemsView
                        anchors {
                            top: headerArea.bottom
                            bottom: parent.bottom
                            left: parent.left
                            right: parent.right
                            bottomMargin: 16
                        }
                        clip: true
                        spacing: 3
                        model: notesData.activeItems

                        delegate: Item {
                            id: itemDelegate
                            required property var modelData
                            width: itemsView.width
                            height: Math.max(24, noteText.implicitHeight + 4)

                            Rectangle {
                                id: hoverPill
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                radius: 3
                                color: theme.isLightMode ? "#eedfc7" : theme.surface1
                                opacity: itemMouse.containsMouse ? 0.35 : 0.0

                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Motion.fadeMs
                                        easing.type: Motion.fadeEasing
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8

                                // Bullet Marker (Ink Dot / Diamond)
                                Text {
                                    text: "•"
                                    font.pixelSize: 12
                                    color: theme.isLightMode ? "#7d5d3b" : theme.primary
                                }

                                // Note Content Text
                                Text {
                                    id: noteText
                                    Layout.fillWidth: true
                                    text: modelData.text || ""
                                    font.family: theme.fontUi
                                    font.pixelSize: 12
                                    color: theme.isLightMode ? "#24170f" : theme.text
                                    wrapMode: Text.Wrap

                                    MouseArea {
                                        anchors.fill: parent
                                        onDoubleClicked: {
                                            inlineEditor.visible = true;
                                            noteText.visible = false;
                                            inlineEditor.focus = true;
                                        }
                                    }
                                }

                                // Inline Text Editor
                                TextInput {
                                    id: inlineEditor
                                    Layout.fillWidth: true
                                    visible: false
                                    text: modelData.text || ""
                                    font.family: theme.fontUi
                                    font.pixelSize: 12
                                    color: theme.isLightMode ? "#24170f" : theme.text
                                    selectByMouse: true
                                    onAccepted: {
                                        notesData.editItem(modelData.id, inlineEditor.text);
                                        inlineEditor.visible = false;
                                        noteText.visible = true;
                                    }
                                    Keys.onEscapePressed: {
                                        inlineEditor.visible = false;
                                        noteText.visible = true;
                                    }
                                }

                                // Delete note button (Visible on hover)
                                Rectangle {
                                    width: 14
                                    height: 14
                                    radius: 7
                                    visible: itemMouse.containsMouse
                                    color: delChipMouse.containsMouse 
                                        ? (theme.isLightMode ? "#cf8686" : theme.red)
                                        : (theme.isLightMode ? "#dfbcbc" : theme.surface2)

                                    Text {
                                        anchors.centerIn: parent
                                        text: "×"
                                        font.pixelSize: 10
                                        font.bold: true
                                        color: theme.isLightMode ? "#471818" : theme.crust
                                    }

                                    MouseArea {
                                        id: delChipMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: notesData.deleteItem(modelData.id)
                                    }
                                }
                            }

                            MouseArea {
                                id: itemMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                propagateComposedEvents: true
                            }
                        }
                    }

                    // ---------------------------------------------------------
                    // Curled Dog-Ear Corner & Resize Handle (Bottom-Right)
                    // ---------------------------------------------------------
                    Item {
                        id: resizeCorner
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        width: 18
                        height: 18

                        Rectangle {
                            anchors.bottom: parent.bottom
                            anchors.right: parent.right
                            width: 14
                            height: 14
                            color: theme.isLightMode ? "#ded1ba" : theme.surface2
                            rotation: 45
                            x: 7
                            y: 7
                        }

                        MouseArea {
                            id: resizeArea
                            anchors.fill: parent
                            cursorShape: Qt.SizeFDiagCursor
                            property real startMouseX: 0
                            property real startMouseY: 0
                            property real startW: 0
                            property real startH: 0

                            onPressed: function(mouse) {
                                startMouseX = mouse.x;
                                startMouseY = mouse.y;
                                startW = paperSheet.width;
                                startH = paperSheet.height;
                            }

                            onPositionChanged: function(mouse) {
                                if (pressed) {
                                    let newW = Math.max(270, Math.min(480, startW + (mouse.x - startMouseX)));
                                    let newH = Math.max(280, Math.min(620, startH + (mouse.y - startMouseY)));
                                    paperSheet.width = newW;
                                    paperSheet.height = newH;
                                }
                            }

                            onReleased: {
                                notesData.setGeom(paperSheet.x, paperSheet.y, paperSheet.width, paperSheet.height);
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // Antique Forged Iron Tack (Hammered Nail Head)
                // -------------------------------------------------------------
                Item {
                    id: ironNail
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: -6
                    width: 18
                    height: 18

                    // Diagonal directional drop shadow
                    Rectangle {
                        width: 10
                        height: 10
                        radius: 2
                        rotation: 15
                        color: "#000000"
                        opacity: 0.40
                        x: 6
                        y: 5
                    }

                    // Forged square-head nail
                    Rectangle {
                        width: 11
                        height: 11
                        radius: 2
                        rotation: 12
                        anchors.centerIn: parent
                        color: theme.isLightMode ? "#2a221b" : theme.surface2
                        border.color: theme.isLightMode ? "#42372d" : theme.surface1
                        border.width: 1

                        // Chiseled metallic highlight
                        Rectangle {
                            width: 3
                            height: 3
                            radius: 1
                            color: "#8a7b73"
                            opacity: 0.65
                            x: 2
                            y: 2
                        }
                    }
                }
            }
        }
    }
}
