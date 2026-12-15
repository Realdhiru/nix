import QtQuick
import QtQuick.Window
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "WindowRegistry.js" as Registry

PanelWindow {
    id: masterWindow
    color: "transparent"


    Process {
        id: startupStateRestorer
        command: ["bash", Config.qsScriptsDir + "/restore_state.sh"]
        running: true
    }

    Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        // Widgets with inner Escape steps expose handleEscape(), so Escape works without keyboard focus.
        // Widgets without it keep handling Escape through key events, so the shortcut stays out of their way.
        enabled: masterWindow.isVisible && !(widgetStack.currentItem && widgetStack.currentItem.escapeHandled && typeof widgetStack.currentItem.handleEscape !== "function")
        onActivated: {
            const item = widgetStack.currentItem;
            if (item && item.escapeHandled && typeof item.handleEscape === "function") item.handleEscape();
            else switchWidget("hidden", "");
        }
    }

    Timer {
        id: reloadDelayTimer
        interval: 100
        repeat: false
        onTriggered: Quickshell.reload(true)
    }

    IpcHandler {
        id: mainIpcHandler
        target: "main"


        function reloadTheme(): void {
             Theme.reload();
        }

        function wake(): void {
             Config.wakeUp();
        }

        function forceReload(): void {
            Config.prepareForReload();
            masterWindow.saveReopenState();
            reloadDelayTimer.restart();
        }

        function openState(): string {
            return masterWindow.reopenState();
        }

        function handleCommand(cmd: string, targetWidget: string, arg: string): void {
            cmd = cmd || "";
            targetWidget = targetWidget || "";
            arg = arg || "";

            let isClosing = (masterWindow.currentActive !== "hidden" && !masterWindow.isWindowActive);
            let effectivelyActive = isClosing ? "hidden" : masterWindow.currentActive;


            if (targetWidget === "topbar" || targetWidget === "bar") {
                if (cmd === "toggle") Config.topBarVisible = !Config.topBarVisible;
                else if (cmd === "open" || cmd === "show") Config.topBarVisible = true;
                else if (cmd === "close" || cmd === "hide") Config.topBarVisible = false;
                else if (cmd === "position" || cmd === "set_position") Config.setTopBarPosition(arg || "top");
                return;
            }

            if (cmd === "close") {
                switchWidget("hidden", "");
            } else if (cmd === "toggle" || cmd === "open") {
                delayedClear.stop();

                if (targetWidget === effectivelyActive) {
                    let currentItem = widgetStack.currentItem;

                    if (arg !== "" && currentItem && currentItem.activeMode !== undefined && currentItem.activeMode !== arg) {
                        currentItem.activeMode = arg;
                    } else if (cmd === "toggle") {
                        switchWidget("hidden", "");
                    }
                } else if (getLayout(targetWidget)) {
                    switchWidget(targetWidget, arg);
                }
            } else if (getLayout(cmd)) {
                let legacyArg = targetWidget;
                delayedClear.stop();

                if (cmd === effectivelyActive) {
                    let currentItem = widgetStack.currentItem;
                    if (legacyArg !== "" && currentItem && currentItem.activeMode !== undefined && currentItem.activeMode !== legacyArg) {
                        currentItem.activeMode = legacyArg;
                    } else {
                        switchWidget("hidden", "");
                    }
                } else {
                    switchWidget(cmd, legacyArg);
                }
            }
        }
    }

    Connections {
        target: Config
        function onRequestWidgetCommand(cmd, targetWidget, arg) {
            mainIpcHandler.handleCommand(cmd, targetWidget, arg || "");
        }
    }

    WlrLayershell.namespace: "qs-master"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: masterWindow.isWindowActive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    HyprlandFocusGrab {
        id: focusGrab
        active: masterWindow.isWindowActive
        windows: [ masterWindow ]
        onCleared: {
            if (masterWindow.isWindowActive) {
                switchWidget("hidden", "");
            }
        }
    }

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    exclusionMode: ExclusionMode.Ignore
    focusable: true

    implicitWidth: masterWindow.screen ? masterWindow.screen.width : 0
    implicitHeight: masterWindow.screen ? masterWindow.screen.height : 0

    visible: isVisible

    mask: Region { item: topBarHole; intersection: Intersection.Xor }

    Item {
        id: topBarHole
        readonly property bool isVertical: Config.topBarPosition === "left"
        x: (!isVertical && masterWindow.currentActive !== "hidden" && masterWindow.animX < 10 && masterWindow.animY < height) ? masterWindow.animW : 0
        y: 0
        width: {
            if (!Config.topBarVisible) return 0;
            if (isVertical) return masterWindow.barThicknessPx;
            let w = masterWindow.width;
            if (masterWindow.currentActive !== "hidden" && masterWindow.animX < 10 && masterWindow.animY < masterWindow.barThicknessPx) w -= masterWindow.animW;
            if (masterWindow.currentActive !== "hidden" && (masterWindow.animX + masterWindow.animW) > (masterWindow.width - 10) && masterWindow.animY < masterWindow.barThicknessPx) w -= masterWindow.animW;
            return Math.max(0, w);
        }
        height: !Config.topBarVisible ? 0 : (isVertical ? masterWindow.height : masterWindow.barThicknessPx)

        Behavior on x {
            enabled: !topBarHole.isVertical && masterWindow.currentActive !== "hidden"
            NumberAnimation { duration: masterWindow.morphDuration; easing.type: Motion.moveEasing }
        }
        Behavior on width {
            enabled: !topBarHole.isVertical && masterWindow.currentActive !== "hidden"
            NumberAnimation { duration: masterWindow.morphDuration; easing.type: Motion.moveEasing }
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: masterWindow.isWindowActive
        onClicked: switchWidget("hidden", "")
    }

    property var widgetCache: ({})

    property var componentCache: ({})

    function resolveComponent(path) {
        if (!path) return null;
        if (componentCache[path]) return componentCache[path];

        let comp = Qt.createComponent(path);

        if (comp.status === Component.Ready) {
            componentCache[path] = comp;
            return comp;
        } else if (comp.status === Component.Error) {
            console.warn("QML Component compilation error for path:", path, comp.errorString());
            return null;
        } else {
            comp.statusChanged.connect(function() {
                if (comp.status === Component.Ready) {
                    componentCache[path] = comp;
                    masterWindow._layoutCacheKey = "";
                } else if (comp.status === Component.Error) {
                    console.warn("QML Component compilation error for path:", path, comp.errorString());
                }
            });
            return null;
        }
    }

    // The open widget and its tab, so a shell reload can bring it back.
    readonly property string reopenPath: Quickshell.env("XDG_RUNTIME_DIR") + "/quickshell-reopen"

    function reopenState() {
        if (masterWindow.currentActive === "hidden" || !masterWindow.isWindowActive) return "";
        const item = widgetStack.currentItem;
        const arg = (item && item.activeMode !== undefined) ? item.activeMode : masterWindow.activeArg;
        return masterWindow.currentActive + "|" + arg;
    }

    function saveReopenState() {
        const state = masterWindow.reopenState();
        if (state === "") return;
        Quickshell.execDetached(["bash", "-c", "printf '%s' \"$1\" > \"$2\"", "_", state, masterWindow.reopenPath]);
    }

    FileView {
        id: reopenFile
        path: masterWindow.reopenPath
        blockLoading: true
        printErrors: false
    }

    Component.onCompleted: {
        Config.masterWidth = masterWindow.width;
        Config.masterHeight = masterWindow.height;

        const saved = reopenFile.text().trim();
        if (saved !== "") {
            Quickshell.execDetached(["rm", "-f", masterWindow.reopenPath]);
            const parts = saved.split("|");
            Qt.callLater(() => mainIpcHandler.handleCommand("open", parts[0], parts[1] || ""));
        }
    }

    Component.onDestruction: masterWindow.saveReopenState()

    property string currentActive: "hidden"
    onCurrentActiveChanged: Config.activeWidget = currentActive

    // NOTE: the old `echo > runDir/current_widget` hook is gone — its only
    // reader (TopBar's widgetPoller) was dead code, so this was a bash spawn
    // on every widget switch feeding nothing.

    property bool isVisible: false
    property bool isWindowActive: false
    onIsWindowActiveChanged: {
        Config.isPopupOpen = isWindowActive;
        if (isWindowActive && widgetStack.currentItem) {
            widgetStack.forceActiveFocus();
            widgetStack.currentItem.forceActiveFocus();
        }
    }
    property string activeArg: ""
    property bool disableMorph: false
    property int switchGeneration: 0
    property int _pendingGen: 0

    property int morphDuration: 110
    property int morphDurationShift: 110
    property real animW: 1
    property real animH: 1
    property real animX: 0
    property real animY: 0


    property real targetW: 1
    property real targetH: 1

    // Bottom-aligned popups keep their bottom edge: Y is always bottomEdge - height.
    // null for widgets that are not bottom-aligned.
    property var bottomEdge: null

    // The bar's real thickness, from the same scale the bar itself uses.
    readonly property int barThicknessPx: Registry.s(46, Registry.getScale(width, height, globalUiScale))

    // Re-applies the widget's content height. Without this, a popup whose height
    // changes after it opens (its rows load later) keeps the old Y and floats.
    // The one place that sets a popup's position and size. t is the registry layout.
    // x/y/w/h always come out of the same layout, so nothing can drift apart.
    function placementFor(name, t, obj) {
        let w = (obj && obj.targetMasterWidth !== undefined) ? obj.targetMasterWidth : t.w;
        let h = (obj && obj.targetMasterHeight !== undefined) ? obj.targetMasterHeight : t.h;
        let cfg = Registry.WIDGETS[name];
        let x = t.rx;
        if (w !== t.w && cfg) {
            let a = cfg.anchor;
            if (a === "top-center" || a === "center" || a === "bottom-center" || a === "bar-audio") {
                x = t.rx + Math.floor((t.w - w) / 2);
            } else if (a === "top-right") {
                x = t.rx + t.w - w;
            }
        }
        return { x: x, y: Registry.placeY(t, h), w: w, h: h, bottomEdge: t.bottomEdge };
    }

    function applyPlacement(name, t, obj) {
        let p = placementFor(name, t, obj);
        masterWindow._activeName = name;
        masterWindow._activeLayout = t;
        masterWindow.bottomEdge = p.bottomEdge;
        masterWindow.animX = p.x;
        masterWindow.animY = p.y;
        masterWindow.animW = p.w;
        masterWindow.animH = p.h;
        masterWindow.targetW = p.w;
        masterWindow.targetH = p.h;
    }

    property string _activeName: ""
    property var _activeLayout: null

    function applyContentHeight() {
        if (masterWindow.currentActive === "hidden" || !masterWindow._activeLayout) return;
        applyPlacement(masterWindow._activeName, masterWindow._activeLayout, widgetStack.currentItem);
    }

    Connections {
        target: widgetStack.currentItem
        ignoreUnknownSignals: true
        function onTargetMasterHeightChanged() { masterWindow.applyContentHeight(); }
    }

    property real globalUiScale: Config.uiScale

    // Notification state/model now lives in the NotifTicker singleton, so
    // TopBar.qml's center clock box can read it directly too -- this window
    // just forwards it to widgets that need it (battery history, etc).
    property var notifModel: NotifTicker.notifModel
    property var liveNotifs: NotifTicker.liveNotifs

    property bool isStartup: true
    Timer {
        id: startupTimer
        interval: 500
        running: true
        onTriggered: masterWindow.isStartup = false
    }

    property var    _layoutCache:    ({})
    property string _layoutCacheKey: ""

    // Live per-output geometry for the offscreen-preload fallback in getLayout().
    // masterWindow.screen is the authoritative per-screen source (already used for
    // implicitWidth/implicitHeight above) and is the same live list TopBar.qml:10 and
    // SideBar.qml:12 replicate over via `model: Quickshell.screens`. Replaces the old
    // ~/.cache/quickshell/monitors.json snapshot, which was written once at startup by
    // restore_state.sh:10 and never refreshed on hotplug, and which also indexed m[0]
    // (first output) instead of the focused one. No resolution literals remain, so any
    // external monitor at any mode/scale/rotation resolves correctly.
    readonly property var _layoutScreen: {
        let s = masterWindow && masterWindow.screen ? masterWindow.screen : null;
        if (s && s.width > 0 && s.height > 0) return s;
        let sc = Quickshell.screens;
        return (sc && sc.length > 0) ? sc[0] : null;
    }

    property int monitorPhysWidth: {
        let s = _layoutScreen;
        if (!s) return 1280;
        return Math.round(s.width * ((s.scale && s.scale > 0) ? s.scale : 1.0));
    }

    property int monitorPhysHeight: {
        let s = _layoutScreen;
        if (!s) return 800;
        return Math.round(s.height * ((s.scale && s.scale > 0) ? s.scale : 1.0));
    }

    property real monitorScale: {
        let s = _layoutScreen;
        return (s && s.scale && s.scale > 0) ? s.scale : 1.0;
    }

    function getLayout(name) {
        let logicalW = (masterWindow.screen && masterWindow.screen.width > 0) ? masterWindow.screen.width : Math.round(masterWindow.monitorPhysWidth / (masterWindow.monitorScale > 0 ? masterWindow.monitorScale : 1.0));
        let logicalH = (masterWindow.screen && masterWindow.screen.height > 0) ? masterWindow.screen.height : Math.round(masterWindow.monitorPhysHeight / (masterWindow.monitorScale > 0 ? masterWindow.monitorScale : 1.0));
        let mw = masterWindow.width > 0 ? masterWindow.width : logicalW;
        let mh = masterWindow.height > 0 ? masterWindow.height : logicalH;

        let key = name + "|" + mw + "|" + mh + "|" + masterWindow.globalUiScale + "|" + Config.topBarPosition + "|" + Config.gapsOut;
        if (_layoutCacheKey === key) return _layoutCache[key];
        let result = Registry.getLayout(name, 0, 0, mw, mh, masterWindow.globalUiScale, Config.topBarPosition, Config.gapsOut, Config.topBarVisible);

        if (result && result.comp && typeof result.comp === "string") {
            result.comp = resolveComponent(result.comp);
        }

        _layoutCache = {};
        _layoutCache[key] = result;
        _layoutCacheKey = key;
        return result;
    }

    Connections {
        target: masterWindow
        function onWidthChanged()  {
            if (masterWindow.width <= 0) return;
            _layoutCacheKey = "";
            Config.masterWidth = masterWindow.width;
            handleNativeScreenChange();
        }
        function onHeightChanged() {
            if (masterWindow.height <= 0) return;
            _layoutCacheKey = "";
            Config.masterHeight = masterWindow.height;
            handleNativeScreenChange();
        }
    }

    Connections {
        target: Config
        function onTopBarPositionChanged() {
            _layoutCacheKey = "";
            handleNativeScreenChange();
        }
    }

    function handleNativeScreenChange() {
        if (masterWindow.currentActive === "hidden" || masterWindow.width <= 0 || masterWindow.height <= 0) return;


        let t = getLayout(masterWindow.currentActive);
        if (!t) return;

        masterWindow.disableMorph = true;
        let currentItem = widgetStack.currentItem;
        if (currentItem) {
            if (currentItem.layoutWidth !== undefined) currentItem.layoutWidth = t.w;
            if (currentItem.layoutHeight !== undefined) currentItem.layoutHeight = t.h;
        }
        applyPlacement(masterWindow.currentActive, t, currentItem);
        morphReenableTimer.restart();
    }

    onGlobalUiScaleChanged: { handleNativeScreenChange(); }

    Item {
        x: masterWindow.animX
        y: masterWindow.animY
        width:  masterWindow.animW
        height: masterWindow.animH
        clip: true

        Behavior on x {
            enabled: !masterWindow.disableMorph
            NumberAnimation { duration: masterWindow.morphDuration; easing.type: Motion.moveEasing }
        }
        Behavior on y {
            enabled: !masterWindow.disableMorph
            NumberAnimation { duration: masterWindow.morphDuration; easing.type: Motion.moveEasing }
        }
        Behavior on width {
            enabled: !masterWindow.disableMorph
            NumberAnimation { duration: masterWindow.morphDuration; easing.type: Motion.moveEasing }
        }
        Behavior on height {
            enabled: !masterWindow.disableMorph
            NumberAnimation { duration: masterWindow.morphDuration; easing.type: masterWindow.isWindowActive ? Motion.moveEasing : Motion.exitEasing }
        }

        scale: masterWindow.isWindowActive ? 1.0 : 0.96
        transformOrigin: Item.Center

        Behavior on scale {
            enabled: !masterWindow.disableMorph
            NumberAnimation {
                duration: Motion.fadeMs
                easing.type: masterWindow.isWindowActive ? Motion.fadeEasing : Motion.exitEasing
            }
        }

        opacity: masterWindow.isWindowActive ? 1.0 : 0.0
        Behavior on opacity {
            NumberAnimation {
                duration: Motion.fadeMs
                easing.type: masterWindow.isWindowActive ? Motion.fadeEasing : Motion.exitEasing
            }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: {
                if (widgetStack.currentItem) {
                    widgetStack.currentItem.forceActiveFocus();
                }
            }
        }

        Item {
            anchors.fill: parent

            StackView {
                id: widgetStack
                anchors.fill: parent
                focus: true

                Keys.onEscapePressed: (event) => {
                    switchWidget("hidden", "");
                    event.accepted = true;
                }

                onCurrentItemChanged: {
                    if (currentItem) currentItem.forceActiveFocus();
                }

                replaceEnter: Transition {
                    ParallelAnimation {
                        NumberAnimation {
                            property: "opacity"
                            from: 0.0; to: 1.0
                            duration: masterWindow.morphDurationShift
                            easing.type: Motion.moveEasing
                        }
                        NumberAnimation {
                            property: "scale"
                            from: 0.98; to: 1.0
                            duration: masterWindow.morphDurationShift
                            easing.type: Motion.moveEasing
                        }
                    }
                }

                replaceExit: Transition {
                    ParallelAnimation {
                        NumberAnimation {
                            property: "opacity"
                            from: 1.0; to: 0.0
                            duration: masterWindow.morphDurationShift
                            easing.type: Motion.exitEasing
                        }
                        NumberAnimation {
                            property: "scale"
                            from: 1.0; to: 0.98
                            duration: masterWindow.morphDurationShift
                            easing.type: Motion.moveEasing
                        }
                    }
                }
            }
        }
    }

    function syncActiveScreen() {
        let sc = Quickshell.screens;
        if (!sc || sc.length <= 1) return;
        let monName = "";
        try {
            if (Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.monitor && Hyprland.focusedWorkspace.monitor.name) {
                monName = Hyprland.focusedWorkspace.monitor.name;
            }
        } catch(e) {}
        if (monName) {
            for (let i = 0; i < sc.length; i++) {
                if (sc[i].name === monName) {
                    if (masterWindow.screen !== sc[i]) {
                        masterWindow.screen = sc[i];
                        _layoutCacheKey = "";
                        Config.masterWidth = sc[i].width;
                        Config.masterHeight = sc[i].height;
                    }
                    return;
                }
            }
        }
    }

    function switchWidget(newWidget, arg) {
        masterWindow.switchGeneration++;
        let gen = masterWindow.switchGeneration;
        masterWindow._pendingGen = gen;

        delayedClear.stop();

        if (newWidget === "hidden") {
            if (currentActive !== "hidden") {
                masterWindow.morphDuration = 130;
                masterWindow.disableMorph = false;
                masterWindow.isWindowActive = false;

                delayedClear.restart();
            }
        } else {
            syncActiveScreen();
            delayedClear.stop();
            if (currentActive === "hidden" || !masterWindow.isWindowActive) {
                morphReenableTimer.stop();
                masterWindow.morphDuration = 140;
                masterWindow.disableMorph = true;

                let t = getLayout(newWidget);
                applyPlacement(newWidget, t, widgetCache[newWidget]);

                masterWindow._pendingWidget = newWidget;
                masterWindow._pendingArg = arg;

                if (!widgetCache[newWidget] && t && t.comp) {
                    let initProps = {
                        "visible": false,
                        "layoutWidth": t.w,
                        "layoutHeight": t.h
                    };
                    if (newWidget === "network") {
                        initProps["activeMode"] = (arg === "wifi" || arg === "eth" || arg === "bt") ? arg : "wifi";
                    }
                    let obj = t.comp.createObject(widgetStack, initProps);
                    if (obj) {
                        if (obj.notifModel !== undefined) obj.notifModel = masterWindow.notifModel;
                        if (obj.liveNotifs !== undefined) obj.liveNotifs = masterWindow.liveNotifs;
                        widgetCache[newWidget] = obj;
                    }
                }

                teleportTimer.restart();
            } else {
                morphReenableTimer.stop();
                let isFull = (newWidget === "wallpaper");
                masterWindow.morphDuration = masterWindow.morphDurationShift;
                masterWindow.disableMorph = isFull;
                executeSwitch(newWidget, arg, isFull, gen);
            }
        }
    }

    function executeSwitch(newWidget, arg, immediate, gen) {
        if (gen !== undefined && gen !== masterWindow.switchGeneration) return;
        let t = getLayout(newWidget);
        masterWindow.currentActive = newWidget;

        masterWindow.activeArg = arg;
        if (!t || !t.comp) return;

        let props = {};
        if (newWidget === "wallpaper") props["widgetArg"] = arg;

        let targetObj = widgetCache[newWidget];
        if (!targetObj) {
            let obj = t.comp.createObject(widgetStack, props);
            if (obj) {
                if (obj.notifModel   !== undefined) obj.notifModel   = masterWindow.notifModel;
                if (obj.liveNotifs   !== undefined) obj.liveNotifs   = masterWindow.liveNotifs;
                if (obj.layoutWidth  !== undefined) obj.layoutWidth  = t.w;
                if (obj.layoutHeight !== undefined) obj.layoutHeight = t.h;
                widgetCache[newWidget] = obj;
                targetObj = obj;
            } else {
                console.warn("Failed to create widget instance for:", newWidget);
            }
        }

        applyPlacement(newWidget, t, targetObj);

        masterWindow.isVisible = true;
        masterWindow.isWindowActive = true;

        if (targetObj) {
            if (targetObj.notifModel   !== undefined) targetObj.notifModel   = masterWindow.notifModel;
            if (targetObj.liveNotifs   !== undefined) targetObj.liveNotifs   = masterWindow.liveNotifs;
            if (targetObj.layoutWidth  !== undefined) targetObj.layoutWidth  = t.w;
            if (targetObj.layoutHeight !== undefined) targetObj.layoutHeight = t.h;
            if (newWidget === "wallpaper" && targetObj.widgetArg !== undefined) targetObj.widgetArg = arg;
            if (arg !== "" && targetObj.activeMode !== undefined) targetObj.activeMode = arg;
            else if (newWidget === "network" && targetObj.activeMode !== undefined) targetObj.activeMode = "wifi";

            targetObj.visible = true;
            if (immediate) {
                widgetStack.replace(targetObj, {}, StackView.Immediate);
            } else {
                widgetStack.replace(targetObj, {});
            }
            if (targetObj.showWidget) targetObj.showWidget(arg);
            targetObj.forceActiveFocus();
        } else {
            if (immediate) {
                widgetStack.replace(t.comp, props, StackView.Immediate);
            } else {
                widgetStack.replace(t.comp, props);
            }
        }
    }

    Item {
        id: blankContainer
        visible: false
    }

    // One check 100 ms after a close starts. It hides the window only if no newer switch started
    // meanwhile. Animation-based, so it needs no timer.
    SequentialAnimation {
        id: delayedClear
        PauseAnimation { duration: 100 }
        ScriptAction {
            script: {
                if (masterWindow._pendingGen !== masterWindow.switchGeneration) return;
                if (!masterWindow.isWindowActive) {
                    masterWindow.isVisible = false;
                    masterWindow.currentActive = "hidden";
                    try {
                        widgetStack.replace(blankContainer, {}, StackView.Immediate);
                    } catch(e) {}
                    masterWindow.disableMorph = false;
                }
            }
        }
    }

    Timer {
        id: morphReenableTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (masterWindow._pendingGen !== masterWindow.switchGeneration) return;
            if (masterWindow.currentActive !== "wallpaper") {
                masterWindow.disableMorph = false;
            }
        }
    }

    property string _pendingWidget: ""
    property string _pendingArg: ""
    Timer {
        id: teleportTimer
        interval: 0
        onTriggered: {
            if (masterWindow._pendingGen !== masterWindow.switchGeneration) return;
            executeSwitch(masterWindow._pendingWidget, masterWindow._pendingArg, true, masterWindow._pendingGen);
            morphReenableTimer.restart();
        }
    }
}
