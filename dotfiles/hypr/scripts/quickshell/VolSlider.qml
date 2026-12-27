import QtQuick

// Horizontal 0–100% slider.
// While dragging the knob follows the pointer and ignores incoming values, so
// PipeWire updates can't make it jump. `moved` fires throttled during the drag,
// `released` fires once with the final value.
Item {
    id: root

    property real value: 0          // 0.0 – 1.0, from the device
    property bool muted: false
    property real px: 1             // pixel scale from the parent popup

    signal moved(real v)
    signal released(real v)

    readonly property bool active: dragging || settling
    property bool dragging: false
    property bool settling: false   // holds the released position until the device catches up
    property real dragValue: 0

    readonly property real shown: active ? dragValue : Math.max(0, Math.min(1, value))
    // Animate the normalized value instead of pixel width/x so layout resizing
    // on popup wake snaps cleanly with zero sliding across the track.
    property real displayValue: shown
    Behavior on displayValue {
        enabled: !root.active && root.visible
        NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing }
    }

    implicitHeight: root.px * 18
    implicitWidth: root.px * 160


    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: root.px * 6
        radius: height / 2
        color: Qt.rgba(Theme.overlay0.r, Theme.overlay0.g, Theme.overlay0.b, 0.35)
    }

    Rectangle {
        id: fill
        anchors.verticalCenter: track.verticalCenter
        width: track.width * root.displayValue
        height: track.height
        radius: height / 2
        color: root.muted ? Theme.overlay1 : Theme.primary
        Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
    }

    Rectangle {
        id: knob
        width: root.px * 12
        height: width
        radius: width / 2
        anchors.verticalCenter: track.verticalCenter
        x: Math.max(0, Math.min(track.width - width, fill.width - width / 2))
        color: root.muted ? Theme.overlay2 : Theme.text
        scale: root.dragging ? 1.25 : 1.0
        Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
        Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
    }

    // Throttle: at most one update every 60 ms while dragging.
    Timer {
        id: throttle
        interval: 60
        repeat: true
        running: root.dragging
        onTriggered: root.moved(root.dragValue)
    }

    Timer {
        id: settle
        interval: 700
        onTriggered: root.settling = false
    }

    function valueAt(mx) {
        return Math.max(0, Math.min(1, mx / root.width));
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        preventStealing: true

        onPressed: (m) => {
            root.dragging = true;
            root.dragValue = root.valueAt(m.x);
        }
        onPositionChanged: (m) => {
            if (root.dragging) root.dragValue = root.valueAt(m.x);
        }
        onReleased: {
            if (!root.dragging) return;
            root.dragging = false;
            root.settling = true;
            settle.restart();
            root.released(root.dragValue);
        }
        onCanceled: root.dragging = false

        onWheel: (w) => {
            let step = w.angleDelta.y > 0 ? 0.02 : -0.02;
            let v = Math.max(0, Math.min(1, root.shown + step));
            root.dragValue = v;
            root.settling = true;
            settle.restart();
            root.released(v);
        }
    }
}
