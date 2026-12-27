import QtQuick
import QtQuick.Layouts
import Quickshell
import "."

// One audio node as a compact full-width Control Center row: dot + name on the
// left (click = switch output), percentage / MUT on the right (click = mute),
// and a full-width volume bar below with zero dead horizontal gaps.
Item {
    id: row

    property var node
    property bool isActive: false
    property real px: 1
    property bool selectable: true
    property bool isSource: false

    readonly property real vol: (node && node.audio) ? node.audio.volume : 0
    readonly property bool muted: (node && node.audio) ? node.audio.muted : false
    readonly property string label: (node) ? (node.nickname || node.description || node.name || "") : ""
    readonly property string osd: Config.scriptsDir + "/osd.sh"

    signal activated()

    implicitHeight: rowCol.implicitHeight

    ColumnLayout {
        id: rowCol
        width: parent.width
        spacing: row.px * 4

        RowLayout {
            Layout.fillWidth: true
            spacing: row.px * 8

            Rectangle {
                width: row.px * 8
                height: row.px * 8
                radius: width / 2
                color: row.isActive ? Theme.primary : "transparent"
                border.width: row.px * 1.4
                border.color: row.isActive ? Theme.primary : Theme.overlay1
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                Layout.fillWidth: true
                text: row.label
                elide: Text.ElideRight
                color: row.isActive ? Theme.text : Theme.subtext0
                font.family: Theme.fontMono
                font.pixelSize: row.px * Typography.title
                font.weight: row.isActive ? Font.DemiBold : Font.Normal

                MouseArea {
                    anchors.fill: parent
                    enabled: row.selectable
                    cursorShape: Qt.PointingHandCursor
                    onClicked: row.activated()
                }
            }

            Text {
                text: row.muted ? "MUT" : Math.round(row.vol * 100) + "%"
                color: row.muted ? Theme.red : (valueMouse.containsMouse ? Theme.text : Theme.subtext0)
                font.family: Theme.fontMono
                font.pixelSize: row.px * Typography.body
                font.weight: row.muted ? Font.DemiBold : Font.Normal

                MouseArea {
                    id: valueMouse
                    anchors.fill: parent
                    anchors.margins: -row.px * 3
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Quickshell.execDetached(row.isSource ? [row.osd, "mic-mute"] : [row.osd, "node-mute", String(row.node.id)])
                }
            }
        }

        VolSlider {
            Layout.fillWidth: true
            px: row.px
            value: row.vol
            muted: row.muted
            onMoved: (v) => Quickshell.execDetached([row.osd, "vol-live", String(row.node.id), v.toFixed(2)])
            onReleased: (v) => Quickshell.execDetached([row.osd, "vol-set", String(row.node.id), v.toFixed(2)])
        }
    }
}
