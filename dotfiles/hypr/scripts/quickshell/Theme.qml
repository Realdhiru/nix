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
    readonly property int transitionMs: 420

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

    // Theme change: one progress value moves every colour and surface opacity together.
    // Colours blend in linear light, so a dark-to-light change passes through even mid-tones, not muddy ones.
    readonly property var colorKeys: ["base", "mantle", "crust", "text", "subtext0", "subtext1", "surface0", "surface1", "surface2",
        "overlay0", "overlay1", "overlay2", "blue", "sapphire", "peach", "green", "red", "mauve", "pink", "yellow", "maroon",
        "teal", "lavender", "primary", "accent", "on_accent"]
    property var _from: ({})
    property var _to: ({})
    property var _surfFrom: ({ panel: 0.14, card: 0.04, backing: 0.04 })
    property var _surfTo: ({ panel: 0.14, card: 0.04, backing: 0.04 })
    property bool _primed: false
    property real _t: 1

    function _lin(c) { return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); }
    function _enc(c) { return c <= 0.0031308 ? c * 12.92 : 1.055 * Math.pow(c, 1 / 2.4) - 0.055; }
    function _mix(a, b, t) {
        return Qt.rgba(_enc(_lin(a.r) + (_lin(b.r) - _lin(a.r)) * t),
                       _enc(_lin(a.g) + (_lin(b.g) - _lin(a.g)) * t),
                       _enc(_lin(a.b) + (_lin(b.b) - _lin(a.b)) * t),
                       a.a + (b.a - a.a) * t);
    }

    function _step() {
        let t = root._t;
        for (let i = 0; i < colorKeys.length; i++) {
            let k = colorKeys[i];
            if (_to[k] !== undefined) root[k] = _mix(_from[k], _to[k], t);
        }
        let sf = _surfFrom, st = _surfTo;
        root.surfaces = { panel: sf.panel + (st.panel - sf.panel) * t,
                          card: sf.card + (st.card - sf.card) * t,
                          backing: sf.backing + (st.backing - sf.backing) * t };
    }
    on_TChanged: _step()

    property NumberAnimation _fade: NumberAnimation {
        id: fade
        target: root
        property: "_t"
        from: 0
        to: 1
        duration: root.transitionMs
        easing.type: Motion.fadeEasing
    }

    function applyJson(txt) {
        if (!txt || txt === "" || txt === "{}" || txt === root._lastJson) return;
        try {
            let data = JSON.parse(txt);
            fade.stop();
            // Start from what is on screen now, so a change during a fade continues smoothly.
            let from = {}, to = {};
            for (let i = 0; i < colorKeys.length; i++) {
                let k = colorKeys[i];
                if (data[k] === undefined) continue;
                from[k] = root[k];
                to[k] = Qt.color(data[k]);
            }
            for (let key in data) {
                if (key === "colorsFile" || key === "_lastJson" || key === "surfaces" || colorKeys.indexOf(key) >= 0) continue;
                if (root.hasOwnProperty(key)) root[key] = data[key];
            }
            if (data.mode !== undefined) root.themeMode = data.mode;
            if (data.surfaces !== undefined) {
                root._surfFrom = root.surfaces;
                root._surfTo = data.surfaces;
            }
            root._from = from;
            root._to = to;
            root._lastJson = txt;
            if (!root._primed) {
                root._primed = true;
                root._surfFrom = root._surfTo;
                root._t = 1;
                for (let i = 0; i < colorKeys.length; i++) if (to[colorKeys[i]] !== undefined) root[colorKeys[i]] = to[colorKeys[i]];
                root.surfaces = root._surfTo;
            } else {
                fade.restart();
            }
        } catch (e) {}
    }

    function reload() {
        root._lastJson = "";
        colorsView.reload();
    }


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
