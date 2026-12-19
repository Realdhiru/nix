import QtQuick
import QtQuick.Layouts
import Quickshell
import "."

// One audio node: marker (active device), name (click = use it), volume, and
// the value, which is also the mute toggle. Volume and mute go through osd.sh
// so changes show the same OSD as the keys.
Item {
    id: row

    property var node
    property bool isActive: false
    property real px: 1
    property bool selectable: true
    property bool isSource: false

    readonly property real vol: (node && node.audio) ? node.audio.volume : 0
    readonly property bool muted: (node && node.audio) ? node.audio.muted : false
    readonly property string label: (node) ? (node.description || node.nickname || node.name || "") : ""
    readonly property string osd: Config.scriptsDir + "/osd.sh"

    signal activated()

    implicitHeight: px * 40


    RowLayout {
        anchors.fill: parent
        spacing: row.px * 10

        Text {
            Layout.preferredWidth: row.px * 14
            horizontalAlignment: Text.AlignHCenter
            text: row.isActive ? "●" : "○"
            color: row.isActive ? Theme.green : Theme.overlay1
            font.family: Theme.fontMono
            font.pixelSize: row.px * 14
        }

        Text {
            Layout.fillWidth: true
            text: row.label
            elide: Text.ElideRight
            color: row.isActive ? Theme.text : Theme.subtext0
            font.family: Theme.fontMono
            font.pixelSize: row.px * 16
            font.weight: row.isActive ? Font.DemiBold : Font.Normal

            MouseArea {
                anchors.fill: parent
                enabled: row.selectable
                cursorShape: Qt.PointingHandCursor
                onClicked: row.activated()
            }
        }

        VolSlider {
            Layout.preferredWidth: row.px * 160
            Layout.alignment: Qt.AlignVCenter
            px: row.px
            value: row.vol
            muted: row.muted
            onMoved: (v) => Quickshell.execDetached([row.osd, "vol-live", String(row.node.id), v.toFixed(2)])
            onReleased: (v) => Quickshell.execDetached([row.osd, "vol-set", String(row.node.id), v.toFixed(2)])
        }

        Text {
            Layout.preferredWidth: row.px * 52
            horizontalAlignment: Text.AlignRight
            text: row.muted ? "MUT" : Math.round(row.vol * 100) + "%"
            color: row.muted ? Theme.red : (valueMouse.containsMouse ? Theme.text : Theme.subtext0)
            font.family: Theme.fontMono
            font.pixelSize: row.px * 14

            MouseArea {
                id: valueMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Quickshell.execDetached(row.isSource ? [row.osd, "mic-mute"] : [row.osd, "node-mute", String(row.node.id)])
            }
        }
    }
}
