pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// =========================================================================
// Shared music / MPRIS / Cava telemetry — SOLE OWNER.
// Consumed by TopBar.qml + SideBar.qml via live aliases
// (property var musicData: MusicState.musicData, ...), so both bars
// observe the same object with zero consumer-site rewrites.
//
// Consolidates the previously duplicated per-bar pipelines:
// exactly ONE metadata follower, ONE status follower, ONE music_info.sh
// invoker, ONE json watcher, ONE cava process, ONE interpolation timer,
// ONE drift timer — regardless of which bar (if any) is visible.
// Event flow (all native/event-driven, no polling):
//   playerctl --follow lines → optimistic status/title patch +
//     debounced music_info.sh → music_info.json → FileView → musicData;
//   musicData.status === "Playing" → cava + 1s interpolation + 45s drift;
//   stop/pause → cava + timers stop, bars zeroed.
// =========================================================================

Item {
    id: root

    // Never orphan followers on engine reload: Quickshell destroys QML
    // Process items without reliably SIGTERMing children, which used to
    // accumulate one stale playerctl pair per reload (PPID 1). Stopping
    // explicitly here keeps exactly one live pair across reloads.
    Component.onDestruction: {
        mprisWatcher.running = false;
        mprisStatusWatcher.running = false;
        cavaProcess.running = false;
        cavaWide.running = false;
        musicForceRefresh.running = false;
    }

    // --- State (live-aliased by both bars) ---
    property var musicData: { "status": "Stopped", "title": "", "artUrl": "", "timeStr": "", "artReady": "false" }
    readonly property bool isMediaActive: musicData.status !== "Stopped" && musicData.title !== ""
    readonly property bool isSpotify: isMediaActive && (
        (musicData.playerName && musicData.playerName.toLowerCase().indexOf("spotify") !== -1) ||
        (musicData.source && musicData.source.toLowerCase().indexOf("spotify") !== -1)
    )
    readonly property string displayTitle: isMediaActive ? musicData.title : ""
    readonly property string displayTime: isMediaActive ? musicData.timeStr : ""
    readonly property string displayArtUrl: isMediaActive ? musicData.artUrl : ""
    readonly property bool displayArtReady: isMediaActive && musicData.artReady === "true"
    readonly property bool hasVisibleMedia: displayTitle !== ""
    readonly property bool visualizerVisible: Config.topBarVisible && Config.topBarPosition === "top" && hasVisibleMedia && musicData.status === "Playing"

    // Raw ascii bar levels (0-100 each) from cava_topbar.conf, one per bar.
    property var cavaBars: [0, 0, 0, 0, 0, 0, 0, 0]

    // Music widget visualizer: 32 mono bands (0-100) from cava_widget.conf plus a beat
    // detector. Runs only while the widget is open and the player is Playing.
    property bool widgetVisualizer: false
    property var waveBars: new Array(32).fill(0)
    property real bassLevel: 0    // 0..1, lowest 4 bands
    property real trebleLevel: 0  // 0..1, highest 12 bands
    signal beat(real strength)
    property real _bassAvg: 0
    property real _bassPrev: 0
    property double _lastBeat: 0

    // --- Debounced refresh trigger (coalesces rapid mpris bursts) ---
    Timer {
        id: musicRefreshDebounce
        interval: 80
        repeat: false
        onTriggered: {
            musicForceRefresh.running = false;
            Qt.callLater(() => { musicForceRefresh.running = true; });
        }
    }

    function refreshMusic() {
        musicRefreshDebounce.restart();
    }

    // App audio without MPRIS (games) has no playerctl events; PipeWire node changes cover it.
    Connections {
        target: Pipewire.nodes
        function onValuesChanged() { root.refreshMusic(); }
    }

    // Equalizer speaker/headphone tuning follows the device the EQ output is linked to.
    // Runs equalizer.sh only when that target changes (also once at startup).
    property string _eqTarget: ""
    function _checkEqTarget() {
        let t = "";
        for (const g of Pipewire.linkGroups.values) {
            if (g.source && g.source.name === "effect_output.eq10" && g.target) { t = g.target.name; break; }
        }
        if (t !== "" && t !== root._eqTarget) {
            root._eqTarget = t;
            Quickshell.execDetached(["bash", Config.qsScriptsDir + "/music/equalizer.sh", "output-changed"]);
        }
    }
    Connections {
        target: Pipewire.linkGroups
        function onValuesChanged() { root._checkEqTarget(); }
    }
    Component.onCompleted: root._checkEqTarget()

    // --- music_info.sh one-shot (cold-start fetch + retriggered) ---
    // Background script writes atomically to music_info.json; musicFileView is the passive consumer
    Process {
        id: musicForceRefresh
        running: true
        command: ["bash", Config.qsScriptsDir + "/music/music_info.sh"]
    }

    FileView {
        id: musicFileView
        path: Caching.getRunDir('music') + "/music_info.json"
        watchChanges: true
        onLoadedChanged: root.parseMusicFile()
        onTextChanged: root.parseMusicFile()
        onFileChanged: {
            musicFileView.reload();
            root.parseMusicFile();
        }
    }

    function parseMusicFile() {
        let txt = (musicFileView.text() || "").trim();
        if (txt !== "") {
            try {
                let newData = JSON.parse(txt);
                let oldData = root.musicData || {};
                let posDiff = Math.abs(newData.position - (oldData.position || 0));

                if (oldData.title !== newData.title || oldData.status !== newData.status ||
                    oldData.artUrl !== newData.artUrl || oldData.blur !== newData.blur ||
                    oldData.artReady !== newData.artReady || oldData.artist !== newData.artist ||
                    oldData.deviceName !== newData.deviceName || oldData.deviceIcon !== newData.deviceIcon ||
                    oldData.grad !== newData.grad || oldData.textColor !== newData.textColor ||
                    JSON.stringify(oldData.accents) !== JSON.stringify(newData.accents) ||
                    oldData.grid !== newData.grid ||
                    oldData.visual !== newData.visual ||
                    posDiff > 3) {
                    root.musicData = newData;
                }
            } catch(e) {}
        }
    }

    // Playback position is animated from the last reported position to the track end, so the
    // progress bar and time text move without a timer. Every script refresh (musicData change)
    // re-syncs the animation.
    property real livePosSecs: 0
    property real liveLenSecs: 0
    property bool _timeHasHours: false
    readonly property int livePosWhole: Math.floor(livePosSecs)
    readonly property real livePercent: liveLenSecs > 0 ? Math.min(100, livePosSecs / liveLenSecs * 100) : 0
    readonly property string livePositionStr: root._formatTime(livePosWhole, root._timeHasHours)

    function _formatTime(secs, hours) {
        let h = Math.floor(secs / 3600), m = Math.floor((secs % 3600) / 60), s = secs % 60;
        let mm = (m < 10 ? "0" : "") + m, ss = (s < 10 ? "0" : "") + s;
        return hours ? h + ":" + mm + ":" + ss : mm + ":" + ss;
    }

    function _parseSecs(str) {
        let p = String(str).split(":").map(Number);
        if (p.some(isNaN)) return NaN;
        return p.length === 3 ? p[0] * 3600 + p[1] * 60 + p[2] : p[0] * 60 + p[1];
    }

    function _syncLive() {
        progressAnim.stop();
        let d = root.musicData;
        if (!d || !d.timeStr) return;
        let parts = String(d.timeStr).split(" / ");
        if (parts.length !== 2) return;
        let pos = root._parseSecs(parts[0]), len = root._parseSecs(parts[1]);
        if (isNaN(pos) || isNaN(len)) return;
        root._timeHasHours = parts[1].split(":").length === 3;
        root.liveLenSecs = len;
        root.livePosSecs = Math.min(pos, len);
        if (d.status === "Playing" && !String(d.playerName).startsWith("stream:") && len > pos) progressAnim.start();
    }

    // Seek: jump to secs and continue from there.
    function setPosition(secs) {
        progressAnim.stop();
        root.livePosSecs = Math.max(0, Math.min(secs, root.liveLenSecs));
        if (root.musicData && root.musicData.status === "Playing" && root.liveLenSecs > root.livePosSecs) progressAnim.start();
    }

    NumberAnimation {
        id: progressAnim
        target: root
        property: "livePosSecs"
        to: root.liveLenSecs
        duration: Math.max(0, root.liveLenSecs - root.livePosSecs) * 1000
        easing.type: Motion.flowEasing
    }

    Connections {
        target: root
        function onMusicDataChanged() { root._syncLive(); }
    }

    // Position drift correction ONLY (Playing only). MPRIS emits no
    // continuous position stream, so the 1s interpolation above
    // accumulates a small offset over long playback.
    Timer {
        interval: 45000
        running: root.isMediaActive && root.musicData.status === "Playing"
        repeat: true
        onTriggered: {
            musicRefreshDebounce.restart();
        }
    }

    // Follows all players (-a superset covering both bars' old commands).
    // Optimistic status/title patch for instant UI response; full refresh
    // (art, position, duration) follows via debounce.
    Process {
        id: mprisWatcher
        running: true
        command: ["playerctl", "-a", "--follow", "metadata", "--format", "{{status}}|{{title}}"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: (line) => {
                let trimmed = line.trim();
                if (trimmed !== "") {
                    let sep = trimmed.indexOf("|");
                    let status = sep !== -1 ? trimmed.substring(0, sep).trim() : trimmed;
                    let title = sep !== -1 ? trimmed.substring(sep + 1).trim() : "";
                    if (status !== "" && status !== "null") {
                        let cur = Object.assign({}, root.musicData || {});
                        cur.status = status;
                        if (title !== "") cur.title = title;
                        root.musicData = cur;
                    }
                }
                musicRefreshDebounce.restart();
            }
        }
    }

    // Catches play/pause/stop transitions that don't trigger metadata changes
    Process {
        id: mprisStatusWatcher
        running: true
        command: ["playerctl", "-a", "--follow", "status"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: (line) => {
                let status = line.trim();
                if (status === "Playing" || status === "Paused" || status === "Stopped") {
                    let cur = Object.assign({}, root.musicData || {});
                    if (cur.status !== status) {
                        cur.status = status;
                        root.musicData = cur;
                        musicRefreshDebounce.restart();
                    }
                }
            }
        }
    }

    // Audio visualizer runs only while its TopBar surface is visible and
    // media is genuinely playing. cava_topbar.conf outputs raw ascii bar levels
    // (0-100, semicolon-separated) once per frame at 30fps directly to
    // stdout — no intermediate FIFO or wrapper script needed.
    // `nice -n 10` deprioritizes it relative to everything else on the
    // system — purely cosmetic background process.
    Process {
        id: cavaProcess
        running: root.visualizerVisible
        command: ["nice", "-n", "10", "cava", "-p", Config.qsScriptsDir + "/watchers/cava_topbar.conf"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: (line) => {
                let segs = line.split(";");
                let out = [];
                for (let i = 0; i < segs.length && out.length < 8; i++) {
                    if (segs[i].length === 0) continue;
                    let v = parseInt(segs[i], 10);
                    if (isNaN(v)) { out = null; break; }
                    out.push(v < 0 ? 0 : (v > 100 ? 100 : v));
                }
                if (out && out.length === 8) root.cavaBars = out;
            }
        }
        onRunningChanged: {
            // Decay bars to resting (empty) state immediately when playback
            // stops/pauses, rather than freezing at the last loud frame.
            if (!running) root.cavaBars = [0, 0, 0, 0, 0, 0, 0, 0];
        }
    }

    // Frame-by-frame bass energy is compared with its slow average; a rising edge well
    // above it, at least 230 ms after the last one, is a beat.
    Process {
        id: cavaWide
        running: root.widgetVisualizer && root.musicData.status === "Playing"
        command: ["nice", "-n", "10", "cava", "-p", Config.qsScriptsDir + "/watchers/cava_widget.conf"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: (line) => {
                let segs = line.split(";");
                let out = [];
                for (let i = 0; i < segs.length && out.length < 32; i++) {
                    if (segs[i].length === 0) continue;
                    let v = parseInt(segs[i], 10);
                    if (isNaN(v)) { out = null; break; }
                    out.push(v < 0 ? 0 : (v > 100 ? 100 : v));
                }
                if (!out || out.length !== 32) return;
                let bass = (out[0] + out[1] + out[2] + out[3]) / 400;
                let treble = 0;
                for (let t = 20; t < 32; t++) treble += out[t];
                root.waveBars = out;
                root.bassLevel = bass;
                root.trebleLevel = treble / 1200;
                let now = Date.now();
                if (bass > root._bassAvg * 1.25 + 0.06 && bass > root._bassPrev && now - root._lastBeat > 230) {
                    root._lastBeat = now;
                    root.beat(Math.min(1, 0.4 + (bass - root._bassAvg) * 2.5));
                }
                root._bassAvg += (bass - root._bassAvg) * 0.04;
                root._bassPrev = bass;
            }
        }
        onRunningChanged: {
            if (!running) {
                root.waveBars = new Array(32).fill(0);
                root.bassLevel = 0;
                root.trebleLevel = 0;
                root._bassAvg = 0;
                root._bassPrev = 0;
            }
        }
    }
}
