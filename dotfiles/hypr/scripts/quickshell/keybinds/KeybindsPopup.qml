import QtQuick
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

    readonly property color base: Theme.base
    readonly property color crust: Theme.crust
    readonly property color surface0: Theme.surface0
    readonly property color surface1: Theme.surface1
    readonly property color text: Theme.text
    readonly property color subtext0: Theme.subtext0
    readonly property color overlay0: Theme.overlay0
    readonly property color yellow: Theme.yellow

    readonly property var sections: [
        "Launch", "Windows", "Workspaces", "Widgets", "Media & volume",
        "Display & power", "Screenshots & recording", "Wallpaper & theme",
        "Modes", "Mouse & gestures", "Other"
    ]

    // First match wins.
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
    readonly property bool escapeHandled: query !== ""
    function handleEscape() { search.text = ""; }
    property string notice: ""
    property bool loadFailed: false

    function keyLabel(key) {
        if (!key) return "";
        if (keyNames[key] !== undefined) return keyNames[key];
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

        // Identical combo + action merges into one row ("duplicate").
        // Same combo with different actions is a "conflict".
        let descsByCombo = {};
        let merged = {};
        data.forEach(function (b) {
            let k = b.modmask + "|" + b.key + "|" + (b.submap || "");
            let d = b.description || "";
            (descsByCombo[k] = descsByCombo[k] || {})[d] = true;
            let mk = k + "|" + d;
            if (!merged[mk]) merged[mk] = { bind: b, copies: 0, k: k };
            merged[mk].copies += 1;
        });

        let list = Object.keys(merged).map(function (mk) {
            let m = merged[mk];
            let b = m.bind;
            let p = parts(b);
            let desc = b.description || "";
            return {
                parts: p,
                combo: p.join(" + "),
                desc: desc,
                submap: b.submap || "",
                copies: m.copies,
                conflict: Object.keys(descsByCombo[m.k]).length > 1,
                section: sectionFor(desc)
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
            rows.push({ kind: "header", title: sec });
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
            spacing: root.s(10)

            RowLayout {
                Layout.fillWidth: true

                Text {
                    text: "Keybinds"
                    color: root.text
                    font.pixelSize: root.s(Typography.heading)
                    font.weight: Font.DemiBold
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: root.shownCount + " / " + root.allBinds.length
                    color: root.subtext0
                    font.pixelSize: root.s(Typography.caption)
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(36)
                radius: root.s(10)
                color: Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.45)

                TextInput {
                    id: search
                    anchors.fill: parent
                    anchors.leftMargin: root.s(12)
                    anchors.rightMargin: root.s(12)
                    verticalAlignment: TextInput.AlignVCenter
                    color: root.text
                    selectionColor: root.surface1
                    selectedTextColor: root.text
                    font.pixelSize: root.s(Typography.body)
                    clip: true

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: search.text.length === 0
                        text: "Search keys or actions"
                        color: root.overlay0
                        font.pixelSize: root.s(Typography.body)
                    }

                    onTextChanged: {
                        root.query = text;
                        root.applyFilter();
                    }
                    Keys.onUpPressed: root.moveSel(-1)
                    Keys.onDownPressed: root.moveSel(1)
                    Keys.onReturnPressed: root.copyCurrent()
                    Keys.onEnterPressed: root.copyCurrent()
                    Keys.onPressed: (event) => {
                        if (event.key === Qt.Key_PageUp) { root.moveSel(-8); event.accepted = true; }
                        else if (event.key === Qt.Key_PageDown) { root.moveSel(8); event.accepted = true; }
                        else if (event.key === Qt.Key_Escape && root.query !== "") { text = ""; event.accepted = true; }
                    }
                }
            }

            ListView {
                id: list
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(root.s(60), Math.min(list.contentHeight, root.s(460)))
                clip: true
                model: root.model
                currentIndex: root.cur
                boundsBehavior: Flickable.StopAtBounds

                delegate: Item {
                    id: rowItem
                    required property int index
                    required property var modelData

                    readonly property var row: modelData
                    readonly property bool isHeader: row.kind === "header"

                    width: list.width
                    height: isHeader ? root.s(28) : root.s(34)

                    Text {
                        visible: rowItem.isHeader
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: root.s(4)
                        text: rowItem.isHeader ? rowItem.row.title : ""
                        color: root.subtext0
                        font.pixelSize: root.s(Typography.caption)
                        font.weight: Font.DemiBold
                    }

                    Rectangle {
                        visible: !rowItem.isHeader
                        anchors.fill: parent
                        radius: root.s(8)
                        color: index === root.cur ? Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.5) : "transparent"

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: root.cur = index
                            onClicked: {
                                root.cur = index;
                                root.copyCurrent();
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: root.s(10)
                            anchors.rightMargin: root.s(10)
                            spacing: root.s(12)

                            RowLayout {
                                Layout.preferredWidth: root.s(280)
                                Layout.maximumWidth: root.s(280)
                                spacing: root.s(4)

                                Repeater {
                                    model: rowItem.isHeader ? [] : rowItem.row.bind.parts
                                    delegate: Rectangle {
                                        required property string modelData
                                        required property int index
                                        readonly property bool isKey: index === rowItem.row.bind.parts.length - 1
                                        implicitWidth: capText.implicitWidth + root.s(12)
                                        implicitHeight: root.s(22)
                                        radius: root.s(5)
                                        color: Qt.rgba(root.surface1.r, root.surface1.g, root.surface1.b, isKey ? 0.6 : 0.35)

                                        Text {
                                            id: capText
                                            anchors.centerIn: parent
                                            text: modelData
                                            color: root.text
                                            font.family: Typography.mono; font.pixelSize: root.s(Typography.keycap)
                                        }
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: rowItem.isHeader ? "" : rowItem.row.bind.desc
                                color: root.text
                                elide: Text.ElideRight
                                font.pixelSize: root.s(Typography.body)
                            }

                            Text {
                                visible: !rowItem.isHeader && rowItem.row.bind.submap !== ""
                                text: rowItem.isHeader ? "" : rowItem.row.bind.submap
                                color: root.subtext0
                                font.pixelSize: root.s(Typography.caption)
                            }

                            Text {
                                visible: !rowItem.isHeader && (rowItem.row.bind.conflict || rowItem.row.bind.copies > 1)
                                text: rowItem.isHeader ? "" : (rowItem.row.bind.conflict ? "conflict" : "duplicate")
                                color: root.yellow
                                font.pixelSize: root.s(Typography.caption)
                            }
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: root.model.length === 0
                    text: root.loadFailed ? "Could not read keybinds from Hyprland" : "No matches"
                    color: root.subtext0
                    font.pixelSize: root.s(Typography.body)
                }
            }

            Text {
                Layout.fillWidth: true
                text: root.notice !== "" ? root.notice : "Up/Down move   Enter copy   Esc close"
                color: root.subtext0
                font.pixelSize: root.s(Typography.caption)
            }
        }
    }
}
