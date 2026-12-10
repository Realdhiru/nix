import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../"

// One slider for the blur behind every window, widget, terminal and the lockscreen.
// blur_ctl.sh owns the level and applies it; this widget only reads and sets it.
FocusScope {
    id: root
    focus: true

    property real layoutWidth: 360
    property real layoutHeight: 170
    width: layoutWidth
    height: layoutHeight

    Scaler {
        id: scaler
        currentWidth: Screen.width
    }
    function s(val) { return scaler.s(val); }

    readonly property string ctl: Config.qsScriptsDir + "/../blur_ctl.sh"
    property int level: 33
    property bool loaded: false

    function handleEscape() {}

    Process {
        id: reader
        command: ["bash", root.ctl, "get"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                let v = parseInt(text);
                if (!isNaN(v)) root.level = v;
                root.loaded = true;
            }
        }
    }

    Process { id: setter }
    function commit(v) {
        setter.command = ["bash", root.ctl, "set", String(v)];
        setter.running = true;
    }

    Rectangle {
        anchors.fill: parent
        radius: root.s(20)
        color: Qt.rgba(Theme.base.r, Theme.base.g, Theme.base.b, Config.effectivePopupOpacity)
        border.width: Config.effectiveBorderWidth
        border.color: Config.effectiveBorderColor
        clip: true

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
            z: -1
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: root.s(18)
            spacing: root.s(14)

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "Blur"
                    color: Theme.text
                    font.family: Theme.fontMono
                    font.pixelSize: root.s(Typography.body)
                    Layout.fillWidth: true
                }
                Text {
                    text: root.level === 0 ? "Off" : root.level + "%"
                    color: Theme.subtext0
                    font.family: Theme.fontMono
                    font.pixelSize: root.s(Typography.body)
                }
            }

            Slider {
                id: slider
                Layout.fillWidth: true
                Layout.preferredHeight: root.s(24)
                focusPolicy: Qt.NoFocus
                from: 0
                to: 100
                stepSize: 1
                value: root.level
                // Applied while dragging; the script is idempotent and cheap.
                onMoved: { root.level = Math.round(value); root.commit(root.level); }

                background: Rectangle {
                    x: slider.leftPadding
                    y: slider.topPadding + (slider.availableHeight - height) / 2
                    width: slider.availableWidth
                    height: root.s(6)
                    radius: root.s(4)
                    color: Qt.rgba(Theme.surface1.r, Theme.surface1.g, Theme.surface1.b, 0.6)
                    Rectangle {
                        width: slider.visualPosition * parent.width
                        height: parent.height
                        radius: root.s(4)
                        color: Theme.primary
                    }
                }
                handle: Rectangle {
                    x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                    y: slider.topPadding + (slider.availableHeight - height) / 2
                    width: root.s(16)
                    height: root.s(16)
                    radius: root.s(8)
                    color: slider.pressed ? Theme.primary : Theme.text
                    Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                }
            }

            Text {
                text: "Windows, widgets, terminal, lockscreen"
                color: Theme.overlay0
                font.family: Theme.fontMono
                font.pixelSize: root.s(Typography.caption)
            }
        }
    }

    Keys.onLeftPressed: { root.level = Math.max(0, root.level - 5); root.commit(root.level); }
    Keys.onRightPressed: { root.level = Math.min(100, root.level + 5); root.commit(root.level); }
}
