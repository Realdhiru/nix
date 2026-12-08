import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    property color base: "#1e1e2e"
    property color mantle: "#181825"
    property color crust: "#11111b"
    property color text: "#F5F5F5"
    property color subtext0: "#D4D4D4"
    property color subtext1: "#A8A8A8"
    property color surface0: "#313244"
    property color surface1: "#45475a"
    property color surface2: "#585b70"
    property color overlay0: "#6c7086"
    property color overlay1: "#7f849c"
    property color overlay2: "#9399b2"
    property color blue: "#8caaee"
    property color sapphire: "#85c1dc"
    property color peach: "#fab387"
    property color green: "#a6e3a1"
    property color red: "#f38ba8"
    property color mauve: "#cba6f7"
    property color pink: "#f5c2e7"
    property color yellow: "#f9e2af"
    property color maroon: "#eba0ac"
    property color teal: "#94e2d5"
    property color lavender: "#b4befe"
    property color primary: "#cba6f7"
    property color accent: "#cba6f7"
    property color on_accent: "#11111b"
    property var brights: []
    readonly property color highlight: (brights && brights.length > 7 && brights[7]) ? brights[7] : subtext0

    // Dynamic wallpaper lightness indicators for adaptive widget styling
    property bool isLight: false
    property real topLuminance: 50.0

    // Dynamically resolve HOME instead of hardcoding the user profile
    readonly property string colorsFile: Quickshell.env("HOME") + "/.cache/theme/colors.json"
    readonly property string stateFile: Caching.stateJsonFile

    property string themeMode: "dark"
    property bool isLightMode: themeMode === "light"

    function contrastColor(bg) {
        if (!bg) return root.text;
        let c = Qt.color(bg);
        let lum = (0.299 * c.r + 0.587 * c.g + 0.114 * c.b);
        return lum > 0.5 ? root.crust : root.text;
    }

    // Unified system font tokens mapped to fontconfig standard aliases
    readonly property string fontMono: "JetBrainsMono Nerd Font"
    readonly property string fontIcon: "Iosevka Nerd Font"

    // Internal state cache to prevent redundant processing
    property string _lastJson: ""

    function applyJson(txt) {
        if (!txt || txt === "" || txt === "{}" || txt === root._lastJson) return;
        try {
            let data = JSON.parse(txt);
            for (let key in data) {
                if (root.hasOwnProperty(key) && key !== "colorsFile" && key !== "stateFile" && key !== "_lastJson") {
                    root[key] = data[key];
                }
            }
            root._lastJson = txt;
        } catch(e) {}
    }

    function parseStateJson(txt) {
        if (!txt || txt === "" || txt === "{}") return;
        try {
            let data = JSON.parse(txt);
            if (data.ui && data.ui.themeMode) {
                root.themeMode = data.ui.themeMode;
            }
        } catch(e) {}
    }

    function reload() {
        root._lastJson = "";
        fileView.reload();
        stateFileView.reload();
    }

    // Instant C++ native file loader & live inotify watcher (0ms startup, zero subprocess overhead)
    FileView {
        id: fileView
        path: root.colorsFile
        watchChanges: true
        onLoadedChanged: root.applyJson(fileView.text())
        onTextChanged: root.applyJson(fileView.text())
        onFileChanged: {
            root._lastJson = "";
            fileView.reload();
        }
    }

    FileView {
        id: stateFileView
        path: root.stateFile
        watchChanges: true
        onLoadedChanged: root.parseStateJson(stateFileView.text())
        onTextChanged: root.parseStateJson(stateFileView.text())
        onFileChanged: {
            stateFileView.reload();
            root.parseStateJson(stateFileView.text());
        }
    }

    Component.onCompleted: {
        root.applyJson(fileView.text());
        root.parseStateJson(stateFileView.text());
    }
}
