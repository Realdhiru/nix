import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Keeps the output routing right when devices change. It reacts only when the set of
// usable outputs changes; app streams create and remove nodes constantly and must not
// move audio or override the saved choice.
//   startup / a device removed -> restore: keep the saved choice if still usable
//   a device added             -> auto:    take the best usable device (Bluetooth first)
Item {
    id: root

    readonly property string script: Config.qsScriptsDir + "/music/route_output.sh"
    readonly property var nodes: Pipewire.nodes.values

    property bool haveList: false
    property string lastList: ""
    property string pendingMode: "restore"

    onNodesChanged: listProc.running = true
    Component.onCompleted: listProc.running = true

    Process {
        id: listProc
        command: ["bash", root.script, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const now = (this.text || "").trim();
                if (root.haveList && now === root.lastList) return;

                const before = root.lastList.split("\n").filter(s => s.length > 0);
                const after = now.split("\n").filter(s => s.length > 0);
                const added = after.some(name => before.indexOf(name) < 0);

                root.pendingMode = (root.haveList && added) ? "auto" : "restore";
                root.haveList = true;
                root.lastList = now;
                routeTimer.restart();
            }
        }
    }

    Timer {
        id: routeTimer
        interval: 800
        repeat: false
        onTriggered: Quickshell.execDetached(["bash", root.script, root.pendingMode])
    }
}
