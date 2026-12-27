import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Window
import QtCore
import Quickshell
import Quickshell.Io
import "../"

FocusScope {
    id: window
    focus: true

    // Hotspot editor: tapping a hotspot node opens it in the centre, like the Wi-Fi password entry.
    property string hsEditId: ""
    property string hsEditText: ""
    property string hsEditError: ""
    readonly property string hsCtlPath: Quickshell.env("HOME") + "/.config/hypr/scripts/quickshell/network/hotspot_ctl.sh"

    function openHsEditor(id) {
        let c = window.hotspotConnected || {};
        window.hsEditError = "";
        window.hsEditText = id === "hs_name" ? (c.name || "") : (id === "hs_pass" ? (c.password || "") : "");
        window.hsEditId = id;
        if (id === "hs_qr" || id === "wf_qr") window.makeHsQr();
        window.hsEditorOpened();
    }

    signal hsEditorOpened()

    // Close the editor when what it edits is gone: hotspot off, device left, block list empty.
    function validateHsEditor() {
        const id = window.hsEditId;
        if (id.indexOf("hs_") !== 0) return;
        const c = window.hotspotConnected;
        if (!c) { window.hsEditId = ""; return; }
        if (id.indexOf("hs_dev_") === 0) {
            const mac = id.substring(7);
            if (!(c.devices || []).some(d => d.mac === mac)) window.hsEditId = "";
        } else if (id === "hs_blocked" && !(c.blocked && c.blocked.length > 0)) {
            window.hsEditId = "";
        }
    }

    property string hsQrSource: ""
    property color hsQrLight: "white"

    // Destructive node actions (forget) need a second tap within a few seconds.
    property string confirmNodeId: ""
    Timer { id: confirmTimer; interval: 4000; onTriggered: window.confirmNodeId = "" }

    Process {
        id: nodeCmd
        onExited: {
            window.confirmNodeId = "";
            if (window.activeMode === "wifi") { wifiPoller.running = false; wifiPoller.running = true; }
            else if (window.activeMode === "bt") { btPoller.running = false; btPoller.running = true; }
        }
    }
    function runNodeCmd(cmd) {
        if (nodeCmd.running) return;
        nodeCmd.command = ["sh", "-c", cmd];
        nodeCmd.running = true;
    }
    function shq(v) { return "'" + String(v).replace(/'/g, "'\\''") + "'"; }

    readonly property bool hsIsQr: window.hsEditId === "hs_qr" || window.hsEditId === "wf_qr"
    // While the QR is open the core grows and the orbit cards fade out.
    readonly property bool hsQrOpen: window.hsIsQr
    property real hsQrGrow: window.hsQrOpen ? window.s(90) : 0
    property real hsQrFade: window.hsQrOpen ? 0.0 : 1.0
    Behavior on hsQrGrow { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
    Behavior on hsQrFade { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
    function makeHsQr() {
        const hex = (c) => Qt.rgba(c.r, c.g, c.b, 1).toString().replace("#", "").slice(-6);
        const lum = (c) => 0.299 * c.r + 0.587 * c.g + 0.114 * c.b;
        const light = lum(window.text) > lum(window.crust) ? window.text : window.crust;
        const dark = light === window.text ? window.crust : window.text;
        window.hsQrSource = "";
        window.hsQrLight = light;
        if (window.hsEditId === "wf_qr") {
            let w = window.wifiConnected;
            if (Array.isArray(w)) w = w[0];
            hsQrProc.command = [window.scriptsDir + "/wifi_share_qr.sh", (w && w.profile) ? w.profile : "", hex(dark), hex(light) + "00"];
        } else {
            hsQrProc.command = [window.hsCtlPath, "qr", hex(dark), hex(light) + "00"];
        }
        hsQrProc.running = true;
    }

    Process {
        id: hsQrProc
        stdout: StdioCollector { id: hsQrOut }
        stderr: StdioCollector { id: hsQrErr }
        onExited: function (code) {
            if (code === 0 && hsQrOut.text.trim() !== "") window.hsQrSource = "file://" + hsQrOut.text.trim() + "?" + Date.now();
            else window.hsEditError = hsQrErr.text.trim() || "Could not make the QR code";
        }
    }

    function runHs(args) {
        if (hsCtl.running) return;
        hsCtl.command = [window.hsCtlPath].concat(args);
        hsCtl.running = true;
    }

    Process {
        id: hsCtl
        stderr: StdioCollector { id: hsCtlErr }
        onExited: function (code) {
            if (code === 0) {
                window.hsEditError = "";
                if (window.hsEditId === "hs_name" || window.hsEditId === "hs_pass" || window.hsEditId.indexOf("hs_dev_") === 0) {
                    window.hsEditId = "";
                }
                hotspotPoller.running = true;
            } else {
                window.hsEditError = hsCtlErr.text.trim() || "Could not complete that";
            }
        }
    }

    // One step back per Escape; called by Main's global shortcut and by key events.
    function handleEscape() {
        if (window.hsEditId !== "") {
            window.hsEditId = "";
        } else if (window.pendingWifiId !== "") {
            window.pendingWifiId = "";
            window.pendingWifiSsid = "";
        } else if (window.kbIndex >= 0) {
            window.kbIndex = -1;
        }
    }

    Keys.onEscapePressed: (event) => {
        if (window.escapeHandled) {
            window.handleEscape();
            event.accepted = true;
        }
        // Otherwise event bubbles to Main.qml to close the window
    }

    property bool isPopupActive: Config.isPopupOpen && Config.activeWidget === "network"

    function showWidget(targetMode) {
        powerToggleContainer.allowPwrAnim = false;
        activeTabHighlight.allowTabAnim = false;
        if (targetMode === "wifi" || targetMode === "eth" || targetMode === "bt" || targetMode === "hotspot") {
            window.activeMode = targetMode;
        } else {
            window.activeMode = "wifi";
        }
        if (window.currentConn) {
            window.showInfoView = true;
            window.updateInfoNodes();
        } else {
            window.showInfoView = false;
        }
        window.isInteractingWithCard = false;
        if (window.activeMode === "eth") {
            if (!ethPoller.running) ethPoller.running = true;
        } else if (window.activeMode === "wifi") {
            if (!wifiPoller.running) wifiPoller.running = true;
        } else if (window.activeMode === "bt") {
            if (!btPoller.running) btPoller.running = true;
        } else if (window.activeMode === "hotspot") {
            if (!hotspotPoller.running) hotspotPoller.running = true;
        }
        syncCores();
        window._syncBtScan();
        refreshOrbitModel(true);
    }

    property real layoutWidth
    property real layoutHeight
    width: layoutWidth
    height: layoutHeight

    Scaler {
        id: scaler
        currentWidth: Screen.width
    }

    function s(val) { return scaler.s(val); }

    function switchTab(dir) {
        if (window.pendingWifiId !== "") {
            window.pendingWifiId = ""; window.pendingWifiSsid = "";
            return;
        }
        window.playSfx("switch.wav");
        let modes = [];
        if (window.ethPresent) modes.push("eth");
        if (window.wifiPresent) modes.push("wifi");
        if (window.btPresent) modes.push("bt");
        if (window.hotspotPresent) modes.push("hotspot");
        if (modes.length > 1) {
            let idx = modes.indexOf(window.activeMode);
            let nextMode = modes[(idx + dir + modes.length) % modes.length];
            if (window.activeMode !== nextMode) {
                activeTabHighlight.allowTabAnim = true;
                window.powerAnimAllowed = false;
                powerAnimBlocker.restart();
                window.activeMode = nextMode;
                window.triggerScan(nextMode);
            }
        }
    }

    Shortcut {
        sequence: "Tab"
        enabled: window.visible && window.isPopupActive
        onActivated: window.switchTab(1)
    }

    // Keyboard selection in the orbit list; -1 = none.
    property int kbIndex: -1
    readonly property bool escapeHandled: hsEditId !== "" || pendingWifiId !== "" || kbIndex >= 0
    Connections {
        target: window
        function onIsPopupActiveChanged() { if (!window.isPopupActive) { window.kbIndex = -1; window.hsEditId = ""; } }
    }

    function kbStep(dir) {
        const n = orbitListModel.count;
        let i = window.kbIndex;
        for (let k = 0; k < n; k++) {
            i = i < 0 ? (dir > 0 ? 0 : n - 1) : (i + dir + n) % n;
            const d = orbitRepeater.itemAt(i);
            if (d && d.card.isInteractable) { window.kbIndex = i; return; }
        }
    }

    function kbActivate() {
        const d = window.kbIndex >= 0 ? orbitRepeater.itemAt(window.kbIndex) : null;
        if (d) d.card.activateCard(); else window.togglePower();
    }

    function togglePower() {
        powerToggleContainer.allowPwrAnim = true;
        if (window.pendingWifiId !== "") { window.pendingWifiId = ""; window.pendingWifiSsid = ""; }
        window.hsEditId = "";

        if (powerToggleProcess.running) powerToggleProcess.running = false;
        powerToggleProcess.targetMode = window.activeMode;

        if (window.activeMode === "eth") {
            if (window.ethPowerPending) return;
            window.expectedEthPower = window.ethPower === "on" ? "off" : "on";
            window.ethPowerPending = true;
            if (window.expectedEthPower === "on") window.playSfx("power_on.wav"); else window.playSfx("power_off.wav");
            ethPendingReset.restart();
            window.ethPower = window.expectedEthPower;
            let targetDev = window.ethDeviceName !== "" ? window.ethDeviceName : (window.currentCores[0] ? window.currentCores[0].id : "");
            if (targetDev !== "") {
                powerToggleProcess.command = window.expectedEthPower === "on" ? ["nmcli", "device", "connect", targetDev] : ["nmcli", "device", "disconnect", targetDev];
                powerToggleProcess.running = true;
            }
            ethPoller.running = true;
        } else if (window.activeMode === "hotspot") {
            if (window.hotspotPowerPending) return;
            window.expectedHotspotPower = window.hotspotPower === "on" ? "off" : "on";
            window.hotspotPowerPending = true;
            hotspotPendingReset.restart();
            window.hotspotPower = window.expectedHotspotPower;
            powerToggleProcess.command = ["systemctl", window.expectedHotspotPower === "on" ? "start" : "stop", "wifi-hotspot.service"];
            powerToggleProcess.running = true;
            hotspotPoller.running = true;
        } else if (window.activeMode === "wifi") {
            if (window.wifiPowerPending) return;
            window.expectedWifiPower = window.wifiPower === "on" ? "off" : "on";
            window.wifiPowerPending = true;
            if (window.expectedWifiPower === "on") window.playSfx("power_on.wav"); else window.playSfx("power_off.wav");
            wifiPendingReset.restart();
            window.wifiPower = window.expectedWifiPower;
            powerToggleProcess.command = ["nmcli", "radio", "wifi", window.wifiPower];
            powerToggleProcess.running = true;
            wifiPoller.running = true;
        } else {
            if (window.btPowerPending) return;
            window.expectedBtPower = window.btPower === "on" ? "off" : "on";
            window.btPowerPending = true;
            if (window.expectedBtPower === "on") window.playSfx("power_on.wav"); else window.playSfx("power_off.wav");
            btPendingReset.restart();
            window.btPower = window.expectedBtPower;
            powerToggleProcess.command = ["bash", window.scriptsDir + "/bluetooth_panel_logic.sh", "--toggle"];
            powerToggleProcess.running = true;
            btPoller.running = true;
        }
    }

    // Window-level shortcuts: work regardless of which item holds focus, and stay off while a text field is open.
    readonly property bool kbEnabled: window.visible && window.isPopupActive && window.hsEditId === "" && window.pendingWifiId === ""
    Shortcut { sequences: ["Space"]; enabled: window.kbEnabled; onActivated: window.togglePower() }
    Shortcut { sequences: ["Return", "Enter"]; enabled: window.kbEnabled; onActivated: window.kbActivate() }
    Shortcut { sequences: ["Down"]; enabled: window.kbEnabled; onActivated: window.kbStep(1) }
    Shortcut { sequences: ["Up"]; enabled: window.kbEnabled; onActivated: window.kbStep(-1) }

    function triggerScan(mode) {
        if (!window.isPopupActive) return;
        if (mode === "wifi") {
            if (window.wifiPower === "on") {
                if (!wifiPoller.running) wifiPoller.running = true;
            }
        } else if (mode === "bt") {
            if (window.btPower === "on") {
                window._syncBtScan();
                if (!btPoller.running) btPoller.running = true;
            }
        } else if (mode === "eth") {
            if (window.ethPower === "on" && !ethPoller.running) {
                ethPoller.running = true;
            }
        } else if (mode === "hotspot") {
            if (!hotspotPoller.running) hotspotPoller.running = true;
        }
    }

    QtObject {
        id: cache
        property string lastWifiSsid: ""
        property string lastWifiJson: ""
        property string lastBtJson: ""
        property string lastEthJson: ""
        property string lastHotspotJson: ""
    }

    readonly property string cacheDir: Caching.getCacheDir("network")

    FileView {
        id: wifiCacheFile
        path: window.cacheDir + "/last_wifi.json"
        watchChanges: false
        onTextChanged: {
            let txt = (text() || "").trim();
            if (txt && window.wifiFirstLoad) {
                processWifiJson(txt, true);
            }
        }
    }

    // Live throughput of the connected Wi-Fi, Ethernet or hotspot interface: /proc/net/dev counters sampled once a second, only while the connected-network view is open.
    property string netSpeedText: "…"
    property real speedRx: -1
    property real speedTx: 0
    property real speedAt: 0
    function fmtRate(b) {
        if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB/s";
        if (b >= 1024) return Math.round(b / 1024) + " KB/s";
        return Math.round(b) + " B/s";
    }
    FileView {
        id: netDevFile
        path: "/proc/net/dev"
        watchChanges: false
        onLoaded: {
            let c = window.activeMode === "eth" ? window.ethConnected : (window.activeMode === "hotspot" ? window.hotspotConnected : window.wifiConnected);
            if (Array.isArray(c)) c = c[0];
            const iface = c ? (c.iface || (window.activeMode === "wifi" ? "" : c.id) || "") : "";
            if (!iface) return;
            const lines = (text() || "").split("\n");
            for (let i = 0; i < lines.length; i++) {
                const l = lines[i].trim();
                if (l.indexOf(iface + ":") !== 0) continue;
                const f = l.substring(iface.length + 1).trim().split(/\s+/);
                const rx = Number(f[0]), tx = Number(f[8]), now = Date.now();
                if (window.speedRx >= 0 && now > window.speedAt) {
                    const dt = (now - window.speedAt) / 1000;
                    window.netSpeedText = "↓ " + window.fmtRate((rx - window.speedRx) / dt) + "  ↑ " + window.fmtRate((tx - window.speedTx) / dt);
                    window.updateInfoNodes();
                }
                window.speedRx = rx; window.speedTx = tx; window.speedAt = now;
                break;
            }
        }
    }
    Timer {
        interval: 1000
        repeat: true
        running: window.isPopupActive && window.showInfoView && window.currentConn && window.activeMode !== "bt"
        onRunningChanged: { window.speedRx = -1; window.netSpeedText = "…"; }
        onTriggered: netDevFile.reload()
    }

    FileView {
        id: btCacheFile
        path: window.cacheDir + "/last_bt.json"
        watchChanges: false
        onTextChanged: {
            let txt = (text() || "").trim();
            if (txt && window.btFirstLoad) {
                processBtJson(txt, true);
            }
        }
    }

    property bool ethPresent: false
    property bool wifiPresent: true
    property bool btPresent: true
    property bool hotspotPresent: false

    property bool ethFirstLoad: true
    property bool wifiFirstLoad: true
    property bool btFirstLoad: true
    property bool hotspotFirstLoad: true

    property bool powerAnimAllowed: false
    Timer { id: powerAnimBlocker; interval: 250; running: true; onTriggered: window.powerAnimAllowed = true }

    Timer {
        id: firstLoadFailsafe
        interval: 1500
        running: true
        onTriggered: {
            let blocked = false;
            if (window.ethFirstLoad) { window.ethFirstLoad = false; blocked = true; }
            if (window.wifiFirstLoad) { window.wifiFirstLoad = false; blocked = true; }
            if (window.btFirstLoad) { window.btFirstLoad = false; blocked = true; }
            if (window.hotspotFirstLoad) { window.hotspotFirstLoad = false; blocked = true; }
            if (blocked) window.validateActiveMode();
        }
    }

    property bool isValidatingMode: false
    function validateActiveMode() {
        if (window.ethFirstLoad || window.wifiFirstLoad || window.btFirstLoad || window.hotspotFirstLoad) return;
        if (isValidatingMode) return;
        isValidatingMode = true;

        let validModes = [];
        if (window.ethPresent) validModes.push("eth");
        if (window.wifiPresent) validModes.push("wifi");
        if (window.btPresent) validModes.push("bt");
        if (window.hotspotPresent) validModes.push("hotspot");

        if (validModes.length > 0 && validModes.indexOf(window.activeMode) === -1) {
            window.powerAnimAllowed = false;
            powerAnimBlocker.restart();
            window.activeMode = validModes[0];
        }

        isValidatingMode = false;
    }

    Component.onCompleted: {
        window.powerAnimAllowed = false;
        powerAnimBlocker.restart();

        let cachedWifi = (wifiCacheFile.text() || "").trim();
        if (cachedWifi) {
            processWifiJson(cachedWifi, true);
        }
        let cachedBt = (btCacheFile.text() || "").trim();
        if (cachedBt) {
            processBtJson(cachedBt, true);
        }

        introState = 1.0;
        if (window.activeMode === "wifi") {
            Quickshell.execDetached(["bash", "-c", "nmcli device wifi rescan 2>/dev/null || true"]);
        }
    }

    function playSfx(filename) {
        // All sound effects disabled per user request
        return;
    }


    readonly property color base: Theme.base
    readonly property color mantle: Theme.mantle
    readonly property color crust: Theme.crust
    readonly property color text: Theme.text
    readonly property color subtext0: Theme.subtext0
    readonly property color overlay0: Theme.overlay0
    readonly property color overlay1: Theme.overlay1
    readonly property color surface0: Theme.surface0
    readonly property color surface1: Theme.surface1
    readonly property color surface2: Theme.surface2
    readonly property color mauve: Theme.mauve
    readonly property color pink: Theme.pink
    readonly property color sapphire: Theme.sapphire
    readonly property color blue: Theme.blue
    readonly property color primary: Theme.primary
    readonly property color red: Theme.red
    readonly property color maroon: Theme.maroon
    readonly property color peach: Theme.peach

    readonly property string scriptsDir: Config.qsScriptsDir + "/network"

    readonly property color sharedAccent: window.primary
    readonly property color btAccent: window.mauve

    property string activeMode: "wifi"
    readonly property color activeColor: activeMode === "bt" ? window.btAccent : window.sharedAccent
    readonly property color activeGradientSecondary: Qt.darker(window.activeColor, 1.25)

    property var busyTasks: ({})
    property var disconnectingDevices: ({})
    property string connectingId: ""
    property string failedId: ""

    Timer { id: busyTimeout; interval: 15000; onTriggered: { window.busyTasks = ({}); window.disconnectingDevices = ({}); window.connectingId = ""; } }
    Timer { id: failClearTimer; interval: 4000; onTriggered: window.failedId = "" }

    Timer { id: ethPendingReset; interval: 8000; onTriggered: { window.ethPowerPending = false; window.expectedEthPower = ""; } }
    Timer { id: wifiPendingReset; interval: 8000; onTriggered: { window.wifiPowerPending = false; window.expectedWifiPower = ""; } }
    Timer { id: btPendingReset; interval: 8000; onTriggered: { window.btPowerPending = false; window.expectedBtPower = ""; } }
    Timer { id: hotspotPendingReset; interval: 8000; onTriggered: { window.hotspotPowerPending = false; window.expectedHotspotPower = ""; } }

    property bool showInfoView: false
    // Orbit content fades out, swaps model, fades back in: the view change reads as a transition.
    property real viewSwapP: 1.0
    SequentialAnimation {
        id: viewSwapAnim
        NumberAnimation { target: window; property: "viewSwapP"; to: 0.0; duration: Motion.fadeMs; easing.type: Motion.fadeEasing }
        ScriptAction { script: window.refreshOrbitModel(true) }
        NumberAnimation { target: window; property: "viewSwapP"; to: 1.0; duration: Motion.settleMs; easing.type: Motion.settleEasing }
    }
    onShowInfoViewChanged: {
        if (showInfoView) updateInfoNodes();
        if (Config.animationsEnabled && window.isPopupActive) viewSwapAnim.restart();
        else refreshOrbitModel(true);
    }

    property string pendingWifiSsid: ""
    property string pendingWifiId: ""
    property bool isInteractingWithCard: false
    Process {
        id: connectProcess
        property string targetId: ""
        property string targetSsid: ""

        onExited: (exitCode, exitStatus) => {
            let code = exitCode;
            let bt = window.busyTasks;
            delete bt[targetId];
            window.busyTasks = Object.assign({}, bt);

            if (code !== 0) {
                window.failedId = targetId;
                failClearTimer.restart();
                window.playSfx("disconnect.wav");
            }
            window.connectingId = "";
            if (window.activeMode === "eth") ethPoller.running = true;
            else if (window.activeMode === "wifi") wifiPoller.running = true;
            else if (window.activeMode === "hotspot") hotspotPoller.running = true;
            else btPoller.running = true;
        }
    }

    Process {
        id: disconnectProcess
        property string targetMode: ""
        onExited: (exitCode, exitStatus) => {
            if (targetMode === "eth") ethPoller.running = true;
            else if (targetMode === "wifi") wifiPoller.running = true;
            else if (targetMode === "hotspot") hotspotPoller.running = true;
            else btPoller.running = true;
        }
    }

    Process {
        id: powerToggleProcess
        property string targetMode: ""
        onExited: (exitCode, exitStatus) => {
            if (targetMode === "eth") ethPoller.running = true;
            else if (targetMode === "wifi") wifiPoller.running = true;
            else if (targetMode === "hotspot") hotspotPoller.running = true;
            else btPoller.running = true;
        }
    }

    function connectDevice(mode, id, macOrSsid, password) {
        window.connectingId = id;
        window.failedId = "";
        let bt = window.busyTasks;
        bt[id] = true;
        window.busyTasks = Object.assign({}, bt);
        busyTimeout.restart();

        connectProcess.targetId = id;
        connectProcess.targetSsid = (mode === "wifi") ? macOrSsid : "";

        if (connectProcess.running) connectProcess.running = false;

        if (mode === "eth") {
            connectProcess.command = ["nmcli", "device", "connect", macOrSsid];
        } else if (mode === "wifi") {
            if (password !== "") {
                connectProcess.command = ["nmcli", "device", "wifi", "connect", macOrSsid, "password", password];
            } else {
                connectProcess.command = ["bash", "-c", "if nmcli -t -f NAME connection show | grep -Fxq -- \"$1\"; then nmcli connection up id \"$1\"; else nmcli device wifi connect \"$1\"; fi", "--", macOrSsid];
            }
        } else {
            connectProcess.command = ["bash", window.scriptsDir + "/bluetooth_panel_logic.sh", "--connect", macOrSsid];
        }
        connectProcess.running = true;
    }

    property var currentCores: [null, null, null, null, null]
    property var coreVisualIndices: [0, 0, 0, 0, 0]
    property int activeCoreCount: 0
    property real smoothedActiveCoreCount: activeCoreCount
    Behavior on smoothedActiveCoreCount { NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }

    function syncCores() {
        let list = [];
        if (activeMode === "eth") {
            list = window.ethConnected ? [window.ethConnected] : [];
        } else if (activeMode === "hotspot") {
            list = window.hotspotConnected ? [window.hotspotConnected] : [];
        } else if (activeMode === "wifi") {
            let wValid = !!window.wifiConnected && window.wifiConnected.ssid !== undefined;
            list = wValid ? [window.wifiConnected] : [];
        } else {
            list = window.btConnected;
        }

        if (!currentPower) list = [];
        else if (!Array.isArray(list)) list = [list];

        let newCores = [window.currentCores[0], window.currentCores[1], window.currentCores[2], window.currentCores[3], window.currentCores[4]];
        let found = [false, false, false, false, false];

        for (let i = 0; i < list.length && i < 5; i++) {
            let dev = list[i];
            let id = activeMode === "wifi" ? dev.ssid : (activeMode === "eth" ? dev.id : dev.mac);
            for (let c = 0; c < 5; c++) {
                if (newCores[c]) {
                    let cId = activeMode === "wifi" ? newCores[c].ssid : (activeMode === "eth" ? newCores[c].id : newCores[c].mac);
                    if (cId === id) { found[c] = true; newCores[c] = dev; break; }
                }
            }
        }

        for (let c = 0; c < 5; c++) { if (!found[c]) newCores[c] = null; }

        for (let i = 0; i < list.length && i < 5; i++) {
            let dev = list[i];
            let id = activeMode === "wifi" ? dev.ssid : (activeMode === "eth" ? dev.id : dev.mac);
            let isFound = false;
            for (let c = 0; c < 5; c++) {
                if (newCores[c]) {
                    let cId = activeMode === "wifi" ? newCores[c].ssid : (activeMode === "eth" ? newCores[c].id : newCores[c].mac);
                    if (cId === id) { isFound = true; break; }
                }
            }
            if (!isFound) {
                for (let c = 0; c < 5; c++) {
                    if (!newCores[c]) { newCores[c] = dev; break; }
                }
            }
        }

        window.currentCores = [...newCores];

        let activeCount = 0;
        let newVis = [0, 0, 0, 0, 0];
        for (let c = 0; c < 5; c++) {
            if (newCores[c]) {
                newVis[c] = activeCount;
                activeCount++;
            }
        }
        window.coreVisualIndices = newVis;
        window.activeCoreCount = activeCount;
    }

    onCurrentConnChanged: {
        if (currentConn) updateInfoNodes();
    }

    onActiveModeChanged: {
        window.kbIndex = -1;
        window.hsEditId = "";
        if (window.activeMode === "wifi") {
            Quickshell.execDetached(["bash", "-c", "nmcli device wifi rescan 2>/dev/null || true"]);
            if (wifiPoller.running) wifiPoller.running = false;
            wifiPoller.running = true;
        } else if (window.activeMode === "bt") {
            if (btPoller.running) btPoller.running = false;
            btPoller.running = true;
        } else if (window.activeMode === "eth") {
            if (ethPoller.running) ethPoller.running = false;
            ethPoller.running = true;
        } else if (window.activeMode === "hotspot") {
            if (hotspotPoller.running) hotspotPoller.running = false;
            hotspotPoller.running = true;
        }
        window._syncBtScan();

        window.infoList = [];
        window.refreshOrbitModel(true);
        window.busyTasks = ({});
        window.disconnectingDevices = ({});
        window.currentCores = [null, null, null, null, null];
        window.coreVisualIndices = [0, 0, 0, 0, 0];
        window.activeCoreCount = 0;
        syncCores();
        if (window.showInfoView) window.updateInfoNodes();
    }

    property var infoList: []

    function refreshOrbitModel(force = false) {
        if (window.isListLocked && !force) return;
        let dataArray = [];
        if (window.currentConn && window.showInfoView) {
            dataArray = window.nextInfoList !== null ? window.nextInfoList : window.infoList;
        } else if (window.activeMode === "wifi") {
            dataArray = window.nextWifiList !== null ? window.nextWifiList : window.wifiList;
        } else if (window.activeMode === "bt") {
            dataArray = window.nextBtList !== null ? window.nextBtList : window.btList;
        }
        window.syncModel(orbitListModel, dataArray);
    }

    ListModel { id: orbitListModel }

    function toggleInfoView() {
        window.showInfoView = !window.showInfoView;
        if (!window.showInfoView) {
            if (window.activeMode === "wifi") { wifiPoller.running = false; wifiPoller.running = true; }
            else if (window.activeMode === "bt") { btPoller.running = false; btPoller.running = true; }
        }
    }

    // Saved/paired first, then signal in 20-point tiers (stable against small fluctuations), then name.
    function rankList(list, strength) {
        list.sort((a, b) => (!!b.saved - !!a.saved)
            || (Math.floor(strength(b) / 20) - Math.floor(strength(a) / 20))
            || String(a.name || a.ssid || a.id).localeCompare(String(b.name || b.ssid || b.id)));
    }

    // Removing a row destroys its card, which changes hoveredCardCount and would re-enter this sync; run it once more afterwards instead.
    property bool syncRunning: false
    property bool syncPending: false
    function syncModel(listModel, dataArray) {
        if (window.syncRunning) { window.syncPending = true; return; }
        window.syncRunning = true;
        try { window.syncModelNow(listModel, dataArray); } finally { window.syncRunning = false; }
        if (window.syncPending) { window.syncPending = false; Qt.callLater(window.refreshOrbitModel); }
    }

    function syncModelNow(listModel, dataArray) {
        if (!dataArray || dataArray.length === 0) {
            listModel.clear();
            return;
        }

        let maxCount = Math.min(dataArray.length, 12);
        let desired = dataArray.slice(0, maxCount);
        let desiredMap = {};
        for (let i = 0; i < desired.length; i++) {
            let id = desired[i].id || "";
            if (id !== "") desiredMap[id] = desired[i];
        }

        // 1. Remove elements from listModel that are no longer present
        for (let i = listModel.count - 1; i >= 0; i--) {
            let item = listModel.get(i);
            let currentId = (item && item.id !== undefined) ? item.id : "";
            if (!currentId || !desiredMap[currentId]) {
                listModel.remove(i);
            }
        }

        // 2. Build index lookup for existing items
        let currentMap = {};
        for (let i = 0; i < listModel.count; i++) {
            let item = listModel.get(i);
            if (item && item.id !== undefined && item.id !== "") {
                currentMap[item.id] = i;
            }
        }

        // 3. Update existing items in place and append new items
        for (let i = 0; i < desired.length; i++) {
            let d = desired[i];
            let id = d.id || "";
            if (!id) continue;
            if (currentMap[id] !== undefined) {
                let idx = currentMap[id];
                let item = listModel.get(idx);
                if (item) {
                    for (let key in d) {
                        if (item[key] !== d[key]) {
                            listModel.setProperty(idx, key, d[key]);
                        }
                    }
                }
            } else {
                listModel.append({
                    id: d.id || "",
                    ssid: d.ssid || "",
                    mac: d.mac || "",
                    name: d.name || d.ssid || "",
                    icon: d.icon || "",
                    security: d.security || "",
                    saved: d.saved || false,
                    rank: d.rank || 0,
                    action: d.action || "",
                    isInfoNode: d.isInfoNode || false,
                    isActionable: d.isActionable !== undefined ? d.isActionable : false,
                    cmdStr: d.cmdStr || "",
                    confirm: d.confirm || false,
                    parentIndex: d.parentIndex !== undefined ? d.parentIndex : -1
                });
                currentMap[id] = listModel.count - 1;
            }
        }

        // 4. Apply the desired order
        for (let i = 0; i < desired.length; i++) {
            let id = desired[i].id || "";
            for (let j = i; j < listModel.count; j++) {
                if (listModel.get(j).id === id) { if (j !== i) listModel.move(j, i, 1); break; }
            }
        }
    }

    property int hoveredCardCount: 0
    readonly property bool isListLocked: hoveredCardCount > 0
    property var nextWifiList: null
    property var nextBtList: null
    property var nextInfoList: null

    onIsListLockedChanged: {
        if (!isListLocked) {
            if (nextWifiList !== null) { window.wifiList = nextWifiList; nextWifiList = null; }
            if (nextBtList !== null) { window.btList = nextBtList; nextBtList = null; }
            if (nextInfoList !== null) { window.infoList = nextInfoList; nextInfoList = null; }
            // A card releasing its hover lock can run inside a Repeater insert; refresh after it returns.
            Qt.callLater(window.refreshOrbitModel);
        }
    }

    property string ethDeviceName: ""
    property bool ethPowerPending: false
    property string expectedEthPower: ""
    property string ethPower: "off"
    property var ethConnected: null
    readonly property bool isEthConn: !!window.ethConnected

    onEthConnectedChanged: { syncCores(); if (window.currentConn && window.activeMode === "eth") updateInfoNodes(); }

    property bool hotspotPowerPending: false
    property string expectedHotspotPower: ""
    property string hotspotPower: "off"
    property var hotspotConnected: null
    readonly property bool isHotspotConn: !!window.hotspotConnected

    onHotspotConnectedChanged: { window.validateHsEditor(); syncCores(); if (window.currentConn && window.activeMode === "hotspot") updateInfoNodes(); }

    property bool wifiPowerPending: false
    property string expectedWifiPower: ""
    property string wifiPower: "on"
    property var wifiConnected: null
    property var wifiList: []
    property string strongestWifiSsid: ""
    readonly property bool isWifiConn: !!window.wifiConnected && window.wifiConnected.ssid !== undefined

    readonly property string targetWifiSsid: {
        let found = false;
        if (cache.lastWifiSsid !== "") {
            for (let i = 0; i < wifiList.length; i++) {
                if (wifiList[i].id === cache.lastWifiSsid) { found = true; break; }
            }
        }
        return found ? cache.lastWifiSsid : strongestWifiSsid;
    }

    onWifiConnectedChanged: {
        if (window.wifiConnected && window.wifiConnected.ssid) { cache.lastWifiSsid = window.wifiConnected.ssid; }
        syncCores();
        if (window.currentConn && window.activeMode === "wifi") updateInfoNodes();
    }

    property bool btPowerPending: false
    property string expectedBtPower: ""
    property string btPower: "off"
    property var btConnected: []
    property var btList: []
    readonly property bool isBtConn: window.btConnected.length > 0

    onBtConnectedChanged: {
        syncCores();
        if (window.currentConn && window.activeMode === "bt") updateInfoNodes()
    }

    readonly property bool currentPower: activeMode === "eth" ? window.ethPower === "on" : (activeMode === "hotspot" ? window.hotspotPower === "on" : (activeMode === "wifi" ? window.wifiPower === "on" : window.btPower === "on"))
    onCurrentPowerChanged: { syncCores(); }

    readonly property bool currentPowerPending: activeMode === "eth" ? window.ethPowerPending : (activeMode === "hotspot" ? window.hotspotPowerPending : (activeMode === "wifi" ? window.wifiPowerPending : window.btPowerPending))
    readonly property bool currentConn: activeMode === "eth" ? window.isEthConn : (activeMode === "hotspot" ? window.isHotspotConn : (activeMode === "wifi" ? window.isWifiConn : window.isBtConn))

    readonly property bool isLogicMultiState: window.activeMode === "bt" && window.activeCoreCount > 1

    property real multiTransitionState: (isLogicMultiState && window.currentPower) ? 1.0 : 0.0
    Behavior on multiTransitionState { NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }

    function updateInfoNodes() {
        let nodes = [];
        let cList = [];

        if (window.activeMode === "eth") {
            cList = window.ethConnected ? [window.ethConnected] : [];
        } else if (window.activeMode === "hotspot") {
            cList = window.hotspotConnected ? [window.hotspotConnected] : [];
        } else if (window.activeMode === "wifi") {
            let wConn = window.wifiConnected;
            if (Array.isArray(wConn)) wConn = wConn[0];
            cList = (!!wConn && wConn.ssid !== undefined) ? [wConn] : [];
        } else {
            cList = window.btConnected;
        }

        if (window.currentConn && cList.length > 0) {
            for (let i = 0; i < cList.length; i++) {
                let obj = cList[i];
                let cIndex = 0;

                if (window.activeMode === "bt") {
                    for (let c = 0; c < 5; c++) {
                        if (window.currentCores[c] && window.currentCores[c].mac === obj.mac) { cIndex = c; break; }
                    }
                }

                if (window.activeMode === "eth") {
                    nodes.push({ id: "ip", name: obj.ip || "No IP", icon: "󰩟", action: "IP Address", isInfoNode: true, isActionable: true, parentIndex: cIndex });
                    nodes.push({ id: "spd", name: obj.speed || "Unknown", icon: "󰓅", action: "Link Speed", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                    nodes.push({ id: "net_speed", name: window.netSpeedText, icon: "󰓅", action: "Current Speed", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                    nodes.push({ id: "mac", name: obj.mac || "Unknown", icon: "󰒋", action: "MAC Address", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                } else if (window.activeMode === "hotspot") {
                    nodes.push({ id: "hs_name", name: obj.name || "NixOS", icon: "󰖩", action: "Network name", isInfoNode: true, isActionable: true, parentIndex: cIndex });
                    nodes.push({ id: "hs_pass", name: obj.password ? "••••••••" : "Not set", icon: "󰌾", action: "Password", isInfoNode: true, isActionable: true, parentIndex: cIndex });
                    nodes.push({ id: "hs_band", name: obj.band || "Unknown", icon: "󰖧", action: "Band", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                    nodes.push({ id: "hs_ip", name: obj.ip || "No IP", icon: "󰩟", action: "IP Address", isInfoNode: true, isActionable: true, parentIndex: cIndex });
                    nodes.push({ id: "net_speed", name: window.netSpeedText, icon: "󰓅", action: "Current Speed", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                    nodes.push({ id: "hs_qr", name: "Scan to join", icon: "󰐲", action: "QR code", isInfoNode: true, isActionable: true, parentIndex: cIndex });
                    (obj.devices || []).forEach(function (d) {
                        nodes.push({ id: "hs_dev_" + d.mac, name: d.name || d.mac, icon: "󰡉", action: "Device", isInfoNode: true, isActionable: true, parentIndex: cIndex });
                    });
                    if (obj.blocked && obj.blocked.length > 0) {
                        nodes.push({ id: "hs_blocked", name: String(obj.blocked.length), icon: "󰂭", action: "Blocked", isInfoNode: true, isActionable: true, parentIndex: cIndex });
                    }
                } else if (window.activeMode === "wifi") {
                    let sigValue = obj.signal !== undefined ? obj.signal + "%" : "Calculating...";
                    nodes.push({ id: "sig_" + i, name: sigValue, icon: obj.icon || "󰤨", action: "Signal Strength", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                    nodes.push({ id: "sec_" + i, name: obj.security || "Open", icon: "󰦝", action: "Security", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                    if (obj.ip) nodes.push({ id: "ip_" + i, name: obj.ip, icon: "󰩟", action: "IP Address", isInfoNode: true, isActionable: true, parentIndex: cIndex });
                    if (obj.freq) nodes.push({ id: "freq_" + i, name: obj.freq, icon: "󰖧", action: "Band", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                    if (obj.iface) nodes.push({ id: "net_speed", name: window.netSpeedText, icon: "󰓅", action: "Current Speed", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                    if (obj.profile) {
                        nodes.push({ id: "wf_auto_" + i, name: obj.autoconnect === "yes" ? "On" : "Off", icon: "󰑓", action: "Auto-connect", isInfoNode: true, isActionable: true, cmdStr: "nmcli connection modify id " + window.shq(obj.profile) + " connection.autoconnect " + (obj.autoconnect === "yes" ? "no" : "yes"), parentIndex: cIndex });
                        nodes.push({ id: "wf_qr", name: "Scan to join", icon: "󰐲", action: "Share network", isInfoNode: true, isActionable: true, parentIndex: cIndex });
                        nodes.push({ id: "wf_forget_" + i, name: "Forget", icon: "󰆴", action: "Saved network", isInfoNode: true, isActionable: true, confirm: true, cmdStr: "nmcli connection delete id " + window.shq(obj.profile), parentIndex: cIndex });
                    }
                } else {
                    nodes.push({ id: "bat_" + obj.mac, name: (obj.battery || "0") + "%", icon: "󰥉", action: "Battery", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                    if (obj.profile) {
                        nodes.push({ id: "prof_" + obj.mac, name: obj.profile, icon: (obj.profile === "Hi-Fi (A2DP)" ? "󰓃" : "󰋎"), action: "Audio Profile", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                    }
                    nodes.push({ id: "mac_" + obj.mac, name: obj.mac || "Unknown", icon: "󰒋", action: "MAC Address", isInfoNode: true, isActionable: false, parentIndex: cIndex });
                    if (obj.path) {
                        nodes.push({ id: "bt_trust_" + obj.mac, name: obj.trusted ? "Trusted" : "Not trusted", icon: "󰒃", action: "Trust", isInfoNode: true, isActionable: true, cmdStr: "busctl --system set-property org.bluez " + window.shq(obj.path) + " org.bluez.Device1 Trusted b " + (obj.trusted ? "false" : "true"), parentIndex: cIndex });
                        nodes.push({ id: "bt_forget_" + obj.mac, name: "Forget", icon: "󰆴", action: "Paired device", isInfoNode: true, isActionable: true, confirm: true, cmdStr: "busctl --system call org.bluez " + window.shq(obj.path.substring(0, obj.path.lastIndexOf("/"))) + " org.bluez.Adapter1 RemoveDevice o " + window.shq(obj.path), parentIndex: cIndex });
                    }
                }
            }
            if (window.activeMode !== "eth" && window.activeMode !== "hotspot") {
                nodes.unshift({ id: "action_scan", name: "Scan Devices", icon: "󰍉", action: "Switch View", isInfoNode: true, isActionable: true, cmdStr: "TOGGLE_VIEW", parentIndex: -1 });
            }
        }

        window.infoList = nodes;
        if (window.isListLocked && window.activeMode !== "eth" && window.activeMode !== "hotspot") window.nextInfoList = nodes;
        else { window.nextInfoList = null; window.refreshOrbitModel(); }
    }

    function processEthJson(textData, isCache = false) {
        if (!isCache && window.ethFirstLoad) {
            window.powerAnimAllowed = false;
            powerAnimBlocker.restart();
            window.ethFirstLoad = false;
        }
        if (textData === "") { if (!isCache) validateActiveMode(); return; }
        try {
            let data = JSON.parse(textData);
            window.ethPresent = data.present === true;
            let fetchedDevice = data.device || "";
            if (fetchedDevice !== "") window.ethDeviceName = fetchedDevice;
            let fetchedPower = data.power || "off";

            if (window.ethPowerPending) {
                window.ethPower = window.expectedEthPower;
                if (fetchedPower === window.expectedEthPower) {
                    window.ethPowerPending = false;
                    ethPendingReset.stop();
                }
            } else {
                window.ethPower = fetchedPower;
                window.expectedEthPower = "";
            }

            let newConnected = data.connected;
            if (JSON.stringify(window.ethConnected) !== JSON.stringify(newConnected)) {
                if (!window.isEthConn && newConnected && window.activeMode === "eth") window.playSfx("connect.wav");
                window.ethConnected = newConnected;
            }
        } catch(e) {}
        if (!isCache) validateActiveMode();
    }

    function processHotspotJson(textData, isCache = false) {
        if (!isCache && window.hotspotFirstLoad) {
            window.powerAnimAllowed = false;
            powerAnimBlocker.restart();
            window.hotspotFirstLoad = false;
        }
        if (textData === "") { if (!isCache) validateActiveMode(); return; }
        try {
            let data = JSON.parse(textData);
            window.hotspotPresent = data.present === true;
            let fetchedPower = data.power || "off";

            if (window.hotspotPowerPending) {
                window.hotspotPower = window.expectedHotspotPower;
                if (fetchedPower === window.expectedHotspotPower) {
                    window.hotspotPowerPending = false;
                    hotspotPendingReset.stop();
                }
            } else {
                window.hotspotPower = fetchedPower;
                window.expectedHotspotPower = "";
            }

            let newConnected = data.connected;
            if (JSON.stringify(window.hotspotConnected) !== JSON.stringify(newConnected)) {
                window.hotspotConnected = newConnected;
            }
        } catch(e) {}
        if (!isCache) validateActiveMode();
    }

    function processWifiJson(textData, isCache = false) {
        if (!isCache && window.wifiFirstLoad) {
            window.powerAnimAllowed = false;
            powerAnimBlocker.restart();
            window.wifiFirstLoad = false;
        }
        if (textData === "") { if (!isCache) validateActiveMode(); return; }
        try {
            let data = JSON.parse(textData);
            window.wifiPresent = data.present === true;
            let fetchedPower = data.power || "off";

            if (window.wifiPowerPending) {
                window.wifiPower = window.expectedWifiPower;
                if (fetchedPower === window.expectedWifiPower) {
                    window.wifiPowerPending = false;
                    wifiPendingReset.stop();
                }
            } else {
                window.wifiPower = fetchedPower;
                window.expectedWifiPower = "";
            }

            let wasWifiConn = !!window.wifiConnected && window.wifiConnected.ssid !== undefined;
            let newConnected = data.connected;
            let newNetworks = data.networks ? data.networks : [];

            if (newConnected && newConnected.ssid) {
                let match = newNetworks.find(n => n.id === newConnected.ssid || n.ssid === newConnected.ssid);
                if (match) {
                    newConnected.icon = match.icon || newConnected.icon;
                    newConnected.name = match.name || newConnected.name;
                    newConnected.security = match.security || newConnected.security;
                    newConnected.signal = match.signal || newConnected.signal;
                    newConnected.freq = match.freq || newConnected.freq;
                    newConnected.ip = match.ip || newConnected.ip;
                }
            }

            let isNowWifiConn = !!newConnected && newConnected.ssid !== undefined;

            if (JSON.stringify(window.wifiConnected) !== JSON.stringify(newConnected)) {
                window.wifiConnected = newConnected;
            }

            if (newNetworks.length > 0) {
                let maxSig = -1; let bestSsid = newNetworks[0].id;
                for (let i = 0; i < newNetworks.length; i++) {
                    let sig = parseInt(newNetworks[i].signal || 0);
                    if (sig > maxSig) { maxSig = sig; bestSsid = newNetworks[i].id; }
                }
                window.strongestWifiSsid = bestSsid;
            } else { window.strongestWifiSsid = ""; }

            window.rankList(newNetworks, n => parseInt(n.signal || 0));

            if (isNowWifiConn && window.activeMode === "wifi") {
                newNetworks.unshift({ id: "action_settings", ssid: "Current Device", mac: "", name: "Current Device", icon: "󰒓", security: "", action: "View Info", isInfoNode: false, isActionable: true, cmdStr: "TOGGLE_VIEW", parentIndex: -1 });
            }

            if (JSON.stringify(window.wifiList) !== JSON.stringify(newNetworks)) {
                // Hover lock defers reordering, but a connect/disconnect must show immediately.
                if (window.isListLocked && wasWifiConn === isNowWifiConn) window.nextWifiList = newNetworks;
                else { window.wifiList = newNetworks; window.nextWifiList = null; window.refreshOrbitModel(); }
            }

            if (window.activeMode === "wifi") {
                if (!wasWifiConn && isNowWifiConn) {
                    Qt.callLater(() => { window.showInfoView = true; });
                }

                let dd = window.disconnectingDevices;
                let ddChanged = false;
                for (let ssid in dd) {
                    if (!isNowWifiConn || (newConnected && newConnected.ssid !== ssid)) {
                        delete dd[ssid];
                        ddChanged = true;
                    }
                }
                if (ddChanged) {
                    window.disconnectingDevices = Object.assign({}, dd);
                    if (Object.keys(window.disconnectingDevices).length === 0 && Object.keys(window.busyTasks).length === 0) busyTimeout.stop();
                }

                let newlyConnected = false;
                let bt = window.busyTasks;
                if (isNowWifiConn && newConnected && bt[newConnected.ssid]) {
                    newlyConnected = true;
                    delete bt[newConnected.ssid];
                    window.connectingId = "";
                }
                if (newlyConnected) {
                    Quickshell.execDetached(["notify-send", "-a", "Wi-Fi", "Connected", newConnected ? (newConnected.ssid || newConnected.name) : ""]);
                    window.playSfx("connect.wav");
                    window.busyTasks = Object.assign({}, bt);
                    if (Object.keys(window.busyTasks).length === 0 && Object.keys(window.disconnectingDevices).length === 0) busyTimeout.stop();
                }

                if (isNowWifiConn || window.isBtConn || window.isEthConn) window.updateInfoNodes();
            }
        } catch(e) {}
        if (!isCache) validateActiveMode();
    }

    property bool isScanningBt: false

    Process {
        id: btScanStarter
        command: ["bash", window.scriptsDir + "/bluetooth_panel_logic.sh", "--scan-start"]
        onExited: window.isScanningBt = true
    }

    Process {
        id: btScanStopper
        command: ["bash", window.scriptsDir + "/bluetooth_panel_logic.sh", "--scan-stop"]
        onExited: window.isScanningBt = false
    }

    // Scanning needs to (re)start on every transition that could newly
    // satisfy "visible + on the bt tab + bt powered on" -- not just the
    // window's visible property, which only fires once per open/close and
    // therefore missed the far more common case of switching INTO the bt
    // tab after the widget was already open, or turning bt on while
    // already on that tab.
    function _syncBtScan() {
        if (window.isPopupActive && window.activeMode === "bt" && window.btPower === "on") {
            if (!window.isScanningBt) {
                if (btScanStarter.running) btScanStarter.running = false;
                btScanStarter.running = true;
            }
        } else {
            if (window.isScanningBt) {
                if (btScanStopper.running) btScanStopper.running = false;
                btScanStopper.running = true;
            }
        }
    }

    Connections {
        target: window
        function onIsPopupActiveChanged() {
            window._syncBtScan();
            if (window.isPopupActive) {
                window.triggerScan(window.activeMode);
            }
        }
        function onActiveModeChanged() {
            window._syncBtScan();
            window.triggerScan(window.activeMode);
        }
        function onBtPowerChanged() { window._syncBtScan(); }
    }


    function processBtJson(textData, isCache = false) {
        if (!isCache && window.btFirstLoad) {
            window.powerAnimAllowed = false;
            powerAnimBlocker.restart();
            window.btFirstLoad = false;
        }
        if (textData === "") { if (!isCache) validateActiveMode(); return; }
        try {
            let data = JSON.parse(textData);
            window.btPresent = data.present === true;
            let fetchedPower = data.power || "off";

            if (window.btPowerPending) {
                window.btPower = window.expectedBtPower;
                if (fetchedPower === window.expectedBtPower) {
                    window.btPowerPending = false;
                    btPendingReset.stop();
                }
            } else {
                window.btPower = fetchedPower;
                window.expectedBtPower = "";
            }

            let oldBtLen = window.btConnected.length;
            let newBtConnected = data.connected || [];
            if (!Array.isArray(newBtConnected)) newBtConnected = [newBtConnected];
            let isNowBtConn = newBtConnected.length > 0;

            if (JSON.stringify(window.btConnected) !== JSON.stringify(newBtConnected)) {
                window.btConnected = newBtConnected;
            }

            let newDevices = data.devices ? data.devices : [];
            window.rankList(newDevices, d => d.rssi === undefined ? -100 : 100 + d.rssi);

            if (isNowBtConn && window.activeMode === "bt") {
                newDevices.unshift({ id: "action_settings", ssid: "", mac: "action_settings", name: "Current Device", icon: "󰒓", action: "View Info", isInfoNode: false, isActionable: true, cmdStr: "TOGGLE_VIEW", parentIndex: -1 });
            }

            if (JSON.stringify(window.btList) !== JSON.stringify(newDevices)) {
                if (window.isListLocked && newBtConnected.length === oldBtLen) window.nextBtList = newDevices;
                else { window.btList = newDevices; window.nextBtList = null; window.refreshOrbitModel(); }
            }

            if (window.activeMode === "bt") {
                if (newBtConnected.length > oldBtLen) {
                    window.showInfoView = true;
                }

                let dd = window.disconnectingDevices;
                let ddChanged = false;
                for (let mac in dd) {
                    let stillConnected = false;
                    for (let i = 0; i < newBtConnected.length; i++) {
                        if (newBtConnected[i].mac === mac) { stillConnected = true; break; }
                    }
                    if (!stillConnected) {
                        Quickshell.execDetached(["notify-send", "-a", "Bluetooth", "Disconnected", mac]);
                        delete dd[mac];
                        ddChanged = true;
                    }
                }
                if (ddChanged) {
                    window.disconnectingDevices = Object.assign({}, dd);
                    if (Object.keys(window.disconnectingDevices).length === 0 && Object.keys(window.busyTasks).length === 0) busyTimeout.stop();
                }

                let newlyConnected = false;
                let bt = window.busyTasks;
                for (let i = 0; i < newBtConnected.length; i++) {
                    let mac = newBtConnected[i].mac;
                    if (bt[mac]) {
                        newlyConnected = true;
                        delete bt[mac];
                        window.connectingId = "";
                    }
                }
                if (newlyConnected) {
                    let dName = "";
                    for (let i = 0; i < newBtConnected.length; i++) {
                        if (newBtConnected[i].name) { dName = newBtConnected[i].name; break; }
                    }
                    Quickshell.execDetached(["notify-send", "-a", "Bluetooth", "Connected", dName]);
                    window.playSfx("connect.wav");
                    window.busyTasks = Object.assign({}, bt);
                    if (Object.keys(window.busyTasks).length === 0 && Object.keys(window.disconnectingDevices).length === 0) busyTimeout.stop();
                }

                if (isNowBtConn || window.isWifiConn || window.isEthConn) window.updateInfoNodes();
            }
        } catch(e) {}
        if (!isCache) validateActiveMode();
    }

    Process {
        id: hotspotPoller
        command: ["bash", window.scriptsDir + "/hotspot_panel_logic.sh"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                cache.lastHotspotJson = this.text.trim();
                processHotspotJson(cache.lastHotspotJson);
            }
        }
    }

    Process {
        id: ethPoller
        command: ["bash", window.scriptsDir + "/eth_panel_logic.sh"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                cache.lastEthJson = this.text.trim();
                processEthJson(cache.lastEthJson);
            }
        }
    }

    Process {
        id: wifiPoller
        command: ["bash", window.scriptsDir + "/wifi_panel_logic.sh"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                cache.lastWifiJson = this.text.trim();
                processWifiJson(cache.lastWifiJson);
            }
        }
    }

    Process {
        id: btPoller
        command: ["bash", window.scriptsDir + "/bluetooth_panel_logic.sh", "--status"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                cache.lastBtJson = this.text.trim();
                processBtJson(cache.lastBtJson);
            }
        }
    }
    // Live updates while open: NetworkManager and BlueZ D-Bus signals (state, access points,
    // devices) trigger a debounced refresh of the visible tab. Nothing runs while closed.
    Process {
        id: netEvents
        running: window.isPopupActive
        command: ["dbus-monitor", "--system", "type='signal',sender='org.freedesktop.NetworkManager'", "type='signal',sender='org.bluez'"]
        stdout: SplitParser {
            onRead: (line) => {
                if (line.indexOf("path=/org/bluez") !== -1) btRefresh.restart();
                else if (line.indexOf("path=/org/freedesktop/NetworkManager") !== -1) netRefresh.restart();
            }
        }
    }
    Timer {
        id: netRefresh
        interval: 300
        onTriggered: {
            if (window.activeMode === "eth" && !ethPoller.running) ethPoller.running = true;
            else if (window.activeMode === "wifi" && !wifiPoller.running) wifiPoller.running = true;
            else if (window.activeMode === "hotspot" && !hotspotPoller.running) hotspotPoller.running = true;
        }
    }
    Timer {
        id: btRefresh
        interval: 300
        onTriggered: { if (window.activeMode === "bt" && !btPoller.running) btPoller.running = true; }
    }
    // Radios never announce a newly switched-on hotspot; only a scan finds it. Scan every 5 s while
    // the scan list is on screen (Wi-Fi tab, not the connected-network info view): a scan briefly
    // leaves the connected channel, so it is skipped when nobody is looking at the list.
    Timer {
        interval: 5000
        repeat: true
        running: window.isPopupActive && window.activeMode === "wifi" && window.wifiPower === "on" && !window.showInfoView
        onTriggered: Quickshell.execDetached(["nmcli", "device", "wifi", "rescan"])
    }

    property real globalOrbitAngle: 0
    NumberAnimation on globalOrbitAngle {
        from: 0; to: Math.PI * 2; duration: 200000; loops: Animation.Infinite; running: window.isPopupActive && Config.animationsEnabled
    }

    property real introState: 0.0
    Behavior on introState { NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }

    component LoadingDots : Row {
        spacing: window.s(5)
        property color dotCol: window.text
        Repeater {
            model: 3
            Rectangle {
                width: window.s(6); height: window.s(6); radius: window.s(4); color: dotCol
                SequentialAnimation on y {
                    loops: Animation.Infinite
                    running: window.isPopupActive && Config.animationsEnabled
                    PauseAnimation { duration: index * 100 }
                    NumberAnimation { from: 0; to: window.s(-6); duration: Motion.moveMs; easing.type: Motion.moveEasing }
                    NumberAnimation { from: window.s(-6); to: 0; duration: Motion.moveMs; easing.type: Motion.exitEasing }
                    PauseAnimation { duration: (2 - index) * 100 }
                }
            }
        }
    }

    Item {
        anchors.fill: parent

        Rectangle {
            anchors.fill: parent
            radius: window.s(20)
            color: Qt.rgba(window.base.r, window.base.g, window.base.b, Config.effectivePopupOpacity)
            border.color: Config.isSolidMode ? Config.effectiveBorderColor : (Config.borderWidth > 0 ? window.surface0 : "transparent")
            border.width: Config.effectiveBorderWidth
            clip: true

            // Anti-bleed base
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: Qt.rgba(window.crust.r, window.crust.g, window.crust.b, Config.antiBleedOpacity)
                z: -1
            }


            Rectangle {
                width: parent.width * 0.8; height: width; radius: width / 2
                x: (parent.width / 2 - width / 2) + Math.cos(window.globalOrbitAngle * 2) * window.s(150)
                y: (parent.height / 2 - height / 2) + Math.sin(window.globalOrbitAngle * 2) * window.s(100)
                opacity: window.currentPower ? 0.08 : 0.02
                color: window.currentConn ? window.activeColor : window.surface2
                Behavior on color { ColorAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }
                Behavior on opacity { NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }
                visible: opacity > 0.01
            }

            Rectangle {
                width: parent.width * 0.9; height: width; radius: width / 2
                x: (parent.width / 2 - width / 2) + Math.sin(window.globalOrbitAngle * 1.5) * window.s(-150)
                y: (parent.height / 2 - height / 2) + Math.cos(window.globalOrbitAngle * 1.5) * window.s(-100)
                opacity: window.currentPower ? 0.06 : 0.01
                color: window.currentConn ? window.activeGradientSecondary : window.surface1
                Behavior on color { ColorAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }
                Behavior on opacity { NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }
                visible: opacity > 0.01
            }

            Item {
                id: radarItem
                anchors.fill: parent
                anchors.bottomMargin: window.s(80)
                opacity: window.currentPower ? 1.0 : 0.0
                scale: window.currentPower ? 1.0 : 1.05
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }
                Behavior on scale { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }

                Repeater {
                    model: 3
                    Rectangle {
                        anchors.centerIn: parent
                        width: window.s(280) + (index * window.s(170))
                        height: width
                        radius: width / 2
                        color: "transparent"

                        border.color: Object.keys(window.disconnectingDevices).length > 0 ? window.red : window.activeColor
                        border.width: Object.keys(window.disconnectingDevices).length > 0 ? window.s(2) : 1

                        Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        Behavior on border.width { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                        opacity: Object.keys(window.disconnectingDevices).length > 0 ? 0.2 : (window.currentConn ? 0.08 - (index * 0.02) : 0.03)
                        Behavior on opacity { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                    }
                }
            }

            Canvas {
                id: nodeLinesCanvas
                anchors.fill: parent
                anchors.bottomMargin: window.s(80)
                z: 0
                opacity: (window.currentConn && window.showInfoView && window.currentPower) ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }

                property real scaleTrigger: window.s(1)
                onScaleTriggerChanged: requestPaint()

                // Lightning phase driven by an animation (repaints per frame while running).
                property real lightningPhase: 0.0
                onLightningPhaseChanged: requestPaint()
                NumberAnimation on lightningPhase {
                    id: lightningAnim
                    from: 0; to: 1
                    duration: Motion.flowMs
                    loops: Animation.Infinite
                    running: window.visible && nodeLinesCanvas.opacity > 0.01 && window.currentPower && (window.showInfoView || window.isValidatingMode)
                }

                Connections {
                    target: window
                    function onGlobalOrbitAngleChanged() {
                        if (window.currentConn && window.showInfoView && window.currentPower) nodeLinesCanvas.requestPaint()
                    }
                }

                onPaint: {
                    var ctx = getContext("2d");
                    var s = window.s;
                    ctx.clearRect(0, 0, width, height);
                    if (!window.currentConn || !window.showInfoView || !window.currentPower) return;

                    var time = Date.now() / 1000;
                    ctx.lineJoin = "round";
                    ctx.lineCap = "round";

                    var tWave1 = time * 2.5;
                    var tWave2 = time * -1.5;

                    for (var i = 0; i < orbitRepeater.count; i++) {
                        var item = orbitRepeater.itemAt(i);
                        if (!item || item.introP < 0.5) continue;

                        var targetX = item.x + item.width / 2;
                        var targetY = item.y + item.height / 2;

                        function drawStrands(startX, startY, parentFade, parentWidth) {
                            var dx = targetX - startX;
                            var dy = targetY - startY;
                            var fullDist = Math.sqrt(dx * dx + dy * dy);

                            if (fullDist < s(10)) return;

                            var alpha = Math.atan2(dy, dx);
                            var cosA = Math.cos(alpha);
                            var sinA = Math.sin(alpha);

                            var coreVisualRadius = parentWidth / 2;
                            var startOffset = coreVisualRadius + s(5);
                            var endOffset = s(35);

                            var drawDist = fullDist - startOffset - endOffset;
                            if (drawDist <= 0) return;

                            var steps = 8;
                            var perpX = -sinA;
                            var perpY = cosA;

                            var sX = startX + cosA * startOffset;
                            var sY = startY + sinA * startOffset;

                            var distanceFactor = Math.max(0, 1.0 - (fullDist / 400.0));
                            var dynamicLineWidthCore = s(1.0) + (distanceFactor * s(2.0));
                            var dynamicLineWidthGlow = s(4.0) + (distanceFactor * s(4.0));
                            var dynamicAlpha = (0.2 + (distanceFactor * 0.7)) * parentFade;

                            ctx.beginPath();
                            ctx.moveTo(sX, sY);
                            for (var j = 1; j <= steps; j++) {
                                var t = j / steps;
                                var currentDist = drawDist * t;
                                var envelope = Math.sin(t * Math.PI);
                                var offset = Math.sin(tWave1 + t * 6) * s(6) * envelope + ((Math.random() - 0.5) * s(5.0) * distanceFactor);
                                ctx.lineTo(sX + cosA * currentDist + perpX * offset, sY + sinA * currentDist + perpY * offset);
                            }
                            ctx.lineWidth = dynamicLineWidthGlow;
                            ctx.strokeStyle = window.activeColor;
                            ctx.globalAlpha = dynamicAlpha * 0.15;
                            ctx.stroke();

                            ctx.lineWidth = dynamicLineWidthCore;
                            ctx.strokeStyle = Theme.text;
                            ctx.globalAlpha = dynamicAlpha;
                            ctx.stroke();

                            ctx.beginPath();
                            ctx.moveTo(sX, sY);
                            for (var k = 1; k <= steps; k++) {
                                var tk = k / steps;
                                var currentDistK = drawDist * tk;
                                var envelopeK = Math.sin(tk * Math.PI);
                                var offsetK = Math.cos(tWave2 + tk * 8) * s(12) * envelopeK + ((Math.random() - 0.5) * s(3.0) * distanceFactor);
                                ctx.lineTo(sX + cosA * currentDistK + perpX * offsetK, sY + sinA * currentDistK + perpY * offsetK);
                            }
                            ctx.lineWidth = dynamicLineWidthCore * 1.5;
                            ctx.strokeStyle = window.activeColor;
                            ctx.globalAlpha = dynamicAlpha * 0.3;
                            ctx.stroke();
                        }

                        if (item.myParentIdx === -1) {
                            for (var c = 0; c < coreRepeater.count; c++) {
                                var cItem = coreRepeater.itemAt(c);
                                if (cItem && cItem.activeTransition > 0.01) {
                                    drawStrands(cItem.x + cItem.width/2, cItem.y + cItem.height/2, cItem.activeTransition, cItem.width);
                                }
                            }
                        } else {
                            var pItem = coreRepeater.itemAt(item.myParentIdx);
                            if (pItem && pItem.activeTransition > 0.01) {
                                drawStrands(pItem.x + pItem.width/2, pItem.y + pItem.height/2, pItem.activeTransition, pItem.width);
                            }
                        }
                    }
                }
            }

            Item {
                id: orbitContainer
                anchors.fill: parent
                anchors.bottomMargin: window.s(80)
                z: 1

                Repeater {
                    id: coreRepeater
                    model: 5

                    delegate: Item {
                        id: coreContainer

                        property var myDevice: window.currentCores[index]

                        property bool isPrimary: index === 0
                        property bool hasDevice: myDevice !== null
                        property bool isReallyActive: window.currentPower && (hasDevice || (isPrimary && window.activeCoreCount === 0))

                        property real activeTransition: isReallyActive ? 1.0 : 0.0

                        Behavior on activeTransition {
                            enabled: window.introState >= 1.0;
                            NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing }
                        }

                        property real multiShift: window.activeMode === "wifi" || window.activeMode === "eth" || window.activeMode === "hotspot" ? 0.0 : window.multiTransitionState

                        width: window.currentPower ? (window.s(200) + window.hsQrGrow - (window.s(30) * multiShift) - (window.s(15) * Math.max(0, window.smoothedActiveCoreCount - 2))) : window.s(160)
                        height: width

                        property real myBaseAngle: (window.coreVisualIndices[index] / Math.max(1, window.activeCoreCount)) * Math.PI * 2
                        property real animatedBaseAngle: myBaseAngle
                        Behavior on animatedBaseAngle { NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }

                        property real coreOrbitAngle: window.globalOrbitAngle * 1.5 + animatedBaseAngle

                        property real myOrbitRadiusX: window.s(180) + (window.activeCoreCount > 2 ? window.s(20) : 0)
                        property real myOrbitRadiusY: window.s(110) + (window.activeCoreCount > 2 ? window.s(15) : 0)

                        x: (window.activeMode === "eth" || window.activeMode === "hotspot") ? (orbitContainer.width / 2 - width / 2) : ((orbitContainer.width / 2 - width / 2) + (Math.cos(coreOrbitAngle) * myOrbitRadiusX * multiShift * activeTransition))
                        y: (window.activeMode === "eth" || window.activeMode === "hotspot") ? (orbitContainer.height / 2 - height / 2) : ((orbitContainer.height / 2 - height / 2) + (Math.sin(coreOrbitAngle) * myOrbitRadiusY * multiShift * activeTransition))

                        opacity: activeTransition
                        scale: centralCore.bumpScale * (0.8 + 0.2 * activeTransition)
                        visible: opacity > 0.01

                        property string myId: myDevice ? (window.activeMode === "wifi" ? myDevice.ssid : ((window.activeMode === "eth" || window.activeMode === "hotspot") ? myDevice.id : myDevice.mac)) : "unknown"
                        property bool isMyDisconnecting: !!window.disconnectingDevices[myId]

                        property bool showScanning: isPrimary && window.currentPower && !window.currentConn && window.pendingWifiId === "" && window.activeMode !== "eth" && window.activeMode !== "hotspot"
                        property bool showConnected: window.currentConn && hasDevice && window.pendingWifiId === "" && window.hsEditId === ""
                        property bool showPassword: isPrimary && ((window.pendingWifiId !== "" && window.activeMode === "wifi") || (window.hsEditId !== "" && (window.activeMode === "hotspot" || window.hsEditId === "wf_qr")))
                        property bool showEthDisconnected: isPrimary && window.currentPower && !window.currentConn && window.activeMode === "eth"

                        MultiEffect {
                            source: centralCore
                            anchors.fill: centralCore
                            shadowEnabled: false
                            visible: false
                            shadowColor: Theme.crust
                            shadowOpacity: window.currentPower ? 0.5 : 0.0
                            shadowBlur: 1.2
                            shadowVerticalOffset: window.s(6)
                            z: -1
                            Behavior on shadowOpacity { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }
                        }

                        Rectangle {
                            id: centralCore
                            anchors.fill: parent
                            radius: width / 2

                            property real disconnectFill: 0.0
                            property bool disconnectTriggered: false
                            property real flashOpacity: 0.0
                            property real bumpScale: 1.0
                            property bool isDangerState: coreMa.containsMouse || disconnectFill > 0 || isMyDisconnecting

                            SequentialAnimation on bumpScale {
                                id: coreBumpAnim
                                running: false
                                NumberAnimation { to: 1.06; duration: Motion.settleMs; easing.type: Motion.settleEasing }
                                NumberAnimation { to: 1.0; duration: Motion.settleMs; easing.type: Motion.settleEasing }
                            }

                            gradient: Gradient {
                                orientation: Gradient.Vertical
                                GradientStop {
                                    position: 0.0
                                    color: {
                                        if (!window.currentPower) return Qt.rgba(window.primary.r, window.primary.g, window.primary.b, 0.28);
                                        if (isMyDisconnecting) return window.surface0;
                                        if (centralCore.isDangerState && window.currentConn && !showPassword) return Qt.lighter(window.red, 1.15);
                                        return window.currentConn || showPassword ? Qt.lighter(window.activeColor, 1.15) : Qt.rgba(window.primary.r, window.primary.g, window.primary.b, 0.28);
                                    }
                                    Behavior on color { ColorAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                                }
                                GradientStop {
                                    position: 1.0
                                    color: {
                                        if (!window.currentPower) return Qt.rgba(window.primary.r, window.primary.g, window.primary.b, 0.28);
                                        if (isMyDisconnecting) return window.surface0;
                                        if (centralCore.isDangerState && window.currentConn && !showPassword) return window.red;
                                        return window.currentConn || showPassword ? window.activeColor : Qt.rgba(window.primary.r, window.primary.g, window.primary.b, 0.28);
                                    }
                                    Behavior on color { ColorAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                                }
                            }

                            border.color: "transparent"
                            border.width: 0

                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                color: Theme.text
                                opacity: centralCore.flashOpacity
                                PropertyAnimation on opacity { id: coreFlashAnim; to: 0; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                            }

                            Canvas {
                                id: coreWave
                                anchors.fill: parent
                                visible: centralCore.disconnectFill > 0
                                opacity: 0.95

                                property real scaleTrigger: window.s(1)
                                onScaleTriggerChanged: requestPaint()

                                property real wavePhase: 0.0
                                NumberAnimation on wavePhase {
                                    running: window.isPopupActive && Config.animationsEnabled && centralCore.disconnectFill > 0.0 && centralCore.disconnectFill < 1.0
                                    loops: Animation.Infinite
                                    from: 0; to: Math.PI * 2; duration: Motion.flowMs; easing.type: Motion.flowEasing
                                }
                                onWavePhaseChanged: requestPaint()
                                Connections { target: centralCore; function onDisconnectFillChanged() { coreWave.requestPaint() } }

                                onPaint: {
                                    var ctx = getContext("2d");
                                    var s = window.s;
                                    ctx.clearRect(0, 0, width, height);
                                    if (centralCore.disconnectFill <= 0.001) return;

                                    var r = width / 2;
                                    var fillY = height * (1.0 - centralCore.disconnectFill);

                                    ctx.save();
                                    ctx.beginPath();
                                    ctx.arc(r, r, r, 0, 2 * Math.PI);
                                    ctx.clip();

                                    ctx.beginPath();
                                    ctx.moveTo(0, fillY);
                                    if (centralCore.disconnectFill < 0.99) {
                                        var waveAmp = s(10) * Math.sin(centralCore.disconnectFill * Math.PI);
                                        var cp1y = fillY + Math.sin(wavePhase) * waveAmp;
                                        var cp2y = fillY + Math.cos(wavePhase + Math.PI) * waveAmp;
                                        ctx.bezierCurveTo(width * 0.33, cp2y, width * 0.66, cp1y, width, fillY);
                                        ctx.lineTo(width, height);
                                        ctx.lineTo(0, height);
                                    } else {
                                        ctx.lineTo(width, 0);
                                        ctx.lineTo(width, height);
                                        ctx.lineTo(0, height);
                                    }
                                    ctx.closePath();

                                    var grad = ctx.createLinearGradient(0, 0, 0, height);
                                    grad.addColorStop(0, window.surface1.toString());
                                    grad.addColorStop(1, window.surface0.toString());
                                    ctx.fillStyle = grad;
                                    ctx.fill();
                                    ctx.restore();
                                }
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width + window.s(40)
                                height: width
                                radius: width / 2
                                color: centralCore.isDangerState && window.currentConn && !showPassword ? window.red : window.activeColor
                                opacity: (window.currentConn || showPassword) && !isMyDisconnecting ? (centralCore.isDangerState && !showPassword ? 0.3 : 0.15) : 0.0
                                z: -1
                                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                Behavior on opacity { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                                SequentialAnimation on scale {
                                    loops: Animation.Infinite; running: window.isPopupActive && Config.animationsEnabled && (window.currentConn || showPassword)
                                    NumberAnimation { to: 1.1; duration: Motion.ambientMs / 2; easing.type: Motion.ambientEasing }
                                    NumberAnimation { to: 1.0; duration: Motion.ambientMs / 2; easing.type: Motion.ambientEasing }
                                }
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width + window.s(15)
                                height: width
                                radius: width / 2
                                color: "transparent"
                                border.color: centralCore.isDangerState && !showPassword ? window.red : window.activeColor
                                Behavior on border.color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                border.width: window.s(3)
                                z: -2

                                property real pulseOp: 0.3
                                property real pulseSc: 1.0
                                opacity: ((window.currentConn || showPassword) && window.showInfoView && window.currentPower && !isMyDisconnecting) ? pulseOp : 0.0
                                scale: pulseSc

                                Timer {
                                    interval: 45
                                    running: parent.opacity > 0.01
                                    repeat: true
                                    onTriggered: {
                                        var time = Date.now() / 1000;
                                        parent.pulseOp = 0.3 + Math.sin(time * 2.5) * 0.15;
                                        parent.pulseSc = 1.02 + Math.cos(time * 3.0) * 0.02;
                                    }
                                }
                            }

                            Item {
                                anchors.fill: parent
                                opacity: showScanning ? 1.0 : 0.0
                                visible: opacity > 0.01
                                Behavior on opacity { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                                Repeater {
                                    model: 3
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: parent.width * 0.4; height: width; radius: width / 2
                                        color: "transparent"
                                        border.color: window.activeColor; border.width: window.s(2)
                                        SequentialAnimation on scale {
                                            running: window.isPopupActive && Config.animationsEnabled && showScanning; loops: Animation.Infinite
                                            PauseAnimation { duration: index * 400 }
                                            NumberAnimation { from: 1.0; to: 2.5; duration: Motion.ambientMs / 2; easing.type: Motion.settleEasing }
                                        }
                                        SequentialAnimation on opacity {
                                            running: window.isPopupActive && Config.animationsEnabled && showScanning; loops: Animation.Infinite
                                            PauseAnimation { duration: index * 400 }
                                            NumberAnimation { from: 0.8; to: 0.0; duration: Motion.ambientMs / 2; easing.type: Motion.settleEasing }
                                        }
                                    }
                                }
                                Text {
                                    anchors.centerIn: parent
                                    font.family: "Iosevka Nerd Font"
                                    font.pixelSize: window.s(48) - (window.s(16) * coreContainer.multiShift)
                                    color: window.activeColor
                                    text: window.activeMode === "wifi" ? "󰤨" : (window.activeMode === "eth" ? "󰈀" : (window.activeMode === "hotspot" ? "󰀃" : "󰂯"))
                                    SequentialAnimation on opacity {
                                        running: window.isPopupActive && Config.animationsEnabled && showScanning; loops: Animation.Infinite
                                        NumberAnimation { to: 0.5; duration: Motion.ambientMs / 3; easing.type: Motion.ambientEasing }
                                        NumberAnimation { to: 1.0; duration: Motion.ambientMs / 3; easing.type: Motion.ambientEasing }
                                    }
                                }
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: window.s(10)
                                visible: showEthDisconnected
                                opacity: visible ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                                Text { Layout.alignment: Qt.AlignHCenter; font.family: "Iosevka Nerd Font"; font.pixelSize: window.s(48); color: window.overlay0; text: "󰈂" }
                                Text { Layout.alignment: Qt.AlignHCenter; font.family: "JetBrains Mono"; font.weight: Font.Bold; font.pixelSize: window.s(Typography.body); color: window.overlay0; text: window.currentPowerPending ? (window.expectedEthPower === "on" ? "Powering On..." : "Powering Off...") : "Disconnected" }
                            }

                            Item {
                                id: pwdLayer
                                anchors.fill: parent
                                opacity: showPassword && window.pendingWifiId !== "" ? 1.0 : 0.0
                                visible: opacity > 0.01
                                scale: showPassword && window.pendingWifiId !== "" ? 1.0 : 0.8
                                Behavior on scale { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.heroEasing } }
                                Behavior on opacity { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: window.s(8)

                                    Text { Layout.alignment: Qt.AlignHCenter; font.family: "Iosevka Nerd Font"; font.pixelSize: window.s(32); color: window.crust; text: "󰤨" }

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter; Layout.maximumWidth: pwdLayer.width - window.s(40)
                                        font.family: "JetBrains Mono"; font.weight: Font.Bold; font.pixelSize: window.s(Typography.body)
                                        color: window.crust; text: window.pendingWifiSsid; elide: Text.ElideRight
                                    }

                                    Rectangle {
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.preferredWidth: pwdLayer.width - window.s(40); height: window.s(36)
                                        radius: window.s(20)
                                        color: Qt.rgba(window.crust.r, window.crust.g, window.crust.b, 0.12)
                                        border.color: wifiPasswordField.activeFocus ? window.crust : "transparent"
                                        border.width: Config.borderWidth
                                        Behavior on border.color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                                        TextInput {
                                            id: wifiPasswordField
                                            anchors.fill: parent
                                            anchors.leftMargin: window.s(15); anchors.rightMargin: window.s(15)
                                            verticalAlignment: TextInput.AlignVCenter
                                            font.family: "JetBrains Mono"; font.pixelSize: window.s(Typography.body); color: window.crust
                                            echoMode: TextInput.Password; clip: true
                                            onAccepted: {
                                                if (text.trim() !== "") {
                                                    window.connectDevice(window.activeMode, window.pendingWifiId, window.pendingWifiSsid, text);
                                                    window.pendingWifiId = ""; window.pendingWifiSsid = ""; text = "";
                                                    window.forceActiveFocus();
                                                }
                                            }
                                            Keys.onEscapePressed: (event) => { window.pendingWifiId = ""; window.pendingWifiSsid = ""; text = ""; window.forceActiveFocus(); }
                                        }
                                    }
                                }

                                Timer { id: deferFocusTimer; interval: 50; onTriggered: wifiPasswordField.forceActiveFocus() }
                                onVisibleChanged: { if (visible) { wifiPasswordField.text = ""; deferFocusTimer.start(); } }
                            }

                            Item {
                                id: hsLayer
                                readonly property bool editing: showPassword && window.pendingWifiId === ""
                                readonly property bool isField: window.hsEditId === "hs_name" || window.hsEditId === "hs_pass"
                                readonly property bool isDevice: window.hsEditId.indexOf("hs_dev_") === 0
                                readonly property string devMac: isDevice ? window.hsEditId.substring(7) : ""
                                readonly property var blockedList: (window.hotspotConnected && window.hotspotConnected.blocked) ? window.hotspotConnected.blocked : []
                                anchors.fill: parent
                                opacity: editing ? 1.0 : 0.0
                                visible: opacity > 0.01
                                scale: editing ? 1.0 : 0.8
                                Behavior on scale { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.heroEasing } }
                                Behavior on opacity { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                                // Refill and refocus on every open, including a switch from another editor.
                                Connections {
                                    target: window
                                    function onHsEditorOpened() {
                                        if (hsLayer.isField) {
                                            hsField.text = window.hsEditText;
                                            hsFocusTimer.restart();
                                        }
                                    }
                                }
                                Timer {
                                    id: hsFocusTimer; interval: 50
                                    onTriggered: hsField.forceActiveFocus()
                                }

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    width: hsLayer.width - window.s(40)
                                    spacing: window.s(8)

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        font.family: "Iosevka Nerd Font"; font.pixelSize: window.s(32); color: window.crust
                                        visible: !window.hsIsQr
                                        text: window.hsEditId === "hs_name" ? "󰖩" : (window.hsEditId === "hs_pass" ? "󰌾" : (hsLayer.isDevice ? "󰡉" : "󰂭"))
                                    }

                                    Text {
                                        visible: !window.hsIsQr
                                        Layout.alignment: Qt.AlignHCenter; Layout.maximumWidth: hsLayer.width - window.s(40)
                                        font.family: "JetBrains Mono"; font.weight: Font.Bold; font.pixelSize: window.s(Typography.body)
                                        color: window.crust; elide: Text.ElideRight
                                        text: {
                                            if (window.hsEditId === "hs_name") return "Network name";
                                            if (window.hsEditId === "hs_pass") return "Password";
                                            if (window.hsEditId === "hs_qr") return "Scan to join";
                                            if (hsLayer.isDevice) {
                                                const list = (window.hotspotConnected && window.hotspotConnected.devices) ? window.hotspotConnected.devices : [];
                                                for (let i = 0; i < list.length; i++) if (list[i].mac === hsLayer.devMac) return list[i].name || list[i].mac;
                                                return hsLayer.devMac;
                                            }
                                            return "Blocked";
                                        }
                                    }

                                    Rectangle {
                                        visible: window.hsIsQr && window.hsQrSource !== ""
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.preferredWidth: hsLayer.width * 0.64; Layout.preferredHeight: Layout.preferredWidth
                                        radius: window.s(14)
                                        color: window.hsQrLight
                                        Image {
                                            anchors.fill: parent
                                            source: window.hsQrSource
                                            sourceSize.width: parent.width * 3; sourceSize.height: parent.width * 3
                                            fillMode: Image.PreserveAspectFit
                                            cache: false
                                        }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: window.hsEditId = "" }
                                    }

                                    Rectangle {
                                        visible: hsLayer.isField
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.preferredWidth: hsLayer.width - window.s(40); height: window.s(36)
                                        radius: window.s(20)
                                        color: Qt.rgba(window.crust.r, window.crust.g, window.crust.b, 0.12)
                                        border.color: hsField.activeFocus ? window.crust : "transparent"
                                        border.width: Config.borderWidth
                                        Behavior on border.color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                                        TextInput {
                                            id: hsField
                                            anchors.fill: parent
                                            anchors.leftMargin: window.s(15); anchors.rightMargin: window.s(15)
                                            verticalAlignment: TextInput.AlignVCenter
                                            font.family: "JetBrains Mono"; font.pixelSize: window.s(Typography.body); color: window.crust
                                            selectionColor: Qt.rgba(window.crust.r, window.crust.g, window.crust.b, 0.25)
                                            selectedTextColor: window.crust
                                            clip: true
                                            onAccepted: if (text.trim() !== "") window.runHs([window.hsEditId === "hs_pass" ? "set-pass" : "set-name", text])
                                            Keys.onEscapePressed: (event) => { window.hsEditId = ""; window.forceActiveFocus(); }
                                        }
                                    }

                                    Text {
                                        visible: window.hsEditId === "hs_pass"
                                        Layout.alignment: Qt.AlignHCenter
                                        font.family: "JetBrains Mono"; font.pixelSize: window.s(Typography.small); color: window.crust
                                        opacity: genMa.containsMouse ? 1.0 : 0.7
                                        Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }
                                        text: "Generate new"
                                        MouseArea { id: genMa; anchors.fill: parent; anchors.margins: -window.s(6); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: window.runHs(["new-pass"]) }
                                    }

                                    RowLayout {
                                        visible: hsLayer.isDevice
                                        Layout.alignment: Qt.AlignHCenter
                                        spacing: window.s(18)
                                        Text {
                                            font.family: "JetBrains Mono"; font.pixelSize: window.s(Typography.small); color: window.crust
                                            opacity: kickMa.containsMouse ? 1.0 : 0.7
                                            Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }
                                            text: "Disconnect"
                                            MouseArea { id: kickMa; anchors.fill: parent; anchors.margins: -window.s(6); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: window.runHs(["kick", hsLayer.devMac]) }
                                        }
                                        Text {
                                            font.family: "JetBrains Mono"; font.pixelSize: window.s(Typography.small); color: window.crust
                                            opacity: blockMa.containsMouse ? 1.0 : 0.7
                                            Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }
                                            text: "Block"
                                            MouseArea { id: blockMa; anchors.fill: parent; anchors.margins: -window.s(6); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: window.runHs(["block", hsLayer.devMac]) }
                                        }
                                    }

                                    Repeater {
                                        model: window.hsEditId === "hs_blocked" ? hsLayer.blockedList.slice(0, 3) : []
                                        delegate: Text {
                                            required property var modelData
                                            Layout.alignment: Qt.AlignHCenter
                                            font.family: "JetBrains Mono"; font.pixelSize: window.s(Typography.caption); color: window.crust
                                            opacity: unblockMa.containsMouse ? 1.0 : 0.7
                                            Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }
                                            text: modelData + "  ×"
                                            MouseArea { id: unblockMa; anchors.fill: parent; anchors.margins: -window.s(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: window.runHs(["unblock", modelData]) }
                                        }
                                    }

                                    Text {
                                        visible: window.hsEditError !== ""
                                        Layout.alignment: Qt.AlignHCenter; Layout.maximumWidth: hsLayer.width - window.s(40)
                                        font.family: "JetBrains Mono"; font.pixelSize: window.s(Typography.caption); color: window.crust
                                        wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                                        text: window.hsEditError
                                    }
                                }
                            }

                            Item {
                                anchors.fill: parent
                                opacity: showConnected ? 1.0 : 0.0
                                visible: opacity > 0.01
                                scale: showConnected ? 1.0 : 0.95
                                Behavior on scale { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.heroEasing } }
                                Behavior on opacity { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                                ColumnLayout {
                                    id: baseCoreText
                                    anchors.centerIn: parent
                                    spacing: window.s(4)

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        font.family: "Iosevka Nerd Font"
                                        font.pixelSize: window.s(48) - (window.s(16) * coreContainer.multiShift)
                                        color: isMyDisconnecting ? window.overlay1 : window.crust
                                        text: isMyDisconnecting ? "" : (coreMa.containsMouse ? (window.activeMode === "wifi" ? "󰖪" : (window.activeMode === "eth" ? "󰈂" : (window.activeMode === "hotspot" ? "󰐥" : "󰂲"))) : (coreContainer.myDevice ? (coreContainer.myDevice.icon || (window.activeMode === "wifi" ? "󰤨" : (window.activeMode === "eth" ? "󰈀" : (window.activeMode === "hotspot" ? "󰀃" : "󰂯")))) : ""))
                                        Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                    }
                                    LoadingDots { Layout.alignment: Qt.AlignHCenter; visible: isMyDisconnecting; dotCol: window.overlay1 }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.maximumWidth: window.s(150) - (window.s(50) * coreContainer.multiShift)
                                        horizontalAlignment: Text.AlignHCenter
                                        font.family: "JetBrains Mono"; font.weight: Font.Black
                                        font.pixelSize: window.s(Typography.title) - (window.s(4) * coreContainer.multiShift)
                                        color: isMyDisconnecting ? window.overlay1 : window.crust
                                        text: coreContainer.myDevice ? (window.activeMode === "wifi" ? coreContainer.myDevice.ssid : coreContainer.myDevice.name) : ""
                                        elide: Text.ElideRight
                                        Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        font.family: "JetBrains Mono"; font.weight: Font.Bold; font.pixelSize: window.s(Typography.small)
                                        color: isMyDisconnecting ? window.overlay1 : (coreMa.containsMouse ? window.crust : Qt.rgba(window.crust.r, window.crust.g, window.crust.b, 0.60))
                                        text: isMyDisconnecting ? "Disconnecting..." : (centralCore.disconnectFill > 0.01 ? "Hold..." : (window.activeMode === "hotspot" ? "On" : "Connected"))
                                        Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                    }
                                }

                                Item {
                                    id: waveClipItem
                                    anchors.bottom: parent.bottom
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: Math.min(parent.height, Math.max(0, parent.height * centralCore.disconnectFill + window.s(8)))
                                    clip: true
                                    visible: centralCore.disconnectFill > 0

                                    ColumnLayout {
                                        spacing: window.s(4)
                                        x: waveClipItem.width / 2 - width / 2
                                        y: (centralCore.height / 2) - (height / 2) - (centralCore.height - waveClipItem.height)

                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            font.family: "Iosevka Nerd Font"
                                            font.pixelSize: window.s(48) - (window.s(16) * coreContainer.multiShift)
                                            color: window.text
                                            text: isMyDisconnecting ? "" : (coreMa.containsMouse ? (window.activeMode === "wifi" ? "󰖪" : (window.activeMode === "eth" ? "󰈂" : (window.activeMode === "hotspot" ? "󰐥" : "󰂲"))) : (coreContainer.myDevice ? (coreContainer.myDevice.icon || (window.activeMode === "wifi" ? "󰤨" : (window.activeMode === "eth" ? "󰈀" : (window.activeMode === "hotspot" ? "󰀃" : "󰂯")))) : ""))
                                        }
                                        LoadingDots { Layout.alignment: Qt.AlignHCenter; visible: isMyDisconnecting; dotCol: window.text }
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            Layout.maximumWidth: window.s(150) - (window.s(50) * coreContainer.multiShift)
                                            horizontalAlignment: Text.AlignHCenter
                                            font.family: "JetBrains Mono"; font.weight: Font.Black
                                            font.pixelSize: window.s(Typography.title) - (window.s(4) * coreContainer.multiShift)
                                            color: window.text
                                            text: coreContainer.myDevice ? (window.activeMode === "wifi" ? coreContainer.myDevice.ssid : coreContainer.myDevice.name) : ""
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            font.family: "JetBrains Mono"; font.weight: Font.Bold; font.pixelSize: window.s(Typography.small)
                                            color: window.text
                                            text: isMyDisconnecting ? "Disconnecting..." : (centralCore.disconnectFill > 0.01 ? "Hold..." : (window.activeMode === "hotspot" ? "On" : "Connected"))
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: coreMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: window.currentConn && !isMyDisconnecting && !showPassword ? Qt.PointingHandCursor : Qt.ArrowCursor

                                onPressed: {
                                    if (window.currentConn && !isMyDisconnecting && !centralCore.disconnectTriggered && !showPassword) {
                                        coreDrainAnim.stop();
                                        coreFillAnim.start();
                                    }
                                }
                                onReleased: {
                                    if (!centralCore.disconnectTriggered && !isMyDisconnecting && !showPassword) {
                                        coreFillAnim.stop();
                                        coreDrainAnim.start();
                                    }
                                }
                                onCanceled: {
                                    if (!centralCore.disconnectTriggered && !isMyDisconnecting && !showPassword) {
                                        coreFillAnim.stop();
                                        coreDrainAnim.start();
                                    }
                                }
                            }

                            NumberAnimation {
                                id: coreFillAnim
                                target: centralCore
                                property: "disconnectFill"
                                to: 1.0
                                duration: Motion.holdMs * (1.0 - centralCore.disconnectFill)
                                easing.type: Motion.holdEasing
                                onFinished: {
                                    if (!coreMa.pressed) {
                                        centralCore.disconnectFill = 0.0;
                                        return;
                                    }

                                    centralCore.disconnectTriggered = true;
                                    centralCore.flashOpacity = 0.6;
                                    coreFlashAnim.start();
                                    coreBumpAnim.start();

                                    window.playSfx("disconnect.wav");

                                    let dd = window.disconnectingDevices;
                                    dd[coreContainer.myId] = true;
                                    window.disconnectingDevices = Object.assign({}, dd);
                                    busyTimeout.restart();

                                    if (disconnectProcess.running) disconnectProcess.running = false;
                                    disconnectProcess.targetMode = window.activeMode;
                                    if (window.activeMode === "eth") disconnectProcess.command = ["nmcli", "device", "disconnect", coreContainer.myId];
                                    else if (window.activeMode === "hotspot") disconnectProcess.command = ["systemctl", "stop", "wifi-hotspot.service"];
                                    else if (window.activeMode === "wifi") disconnectProcess.command = ["bash", "-c", "nmcli connection down id '" + coreContainer.myId.replace(/'/g, "'\\''") + "' 2>/dev/null || nmcli device disconnect $(nmcli -t -f DEVICE,TYPE d | grep wifi | cut -d: -f1 | head -n1)"];
                                    else disconnectProcess.command = ["bash", window.scriptsDir + "/bluetooth_panel_logic.sh", "--disconnect", coreContainer.myId];
                                    disconnectProcess.running = true;

                                    centralCore.disconnectFill = 0.0;
                                    centralCore.disconnectTriggered = false;

                                    if (window.activeMode === "eth") ethPoller.running = true;
                                    else if (window.activeMode === "wifi") wifiPoller.running = true;
                                    else if (window.activeMode === "hotspot") hotspotPoller.running = true;
                                    else btPoller.running = true;
                                }
                            }

                            NumberAnimation {
                                id: coreDrainAnim
                                target: centralCore
                                property: "disconnectFill"
                                to: 0.0
                                duration: Motion.settleMs * centralCore.disconnectFill
                                easing.type: Motion.settleEasing
                            }
                        }
                    }
                }

                Item {
                    anchors.fill: parent
                    opacity: (window.currentPower ? 1.0 : 0.0) * (0.4 + 0.6 * window.viewSwapP)
                    scale: 0.97 + 0.03 * window.viewSwapP
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }

                    Repeater {
                        id: orbitRepeater
                        model: orbitListModel

                        delegate: Item {
                            id: floatCardDelegateContainer
                            property alias card: floatCard
                            width: window.s(170); height: window.s(60)

                            // Staggered intro for every node that enters the orbit (new or swapped in).
                            property real introP: Config.animationsEnabled ? 0.0 : 1.0
                            opacity: introP * window.hsQrFade
                            visible: opacity > 0.01
                            SequentialAnimation {
                                running: Config.animationsEnabled
                                PauseAnimation { duration: Math.max(0, Math.min(index, 8)) * Motion.staggerMs }
                                NumberAnimation { target: floatCardDelegateContainer; property: "introP"; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
                            }

                            property bool animReady: false
                            Component.onCompleted: Qt.callLater(() => { animReady = true; })

                            property int myParentIdx: model.parentIndex !== undefined ? model.parentIndex : -1

                            property int siblingsCount: {
                                if (myParentIdx === -1) return 1;
                                let c = 0;
                                let m = orbitRepeater.model;
                                if (m && m.count !== undefined) {
                                    for (let i = 0; i < m.count; i++) {
                                        let d = m.get(i);
                                        if (d && (d.parentIndex !== undefined ? d.parentIndex : -1) === myParentIdx) c++;
                                    }
                                }
                                return Math.max(1, c);
                            }
                            property int localIndex: {
                                if (myParentIdx === -1) return index;
                                let idx = 0;
                                let m = orbitRepeater.model;
                                if (m && m.count !== undefined) {
                                    for (let i = 0; i < index; i++) {
                                        let d = m.get(i);
                                        if (d && (d.parentIndex !== undefined ? d.parentIndex : -1) === myParentIdx) idx++;
                                    }
                                }
                                return idx;
                            }

                            property real unifiedRatio: window.activeMode === "wifi" || window.activeMode === "eth" || window.activeMode === "hotspot" ? 0.0 : window.multiTransitionState

                            property real activeCount: (unifiedRatio > 0.5 && myParentIdx !== -1) ? siblingsCount : orbitRepeater.count
                            property real dynamicScale: activeCount > 10 ? Math.max(0.6, 12.0 / activeCount) : (unifiedRatio > 0.5 ? (window.activeCoreCount > 2 ? 0.7 : 0.8) : 1.0)

                            property real safeMultiShift: window.activeMode === "wifi" || window.activeMode === "eth" || window.activeMode === "hotspot" ? 0.0 : window.multiTransitionState
                            property var pItem: myParentIdx !== -1 ? coreRepeater.itemAt(myParentIdx) : null

                            property real parentX: pItem ? (orbitContainer.width / 2) + (Math.cos(parentCoreAngle) * pItem.myOrbitRadiusX * safeMultiShift * pItem.activeTransition) : (orbitContainer.width / 2)
                            property real parentY: pItem ? (orbitContainer.height / 2) + (Math.sin(parentCoreAngle) * pItem.myOrbitRadiusY * safeMultiShift * pItem.activeTransition) : (orbitContainer.height / 2)

                            property real parentBaseAngle: pItem ? pItem.animatedBaseAngle : 0

                            property real targetSingleBaseAngle: (index / Math.max(1, orbitRepeater.count)) * Math.PI * 2
                            property real singleBaseAngle: targetSingleBaseAngle
                            Behavior on singleBaseAngle {
                                enabled: floatCardDelegateContainer.animReady && window.isPopupActive
                                NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing }
                            }

                            property real singleLiveAngle: (window.globalOrbitAngle * 1.5) + singleBaseAngle

                            property real arcSpread: Math.PI * 0.8
                            property real targetNodeOffset: (siblingsCount > 1) ? ((localIndex / (siblingsCount - 1)) - 0.5) * arcSpread : 0
                            property real nodeOffset: targetNodeOffset
                            Behavior on nodeOffset {
                                enabled: floatCardDelegateContainer.animReady && window.isPopupActive
                                NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing }
                            }

                            property real parentCoreAngle: (window.globalOrbitAngle * 1.5) + parentBaseAngle
                            property real multiLiveAngle: myParentIdx === -1 ? singleLiveAngle : (parentCoreAngle + nodeOffset)

                            property int ringIndex: isInfoNode ? 0 : index % 2
                            property real targetRingOffset: ringIndex * window.s(40)
                            property real ringOffset: targetRingOffset
                            Behavior on ringOffset {
                                enabled: floatCardDelegateContainer.animReady && window.isPopupActive
                                NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing }
                            }

                            property real singleRadX: isInfoNode ? window.s(280) : window.s(320) + ringOffset
                            property real singleRadY: isInfoNode ? window.s(180) : window.s(200) + ringOffset

                            property real multiRadX: isInfoNode ? (myParentIdx === -1 ? 0 : (window.activeCoreCount > 2 ? window.s(180) : window.s(160))) : window.s(340) + ringOffset
                            property real multiRadY: isInfoNode ? (myParentIdx === -1 ? 0 : (window.activeCoreCount > 2 ? window.s(180) : window.s(160))) : window.s(240) + ringOffset

                            property real currentRadX: (window.activeMode === "eth" || window.activeMode === "hotspot") ? window.s(280) : ((singleRadX * (1 - unifiedRatio)) + (multiRadX * unifiedRatio))
                            property real currentRadY: (window.activeMode === "eth" || window.activeMode === "hotspot") ? window.s(180) : ((singleRadY * (1 - unifiedRatio)) + (multiRadY * unifiedRatio))
                            property real currentAngle: (singleLiveAngle * (1 - unifiedRatio)) + (multiLiveAngle * unifiedRatio)

                            property real pwrDrift: window.currentPower ? 0 : window.s(40)
                            Behavior on pwrDrift { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                            property real animRadX: currentRadX + pwrDrift
                            property real animRadY: currentRadY + pwrDrift

                            property real targetX: myParentIdx === -1
                                ? (orbitContainer.width / 2) - (width / 2) + Math.cos(currentAngle) * animRadX
                                : parentX - (width / 2) + Math.cos(currentAngle) * animRadX

                            property real targetY: myParentIdx === -1
                                ? (orbitContainer.height / 2) - (height / 2) + Math.sin(currentAngle) * animRadY
                                : parentY - (height / 2) + Math.sin(currentAngle) * animRadY

                            property real liveBob: myParentIdx === -1 && isInfoNode
                                ? Math.sin(window.globalOrbitAngle * 6) * window.s(12) * (1 - unifiedRatio)
                                : 0

                            x: targetX
                            y: targetY + liveBob

                            scale: (0.92 + 0.08 * introP) * (floatMa.pressed ? dynamicScale * 0.95 : (floatCard.locksList ? dynamicScale * 1.08 : dynamicScale)) * floatCard.bumpScale
                            Behavior on scale { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                            z: floatCard.locksList ? 10 : 1

                            MultiEffect {
                                source: floatCard
                                anchors.fill: floatCard
                                shadowEnabled: window.currentPower && floatCardDelegateContainer.opacity > 0.05
                                shadowColor: Theme.crust
                                shadowOpacity: 0.3
                                shadowBlur: 0.8
                                shadowVerticalOffset: window.s(4)
                                z: -1
                            }

                            Rectangle {
                                id: floatCard
                                anchors.fill: parent
                                radius: window.s(14)

                                property string itemId: id
                                property string itemName: window.confirmNodeId === itemId ? "Tap again" : name

                                property bool isMyBusy: window.connectingId === itemId || !!window.busyTasks[itemId]
                                property bool isFailed: window.failedId === itemId

                                property bool isPairedBT: window.activeMode === "bt" && action === "Connect"
                                property bool isTargetWifi: window.activeMode === "wifi" && !window.isWifiConn && itemId === window.targetWifiSsid
                                property bool isSpecialAction: itemId === "action_scan" || itemId === "action_settings" || itemId === "ip_0"
                                property bool isHighlighted: isPairedBT || isTargetWifi || isSpecialAction

                                property bool isCurrentlyConnected: {
                                    if (window.activeMode === "eth") return (window.ethConnected && window.ethConnected.id === itemId);
                                    if (window.activeMode === "hotspot") return false;
                                    if (window.activeMode === "wifi") return (window.wifiConnected && window.wifiConnected.ssid === itemId);
                                    for (let i = 0; i < window.btConnected.length; i++) {
                                        if (window.btConnected[i].mac === itemId) return true;
                                    }
                                    return false;
                                }

                                property bool isInteractable: !isInfoNode || isActionable
                                property bool locksList: isInteractable && (floatMa.containsMouse || floatMa.pressed || window.kbIndex === index)
                                onLocksListChanged: { if (floatCard.locksList) window.hoveredCardCount++; else window.hoveredCardCount--; }
                                Component.onDestruction: { if (floatCard.locksList) window.hoveredCardCount--; }

                                property real bumpScale: 1.0
                                SequentialAnimation on bumpScale {
                                    id: cardBumpAnim
                                    running: false
                                    NumberAnimation { to: 1.08; duration: Motion.settleMs; easing.type: Motion.settleEasing }
                                    NumberAnimation { to: 1.0; duration: Motion.settleMs; easing.type: Motion.settleEasing }
                                }

                                property real nameImplicitWidth: baseNameText.implicitWidth
                                property real nameContainerWidth: nameContainerBase.width
                                property bool doMarquee: floatMa.containsMouse && nameImplicitWidth > nameContainerWidth
                                property real textOffset: 0

                                SequentialAnimation on textOffset {
                                    running: window.isPopupActive && Config.animationsEnabled && floatCard.doMarquee
                                    loops: Animation.Infinite
                                    PauseAnimation { duration: Motion.marqueePauseMs }
                                    NumberAnimation {
                                        from: 0
                                        to: -(floatCard.nameImplicitWidth + window.s(30))
                                        duration: (floatCard.nameImplicitWidth + window.s(30)) * Motion.marqueeMsPerPx
                                    }
                                }
                                onDoMarqueeChanged: if (!doMarquee) textOffset = 0;

                                property real fillLevel: 0.0
                                property bool triggered: false
                                property real flashOpacity: 0.0

                                property real renderFill: (isCurrentlyConnected) ? 1.0 : fillLevel

                                onIsFailedChanged: {
                                    if (isFailed) {
                                        triggered = false;
                                        drainAnim.start();
                                    }
                                }

                                Connections {
                                    target: window
                                    function onPendingWifiIdChanged() {
                                        if (window.pendingWifiId === "" && floatCard.fillLevel > 0 && !floatCard.isMyBusy && !floatCard.isCurrentlyConnected) {
                                            floatCard.triggered = false;
                                            drainAnim.start();
                                        }
                                    }
                                }

                                color: floatCard.locksList ? Qt.rgba(window.text.r, window.text.g, window.text.b, 0.165) : Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, 0.45)
                                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: parent.radius
                                    color: window.red
                                    opacity: floatCard.isFailed ? 0.3 : 0.0
                                    Behavior on opacity { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: window.s(14)
                                    color: "transparent"
                                    border.width: 0
                                    border.color: "transparent"
                                    visible: !floatCard.isHighlighted && !floatCard.locksList
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: window.s(14)
                                    opacity: floatCard.locksList || floatCard.isHighlighted ? 1.0 : 0.0
                                    color: "transparent"
                                    border.width: floatCard.isFailed ? (floatCard.isHighlighted && !floatCard.locksList ? 1 : window.s(2)) : 0
                                    border.color: floatCard.isFailed ? window.red : "transparent"
                                    Behavior on border.color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                    Behavior on opacity { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: floatCard.isHighlighted && !floatCard.locksList ? 1 : window.s(2)
                                        radius: window.s(14)
                                        color: window.base
                                        opacity: floatCard.locksList ? 0.9 : 1.0
                                        Behavior on opacity { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                    }

                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: floatCard.isFailed ? Qt.lighter(window.red, 1.15) : Qt.lighter(window.activeColor, 1.15) }
                                        GradientStop { position: 1.0; color: floatCard.isFailed ? window.red : window.activeColor }
                                    }
                                    z: -1
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: window.s(14)
                                    color: Theme.text
                                    opacity: floatCard.flashOpacity
                                    PropertyAnimation on opacity { id: cardFlashAnim; to: 0; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                                    z: 5
                                }

                                Canvas {
                                    id: waveCanvas
                                    anchors.fill: parent

                                    property real scaleTrigger: window.s(1)
                                    onScaleTriggerChanged: requestPaint()

                                    property real wavePhase: 0.0

                                    NumberAnimation on wavePhase {
                                        running: floatCard.renderFill > 0.0 && floatCard.renderFill < 1.0
                                        loops: Animation.Infinite
                                        from: 0; to: Math.PI * 2
                                        duration: Motion.introMs
                                    }

                                    onWavePhaseChanged: requestPaint()
                                    Connections { target: floatCard; function onRenderFillChanged() { waveCanvas.requestPaint() } }

                                    onPaint: {
                                        var ctx = getContext("2d");
                                        var s = window.s;
                                        ctx.clearRect(0, 0, width, height);
                                        if (floatCard.renderFill <= 0.001) return;

                                        var currentW = width * floatCard.renderFill;
                                        var r = s(14);

                                        ctx.save();
                                        ctx.beginPath();
                                        ctx.moveTo(0, 0);

                                        if (floatCard.renderFill < 0.99) {
                                            var waveAmp = s(12) * Math.sin(floatCard.renderFill * Math.PI);
                                            if (currentW - waveAmp < 0) waveAmp = currentW;
                                            var cp1x = currentW + Math.sin(wavePhase) * waveAmp;
                                            var cp2x = currentW + Math.cos(wavePhase + Math.PI) * waveAmp;

                                            ctx.lineTo(currentW, 0);
                                            ctx.bezierCurveTo(cp2x, height * 0.33, cp1x, height * 0.66, currentW, height);
                                            ctx.lineTo(0, height);
                                        } else {
                                            ctx.lineTo(width, 0);
                                            ctx.lineTo(width, height);
                                            ctx.lineTo(0, height);
                                        }
                                        ctx.closePath();
                                        ctx.clip();

                                        ctx.beginPath();
                                        ctx.moveTo(r, 0);
                                        ctx.lineTo(width - r, 0);
                                        ctx.arcTo(width, 0, width, r, r);
                                        ctx.lineTo(width, height - r);
                                        ctx.arcTo(width, height, width - r, height, r);
                                        ctx.lineTo(r, height);
                                        ctx.arcTo(0, height, 0, height - r, r);
                                        ctx.lineTo(0, r);
                                        ctx.arcTo(0, 0, r, 0, r);
                                        ctx.closePath();

                                        var grad = ctx.createLinearGradient(0, 0, currentW, 0);
                                        grad.addColorStop(0, Qt.lighter(window.activeColor, 1.15).toString());
                                        grad.addColorStop(1, window.activeColor.toString());
                                        ctx.fillStyle = grad;
                                        ctx.fill();

                                        ctx.restore();
                                    }
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: parent.radius
                                    color: "transparent"
                                    border.color: window.activeColor
                                    border.width: window.s(2)
                                    visible: parent.isHighlighted && !parent.isMyBusy && !parent.isCurrentlyConnected && !parent.isFailed

                                    SequentialAnimation on scale {
                                        loops: Animation.Infinite; running: window.isPopupActive && parent.visible && Config.animationsEnabled
                                        NumberAnimation { to: 1.15; duration: Motion.ambientMs / 3; easing.type: Motion.ambientEasing }
                                        NumberAnimation { to: 1.0; duration: Motion.ambientMs / 3; easing.type: Motion.ambientEasing }
                                    }
                                    SequentialAnimation on opacity {
                                        loops: Animation.Infinite; running: window.isPopupActive && parent.visible && Config.animationsEnabled
                                        NumberAnimation { to: 0.0; duration: Motion.ambientMs / 3; easing.type: Motion.ambientEasing }
                                        NumberAnimation { to: 0.8; duration: Motion.ambientMs / 3; easing.type: Motion.ambientEasing }
                                    }
                                }

                                RowLayout {
                                    id: baseTextRow
                                    anchors.fill: parent
                                    anchors.margins: window.s(12)
                                    spacing: window.s(10)

                                    Text {
                                        font.family: "Iosevka Nerd Font"
                                        font.pixelSize: window.s(Typography.heading)
                                        color: floatCard.isFailed ? window.red : (floatCard.isMyBusy ? window.text : window.activeColor)
                                        text: icon
                                        Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: window.s(2)

                                        Item {
                                            id: nameContainerBase
                                            Layout.fillWidth: true
                                            height: window.s(18)
                                            clip: true

                                            Text {
                                                id: baseNameText
                                                anchors.left: parent.left
                                                anchors.leftMargin: floatCard.textOffset
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: floatCard.itemName
                                                font.family: "JetBrains Mono"
                                                font.weight: Font.Bold
                                                font.pixelSize: window.s(Typography.body)
                                                color: floatCard.isFailed ? window.red : (floatCard.isHighlighted ? window.activeColor : window.text)
                                                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                            }
                                            Text {
                                                anchors.left: baseNameText.right
                                                anchors.leftMargin: window.s(30)
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: floatCard.doMarquee
                                                text: floatCard.itemName
                                                font.family: "JetBrains Mono"
                                                font.weight: Font.Bold
                                                font.pixelSize: window.s(Typography.body)
                                                color: floatCard.isFailed ? window.red : (floatCard.isHighlighted ? window.activeColor : window.text)
                                                Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                            }
                                        }

                                        Text {
                                            font.family: "JetBrains Mono"
                                            font.pixelSize: window.s(Typography.caption)
                                            color: floatCard.isFailed ? window.maroon : (floatCard.isMyBusy ? window.activeColor : window.overlay0)
                                            text: floatCard.isFailed ? "Connection Failed" : (floatCard.isMyBusy ? "Connecting..." : (floatCard.renderFill > 0.1 && floatCard.renderFill < 1.0 ? floatCard.itemId === "ip_0" ? floatCard.triggered ? "Copied!" : "Hold to copy...": "Hold..." : action))
                                            Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                        }
                                    }
                                }

                                Item {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: floatCard.width * floatCard.renderFill
                                    clip: true

                                    RowLayout {
                                        x: baseTextRow.x; y: baseTextRow.y
                                        width: baseTextRow.width; height: baseTextRow.height
                                        spacing: window.s(10)

                                        Text { font.family: "Iosevka Nerd Font"; font.pixelSize: window.s(Typography.heading); color: window.crust; text: icon }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: window.s(2)

                                            Item {
                                                Layout.fillWidth: true
                                                height: window.s(18)
                                                clip: true

                                                Text {
                                                    id: filledNameText
                                                    anchors.left: parent.left
                                                    anchors.leftMargin: floatCard.textOffset
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: floatCard.itemName
                                                    font.family: "JetBrains Mono"; font.weight: Font.Bold; font.pixelSize: window.s(Typography.body); color: window.crust
                                                }
                                                Text {
                                                    anchors.left: filledNameText.right
                                                    anchors.leftMargin: window.s(30)
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    visible: floatCard.doMarquee
                                                    text: floatCard.itemName
                                                    font.family: "JetBrains Mono"; font.weight: Font.Bold; font.pixelSize: window.s(Typography.body); color: window.crust
                                                }
                                            }
                                            Text {
                                                font.family: "JetBrains Mono"; font.pixelSize: window.s(Typography.caption); color: window.crust
                                                text: floatCard.isMyBusy ? "Connecting..." : (floatCard.renderFill > 0.1 && floatCard.renderFill < 1.0 ? floatCard.itemId === "ip_0" ? floatCard.triggered ? "Copied!" : "Hold to copy..." : "Hold..." : action)
                                            }
                                        }
                                    }
                                }

                                function activateCard() {
                                    if (!floatCard.isInteractable || floatCard.triggered || floatCard.isMyBusy || floatCard.isCurrentlyConnected) return;

                                    floatCard.triggered = true;
                                    floatCard.flashOpacity = 0.6;
                                    cardFlashAnim.start();
                                    cardBumpAnim.start();

                                    if (cmdStr === "TOGGLE_VIEW") {
                                        window.playSfx("switch.wav");
                                        floatCard.triggered = false;
                                        window.isInteractingWithCard = false;
                                        window.hoveredCardCount = 0;
                                        drainAnim.start();
                                        // Toggling rebuilds the orbit model and destroys this delegate; run it after the handler returns.
                                        const w = window;
                                        Qt.callLater(() => w.toggleInfoView());
                                    } else if (isInfoNode && floatCard.itemId === "wf_qr") {
                                        window.playSfx("switch.wav");
                                        window.openHsEditor("wf_qr");
                                        floatCard.triggered = false;
                                        drainAnim.start();
                                    } else if (isInfoNode && window.activeMode === "hotspot" && floatCard.itemId.indexOf("hs_") === 0 && action !== "IP Address") {
                                        window.playSfx("switch.wav");
                                        window.openHsEditor(floatCard.itemId);
                                        floatCard.triggered = false;
                                        drainAnim.start();
                                    } else if (isInfoNode && action === "IP Address") {
                                        if (name && name !== "No IP" && name !== "Unknown") {
                                            window.playSfx("switch.wav");
                                            let safeIp = name.replace(/'/g, "'\\''");
                                            Quickshell.execDetached(["bash", "-c", "printf '%s' '" + safeIp + "' | wl-copy && notify-send -a 'Network' 'IP copied'"]);
                                        }
                                        floatCard.triggered = true;
                                        drainAnim.start();
                                    } else if (isInfoNode && cmdStr) {
                                        window.playSfx("switch.wav");
                                        if (confirm && window.confirmNodeId !== floatCard.itemId) {
                                            window.confirmNodeId = floatCard.itemId;
                                            confirmTimer.restart();
                                        } else {
                                            confirmTimer.stop();
                                            window.runNodeCmd(cmdStr);
                                        }
                                        floatCard.triggered = false;
                                        drainAnim.start();
                                    } else {
                                        let sec = typeof security !== "undefined" && security ? security.trim().toLowerCase() : "";
                                        let isSecure = sec !== "" && sec !== "open" && sec !== "--" && sec !== "none";
                                        let isSaved = !!saved;

                                        if (window.activeMode === "wifi" && isSecure && !isSaved) {
                                            window.pendingWifiSsid = ssid;
                                            window.pendingWifiId = floatCard.itemId;
                                        } else {
                                            window.connectDevice(window.activeMode, floatCard.itemId, window.activeMode === "wifi" ? ssid : (window.activeMode === "eth" ? floatCard.itemId : mac), "");
                                        }
                                    }
                                }

                                MouseArea {
                                    id: floatMa
                                    anchors.fill: parent
                                    hoverEnabled: floatCard.isInteractable

                                    cursorShape: (floatCard.triggered || floatCard.isMyBusy || floatCard.renderFill === 1.0 || !floatCard.isInteractable) ? Qt.ArrowCursor : Qt.PointingHandCursor

                                    preventStealing: true

                                    onPressed: {
                                        window.isInteractingWithCard = true;
                                        if (floatCard.isInteractable && !floatCard.triggered && !floatCard.isMyBusy && floatCard.fillLevel < 1.0) {
                                            if (window.pendingWifiId !== "") {
                                                window.pendingWifiId = ""; window.pendingWifiSsid = "";
                                            }
                                            drainAnim.stop();
                                            fillAnim.start();
                                        }
                                    }
                                    onReleased: {
                                        window.isInteractingWithCard = false;
                                        if (floatCard.isInteractable && !floatCard.triggered && !floatCard.isMyBusy && floatCard.fillLevel < 1.0) {
                                            fillAnim.stop();
                                            drainAnim.start();
                                        }
                                    }
                                    onCanceled: {
                                        window.isInteractingWithCard = false;
                                        if (floatCard.isInteractable && !floatCard.triggered && !floatCard.isMyBusy && floatCard.fillLevel < 1.0) {
                                            fillAnim.stop();
                                            drainAnim.start();
                                        }
                                    }
                                }

                                NumberAnimation {
                                    id: fillAnim
                                    target: floatCard
                                    property: "fillLevel"
                                    to: 1.0
                                    duration: Motion.holdMs * (1.0 - floatCard.fillLevel)
                                    easing.type: Motion.holdEasing
                                    onFinished: {
                                        if (!floatMa.pressed) {
                                            drainAnim.start();
                                            return;
                                        }
                                        floatCard.activateCard();
                                    }
                                }

                                NumberAnimation {
                                    id: drainAnim
                                    target: floatCard
                                    property: "fillLevel"
                                    to: 0.0
                                    duration: Motion.settleMs * floatCard.fillLevel
                                    easing.type: Motion.settleEasing
                                    onFinished: {
                                        if (isInfoNode && action === "IP Address") {
                                            floatCard.triggered = false;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                id: bottomTabsContainer
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottomMargin: window.s(25)
                width: window.s(Math.max(360, 120 * ((window.ethPresent ? 1 : 0) + (window.wifiPresent ? 1 : 0) + (window.btPresent ? 1 : 0) + (window.hotspotPresent ? 1 : 0))))
                height: window.s(54)
                radius: window.s(14)
                color: Qt.rgba(window.text.r, window.text.g, window.text.b, 0.10)
                border.color: "transparent"
                border.width: 0
                visible: window.ethPresent || window.wifiPresent || window.btPresent || window.hotspotPresent

                Rectangle {
                    id: activeTabHighlight
                    y: window.s(6)
                    height: bottomTabsContainer.height - window.s(12)
                    radius: window.s(10)
                    z: 0

                    property int curIdx: {
                        if (window.activeMode === "eth") return 0;
                        if (window.activeMode === "wifi") return window.ethPresent ? 1 : 0;
                        if (window.activeMode === "bt") return window.ethPresent ? 2 : 1;
                        return window.ethPresent ? 3 : 2;
                    }
                    property int prevIdx: curIdx
                    property bool allowTabAnim: false

                    onCurIdxChanged: {
                        allowTabAnim = true;
                        if (curIdx > prevIdx) { rightAnim.duration = Motion.enterMs; leftAnim.duration = Motion.heroMs; }
                        else if (curIdx < prevIdx) { leftAnim.duration = Motion.enterMs; rightAnim.duration = Motion.heroMs; }
                        prevIdx = curIdx;
                    }

                    property Item activeItem: {
                        if (window.activeMode === "eth" && window.ethPresent) return ethTabRect;
                        if (window.activeMode === "wifi" && window.wifiPresent) return wifiTabRect;
                        if (window.activeMode === "bt" && window.btPresent) return btTabRect;
                        if (window.activeMode === "hotspot" && window.hotspotPresent) return hotspotTabRect;
                        return null;
                    }

                    property real targetLeft: activeItem ? activeItem.x : 0
                    property real targetRight: activeItem ? (activeItem.x + activeItem.width) : 0

                    property real actualLeft: targetLeft
                    property real actualRight: targetRight

                    Behavior on actualLeft {
                        enabled: activeTabHighlight.allowTabAnim && window.isPopupActive
                        NumberAnimation { id: leftAnim; duration: Motion.moveMs; easing.type: Motion.moveEasing }
                    }
                    Behavior on actualRight {
                        enabled: activeTabHighlight.allowTabAnim && window.isPopupActive
                        NumberAnimation { id: rightAnim; duration: Motion.moveMs; easing.type: Motion.moveEasing }
                    }

                    x: window.s(6) + actualLeft
                    width: Math.max(0, actualRight - actualLeft)
                    opacity: activeItem ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.lighter(window.activeColor, 1.15) }
                        GradientStop { position: 1.0; color: window.activeColor }
                    }
                }

                RowLayout {
                    id: tabsLayout
                    anchors.fill: parent
                    anchors.margins: window.s(6)
                    spacing: window.s(6)

                    Rectangle {
                        id: ethTabRect
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: window.ethPresent
                        radius: window.s(10)
                        color: window.activeMode === "eth" ? "transparent" : (ethTabMa.containsMouse ? window.surface1 : "transparent")
                        Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: window.s(8)
                            Text { font.family: "Iosevka Nerd Font"; font.pixelSize: window.s(Typography.subheading); color: window.activeMode === "eth" ? window.crust : window.text; text: "󰈀"; Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } } }
                            Text { font.family: "JetBrains Mono"; font.weight: Font.Black; font.pixelSize: window.s(Typography.body); color: window.activeMode === "eth" ? window.crust : window.text; text: "Ethernet"; Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } } }
                        }
                        MouseArea {
                            id: ethTabMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (window.pendingWifiId !== "") { window.pendingWifiId = ""; window.pendingWifiSsid = ""; }
                                if (window.activeMode !== "eth") {
                                    activeTabHighlight.allowTabAnim = true;
                                    window.powerAnimAllowed = false;
                                    powerAnimBlocker.restart();
                                    window.playSfx("switch.wav");
                                    window.activeMode = "eth";
                                }
                            }
                        }
                    }

                    Rectangle { visible: window.ethPresent && (window.wifiPresent || window.btPresent); width: 1; Layout.fillHeight: true; Layout.margins: window.s(5); color: Qt.rgba(window.text.r, window.text.g, window.text.b, 0.20) }

                    Rectangle {
                        id: wifiTabRect
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: window.wifiPresent
                        radius: window.s(10)

                        color: window.activeMode === "wifi" ? "transparent" : (wifiTabMa.containsMouse ? window.surface1 : "transparent")
                        Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: window.s(8)
                            Text { font.family: "Iosevka Nerd Font"; font.pixelSize: window.s(Typography.subheading); color: window.activeMode === "wifi" ? window.crust : window.text; text: "󰤨"; Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } } }
                            Text { font.family: "JetBrains Mono"; font.weight: Font.Black; font.pixelSize: window.s(Typography.body); color: window.activeMode === "wifi" ? window.crust : window.text; text: "Wi-Fi"; Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } } }
                        }
                        MouseArea {
                            id: wifiTabMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (window.pendingWifiId !== "") { window.pendingWifiId = ""; window.pendingWifiSsid = ""; }
                                if (window.activeMode !== "wifi") {
                                    activeTabHighlight.allowTabAnim = true;
                                    window.powerAnimAllowed = false;
                                    powerAnimBlocker.restart();
                                    window.playSfx("switch.wav");
                                    window.activeMode = "wifi";
                                }
                            }
                        }
                    }

                    Rectangle { visible: window.wifiPresent && window.btPresent; width: 1; Layout.fillHeight: true; Layout.margins: window.s(5); color: Qt.rgba(window.text.r, window.text.g, window.text.b, 0.20) }

                    Rectangle {
                        id: btTabRect
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: window.btPresent
                        radius: window.s(10)
                        color: window.activeMode === "bt" ? "transparent" : (btTabMa.containsMouse ? window.surface1 : "transparent")
                        Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: window.s(8)
                            Text { font.family: "Iosevka Nerd Font"; font.pixelSize: window.s(Typography.subheading); color: window.activeMode === "bt" ? window.crust : window.text; text: "󰂯"; Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } } }
                            Text { font.family: "JetBrains Mono"; font.weight: Font.Black; font.pixelSize: window.s(Typography.body); color: window.activeMode === "bt" ? window.crust : window.text; text: "Bluetooth"; Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } } }
                        }
                        MouseArea {
                            id: btTabMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (window.pendingWifiId !== "") { window.pendingWifiId = ""; window.pendingWifiSsid = ""; }
                                if (window.activeMode !== "bt") {
                                    activeTabHighlight.allowTabAnim = true;
                                    window.powerAnimAllowed = false;
                                    powerAnimBlocker.restart();
                                    window.playSfx("switch.wav");
                                    window.activeMode = "bt";
                                }
                            }
                        }
                    }

                    Rectangle { visible: window.btPresent && window.hotspotPresent; width: 1; Layout.fillHeight: true; Layout.margins: window.s(5); color: Qt.rgba(window.text.r, window.text.g, window.text.b, 0.20) }

                    Rectangle {
                        id: hotspotTabRect
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: window.hotspotPresent
                        radius: window.s(10)
                        color: window.activeMode === "hotspot" ? "transparent" : (hotspotTabMa.containsMouse ? window.surface1 : "transparent")
                        Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: window.s(8)
                            Text { font.family: "Iosevka Nerd Font"; font.pixelSize: window.s(Typography.subheading); color: window.activeMode === "hotspot" ? window.crust : window.text; text: "󰀃"; Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } } }
                            Text { font.family: "JetBrains Mono"; font.weight: Font.Black; font.pixelSize: window.s(Typography.body); color: window.activeMode === "hotspot" ? window.crust : window.text; text: "Hotspot"; Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } } }
                        }
                        MouseArea {
                            id: hotspotTabMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (window.pendingWifiId !== "") { window.pendingWifiId = ""; window.pendingWifiSsid = ""; }
                                if (window.activeMode !== "hotspot") {
                                    activeTabHighlight.allowTabAnim = true;
                                    window.powerAnimAllowed = false;
                                    powerAnimBlocker.restart();
                                    window.playSfx("switch.wav");
                                    window.activeMode = "hotspot";
                                }
                            }
                        }
                    }
                }
            }

            Item {
                id: powerToggleContainer
                z: 100

                property bool allowPwrAnim: false
                property real pwrMorph: window.currentPower ? 1.0 : 0.0
                Behavior on pwrMorph {
                    enabled: powerToggleContainer.allowPwrAnim && window.powerAnimAllowed && window.isPopupActive;
                    NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing }
                }

                width: window.s(160) + (window.s(48) - window.s(160)) * pwrMorph
                height: width

                x: {
                    let startX = (parent.width / 2) - window.s(80);
                    let endX = parent.width - window.s(30) - window.s(48);
                    return startX + (endX - startX) * pwrMorph;
                }

                y: {
                    let startY = (parent.height - window.s(80)) / 2 - window.s(80);
                    let endY = parent.height - window.s(30) - window.s(48);
                    return startY + (endY - startY) * pwrMorph;
                }

                MultiEffect {
                    source: powerBtnRect
                    anchors.fill: powerBtnRect
                    shadowEnabled: false
                    shadowColor: Theme.crust
                    shadowOpacity: 0.4
                    shadowBlur: 1.2
                    shadowVerticalOffset: window.s(4)
                }

                Rectangle {
                    id: powerBtnRect
                    anchors.fill: parent
                    radius: width / 2

                    scale: pwrMa.pressed ? 0.95 : (pwrMa.containsMouse ? 1.05 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: window.currentPower ? "transparent" : Qt.rgba(window.primary.r, window.primary.g, window.primary.b, 0.28) }
                        GradientStop { position: 1.0; color: window.currentPower ? "transparent" : Qt.rgba(window.primary.r, window.primary.g, window.primary.b, 0.28) }
                    }

                    border.color: "transparent"
                    border.width: 0

                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        opacity: window.currentPower ? 1.0 : 0.0
                        Behavior on opacity { enabled: window.powerAnimAllowed; NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Qt.lighter(window.activeColor, 1.15) }
                            GradientStop { position: 1.0; color: window.activeColor }
                        }
                    }

                    Text {
                        id: pwrIcon
                        anchors.centerIn: parent
                        font.family: "Iosevka Nerd Font"
                        font.pixelSize: window.currentPower ? window.s(22) : window.s(64)
                        color: window.currentPower ? window.crust : window.text
                        text: window.currentPowerPending ? "󰑮" : ""
                        Behavior on font.pixelSize { enabled: window.powerAnimAllowed; NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }
                        Behavior on color { enabled: window.powerAnimAllowed; ColorAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }

                        RotationAnimation {
                            target: pwrIcon
                            property: "rotation"
                            from: 0; to: 360
                            duration: Motion.introMs
                            loops: Animation.Infinite
                            running: window.currentPowerPending
                            onRunningChanged: {
                                if (!running) pwrIcon.rotation = 0;
                            }
                        }
                    }

                    MouseArea {
                        id: pwrMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: window.togglePower()
                    }
                }
            }
        }
    }
}
