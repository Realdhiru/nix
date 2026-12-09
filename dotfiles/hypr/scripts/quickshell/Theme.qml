pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// One palette for the whole shell. Every widget reads this single instance, so a
// theme change reaches all surfaces in the same frame and fades together.
QtObject {
    id: root

    // Colour tokens from ~/.cache/theme/theme.json (written by wallust/theme.sh). Transparent until it exists: no fallback palette.
    property color base: "transparent"
    property color mantle: "transparent"
    property color crust: "transparent"
    property color text: "transparent"
    property color subtext0: "transparent"
    property color subtext1: "transparent"
    property color surface0: "transparent"
    property color surface1: "transparent"
    property color surface2: "transparent"
    property color overlay0: "transparent"
    property color overlay1: "transparent"
    property color overlay2: "transparent"
    property color blue: "transparent"
    property color sapphire: "transparent"
    property color peach: "transparent"
    property color green: "transparent"
    property color red: "transparent"
    property color mauve: "transparent"
    property color pink: "transparent"
    property color yellow: "transparent"
    property color maroon: "transparent"
    property color teal: "transparent"
    property color lavender: "transparent"
    property color primary: "transparent"
    property color accent: "transparent"
    property color on_accent: "transparent"
    property var brights: []
    readonly property color highlight: (brights && brights.length > 7 && brights[7]) ? brights[7] : subtext0
    property bool isLight: false
    property real topLuminance: 50.0

    // Shared transition for every colour change (theme switch, Super+L).
    readonly property int transitionMs: 360

    readonly property string colorsFile: Quickshell.env("HOME") + "/.cache/theme/theme.json"

    property string themeMode: "dark"
    // Surface opacities and the solid flag come from theme.json, decided by wallust/theme.sh.
    property var surfaces: ({ panel: 0.14, card: 0.04, backing: 0.04 })
    property bool solid: false
    property bool isLightMode: themeMode === "light"

    // Readable ink for a given background: dark ink on bright, light ink on dark.
    function contrastColor(bg) {
        if (!bg) return root.text;
        let c = Qt.color(bg);
        let lum = (0.299 * c.r + 0.587 * c.g + 0.114 * c.b);
        return lum > 0.5 ? root.crust : root.text;
    }

    readonly property string fontMono: "JetBrainsMono Nerd Font"
    readonly property string fontIcon: "Iosevka Nerd Font"

    property string _lastJson: ""

    function applyJson(txt) {
        if (!txt || txt === "" || txt === "{}" || txt === root._lastJson) return;
        try {
            let data = JSON.parse(txt);
            for (let key in data) {
                if (key === "colorsFile" || key === "_lastJson") continue;
                if (root.hasOwnProperty(key)) root[key] = data[key];
            }
            if (data.mode !== undefined) root.themeMode = data.mode;
            root._lastJson = txt;
        } catch (e) {}
    }

    function reload() {
        root._lastJson = "";
        colorsView.reload();
    }

    // Colour properties animate; Behavior runs on every assignment, including ones from applyJson.
    Behavior on base { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on mantle { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on crust { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on text { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on subtext0 { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on subtext1 { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on surface0 { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on surface1 { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on surface2 { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on overlay0 { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on overlay1 { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on overlay2 { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on blue { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on sapphire { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on peach { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on green { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on red { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on mauve { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on pink { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on yellow { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on maroon { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on teal { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on lavender { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on primary { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on accent { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on on_accent { ColorAnimation { duration: root.transitionMs; easing.type: Motion.settleEasing } }

    // One watcher for the whole shell; inotify reports the rewrite and every widget updates at once.
    property FileView _colors: FileView {
        id: colorsView
        path: root.colorsFile
        watchChanges: true
        onLoaded: root.applyJson(colorsView.text())
        onTextChanged: root.applyJson(colorsView.text())
        onFileChanged: {
            root._lastJson = "";
            colorsView.reload();
        }
    }

    Component.onCompleted: {
        root.applyJson(colorsView.text());
    }
}
