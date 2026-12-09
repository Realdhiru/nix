pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// One palette for the whole shell. Every widget reads this single instance, so a
// theme change reaches all surfaces in the same frame and fades together.
QtObject {
    id: root

    // Colour tokens from ~/.cache/theme/colors.json (written by wallust/generate.sh).
    property color base: "#101214"
    property color mantle: "#0D0E0F"
    property color crust: "#090A0B"
    property color text: "#E4E6E7"
    property color subtext0: "#B6BEC3"
    property color subtext1: "#C9D0D4"
    property color surface0: "#191D1F"
    property color surface1: "#22272A"
    property color surface2: "#2C3235"
    property color overlay0: "#707F89"
    property color overlay1: "#8A9AA4"
    property color overlay2: "#A4B3BC"
    property color blue: "#8CAAEE"
    property color sapphire: "#85C1DC"
    property color peach: "#FAB387"
    property color green: "#A6E3A1"
    property color red: "#F38BA8"
    property color mauve: "#CBA6F7"
    property color pink: "#F5C2E7"
    property color yellow: "#F9E2AF"
    property color maroon: "#EBA0AC"
    property color teal: "#94E2D5"
    property color lavender: "#B4BEFE"
    property color primary: "#CBA6F7"
    property color accent: "#CBA6F7"
    property color on_accent: "#090A0B"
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
    Behavior on base { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on mantle { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on crust { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on text { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on subtext0 { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on subtext1 { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on surface0 { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on surface1 { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on surface2 { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on overlay0 { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on overlay1 { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on overlay2 { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on blue { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on sapphire { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on peach { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on green { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on red { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on mauve { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on pink { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on yellow { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on maroon { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on teal { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on lavender { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on primary { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on accent { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on on_accent { ColorAnimation { duration: root.transitionMs; easing.type: Easing.OutCubic } }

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

    // Palette fallback: theme.json only exists after wallust/theme.sh runs; colors.json
    // (written by generate.sh) has the same palette tokens and is read when theme.json is missing.
    property FileView _palette: FileView {
        id: paletteView
        path: Quickshell.env("HOME") + "/.cache/theme/colors.json"
        watchChanges: true
        onLoaded: root.applyJson(paletteView.text())
        onFileChanged: {
            root._lastJson = "";
            paletteView.reload();
        }
    }

    Component.onCompleted: {
        root.applyJson(colorsView.text());
    }
}
