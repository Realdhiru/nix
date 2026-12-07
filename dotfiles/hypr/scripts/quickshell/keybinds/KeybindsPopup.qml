import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../"

// Read-only keybind reference. Data: `hyprctl binds -j`, read on open and on
// Hyprland config reload. Nothing here runs a bind.
FocusScope {
    id: root
    focus: true

    property real layoutWidth: 900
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
    readonly property color mantle: _theme.mantle
    readonly property color surface0: _theme.surface0
    readonly property color surface1: _theme.surface1
    readonly property color text: _theme.text
    readonly property color subtext0: _theme.subtext0
    readonly property color overlay0: _theme.overlay0
    readonly property color yellow: _theme.yellow

    readonly property var sections: [
        "Launch", "Windows", "Workspaces", "Widgets", "Media & volume",
        "Display & power", "Screenshots & recording", "Wallpaper & theme",
        "Modes", "Mouse & gestures", "Other"
    ]

    // First match wins. Order matters: mouse and screenshot words are checked before
    // generic words such as "window" or "app".
    readonly property var sectionRules: [
        { name: "Mouse & gestures", re: /mouse|zoom|wheel|gesture/i },
        { name: "Screenshots & recording", re: /screenshot|capture|ocr|record/i },
        { name: "Widgets", re: /widget|quickshell|topbar|keybinds cheat|\bbar\b|sunset|kde connect|tray/i },
        { name: "Wallpaper & theme", re: /wallpaper|theme/i },
        { name: "Modes", re: /\bmode\b|gaming|saver|lock all keybinds|unlock keybinds/i },
        { name: "Media & volume", re: /volume|media|play|pause|track|mute|microphone|stop|brightness|backlight/i },
        { name: "Display & power", re: /display|monitor|power|suspend|lock|lid|rotate|sleep|inhibit/i },
        { name: "Workspaces", re: /workspace|magic|special|empty/i },
        { name: "Windows", re: /window|focus|move|pin|float|tiling|fullscreen|resize|drag|close|direction|pseudo|layout|column|ribbon/i },
        { name: "Launch", re: /launch|launcher|finder|picker|emoji|terminal|browser|editor|file|\bapp\b|bluetooth|audio control/i }
    ]

    readonly property var keyNames: ({
        "XF86AudioRaiseVolume": "Volume up", "XF86AudioLowerVolume": "Volume down",
        "XF86AudioMute": "Mute", "XF86AudioMicMute": "Mic mute",
        "XF86MonBrightnessUp": "Brightness up", "XF86MonBrightnessDown": "Brightness down",
        "XF86AudioPlay": "Play", "XF86AudioPause": "Pause", "XF86AudioNext": "Next track",
        "XF86AudioPrev": "Previous track", "XF86AudioStop": "Stop",
        "XF86KbdBrightnessUp": "Keyboard light up", "XF86KbdBrightnessDown": "Keyboard light down",
        "XF86Display": "Display", "XF86PowerOff": "Power",
        "SPACE": "Space", "PERIOD": "Period", "slash": "/", "Print": "Print Screen",
        "escape": "Esc", "Escape": "Esc", "Delete": "Delete",
        "mouse:272": "Left click", "mouse:273": "Right click",
        "mouse_up": "Wheel up", "mouse_down": "Wheel down",
        "switch:on:Lid Switch": "Lid close", "switch:off:Lid Switch": "Lid open"
    })

    property var allBinds: []
    property var model: []
    property int cur: -1
    property int shownCount: 0
    property string query: ""
    property string notice: ""
    property bool loadFailed: false

    function keyLabel(key) {
        if (!key) return "";
        if (keyNames[key] !== undefined) return keyNames[key];
        if (key.indexOf("XF86") === 0) {
            return key.substring(4).replace(/([a-z])([A-Z])/g, "$1 $2");
        }
        if (key.length === 1) return key.toUpperCase();
        return key;
    }

    function sectionFor(desc) {
        for (let i = 0; i < sectionRules.length; i++) {
            if (sectionRules[i].re.test(desc)) return sectionRules[i].name;
        }
        return "Other";
    }

    function parts(b) {
        let p = [];
        if (b.modmask & 64) p.push("Super");
        if (b.modmask & 4) p.push("Ctrl");
        if (b.modmask & 8) p.push("Alt");
        if (b.modmask & 1) p.push("Shift");
        p.push(keyLabel(b.key));
        return p;
    }

    function load(text) {
        let data;
        try {
            data = JSON.parse(text);
        } catch (e) {
            root.loadFailed = true;
            root.allBinds = [];
            applyFilter();
            return;
        }
        root.loadFailed = false;

        let counts = {};
        data.forEach(function (b) {
            let k = b.modmask + "|" + b.key + "|" + (b.submap || "");
            counts[k] = (counts[k] || 0) + 1;
        });

        let list = data.map(function (b) {
            let k = b.modmask + "|" + b.key + "|" + (b.submap || "");
            let p = parts(b);
            let desc = b.description || "";
            return {
                parts: p,
                combo: p.join(" + "),
                desc: desc,
                submap: b.submap || "",
                dup: counts[k] > 1,
                section: sectionFor(desc),
            };
        });

        list.sort(function (a, b) {
            if (a.combo !== b.combo) return a.combo < b.combo ? -1 : 1;
            return 0;
        });

        root.allBinds = list;
        applyFilter();
    }

    function applyFilter() {
        let terms = root.query.toLowerCase().split(/\s+/).filter(function (t) { return t.length > 0; });
        let visible = root.allBinds.filter(function (b) {
            let hay = (b.combo + " " + b.desc + " " + b.submap + " " + b.section).toLowerCase();
            return terms.every(function (t) { return hay.indexOf(t) >= 0; });
        });

        let rows = [];
        root.sections.forEach(function (sec) {
            let items = visible.filter(function (b) { return b.section === sec; });
            if (items.length === 0) return;
            rows.push({ kind: "header", title: sec, count: items.length });
            items.forEach(function (b) { rows.push({ kind: "bind", bind: b }); });
        });

        root.shownCount = visible.length;
        root.model = rows;
        root.cur = -1;
        for (let i = 0; i < rows.length; i++) {
            if (rows[i].kind === "bind") { root.cur = i; break; }
        }
        list.positionViewAtBeginning();
    }

    function moveSel(dir) {
        let i = root.cur + dir;
        while (i >= 0 && i < root.model.length) {
            if (root.model[i].kind === "bind") {
                root.cur = i;
                list.positionViewAtIndex(i, ListView.Contain);
                return;
            }
            i += dir;
        }
    }

    function copyCurrent() {
        if (root.cur < 0 || root.cur >= root.model.length) return;
        let row = root.model[root.cur];
        if (row.kind !== "bind") return;
        copier.command = ["wl-copy", row.bind.combo];
        copier.running = true;
        root.notice = "Copied " + row.bind.combo;
        noticeTimer.restart();
    }

    Component.onCompleted: {
        loader.running = true;
        search.forceActiveFocus();
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded") loader.running = true;
        }
    }

    Process {
        id: loader
        command: ["hyprctl", "binds", "-j"]
        stdout: StdioCollector {
            onStreamFinished: root.load(this.text)
        }
    }

    Process {
        id: copier
        running: false
    }

    Timer {
        id: noticeTimer
        interval: 1600
        repeat: false
        onTriggered: root.notice = ""
    }

    Rectangle {
        anchors.fill: parent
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
            anchors.fill: parent
            anchors.margins: root.s(22)
            spacing: root.s(12)

            RowLayout {
                Layout.fillWidth: true
                spacing: root.s(12)

                Text {
                    text: "Keybinds"
                    color: root.text
                    font.pixelSize: root.s(22)
                    font.weight: Font.DemiBold
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: root.shownCount + " of " + root.allBinds.length
                    color: root.subtext0
                    font.pixelSize: root.s(13)
                }
            }

            TextField {
                id: search
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(44)
                placeholderText: "Search by key or action"
                placeholderTextColor: root.overlay0
                color: root.text
                font.pixelSize: root.s(15)
                leftPadding: root.s(14)
                rightPadding: root.s(14)
                background: Rectangle {
                    radius: root.s(12)
                    color: root.mantle
                }
                onTextChanged: {
                    root.query = text;
                    root.applyFilter();
                }
                Keys.onUpPressed: root.moveSel(-1)
                Keys.onDownPressed: root.moveSel(1)
                Keys.onPressed: (event) => {
                    if (event.key === Qt.Key_PageUp) { root.moveSel(-8); event.accepted = true; }
                    else if (event.key === Qt.Key_PageDown) { root.moveSel(8); event.accepted = true; }
                }
                Keys.onReturnPressed: root.copyCurrent()
                Keys.onEnterPressed: root.copyCurrent()
            }

            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: root.model
                currentIndex: root.cur
                boundsBehavior: Flickable.StopAtBounds
                spacing: 0

                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Item {
                    id: rowItem
                    required property int index
                    required property var modelData

                    readonly property var row: modelData
                    readonly property bool isHeader: row.kind === "header"

                    width: list.width
                    height: isHeader ? root.s(38) : root.s(46)

                    Text {
                        visible: rowItem.isHeader
                        anchors.left: parent.left
                        anchors.leftMargin: root.s(6)
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: root.s(6)
                        text: rowItem.isHeader ? (rowItem.row.title + "  " + rowItem.row.count) : ""
                        color: root.subtext0
                        font.pixelSize: root.s(12)
                        font.weight: Font.DemiBold
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: root.s(1)
                    }

                    Rectangle {
                        visible: !rowItem.isHeader
                        anchors.fill: parent
                        anchors.topMargin: root.s(2)
                        anchors.bottomMargin: root.s(2)
                        radius: root.s(10)
                        color: index === root.cur ? root.surface0 : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: root.s(12)
                            anchors.rightMargin: root.s(12)
                            spacing: root.s(14)

                            RowLayout {
                                Layout.preferredWidth: root.s(300)
                                Layout.maximumWidth: root.s(300)
                                spacing: root.s(5)

                                Repeater {
                                    model: rowItem.isHeader ? [] : rowItem.row.bind.parts
                                    delegate: Rectangle {
                                        required property string modelData
                                        readonly property bool isKey: index === rowItem.row.bind.parts.length - 1
                                        implicitWidth: capText.implicitWidth + root.s(14)
                                        implicitHeight: root.s(24)
                                        radius: root.s(6)
                                        color: root.surface1

                                        Text {
                                            id: capText
                                            anchors.centerIn: parent
                                            text: modelData
                                            color: root.text
                                            font.family: "JetBrains Mono"
                                            font.pixelSize: root.s(12)
                                            font.weight: isKey ? Font.DemiBold : Font.Normal
                                        }
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: rowItem.isHeader ? "" : rowItem.row.bind.desc
                                color: root.text
                                elide: Text.ElideRight
                                font.pixelSize: root.s(14)
                            }

                            Text {
                                visible: !rowItem.isHeader && rowItem.row.bind.submap !== ""
                                text: rowItem.isHeader ? "" : ("mode: " + rowItem.row.bind.submap)
                                color: root.subtext0
                                font.pixelSize: root.s(12)
                            }

                            Text {
                                visible: !rowItem.isHeader && rowItem.row.bind.dup
                                text: "duplicate"
                                color: root.yellow
                                font.pixelSize: root.s(12)
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.cur = index
                            onClicked: {
                                root.cur = index;
                                root.copyCurrent();
                            }
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: root.model.length === 0
                    text: root.loadFailed ? "Could not read keybinds from Hyprland" : "No matching keybinds"
                    color: root.subtext0
                    font.pixelSize: root.s(15)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: root.s(16)

                Text {
                    text: root.notice !== "" ? root.notice : "Up/Down move    Enter copy    Esc close"
                    color: root.subtext0
                    font.pixelSize: root.s(12)
                }

                Item { Layout.fillWidth: true }
            }
        }
    }
}
