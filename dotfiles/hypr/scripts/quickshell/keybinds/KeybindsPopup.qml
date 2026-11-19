import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../"

FocusScope {
    id: root
    focus: true

    property real layoutWidth: 920
    property real layoutHeight: 640
    width: layoutWidth
    height: layoutHeight

    Scaler {
        id: scaler
        currentWidth: Screen.width
    }

    function s(val) {
        return scaler.s(val);
    }

    Theme { id: theme }

    readonly property color base: theme.base
    readonly property color mantle: theme.mantle
    readonly property color crust: theme.crust
    readonly property color surface0: theme.surface0
    readonly property color surface1: theme.surface1
    readonly property color surface2: theme.surface2
    readonly property color text: theme.text
    readonly property color subtext0: theme.subtext0
    readonly property color primary: theme.primary

    property string statePath: {
        var xdg = Quickshell.env("XDG_STATE_HOME");
        return (xdg && xdg.length > 0 ? xdg : (Quickshell.env("HOME") + "/.local/state")) + "/desktop/keybinds/binds.json";
    }

    property var allBinds: []
    property var categories: ["All", "Core", "Window", "Scrolling", "Widgets", "Media", "System", "Apps"]
    property string activeCategory: "All"
    property string searchQuery: ""

    // -------------------------------------------------------------------------
    // Escape Handling (ADR-092 hierarchy)
    // -------------------------------------------------------------------------
    Keys.onEscapePressed: function(event) {
        if (searchBox.text !== "") {
            searchBox.text = "";
            event.accepted = true;
        } else if (activeCategory !== "All") {
            activeCategory = "All";
            event.accepted = true;
        } else {
            event.accepted = false; // Bubbles up to Main.qml to dismiss
        }
    }

    // -------------------------------------------------------------------------
    // State Loading & File Watching
    // -------------------------------------------------------------------------
    FileView {
        id: bindsView
        path: root.statePath
        watchChanges: true
        onTextChanged: root.parseState()
    }

    Process {
        id: syncProcess
        command: ["bash", Quickshell.env("HOME") + "/.config/hypr/scripts/quickshell/keybinds/update_binds.sh"]
    }

    Component.onCompleted: {
        root.parseState();
        syncProcess.running = true;
    }

    function parseState() {
        try {
            var raw = bindsView.text();
            if (!raw || raw.trim() === "") return;
            var parsed = JSON.parse(raw);
            if (parsed && parsed.binds && Array.isArray(parsed.binds)) {
                root.allBinds = parsed.binds;
            }
        } catch (e) {
            console.warn("[KeybindsPopup] Error parsing binds JSON:", e);
        }
    }

    readonly property var filteredBinds: {
        var list = root.allBinds || [];
        var q = root.searchQuery.toLowerCase().trim();
        var cat = root.activeCategory;

        return list.filter(function(item) {
            if (cat !== "All" && item.category !== cat) return false;
            if (q === "") return true;

            var matchMods = item.mods ? item.mods.toLowerCase().indexOf(q) !== -1 : false;
            var matchKey = item.key ? item.key.toLowerCase().indexOf(q) !== -1 : false;
            var matchDesc = item.desc ? item.desc.toLowerCase().indexOf(q) !== -1 : false;
            var matchCat = item.category ? item.category.toLowerCase().indexOf(q) !== -1 : false;

            return matchMods || matchKey || matchDesc || matchCat;
        });
    }

    // -------------------------------------------------------------------------
    // Main Container
    // -------------------------------------------------------------------------
    Rectangle {
        id: container
        anchors.fill: parent
        radius: s(14)
        color: Qt.rgba(root.base.r, root.base.g, root.base.b, Config.effectivePopupOpacity || 0.88)
        border.width: Config.borderWidth || 1
        border.color: Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.35)
        clip: true

        // Foundation anti-bleed fill
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: root.crust
            opacity: 0.18
            z: -1
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: s(20)
            spacing: s(14)

            // Header Row
            RowLayout {
                Layout.fillWidth: true
                spacing: s(12)

                RowLayout {
                    spacing: s(8)
                    Text {
                        text: "Keybindings"
                        font.family: theme.fontUi
                        font.pixelSize: s(16)
                        font.weight: Font.DemiBold
                        color: root.text
                    }

                    Rectangle {
                        height: s(20)
                        width: countLabel.implicitWidth + s(12)
                        radius: s(10)
                        color: Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.55)

                        Text {
                            id: countLabel
                            anchors.centerIn: parent
                            text: root.filteredBinds.length.toString()
                            font.family: theme.fontMono
                            font.pixelSize: s(11)
                            font.weight: Font.Bold
                            color: root.primary
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // Search field
                Rectangle {
                    Layout.preferredWidth: s(260)
                    Layout.preferredHeight: s(32)
                    radius: s(6)
                    color: Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.50)
                    border.width: 1
                    border.color: searchBox.activeFocus ? root.primary : Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.40)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: s(10)
                        anchors.rightMargin: s(10)
                        spacing: s(6)

                        TextInput {
                            id: searchBox
                            Layout.fillWidth: true
                            font.family: theme.fontUi
                            font.pixelSize: s(12)
                            color: root.text
                            clip: true
                            selectByMouse: true
                            selectionColor: root.primary
                            selectedTextColor: root.base
                            onTextChanged: root.searchQuery = text

                            Text {
                                text: "Search shortcut or action..."
                                font.family: theme.fontUi
                                font.pixelSize: s(12)
                                color: root.subtext0
                                opacity: 0.50
                                visible: searchBox.text === "" && !searchBox.activeFocus
                            }
                        }

                        Text {
                            visible: searchBox.text !== ""
                            text: "Clear"
                            font.family: theme.fontUi
                            font.pixelSize: s(11)
                            color: root.subtext0
                            opacity: 0.70

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: searchBox.text = ""
                            }
                        }
                    }
                }
            }

            // Category Pills
            RowLayout {
                Layout.fillWidth: true
                spacing: s(6)

                Repeater {
                    model: root.categories

                    Rectangle {
                        id: catBtn
                        readonly property bool isSelected: root.activeCategory === modelData
                        Layout.preferredHeight: s(26)
                        Layout.preferredWidth: catText.implicitWidth + s(16)
                        radius: s(6)
                        color: isSelected ? root.primary : (catMouse.containsMouse ? Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.50) : Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.35))
                        border.width: 1
                        border.color: isSelected ? root.primary : Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.25)

                        Text {
                            id: catText
                            anchors.centerIn: parent
                            text: modelData.toUpperCase()
                            font.family: theme.fontUi
                            font.pixelSize: s(10.5)
                            font.weight: catBtn.isSelected ? Font.Bold : Font.DemiBold
                            color: catBtn.isSelected ? root.base : root.text
                        }

                        MouseArea {
                            id: catMouse
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: root.activeCategory = modelData
                        }

                        Behavior on color {
                            ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing }
                        }
                    }
                }
            }

            // Thin divider
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.25)
            }

            // 2-Column Grid of Keybinds
            GridView {
                id: bindsGrid
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                cellWidth: Math.floor((bindsGrid.width - s(10)) / 2)
                cellHeight: s(46)
                model: root.filteredBinds

                ScrollBar.vertical: ScrollBar {
                    active: true
                    policy: ScrollBar.AsNeeded
                }

                delegate: Item {
                    width: bindsGrid.cellWidth
                    height: bindsGrid.cellHeight

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: s(3)
                        radius: s(6)
                        color: itemHover.containsMouse ? Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.55) : Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.20)
                        border.width: 1
                        border.color: itemHover.containsMouse ? Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.45) : Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.20)

                        MouseArea {
                            id: itemHover
                            anchors.fill: parent
                            hoverEnabled: true
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: s(10)
                            anchors.rightMargin: s(10)
                            spacing: s(8)

                            // Keycap group
                            RowLayout {
                                spacing: s(3)

                                // Modifiers
                                Repeater {
                                    model: {
                                        var m = modelData.mods ? modelData.mods.split(" + ") : [];
                                        return m.filter(function(x) { return x.trim() !== ""; });
                                    }

                                    Rectangle {
                                        height: s(22)
                                        width: modCapText.implicitWidth + s(10)
                                        radius: s(4)
                                        color: Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, 0.65)
                                        border.width: 1
                                        border.color: Qt.rgba(root.surface2.r, root.surface2.g, root.surface2.b, 0.50)

                                        Text {
                                            id: modCapText
                                            anchors.centerIn: parent
                                            text: modelData
                                            font.family: theme.fontMono
                                            font.pixelSize: s(10)
                                            font.weight: Font.DemiBold
                                            color: root.text
                                        }
                                    }
                                }

                                Text {
                                    visible: (modelData.mods && modelData.mods.length > 0 && modelData.key && modelData.key.length > 0)
                                    text: "+"
                                    font.family: theme.fontMono
                                    font.pixelSize: s(10)
                                    color: root.subtext0
                                    opacity: 0.60
                                }

                                // Main keycap
                                Rectangle {
                                    height: s(22)
                                    width: keyCapText.implicitWidth + s(10)
                                    radius: s(4)
                                    color: Qt.rgba(root.primary.r, root.primary.g, root.primary.b, 0.16)
                                    border.width: 1
                                    border.color: Qt.rgba(root.primary.r, root.primary.g, root.primary.b, 0.40)

                                    Text {
                                        id: keyCapText
                                        anchors.centerIn: parent
                                        text: modelData.key || ""
                                        font.family: theme.fontMono
                                        font.pixelSize: s(10.5)
                                        font.weight: Font.Bold
                                        color: root.primary
                                    }
                                }
                            }

                            // Description
                            Text {
                                Layout.fillWidth: true
                                text: modelData.desc || ""
                                font.family: theme.fontUi
                                font.pixelSize: s(12)
                                color: root.text
                                elide: Text.ElideRight
                            }

                            // Category tag
                            Rectangle {
                                height: s(18)
                                width: catBadgeText.implicitWidth + s(8)
                                radius: s(3)
                                color: Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.45)

                                Text {
                                    id: catBadgeText
                                    anchors.centerIn: parent
                                    text: modelData.category || "General"
                                    font.family: theme.fontUi
                                    font.pixelSize: s(9.5)
                                    color: root.subtext0
                                }
                            }
                        }
                    }
                }

                // Empty state
                Item {
                    anchors.centerIn: parent
                    visible: root.filteredBinds.length === 0
                    width: s(200)
                    height: s(80)

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: s(4)
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "No keybindings matched"
                            font.family: theme.fontUi
                            font.pixelSize: s(13)
                            color: root.text
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Press Escape to reset search"
                            font.family: theme.fontUi
                            font.pixelSize: s(11)
                            color: root.subtext0
                            opacity: 0.60
                        }
                    }
                }
            }
        }
    }
}
