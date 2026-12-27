import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import "../"

FocusScope {
    id: window
    focus: true

    property real layoutWidth
    property real layoutHeight
    width: layoutWidth
    height: layoutHeight
    readonly property bool isPopupActive: Config.isPopupOpen && Config.activeWidget === "monitors"

    // --- Responsive Scaling Logic ---
    Scaler {
        id: scaler
        currentWidth: Screen.width
    }

    // Helper function scoped to the root Item
    function s(val) {
        return scaler.s(val);
    }

    // Custom Logger
    function debugLog(msg) {
        console.debug("[MonitorPopup]", msg);
    }

    // -------------------------------------------------------------------------
    // COLORS (Dynamic Wallust Palette)
    // -------------------------------------------------------------------------
    readonly property color base: Theme.base
    readonly property color mantle: Theme.mantle
    readonly property color crust: Theme.crust
    readonly property color text: Theme.text
    readonly property color subtext0: Theme.subtext0
    readonly property color overlay0: Theme.overlay0
    readonly property color surface0: Theme.surface0
    readonly property color surface1: Theme.surface1
    readonly property color surface2: Theme.surface2
    readonly property color primary: Theme.primary
    // Monitor illustration: dark in light mode, where crust and the surfaces are near white.
    readonly property color monitorBody: Theme.isLightMode ? window.text : window.crust
    readonly property color monitorStand: Theme.isLightMode ? Qt.lighter(window.text, 1.45) : window.surface1
    readonly property color monitorNeck: Theme.isLightMode ? Qt.lighter(window.text, 1.25) : window.surface0
    readonly property color monitorNeckInset: Theme.isLightMode ? Qt.lighter(window.text, 1.7) : window.base

    readonly property color mauve: Theme.mauve
    readonly property color blue: Theme.blue
    readonly property color yellow: Theme.yellow
    readonly property color peach: Theme.peach
    readonly property color green: Theme.green
    readonly property color red: Theme.red

    // -------------------------------------------------------------------------
    // STATE & MATH
    // -------------------------------------------------------------------------
    property int activeEditIndex: 0
    property int activeFocusIndex: 0 // 0: Res, 1: Orientation, 2: Frame, 3: Scale, 4: Apply
    property string displayMode: "extend"
    property int externalMonitorCount: 0
    property real uiScale: 0.10

    // Wayland Absolute Anchor tracking
    property int originalLayoutOriginX: 0
    property int originalLayoutOriginY: 0

    ListModel {
        id: monitorsModel
    }

    // Common presets, used as a floor so the picker is never degenerate. The
    // authoritative list is the union of these with the active monitor's real
    // Hyprland `availableModes`, so any mode an attached output actually
    // supports (2560x1440@180, 3440x1440 ultrawide, 5120x1440, arbitrary
    // laptop panels) is selectable without touching this table.
    property var _presetRes: [
        {w: 3840, h: 2160, l: "4K"},
        {w: 3440, h: 1440, l: "UWQHD"},
        {w: 2560, h: 1440, l: "QHD"},
        {w: 2880, h: 1620, l: "QHD+"},
        {w: 1920, h: 1080, l: "FHD"},
        {w: 1600, h: 900,  l: "HD+"},
        {w: 1366, h: 768,  l: "WXGA"},
        {w: 1280, h: 720,  l: "HD"},
        {w: 1024, h: 768,  l: "XGA"},
        {w: 800,  h: 600,  l: "SVGA"}
    ]

    // Extra distinct modes used ONLY to pad the 2-column grid to an even row
    // count. Must never duplicate an already-listed entry.
    property var _padRes: [
        {w: 2560, h: 1600, l: "WQXGA"},
        {w: 1920, h: 1200, l: "DCI"},
        {w: 1680, h: 1050, l: "WSXGA+"},
        {w: 1440, h: 900,  l: "WXGA+"},
        {w: 1280, h: 1024, l: "SXGA"},
        {w: 1152, h: 720,  l: "WGA"}
    ]

    function _resLabel(w, h) {
        for (let i = 0; i < _presetRes.length; i++) {
            if (_presetRes[i].w === w && _presetRes[i].h === h) return _presetRes[i].l;
        }
        return "";
    }

    // Bumped whenever the loaded monitor model or edited monitor properties
    // change. ListModel.set()/setProperty() do NOT reliably re-trigger QML
    // bindings that read via monitorsModel.get().
    // - _modelEpoch: bumped only when displayPoller reloads live monitor data
    //   (resList depends on this, NOT on pending edits, so clicking a button
    //   never rebuilds the Repeater or destroys the delegate mid-onClicked).
    // - _editEpoch: bumped on every draft edit (selection highlights, sliders,
    //   dial, and preview read this).
    property int _modelEpoch: 0
    property int _editEpoch: 0
    property int _resEpoch: 0
    property string _preferredMonitorName: ""

    function activeMon() {
        if (monitorsModel.count === 0) return null;
        if (window.activeEditIndex < 0 || window.activeEditIndex >= monitorsModel.count) return null;
        return monitorsModel.get(window.activeEditIndex);
    }

    function _activeAvailableModes() {
        window._modelEpoch;
        let m = window.activeMon();
        if (!m || !m.availableModes) return [];
        try { return JSON.parse(m.availableModes) || []; } catch(e) { return []; }
    }

    function _ratesForResolution(w, h, modes) {
        let seen = {};
        let out = [];
        let push = function(r) {
            let v = Math.round(parseFloat(r));
            if (isNaN(v) || v < 20 || v > 1000 || seen[v]) return;
            seen[v] = true;
            out.push(v);
        };
        for (let i = 0; i < modes.length; i++) {
            let parts = String(modes[i]).split("@");
            if (parts.length < 2) continue;
            let wh = parts[0].trim().split("x");
            if (parseInt(wh[0]) === w && parseInt(wh[1]) === h) {
                push(parts[1].replace(/[^0-9.]/g, ""));
            }
        }
        if (out.length === 0) {
            // Preset resolution not explicitly enumerated in availableModes:
            // offer the monitor's advertised unique refresh rates so the user
            // can still pick any panel rate (e.g. 60 or 120 Hz).
            for (let i = 0; i < modes.length; i++) {
                let parts = String(modes[i]).split("@");
                if (parts.length < 2) continue;
                push(parts[1].replace(/[^0-9.]/g, ""));
            }
        }
        out.sort(function(a, b) { return a - b; });
        return out;
    }

    function _closestValue(target, list) {
        if (!list || list.length === 0) return target;
        let best = list[0];
        let minDiff = Math.abs(list[0] - target);
        for (let i = 1; i < list.length; i++) {
            let d = Math.abs(list[i] - target);
            if (d < minDiff) {
                minDiff = d;
                best = list[i];
            }
        }
        return best;
    }

    function _resolveModeString(w, h, rate, availableModesJson) {
        let modes = [];
        try { modes = JSON.parse(availableModesJson || "[]") || []; } catch(e) {}
        let targetRate = parseFloat(rate);
        let bestExact = "";
        let bestDiff = 9999;
        for (let i = 0; i < modes.length; i++) {
            let parts = String(modes[i]).split("@");
            if (parts.length < 2) continue;
            let wh = parts[0].trim().split("x");
            if (parseInt(wh[0]) !== w || parseInt(wh[1]) !== h) continue;
            let rawRate = parts[1].replace(/[^0-9.]/g, "");
            let parsed = parseFloat(rawRate);
            if (isNaN(parsed)) continue;
            let diff = Math.abs(parsed - targetRate);
            if (diff < 0.6 && diff < bestDiff) {
                bestDiff = diff;
                bestExact = rawRate;
            }
        }
        return w + "x" + h + "@" + (bestExact.length > 0 ? bestExact : rate);
    }

    function selectResolution(w, h, accent) {
        let m = window.activeMon();
        if (!m) return;
        let idx = window.activeEditIndex;
        let modes = window._activeAvailableModes();
        let nextRates = window._ratesForResolution(w, h, modes);
        let currentRate = parseInt(m.rate) || 60;
        let nextRate = currentRate;
        if (nextRates.length > 0 && nextRates.indexOf(currentRate) === -1) {
            nextRate = window._closestValue(currentRate, nextRates);
        }
        if (accent !== undefined) window.selectedResAccent = accent;
        monitorsModel.setProperty(idx, "resW", w);
        monitorsModel.setProperty(idx, "resH", h);
        if (nextRate !== currentRate) {
            monitorsModel.setProperty(idx, "rate", nextRate.toString());
        }
        window._resEpoch++;
        window._editEpoch++;
        delayedLayoutUpdate.restart();
    }

    function selectRate(rateVal) {
        let m = window.activeMon();
        if (!m) return;
        monitorsModel.setProperty(window.activeEditIndex, "rate", rateVal.toString());
        window.selectedRateAccent = window.primary;
        window._editEpoch++;
    }

    function selectScale(scaleVal) {
        let m = window.activeMon();
        if (!m) return;
        monitorsModel.setProperty(window.activeEditIndex, "sysScale", scaleVal);
        window.selectedScaleAccent = window.primary;
        window._editEpoch++;
        delayedLayoutUpdate.restart();
    }

    function selectTransform(tf) {
        let m = window.activeMon();
        if (!m) return;
        monitorsModel.setProperty(window.activeEditIndex, "transform", tf);
        window._editEpoch++;
        delayedLayoutUpdate.restart();
    }

    function shQuote(str) {
        return "'" + String(str).replace(/'/g, "'\\''") + "'";
    }

    // Resolution picker: union of curated presets + the monitor's real modes,
    // deduped, sorted by pixel count descending. Padded to an even length so
    // the 2-column GridLayout and the Left/Right/Up/Down keyboard navigation
    // keep their row-pair invariant without a hardcoded entry count.
    // Depends ONLY on _modelEpoch + activeEditIndex (never pending resW/resH)
    // so selecting a resolution never rebuilds or destroys delegates.
    property var resList: {
        window._modelEpoch;
        let seen = {};
        let out = [];

        let push = function(w, h) {
            if (!w || !h || w < 200 || h < 200) return;
            let k = w + "x" + h;
            if (seen[k]) return;
            seen[k] = true;
            let lbl = _resLabel(w, h);
            out.push({ w: w, h: h, l: lbl.length > 0 ? lbl : (w + "x" + h), accent: window.primary });
        };

        // Real monitor modes first — exact strings straight from Hyprland.
        let modes = _activeAvailableModes();
        for (let i = 0; i < modes.length; i++) {
            let wh = String(modes[i]).split("@")[0].trim().split("x");
            let w = parseInt(wh[0]), h = parseInt(wh[1]);
            if (!isNaN(w) && !isNaN(h)) push(w, h);
        }

        // Applied live mode always reachable, even if Hyprland didn't enumerate it.
        let m = window.activeMon();
        if (m) {
            push(m.appliedResW, m.appliedResH);
        }

        for (let i = 0; i < _presetRes.length; i++) push(_presetRes[i].w, _presetRes[i].h);

        // Sort by pixel count desc, then width desc — stable, deterministic.
        out.sort(function(a, b) {
            let pa = a.w * a.h, pb = b.w * b.h;
            if (pb !== pa) return pb - pa;
            return b.w - a.w;
        });

        // Even count for the 2-column grid, padding only with modes that are
        // not already listed (duplicating an entry renders two identical tiles).
        for (let i = 0; i < _padRes.length && out.length % 2 !== 0; i++) {
            push(_padRes[i].w, _padRes[i].h);
        }
        return out;
    }

    // Refresh-rate picker: rates advertised for the currently selected
    // resolution (or the monitor's advertised unique rates for presets).
    // Falls back to the current rate so the slider is never empty.
    property var rateList: {
        window._modelEpoch;
        window._resEpoch;
        let cur = window.activeMon();
        if (!cur) return [60];
        let modes = _activeAvailableModes();
        let out = _ratesForResolution(cur.resW, cur.resH, modes);
        if (out.length === 0) {
            let v = Math.round(parseFloat(cur.rate));
            out.push((isNaN(v) || v < 20 || v > 1000) ? 60 : v);
        }
        return out;
    }

    property color selectedResAccent: window.primary
    property color selectedRateAccent: window.primary
    property color selectedScaleAccent: window.primary

    property int currentTransform: {
        window._modelEpoch;
        window._editEpoch;
        let m = window.activeMon();
        return m ? m.transform : 0;
    }
    property bool currentIsPortrait: currentTransform === 1 || currentTransform === 3

    // Fallbacks below are the model-empty case only (popup opening before its
    // one-shot `hyprctl monitors -j` collector lands). Sourced from the live
    // Quickshell.screens list rather than resolution literals so an external
    // monitor at any mode/scale is already correct on frame 0.
    property var _fallbackScreen: {
        let sc = Quickshell.screens;
        return (sc && sc.length > 0) ? sc[0] : null;
    }

    property real currentSimW: {
        window._modelEpoch;
        window._editEpoch;
        let mon = window.activeMon();
        if (!mon) {
            // Physical pixels, same units as the model — logical screen size
            // times scale, not logical px.
            let s = _fallbackScreen;
            if (!s || !(s.width > 0)) return 1280;
            let sc = (s.scale && s.scale > 0) ? s.scale : 1.0;
            return Math.round(s.width * sc);
        }
        return currentIsPortrait ? mon.resH : mon.resW;
    }
    property real currentSimH: {
        window._modelEpoch;
        window._editEpoch;
        let mon = window.activeMon();
        if (!mon) {
            let s = _fallbackScreen;
            if (!s || !(s.height > 0)) return 800;
            let sc = (s.scale && s.scale > 0) ? s.scale : 1.0;
            return Math.round(s.height * sc);
        }
        return currentIsPortrait ? mon.resW : mon.resH;
    }

    property real globalOrbitAngle: 0
    NumberAnimation on globalOrbitAngle {
        from: 0
        to: Math.PI * 2
        duration: 90000
        loops: Animation.Infinite
        running: window.isPopupActive && Config.animationsEnabled
    }

    // -------------------------------------------------------------------------
    // KEYBOARD NAVIGATION LOGIC
    // -------------------------------------------------------------------------
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Tab) {
            if (event.modifiers & Qt.ControlModifier) {
                if (monitorsModel.count > 1) {
                    window.activeEditIndex = (window.activeEditIndex + 1) % monitorsModel.count;
                }
            } else {
                window.activeFocusIndex = (window.activeFocusIndex + 1) % 5;
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Backtab) {
            if (event.modifiers & Qt.ControlModifier) {
                if (monitorsModel.count > 1) {
                    window.activeEditIndex = (window.activeEditIndex - 1 + monitorsModel.count) % monitorsModel.count;
                }
            } else {
                window.activeFocusIndex = (window.activeFocusIndex - 1 + 5) % 5;
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Left) {
            handleArrowKey("Left"); event.accepted = true;
        } else if (event.key === Qt.Key_Right) {
            handleArrowKey("Right"); event.accepted = true;
        } else if (event.key === Qt.Key_Up) {
            handleArrowKey("Up"); event.accepted = true;
        } else if (event.key === Qt.Key_Down) {
            handleArrowKey("Down"); event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (activeFocusIndex === 4) {
                window.applyPressed = true;
                window.triggerApply();
            }
            event.accepted = true;
        }
    }

    Keys.onReleased: (event) => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            window.applyPressed = false;
        }
    }

    function scrollResIntoView(idx) {
        if (typeof resFlickable === "undefined" || !resFlickable) return;
        let row = Math.floor(idx / 2);
        let rowH = window.s(42) + window.s(8);
        let targetY = row * rowH;
        if (targetY < resFlickable.contentY) {
            resFlickable.contentY = Math.max(0, targetY);
        } else if (targetY + rowH > resFlickable.contentY + resFlickable.height) {
            resFlickable.contentY = Math.min(resFlickable.contentHeight - resFlickable.height, targetY + rowH - resFlickable.height);
        }
    }

    function handleArrowKey(dir) {
        let activeMon = window.activeMon();
        if (!activeMon) return;

        if (activeFocusIndex === 0) {
            let list = window.resList;
            if (list.length === 0) return;
            let idx = 0;
            for (let i = 0; i < list.length; i++) {
                if (list[i].w === activeMon.resW && list[i].h === activeMon.resH) {
                    idx = i; break;
                }
            }

            if (dir === "Left" && idx % 2 !== 0) idx--;
            else if (dir === "Right" && idx % 2 === 0 && idx + 1 < list.length) idx++;
            else if (dir === "Up" && idx >= 2) idx -= 2;
            else if (dir === "Down" && idx + 2 < list.length) idx += 2;

            idx = Math.max(0, Math.min(list.length - 1, idx));
            window.selectResolution(list[idx].w, list[idx].h, list[idx].accent);
            scrollResIntoView(idx);
        } else if (activeFocusIndex === 1) {
            let t = activeMon.transform;
            if (dir === "Up") t = 0;
            else if (dir === "Right") t = 1;
            else if (dir === "Down") t = 2;
            else if (dir === "Left") t = 3;
            window.selectTransform(t);

        } else if (activeFocusIndex === 2) {
            let cIdx = sliderContainer.currentIndex;
            if (dir === "Left" && cIdx > 0) cIdx--;
            else if (dir === "Right" && cIdx < sliderContainer.rates.length - 1) cIdx++;
            sliderContainer.updateSelectionVisual(cIdx);
        } else if (activeFocusIndex === 3) {
            let cIdx = scaleSliderContainer.currentIndex;
            if (dir === "Left" && cIdx > 0) cIdx--;
            else if (dir === "Right" && cIdx < scaleSliderContainer.scales.length - 1) cIdx++;
            scaleSliderContainer.updateSelectionVisual(cIdx);
        }
    }

    // -------------------------------------------------------------------------
    // FLUID STARTUP ANIMATIONS
    // -------------------------------------------------------------------------
    property real introProgress: 0.0
    property real monitorScale: 0.85
    property real uiYOffset: window.s(25)
    property real screenLight: 0.0

    Component.onCompleted: startupAnim.start()
    Component.onDestruction: {
        displayPoller.running = false;
        applyProcess.running = false;
    }

    ParallelAnimation {
        id: startupAnim
        NumberAnimation { target: window; property: "introProgress"; from: 0.0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
        NumberAnimation { target: window; property: "monitorScale"; from: 0.85; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
        NumberAnimation { target: window; property: "uiYOffset"; from: window.s(25); to: 0; duration: 1800; easing.type: Motion.moveEasing }
        NumberAnimation { target: window; property: "screenLight"; from: 0.0; to: 1.0; duration: 1500; easing.type: Motion.fadeEasing }
    }
    property bool applyHovered: false
    property bool applyPressed: false
    property bool applyInFlight: false

    onActiveEditIndexChanged: {
        let m = window.activeMon();
        if (m && m.name) window._preferredMonitorName = m.name;
        window._editEpoch++;
    }

    // -------------------------------------------------------------------------
    // MATHEMATICAL PERIMETER GLUE (Virtual Coordinates - Do not scale)
    // -------------------------------------------------------------------------
    function isOverlapping(ax, ay, aw, ah, bx, by, bw, bh) {
        return ax < bx + bw && ax + aw > bx && ay < by + bh && ay + ah > by;
    }

    function isOverlappingAny(x, y, w, h, skipIdx) {
        for (let i = 0; i < monitorsModel.count; i++) {
            if (i === skipIdx) continue;
            let m = monitorsModel.get(i);
            let isP = m.transform === 1 || m.transform === 3;
            let mW = ((isP ? m.resH : m.resW) / m.sysScale) * window.uiScale;
            let mH = ((isP ? m.resW : m.resH) / m.sysScale) * window.uiScale;
            if (isOverlapping(x, y, w, h, m.uiX, m.uiY, mW, mH)) return true;
        }
        return false;
    }

    function getPerimeterSnap(pX, pY, sX, sY, sW, sH, mW, mH, snapT) {
        let edges = [
            { x1: sX - mW, x2: sX + sW, y1: sY - mH, y2: sY - mH }, // Top Edge
            { x1: sX - mW, x2: sX + sW, y1: sY + sH, y2: sY + sH }, // Bottom Edge
            { x1: sX - mW, x2: sX - mW, y1: sY - mH, y2: sY + sH }, // Left Edge
            { x1: sX + sW, x2: sX + sW, y1: sY - mH, y2: sY + sH }  // Right Edge
        ];

        let bestX = pX;
        let bestY = pY;
        let minDist = 999999;

        for (let i = 0; i < 4; i++) {
            let e = edges[i];

            let cx = Math.max(e.x1, Math.min(pX, e.x2));
            let cy = Math.max(e.y1, Math.min(pY, e.y2));

            if (Math.abs(cx - sX) < snapT) cx = sX;
            if (Math.abs(cx - (sX + sW - mW)) < snapT) cx = sX + sW - mW;
            if (Math.abs(cx - (sX + sW/2 - mW/2)) < snapT) cx = sX + sW/2 - mW/2;

            if (Math.abs(cy - sY) < snapT) cy = sY;
            if (Math.abs(cy - (sY + sH - mH)) < snapT) cy = sY + sH - mH;
            if (Math.abs(cy - (sY + sH/2 - mH/2)) < snapT) cy = sY + sH/2 - mH/2;

            let dist = Math.hypot(pX - cx, pY - cy);
            if (dist < minDist) {
                minDist = dist;
                bestX = cx;
                bestY = cy;
            }
        }
        return { x: bestX, y: bestY };
    }

    function forceLayoutUpdate() {
        if (monitorsModel.count < 2) return;

        let mIdx = window.activeEditIndex;
        let mModel = window.activeMon();
        if (!mModel) return;
        let isP = mModel.transform === 1 || mModel.transform === 3;
        let mW = ((isP ? mModel.resH : mModel.resW) / mModel.sysScale) * window.uiScale;
        let mH = ((isP ? mModel.resW : mModel.resH) / mModel.sysScale) * window.uiScale;

        let bestX = mModel.uiX;
        let bestY = mModel.uiY;
        let bestDist = 999999;

        for (let i = 0; i < monitorsModel.count; i++) {
            if (i === mIdx) continue;
            let sModel = monitorsModel.get(i);
            let sIsP = sModel.transform === 1 || sModel.transform === 3;
            let sW = ((sIsP ? sModel.resH : sModel.resW) / sModel.sysScale) * window.uiScale;
            let sH = ((sIsP ? sModel.resW : sModel.resH) / sModel.sysScale) * window.uiScale;

            let snapped = window.getPerimeterSnap(
                mModel.uiX, mModel.uiY,
                sModel.uiX, sModel.uiY,
                sW, sH, mW, mH, window.s(20)
            );

            let dist = Math.hypot(snapped.x - mModel.uiX, snapped.y - mModel.uiY);
            if (dist < bestDist) {
                bestDist = dist;
                bestX = snapped.x;
                bestY = snapped.y;
            }
        }

        monitorsModel.setProperty(mIdx, "uiX", bestX);
        monitorsModel.setProperty(mIdx, "uiY", bestY);
    }

    Timer {
        id: delayedLayoutUpdate
        interval: 10
        running: false
        repeat: false
        onTriggered: window.forceLayoutUpdate()
    }

    // -------------------------------------------------------------------------
    // NATIVE SYSTEM PROCESSES
    // -------------------------------------------------------------------------
    StackView.onActivated: {
        if (monitorsModel.count === 0 && !displayPoller.running) {
            displayPoller.running = true;
        }
    }

    function showWidget() {
        if (!applyProcess.running) {
            window.applyInFlight = false;
            if (!displayPoller.running) {
                displayPoller.running = true;
            }
        }
    }

    onVisibleChanged: {
        if (visible) {
            window.showWidget();
        }
    }

    Process {
        id: displayPoller
        command: ["timeout", "3", "hyprctl", "monitors", "all", "-j"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                let raw = this.text.trim();
                if (raw.length === 0) return;
                try {
                    let data = JSON.parse(raw);
                    let prevName = window._preferredMonitorName;
                    monitorsModel.clear();

                    if (data.length > 0) {
                        let minX = 999999, minY = 999999;

                        for (let i = 0; i < data.length; i++) {
                            if (data[i].x < minX) minX = data[i].x;
                            if (data[i].y < minY) minY = data[i].y;
                        }
                        if (minX === 999999) minX = 0;
                        if (minY === 999999) minY = 0;

                        window.originalLayoutOriginX = minX;
                        window.originalLayoutOriginY = minY;

                        let batch = [];
                        let matchedIdx = -1;
                        let focusedIdx = -1;
                        for (let i = 0; i < data.length; i++) {
                            let scl = data[i].scale !== undefined ? data[i].scale : 1.0;
                            let tf = data[i].transform !== undefined ? data[i].transform : 0;
                            let roundedRate = Math.round(data[i].refreshRate).toString();
                            let normalizedX = (data[i].x - minX) * window.uiScale;
                            let normalizedY = (data[i].y - minY) * window.uiScale;

                            batch.push({
                                name: data[i].name,
                                description: data[i].description || "",
                                resW: data[i].width,
                                resH: data[i].height,
                                appliedResW: data[i].width,
                                appliedResH: data[i].height,
                                sysScale: scl,
                                appliedScale: scl,
                                rate: roundedRate,
                                appliedRate: roundedRate,
                                bitDepth: 10,
                                uiX: normalizedX,
                                uiY: normalizedY,
                                transform: tf,
                                appliedTransform: tf,
                                disabled: !!data[i].disabled,
                                availableModes: JSON.stringify(data[i].availableModes || [])
                            });

                            if (prevName && data[i].name === prevName) matchedIdx = i;
                            if (data[i].focused) focusedIdx = i;
                        }

                        monitorsModel.append(batch);
                        let nextIdx = matchedIdx >= 0 ? matchedIdx : (focusedIdx >= 0 ? focusedIdx : 0);
                        window.activeEditIndex = Math.max(0, Math.min(batch.length - 1, nextIdx));
                        window._preferredMonitorName = batch[window.activeEditIndex].name;
                    } else {
                        window.activeEditIndex = 0;
                    }

                    let hasMirror = false;
                    let activeExtCount = 0;
                    let totalExtCount = 0;
                    let internalActive = false;
                    for (let i = 0; i < data.length; i++) {
                        if (data[i].mirrorOf && data[i].mirrorOf !== "none" && data[i].mirrorOf !== "") {
                            hasMirror = true;
                        }
                        if (data[i].name && window.isInternalName(data[i].name)) {
                            if (!data[i].disabled) internalActive = true;
                        } else if (data[i].name) {
                            totalExtCount++;
                            if (!data[i].disabled) activeExtCount++;
                        }
                    }
                    window.externalMonitorCount = totalExtCount;

                    if (hasMirror) {
                        window.displayMode = "mirror";
                    } else if (totalExtCount === 0 || activeExtCount === 0) {
                        window.displayMode = "internal";
                    } else if (!internalActive && activeExtCount > 0) {
                        window.displayMode = "external";
                    } else {
                        window.displayMode = "extend";
                    }

                    window._modelEpoch++;
                    window._resEpoch++;
                    window._editEpoch++;
                } catch(e) {
                    window.debugLog("displayPoller parse error: " + e);
                }
                if (!applyProcess.running) window.applyInFlight = false;
            }
        }
    }

    Process {
        id: applyProcess
        stderr: StdioCollector {
            id: applyStderr
        }
        onExited: (exitCode) => {
            if (exitCode === 0) {
                Quickshell.execDetached(["notify-send", "-a", "Display", "-u", "low", "Display Applied"]);
            } else {
                window.debugLog("apply failed (" + exitCode + "): " + applyStderr.text.trim());
                Quickshell.execDetached(["notify-send", "-a", "Display", "-u", "normal", "Apply Failed"]);
            }
            window.applyInFlight = false;
            displayPoller.running = false;
            displayPoller.running = true;
        }
    }

    // -------------------------------------------------------------------------
    // SYSTEM APPLY FUNCTION & DEBUG LOGGING
    // -------------------------------------------------------------------------
    function isInternalName(name) {
        if (!name) return false;
        let prefixes = ["eDP", "LVDS", "DSI", "MIPI"];
        for (let i = 0; i < prefixes.length; i++) {
            if (name.indexOf(prefixes[i]) === 0) return true;
        }
        return false;
    }

    function triggerApply() {
        if (applyInFlight || applyProcess.running || monitorsModel.count === 0) return;
        applyInFlight = true;

        flashRect.opacity = 0.8;
        applyFlashAnim.start();

        window.debugLog("================= NEW APPLY RUN =================");

        let stateDir = Quickshell.env("DESKTOP_STATE_DIR") || ((Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/desktop");
        let monitorsDir = stateDir + "/monitors";
        let intentFile = monitorsDir + "/intent.json";
        let tmpFile = intentFile + ".tmp.$$";
        let lockFile = intentFile + ".lock";
        let intent = (window.externalMonitorCount === 0)
            ? "internal"
            : ((window.displayMode === "mirror" || window.displayMode === "internal" || window.displayMode === "external") ? window.displayMode : "extend");

        // 1. Build displays dictionary keyed by desc:
        let displays = {};
        for (let i = 0; i < monitorsModel.count; i++) {
            let m = monitorsModel.get(i);
            if (!m) continue;
            let key = (m.description && m.description.length > 0) ? ("desc:" + m.description) : m.name;
            let modeStr = window._resolveModeString(m.resW, m.resH, m.rate, m.availableModes);
            displays[key] = {
                name: m.name,
                description: m.description || "",
                scale: m.sysScale,
                transform: m.transform,
                mode: modeStr,
                placement: Math.round(m.uiX / window.uiScale + window.originalLayoutOriginX) + "x" + Math.round(m.uiY / window.uiScale + window.originalLayoutOriginY)
            };
        }

        let mergeIntent = '.layout = $layout | .displays = ((.displays // {}) * $displays)';
        let stateCmd = "set -euo pipefail; mkdir -p " + window.shQuote(monitorsDir) +
            " && (flock -w 5 9 || exit 1; " +
            "if [ -s " + window.shQuote(intentFile) + " ]; then " +
            "jq --arg layout " + window.shQuote(intent) + " --argjson displays " + window.shQuote(JSON.stringify(displays)) + " " + window.shQuote(mergeIntent) + " " + window.shQuote(intentFile) + " > " + window.shQuote(tmpFile) + "; " +
            "else " +
            "jq -n --arg layout " + window.shQuote(intent) + " --argjson displays " + window.shQuote(JSON.stringify(displays)) + " '{layout: $layout, displays: $displays}' > " + window.shQuote(tmpFile) + "; fi && " +
            "mv -f " + window.shQuote(tmpFile) + " " + window.shQuote(intentFile) + ") 9>" + window.shQuote(lockFile);

        // 2. Apply via the single compositor layout manager so intent.json and live
        // output state stay in sync with startup/hotplug and avoid double modesets.
        let luaCmd = "apply_layout('" + intent + "')";
        let fullCmd = stateCmd + " && timeout 5 hyprctl eval " + window.shQuote(luaCmd);

        window.debugLog("Executing display apply: intent=" + intent);
        applyProcess.command = ["bash", "-c", fullCmd];
        applyProcess.running = true;
    }


    // -------------------------------------------------------------------------
    // UI LAYOUT
    // -------------------------------------------------------------------------
    Item {
        anchors.fill: parent
        scale: 0.95 + (0.05 * window.introProgress)
        opacity: window.introProgress

        // Anti-bleed base
        Rectangle {
            anchors.fill: parent
            radius: window.s(30)
            color: Qt.rgba(window.crust.r, window.crust.g, window.crust.b, Config.antiBleedOpacity)
            z: -1
        }

        Rectangle {
            anchors.fill: parent
            radius: window.s(30)
            color: Qt.rgba(window.base.r, window.base.g, window.base.b, Config.effectivePopupOpacity)
            border.color: Config.effectiveBorderColor
            border.width: Config.effectiveBorderWidth
            clip: true


            Rectangle {
                width: parent.width * 0.8
                height: width
                radius: width / 2
                x: (parent.width / 2 - width / 2) + Math.cos(window.globalOrbitAngle * 2) * window.s(150)
                y: (parent.height / 2 - height / 2) + Math.sin(window.globalOrbitAngle * 2) * window.s(100)
                opacity: 0.04
                color: window.selectedResAccent
                Behavior on color { ColorAnimation { duration: Motion.introMs } }
            }
            Rectangle {
                width: parent.width * 0.9
                height: width
                radius: width / 2
                x: (parent.width / 2 - width / 2) + Math.sin(window.globalOrbitAngle * 1.5) * window.s(-150)
                y: (parent.height / 2 - height / 2) + Math.cos(window.globalOrbitAngle * 1.5) * window.s(-100)
                opacity: 0.04
                color: window.selectedRateAccent
                Behavior on color { ColorAnimation { duration: Motion.introMs } }
            }

            // ==========================================
            // LEFT SIDE VISUAL AREA
            // ==========================================
            Item {
                id: leftVisualArea
                width: window.s(380)
                height: window.s(260)
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.topMargin: window.s(20)
                anchors.leftMargin: window.s(20)

                // --------------------------------------------------
                // MODE 1: SINGLE MONITOR
                // --------------------------------------------------
                Item {
                    anchors.fill: parent
                    visible: monitorsModel.count === 1

                    Item {
                        id: singleMonitorZoom
                        anchors.centerIn: parent
                        width: window.s(380)
                        height: window.s(280)

                        property real baseScale: Math.min(1.0, Math.min(2200 / window.currentSimW, 1400 / Math.max(1, window.currentSimH)))
                        scale: baseScale * window.monitorScale
                        opacity: window.introProgress
                        Behavior on baseScale { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }

                        Rectangle {
                            id: deskSurface
                            width: parent.width
                            height: window.s(16)
                            radius: window.s(8)
                            anchors.top: standBase.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            color: window.mantle
                            border.color: window.surface0
                            border.width: 1
                        }

                        Rectangle {
                            id: standBase
                            width: window.s(130)
                            height: window.s(8)
                            radius: window.s(4)
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: window.s(20)
                            anchors.horizontalCenter: parent.horizontalCenter
                            color: window.monitorStand
                        }

                        Rectangle {
                            id: standNeck
                            width: window.s(34)
                            height: window.s(70)
                            anchors.bottom: standBase.top
                            anchors.horizontalCenter: parent.horizontalCenter
                            color: window.monitorNeck
                            Rectangle {
                                width: window.s(10)
                                height: window.s(30)
                                radius: window.s(4)
                                anchors.centerIn: parent
                                color: window.monitorNeckInset
                            }
                        }

                        Rectangle {
                            id: screenBezel

                            // Fit inside a s(320) square stage preserving the REAL panel aspect —
                            // no square monitors exist. Landscape (16:9 → 320x180), portrait
                            // (9:16 → 180x320) and ultrawide all render true to life. The old math
                            // scaled w and h independently off the same s(320) base, which made
                            // every 16:9 panel a perfect square (320×1.5 × 320×1.5).
                            width: {
                                let w = Math.max(1, window.currentSimW), h = Math.max(1, window.currentSimH);
                                return w * Math.min(window.s(320) / w, window.s(320) / h);
                            }
                            height: {
                                let w = Math.max(1, window.currentSimW), h = Math.max(1, window.currentSimH);
                                return h * Math.min(window.s(320) / w, window.s(320) / h);
                            }

                            anchors.bottom: standNeck.top
                            anchors.bottomMargin: window.s(-10)
                            anchors.horizontalCenter: parent.horizontalCenter
                            radius: window.s(14)
                            color: window.monitorBody
                            border.color: window.surface2
                            border.width: window.s(2)

                            Behavior on width { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }
                            Behavior on height { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: window.s(10)
                                radius: window.s(8)
                                color: window.surface0
                                clip: true

                                Rectangle {
                                    anchors.fill: parent
                                    color: "transparent"
                                    opacity: window.screenLight

                                    gradient: Gradient {
                                        orientation: Gradient.Vertical
                                        GradientStop {
                                            position: 0.0
                                            color: Qt.tint(window.surface0, Qt.alpha(window.selectedResAccent, 0.15))
                                            Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                        }
                                        GradientStop {
                                            position: 1.0
                                            color: Qt.tint(window.surface0, Qt.alpha(window.selectedRateAccent, 0.1))
                                            Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                        }
                                    }

                                    Grid {
                                        anchors.centerIn: parent
                                        rows: 10
                                        columns: 15
                                        spacing: window.s(20)
                                        Repeater {
                                            model: 150
                                            Rectangle { width: window.s(2); height: window.s(2); radius: window.s(1); color: Qt.alpha(window.text, 0.1) }
                                        }
                                    }
                                }

                                Item {
                                    anchors.centerIn: parent
                                    width: window.s(160)
                                    height: window.s(100)

                                    // 1. Counteract the environmental zoom factor
                                    property real counterScale: 1.0 / singleMonitorZoom.scale

                                    // 2. Compute a safe physical boundary based on current visual rotation
                                    // If rotated (portrait), we compare the wrapper's height to the screen's width, etc.
                                    property real maxPhysicalScale: window.currentIsPortrait
                                        ? Math.min((parent.width * 0.9) / height, (parent.height * 0.9) / width)
                                        : Math.min((parent.width * 0.9) / width, (parent.height * 0.9) / height)

                                    scale: Math.min(counterScale, maxPhysicalScale)

                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        spacing: window.s(4)

                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            font.family: "Iosevka Nerd Font"
                                            font.pixelSize: window.s(38)
                                            color: window.selectedResAccent
                                            text: "󰍹"
                                            Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                        }
                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            font.family: "JetBrains Mono"
                                            font.weight: Font.Bold
                                            font.pixelSize: window.s(Typography.title)
                                            color: window.text
                                            text: {
                                                window._modelEpoch;
                                                let m = window.activeMon();
                                                return m ? m.name : (monitorsModel.count > 0 ? monitorsModel.get(0).name : "Unknown");
                                            }
                                        }

                                    }
                                }
                            }
                        }
                    }
                }

                // --------------------------------------------------
                // MODE 2: MULTI-MONITOR (3+ Supported)
                // --------------------------------------------------
                Item {
                    anchors.fill: parent
                    visible: monitorsModel.count > 1

                    Item {
                        id: multiMonitorView
                        width: window.s(380)
                        height: window.s(280)
                        anchors.centerIn: parent
                        clip: true

                        Grid {
                            anchors.centerIn: parent
                            rows: 25
                            columns: 34
                            spacing: window.s(18)
                            Repeater {
                                model: 850
                                Rectangle { width: window.s(2); height: window.s(2); radius: window.s(1); color: Qt.alpha(window.text, 0.1) }
                            }
                        }

                        property real targetScale: {
                            window._modelEpoch;
                            window._editEpoch;
                            if (monitorsModel.count < 2) return 1.0;
                            let minX = 999999, minY = 999999, maxX = -999999, maxY = -999999;

                            for (let i = 0; i < monitorsModel.count; i++) {
                                let m = monitorsModel.get(i);
                                let isP = m.transform === 1 || m.transform === 3;
                                let w = ((isP ? m.resH : m.resW) / m.sysScale) * window.uiScale;
                                let h = ((isP ? m.resW : m.resH) / m.sysScale) * window.uiScale;

                                minX = Math.min(minX, m.uiX);
                                minY = Math.min(minY, m.uiY);
                                maxX = Math.max(maxX, m.uiX + w);
                                maxY = Math.max(maxY, m.uiY + h);
                            }

                            let requiredW = (maxX - minX) + window.s(80);
                            let requiredH = (maxY - minY) + window.s(80);

                            return Math.min(1.8 * scaler.baseScale, Math.min(window.s(340) / requiredW, window.s(240) / requiredH));
                        }

                        property real offsetX: {
                            window._modelEpoch;
                            window._editEpoch;
                            if (monitorsModel.count < 2) return 0;
                            let minX = 999999, maxX = -999999;

                            for (let i = 0; i < monitorsModel.count; i++) {
                                let m = monitorsModel.get(i);
                                let isP = m.transform === 1 || m.transform === 3;
                                let w = ((isP ? m.resH : m.resW) / m.sysScale) * window.uiScale;

                                minX = Math.min(minX, m.uiX);
                                maxX = Math.max(maxX, m.uiX + w);
                            }

                            let centerX = minX + (maxX - minX) / 2;
                            return window.s(190) - (centerX * targetScale);
                        }

                        property real offsetY: {
                            window._modelEpoch;
                            window._editEpoch;
                            if (monitorsModel.count < 2) return 0;
                            let minY = 999999, maxY = -999999;

                            for (let i = 0; i < monitorsModel.count; i++) {
                                let m = monitorsModel.get(i);
                                let isP = m.transform === 1 || m.transform === 3;
                                let h = ((isP ? m.resW : m.resH) / m.sysScale) * window.uiScale;

                                minY = Math.min(minY, m.uiY);
                                maxY = Math.max(maxY, m.uiY + h);
                            }

                            let centerY = minY + (maxY - minY) / 2;
                            return window.s(140) - (centerY * targetScale);
                        }

                        Item {
                            id: transformNode
                            x: multiMonitorView.offsetX
                            y: multiMonitorView.offsetY
                            scale: multiMonitorView.targetScale
                            transformOrigin: Item.TopLeft

                            Behavior on x { enabled: window.visible; NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                            Behavior on y { enabled: window.visible; NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                            Behavior on scale { enabled: window.visible; NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                            Repeater {
                                id: monitorRepeater
                                model: monitorsModel

                                Item {
                                    property bool isActive: window.activeEditIndex === index
                                    property bool isPortrait: model.transform === 1 || model.transform === 3

                                    // THE VISIBLE SNAPPED MONITOR CARD
                                    Rectangle {
                                        id: monitorCard
                                        x: model.uiX
                                        y: model.uiY

                                        width: (isPortrait ? model.resH : model.resW) / model.sysScale * window.uiScale
                                        height: (isPortrait ? model.resW : model.resH) / model.sysScale * window.uiScale

                                        radius: window.s(8)
                                        color: isActive ? Qt.alpha(window.selectedResAccent, 0.2) : (Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : Qt.rgba(window.text.r, window.text.g, window.text.b, 0.08))
                                        border.color: isActive ? window.selectedResAccent : Qt.alpha(window.surface2, 0.4)
                                        border.width: isActive ? window.s(2) : window.s(1)
                                        z: isActive ? 5 : 0

                                        Behavior on x { enabled: window.visible; NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                                        Behavior on y { enabled: window.visible; NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                                        Behavior on border.color { ColorAnimation { duration: Motion.settleMs } }
                                        Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                        Behavior on width { enabled: window.visible; NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                                        Behavior on height { enabled: window.visible; NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                                        Item {
                                            anchors.centerIn: parent
                                            width: window.s(110)
                                            height: window.s(80)

                                            property real idealScale: 1.2 / transformNode.scale
                                            // Ensure the bounded box checks against the correct axis when visually rotated
                                            property real maxPhysicalScale: isPortrait
                                                ? Math.min((parent.width * 0.9) / height, (parent.height * 0.9) / width)
                                                : Math.min((parent.width * 0.9) / width, (parent.height * 0.9) / height)

                                            scale: Math.min(idealScale, maxPhysicalScale)

                                            ColumnLayout {
                                                anchors.centerIn: parent
                                                spacing: window.s(2)

                                                Behavior on rotation { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    font.family: "Iosevka Nerd Font"
                                                    font.pixelSize: window.s(32)
                                                    color: isActive ? window.selectedResAccent : window.text
                                                    text: "󰍹"
                                                    Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                                }
                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    font.family: "JetBrains Mono"
                                                    font.weight: Font.Black
                                                    font.pixelSize: window.s(Typography.body)
                                                    color: window.text
                                                    text: model.name
                                                }
                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    font.family: "JetBrains Mono"
                                                    font.pixelSize: window.s(Typography.caption)
                                                    color: window.subtext0
                                                    text: model.resW + "x" + model.resH + " @ " + model.rate + "Hz"
                                                }
                                            }
                                        }
                                    }

                                    // THE INVISIBLE GHOST DRAGGER
                                    Item {
                                        id: ghostDrag
                                        x: model.uiX
                                        y: model.uiY
                                        width: monitorCard.width
                                        height: monitorCard.height
                                        z: isActive ? 10 : 1

                                        MouseArea {
                                            id: ghostMa
                                            anchors.fill: parent
                                            drag.target: ghostDrag
                                            drag.axis: Drag.XAndYAxis

                                            onPressed: {
                                                window.activeEditIndex = index;
                                                ghostDrag.x = model.uiX;
                                                ghostDrag.y = model.uiY;
                                            }

                                            onPositionChanged: {
                                                if (drag.active && monitorsModel.count >= 2) {
                                                    let mW = monitorCard.width;
                                                    let mH = monitorCard.height;

                                                    let padding = window.s(40);
                                                    let boundMinX = 999999, boundMinY = 999999;
                                                    let boundMaxX = -999999, boundMaxY = -999999;

                                                    for (let j = 0; j < monitorsModel.count; j++) {
                                                        if (j === index) continue;
                                                        let sModel = monitorsModel.get(j);
                                                        let sIsP = sModel.transform === 1 || sModel.transform === 3;
                                                        let sW = ((sIsP ? sModel.resH : sModel.resW) / sModel.sysScale) * window.uiScale;
                                                        let sH = ((sIsP ? sModel.resW : sModel.resH) / sModel.sysScale) * window.uiScale;

                                                        boundMinX = Math.min(boundMinX, sModel.uiX - mW - padding);
                                                        boundMinY = Math.min(boundMinY, sModel.uiY - mH - padding);
                                                        boundMaxX = Math.max(boundMaxX, sModel.uiX + sW + padding);
                                                        boundMaxY = Math.max(boundMaxY, sModel.uiY + sH + padding);
                                                    }

                                                    ghostDrag.x = Math.max(boundMinX, Math.min(ghostDrag.x, boundMaxX));
                                                    ghostDrag.y = Math.max(boundMinY, Math.min(ghostDrag.y, boundMaxY));

                                                    let bestX = ghostDrag.x;
                                                    let bestY = ghostDrag.y;
                                                    let bestDist = 999999;

                                                    for (let j = 0; j < monitorsModel.count; j++) {
                                                        if (j === index) continue;
                                                        let sModel = monitorsModel.get(j);
                                                        let sIsP = sModel.transform === 1 || sModel.transform === 3;
                                                        let sW = ((sIsP ? sModel.resH : sModel.resW) / sModel.sysScale) * window.uiScale;
                                                        let sH = ((sIsP ? sModel.resW : sModel.resH) / sModel.sysScale) * window.uiScale;

                                                        let snapped = window.getPerimeterSnap(
                                                            ghostDrag.x, ghostDrag.y,
                                                            sModel.uiX, sModel.uiY,
                                                            sW, sH, mW, mH, window.s(20)
                                                        );

                                                        let dist = Math.hypot(ghostDrag.x - snapped.x, ghostDrag.y - snapped.y);
                                                        if (dist < bestDist) {
                                                            bestDist = dist;
                                                            bestX = snapped.x;
                                                            bestY = snapped.y;
                                                        }
                                                    }

                                                    if (!window.isOverlappingAny(bestX, bestY, mW, mH, index)) {
                                                        monitorsModel.setProperty(index, "uiX", bestX);
                                                        monitorsModel.setProperty(index, "uiY", bestY);
                                                    }
                                                }
                                            }

                                            onReleased: {
                                                ghostDrag.x = Qt.binding(function() { return model.uiX; });
                                                ghostDrag.y = Qt.binding(function() { return model.uiY; });
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ==========================================
            // TOP RIGHT: RESOLUTION CARDS
            // ==========================================
Item {
                id: rightSideOuter
                anchors.left: leftVisualArea.right
                anchors.right: parent.right
                anchors.top: parent.top
                height: window.s(260)
                anchors.topMargin: window.s(20)
                anchors.leftMargin: window.s(10)
                anchors.rightMargin: window.s(24)

                opacity: window.introProgress
                transform: Translate { y: window.uiYOffset }

                Item {
                    id: rightSideContainer
                    anchors.fill: parent
                    clip: true

                    Flickable {
                        id: resFlickable
                        anchors.fill: parent
                        contentWidth: width
                        contentHeight: resGrid.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        GridLayout {
                            id: resGrid
                            width: resFlickable.width - (resFlickable.contentHeight > resFlickable.height ? window.s(10) : 0)
                            columns: 2
                            columnSpacing: window.s(8)
                            rowSpacing: window.s(8)

                            Repeater {
                                model: window.resList

                                delegate: Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: window.s(42)
                                    radius: window.s(10)

                                    property bool isSel: {
                                        window._modelEpoch;
                                        window._editEpoch;
                                        let activeMon = window.activeMon();
                                        return !!activeMon && activeMon.resW === modelData.w && activeMon.resH === modelData.h;
                                    }
                                    property color accentColor: modelData.accent

                                    color: isSel ? Qt.alpha(accentColor, 0.15) : (resMa.containsMouse ? Qt.rgba(window.text.r, window.text.g, window.text.b, 0.12) : (Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : Qt.rgba(window.text.r, window.text.g, window.text.b, 0.08)))
                                    border.color: isSel ? accentColor : (resMa.containsMouse ? Qt.alpha(window.text, 0.2) : Qt.alpha(window.surface1, 0.3))
                                    border.width: isSel ? window.s(2) : window.s(1)

                                    Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                                    Behavior on border.color { ColorAnimation { duration: Motion.moveMs } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: window.s(10)
                                        spacing: window.s(6)

                                        Text {
                                            font.family: "JetBrains Mono"
                                            font.weight: isSel ? Font.Black : Font.Bold
                                            font.pixelSize: window.s(Typography.body)
                                            color: isSel ? accentColor : window.text
                                            text: modelData.l
                                            Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                                        }

                                        Item { Layout.fillWidth: true }

                                        Text {
                                            font.family: "JetBrains Mono"
                                            font.pixelSize: window.s(Typography.caption)
                                            color: isSel ? window.text : window.subtext0
                                            text: modelData.w + "x" + modelData.h
                                            Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                                        }
                                    }

                                    scale: resMa.pressed ? 0.96 : 1.0
                                    Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                                    MouseArea {
                                        id: resMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            window.activeFocusIndex = 0;
                                            let w = modelData.w;
                                            let h = modelData.h;
                                            let acc = accentColor;
                                            window.selectResolution(w, h, acc);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Scroll Indicator
                    Rectangle {
                        id: scrollBarTrack
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: window.s(4)
                        radius: window.s(2)
                        color: "transparent"
                        visible: resFlickable.contentHeight > resFlickable.height

                        Rectangle {
                            width: parent.width
                            height: Math.max(window.s(24), resFlickable.height * (resFlickable.height / Math.max(1, resFlickable.contentHeight)))
                            y: resFlickable.contentHeight > resFlickable.height ? (resFlickable.contentY / (resFlickable.contentHeight - resFlickable.height)) * (resFlickable.height - height) : 0
                            radius: parent.radius
                            color: Qt.alpha(window.text, 0.25)
                        }
                    }

                    WheelHandler {
                        target: resFlickable
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: (event) => {
                            let delta = -event.angleDelta.y * 0.8;
                            resFlickable.contentY = Math.max(0, Math.min(resFlickable.contentHeight - resFlickable.height, resFlickable.contentY + delta));
                        }
                    }
                }
            }

            // ==========================================

            // ==========================================
            // BOTTOM CONTROLS ROW
            // [ Sliders (Left) | Display Mode | Rotation + Apply (Right) ]
            // ==========================================
Item {
                id: bottomControlsArea
                anchors.top: leftVisualArea.bottom
                anchors.topMargin: window.s(0)
                anchors.bottom: parent.bottom
                anchors.bottomMargin: window.s(12)
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: window.s(20)
                anchors.rightMargin: window.s(20)
                opacity: window.introProgress

                RowLayout {
                    anchors.fill: parent
                    spacing: window.s(14)

                    // ------------------------------------------------------
                    // 1. SLIDERS COLUMN (Rate & Scale)
                    // Aligned with the black table legs and condensed to match
                    // ------------------------------------------------------
                    ColumnLayout {
                        Layout.leftMargin: window.s(75)
                        Layout.preferredWidth: window.s(230)
                        Layout.fillWidth: false
                        Layout.fillHeight: true
                        spacing: window.s(8)
                        Layout.alignment: Qt.AlignVCenter

                        // --- Refresh Rate Slider ---
                        Item {
                            id: sliderContainer
                            Layout.fillWidth: true
                            Layout.preferredHeight: window.s(38)

                            property var rates: window.rateList.length > 0 ? window.rateList : [60]
                            property int currentIndex: {
                                window._modelEpoch;
                                window._editEpoch;
                                let m = window.activeMon();
                                if (!m) return 0;
                                let currentVal = parseInt(m.rate) || 60;
                                let closestIdx = 0;
                                let minDiff = 9999;
                                for (let i = 0; i < rates.length; i++) {
                                    let diff = Math.abs(rates[i] - currentVal);
                                    if (diff < minDiff) {
                                        minDiff = diff;
                                        closestIdx = i;
                                    }
                                }
                                return closestIdx;
                            }
                            property real _dragPct: 0.0
                            property real visualPct: sliderMa.pressed ? _dragPct : (rates.length > 1 ? (currentIndex / (rates.length - 1)) : 0)

                            function updateSelectionVisual(idx) {
                                if (!window.activeMon() || rates.length === 0) return;
                                let clamped = Math.max(0, Math.min(rates.length - 1, idx));
                                window.selectRate(rates[clamped]);
                            }

                            Rectangle {
                                id: track
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.verticalCenterOffset: window.s(-8)
                                height: window.s(8)
                                radius: window.s(4)
                                color: Qt.rgba(window.text.r, window.text.g, window.text.b, 0.10)
                                border.color: Qt.alpha(window.surface2, 0.3)
                                border.width: Config.borderWidth

                                Rectangle {
                                    id: trackFill
                                    width: Math.max(0, knob.x + knob.width / 2)
                                    height: parent.height
                                    radius: parent.radius
                                    color: window.selectedRateAccent
                                    Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                                }

                                Rectangle {
                                    id: knob
                                    width: window.s(18)
                                    height: window.s(18)
                                    radius: window.s(10)
                                    color: sliderMa.containsPress ? window.selectedRateAccent : window.text
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: (sliderContainer.visualPct * parent.width) - width / 2

                                    Behavior on x {
                                        enabled: !sliderMa.pressed
                                        NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing }
                                    }
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs } }

                                    border.width: (sliderMa.containsMouse || window.activeFocusIndex === 2) ? window.s(3) : 0
                                    border.color: Qt.alpha(window.selectedRateAccent, 0.4)
                                    Behavior on border.width { NumberAnimation { duration: Motion.fadeMs } }
                                }
                            }

                            Repeater {
                                model: sliderContainer.rates.length
                                Item {
                                    x: track.x + (index / Math.max(1, sliderContainer.rates.length - 1)) * track.width
                                    y: track.y + window.s(14)

                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: sliderContainer.rates[index]
                                        font.family: "JetBrains Mono"
                                        font.pixelSize: window.s(Typography.caption)
                                        font.weight: sliderContainer.currentIndex === index ? Font.Bold : Font.Normal
                                        color: sliderContainer.currentIndex === index ? window.selectedRateAccent : window.subtext0
                                        Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                                    }
                                }
                            }

                            MouseArea {
                                id: sliderMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                function updateSelection(mouseX, snapToGrid) {
                                    if (!window.activeMon() || sliderContainer.rates.length === 0) return;
                                    window.activeFocusIndex = 2;

                                    let pct = (mouseX - track.x) / track.width;
                                    pct = Math.max(0, Math.min(1, pct));
                                    let idx = sliderContainer.rates.length > 1
                                        ? Math.round(pct * (sliderContainer.rates.length - 1))
                                        : 0;

                                    if (snapToGrid || sliderContainer.rates.length <= 1) {
                                        sliderContainer._dragPct = sliderContainer.rates.length > 1
                                            ? (idx / (sliderContainer.rates.length - 1))
                                            : 0;
                                    } else {
                                        sliderContainer._dragPct = pct;
                                    }

                                    window.selectRate(sliderContainer.rates[idx]);
                                }

                                onPressed: (mouse) => updateSelection(mouse.x, false)
                                onPositionChanged: (mouse) => { if (pressed) updateSelection(mouse.x, false) }
                                onReleased: (mouse) => updateSelection(mouse.x, true)
                            }
                        }

                        // --- Display Scale Slider ---
                        Item {
                            id: scaleSliderContainer
                            Layout.fillWidth: true
                            Layout.preferredHeight: window.s(38)

                            property var scales: [1.0, 1.25, 1.33, 1.5, 1.8, 2.0, 2.5]
                            property var scaleLabels: ["1x", "1.25", "1.33", "1.5", "1.8", "2x", "2.5x"]

                            property int currentIndex: {
                                window._modelEpoch;
                                window._editEpoch;
                                let m = window.activeMon();
                                if (!m) return 0;
                                let currentVal = parseFloat(m.sysScale) || 1.0;
                                let closestIdx = 0;
                                let minDiff = 9999;
                                for (let i = 0; i < scales.length; i++) {
                                    let diff = Math.abs(scales[i] - currentVal);
                                    if (diff < minDiff) {
                                        minDiff = diff;
                                        closestIdx = i;
                                    }
                                }
                                return closestIdx;
                            }

                            property real _dragPct: 0.0
                            property real visualPct: scaleSliderMa.pressed ? _dragPct : (currentIndex / (scales.length - 1))

                            function updateSelectionVisual(idx) {
                                if (!window.activeMon()) return;
                                let clamped = Math.max(0, Math.min(scales.length - 1, idx));
                                window.selectScale(scales[clamped]);
                            }

                            Rectangle {
                                id: scaleTrack
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.verticalCenterOffset: window.s(-8)
                                height: window.s(8)
                                radius: window.s(4)
                                color: Qt.rgba(window.text.r, window.text.g, window.text.b, 0.10)
                                border.color: Qt.alpha(window.surface2, 0.3)
                                border.width: Config.borderWidth

                                Rectangle {
                                    id: scaleTrackFill
                                    width: Math.max(0, scaleKnob.x + scaleKnob.width / 2)
                                    height: parent.height
                                    radius: parent.radius
                                    color: window.selectedScaleAccent
                                    Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                                }

                                Rectangle {
                                    id: scaleKnob
                                    width: window.s(18)
                                    height: window.s(18)
                                    radius: window.s(10)
                                    color: scaleSliderMa.containsPress ? window.selectedScaleAccent : window.text
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: (scaleSliderContainer.visualPct * parent.width) - width / 2

                                    Behavior on x {
                                        enabled: !scaleSliderMa.pressed
                                        NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing }
                                    }
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs } }

                                    border.width: (scaleSliderMa.containsMouse || window.activeFocusIndex === 3) ? window.s(3) : 0
                                    border.color: Qt.alpha(window.selectedScaleAccent, 0.4)
                                    Behavior on border.width { NumberAnimation { duration: Motion.fadeMs } }
                                }
                            }

                            Repeater {
                                model: scaleSliderContainer.scales.length
                                Item {
                                    x: scaleTrack.x + (index / (scaleSliderContainer.scales.length - 1)) * scaleTrack.width
                                    y: scaleTrack.y + window.s(14)

                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: scaleSliderContainer.scaleLabels[index]
                                        font.family: "JetBrains Mono"
                                        font.pixelSize: window.s(Typography.caption)
                                        font.weight: scaleSliderContainer.currentIndex === index ? Font.Bold : Font.Normal
                                        color: scaleSliderContainer.currentIndex === index ? window.selectedScaleAccent : window.subtext0
                                        Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                                    }
                                }
                            }

                            MouseArea {
                                id: scaleSliderMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                function updateSelection(mouseX, snapToGrid) {
                                    if (!window.activeMon()) return;
                                    window.activeFocusIndex = 3;

                                    let pct = (mouseX - scaleTrack.x) / scaleTrack.width;
                                    pct = Math.max(0, Math.min(1, pct));
                                    let idx = Math.round(pct * (scaleSliderContainer.scales.length - 1));

                                    if (snapToGrid) {
                                        scaleSliderContainer._dragPct = idx / (scaleSliderContainer.scales.length - 1);
                                    } else {
                                        scaleSliderContainer._dragPct = pct;
                                    }

                                    window.selectScale(scaleSliderContainer.scales[idx]);
                                }

                                onPressed: (mouse) => updateSelection(mouse.x, false)
                                onPositionChanged: (mouse) => { if (pressed) updateSelection(mouse.x, false) }
                                onReleased: (mouse) => updateSelection(mouse.x, true)
                            }
                        }
                    }

                    // ------------------------------------------------------
                    // 2. DISPLAY MODE SELECTOR (VERTICAL STACK)
                    // Extend, Mirror, Internal, and External (when connected)
                    // ------------------------------------------------------
                    ColumnLayout {
                        id: modeSelectorContainer
                        Layout.preferredWidth: window.s(96)
                        Layout.fillWidth: false
                        Layout.fillHeight: false
                        Layout.alignment: Qt.AlignVCenter
                        spacing: window.s(5)
                        enabled: !window.applyInFlight
                        opacity: window.applyInFlight ? 0.5 : 1.0
                        Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }

                        property var modeItems: {
                            let items = [
                                { mode: "extend",   label: "Extend" },
                                { mode: "mirror",   label: "Mirror" },
                                { mode: "internal", label: "Internal" }
                            ];
                            if (window.externalMonitorCount > 0) {
                                items.push({ mode: "external", label: "External" });
                            }
                            return items;
                        }

                        Repeater {
                            model: parent.modeItems

                            delegate: Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: window.s(24)
                                radius: window.s(8)

                                property bool isSelected: window.displayMode === modelData.mode
                                property bool modeAvailable: modelData.mode === "internal" || window.externalMonitorCount > 0
                                opacity: modeAvailable ? 1.0 : 0.4

                                color: isSelected ? Qt.alpha(window.primary, 0.22) : (modeAvailable && modeItemMa.containsMouse ? Qt.rgba(window.text.r, window.text.g, window.text.b, 0.12) : (Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : Qt.rgba(window.text.r, window.text.g, window.text.b, 0.08)))
                                border.color: isSelected ? window.primary : (modeAvailable && modeItemMa.containsMouse ? Qt.alpha(window.text, 0.2) : Qt.alpha(window.surface1, 0.3))
                                border.width: isSelected ? window.s(1.5) : window.s(1)

                                Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                                Behavior on border.color { ColorAnimation { duration: Motion.fadeMs } }

                                Text {
                                    anchors.centerIn: parent
                                    font.family: "JetBrains Mono"
                                    font.weight: isSelected ? Font.Bold : Font.Normal
                                    font.pixelSize: window.s(Typography.caption)
                                    color: isSelected ? window.primary : window.text
                                    Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                                    text: modelData.label
                                }

                                MouseArea {
                                    id: modeItemMa
                                    anchors.fill: parent
                                    enabled: parent.modeAvailable
                                    hoverEnabled: parent.modeAvailable
                                    cursorShape: parent.modeAvailable ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: {
                                        if (!parent.modeAvailable) return;
                                        window.displayMode = modelData.mode;
                                        window.triggerApply();
                                    }
                                }
                            }
                        }
                    }

                    // ------------------------------------------------------
                    // 3. RIGHT COLUMN: ROTATION DIAL + APPLY BUTTON (STACKED)
                    // Exactly 3 columns total in the bottom row
                    // ------------------------------------------------------
                    ColumnLayout {
                        Layout.preferredWidth: window.s(90)
                        Layout.fillWidth: false
                        Layout.fillHeight: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: window.s(6)

                        // --- ROTATION CLOCK DIAL ---
                        Rectangle {
                            id: clockDial
                            Layout.preferredWidth: window.s(72)
                            Layout.preferredHeight: window.s(72)
                            Layout.alignment: Qt.AlignHCenter

                            radius: width / 2
                            color: Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : Qt.rgba(window.text.r, window.text.g, window.text.b, 0.08)

                            border.color: window.activeFocusIndex === 1 ? window.primary : Qt.alpha(window.surface1, 0.3)
                            border.width: window.activeFocusIndex === 1 ? window.s(2) : window.s(1)
                            Behavior on border.color { ColorAnimation { duration: Motion.moveMs } }
                            Behavior on border.width { NumberAnimation { duration: Motion.moveMs } }

                            // 12-Hour Clock Tick Marks
                            Repeater {
                                model: 12
                                Item {
                                    anchors.fill: parent
                                    rotation: index * 30
                                    Rectangle {
                                        width: index % 3 === 0 ? window.s(2) : window.s(1)
                                        height: index % 3 === 0 ? window.s(4) : window.s(2)
                                        radius: width / 2
                                        color: index % 3 === 0 ? window.subtext0 : window.surface2
                                        anchors.top: parent.top
                                        anchors.topMargin: window.s(2)
                                        anchors.horizontalCenter: parent.horizontalCenter
                                    }
                                }
                            }

                            // The Interactive Pointer
                            Item {
                                id: dialPointer
                                anchors.fill: parent
                                property int activeTransform: window.currentTransform
                                rotation: activeTransform * 90
                                Behavior on rotation { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.heroEasing } }

                                Rectangle {
                                    width: window.s(3)
                                    height: parent.height / 2 - window.s(8)
                                    radius: window.s(1.5)
                                    color: window.primary
                                    anchors.bottom: parent.verticalCenter
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                }

                                Rectangle {
                                    width: window.s(10)
                                    height: window.s(10)
                                    radius: width / 2
                                    color: window.base
                                    border.color: window.primary
                                    border.width: window.s(2)
                                    anchors.centerIn: parent
                                    Behavior on border.color { ColorAnimation { duration: Motion.settleMs } }
                                }
                            }

                            MouseArea {
                                id: dialMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                function updateAngle(mouse) {
                                    if (monitorsModel.count === 0) return;
                                    window.activeFocusIndex = 1;

                                    let dx = mouse.x - width / 2;
                                    let dy = mouse.y - height / 2;

                                    if (Math.hypot(dx, dy) < window.s(10)) return;

                                    let snap = 0;
                                    if (Math.abs(dx) > Math.abs(dy)) {
                                        snap = dx > 0 ? 1 : 3;
                                    } else {
                                        snap = dy > 0 ? 2 : 0;
                                    }

                                    window.selectTransform(snap);
                                }

                                onPressed: (mouse) => updateAngle(mouse)
                                onPositionChanged: (mouse) => { if (pressed) updateAngle(mouse) }
                            }
                        }

                        // --- COMPACT APPLY BUTTON ---
                        Item {
                            id: applyButtonContainer
                            Layout.preferredWidth: window.s(90)
                            Layout.preferredHeight: window.s(32)
                            Layout.alignment: Qt.AlignHCenter
                            enabled: !window.applyInFlight
                            opacity: window.applyInFlight ? 0.5 : 1.0
                            Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }

                            MultiEffect {
                                source: applyBtn
                                anchors.fill: applyBtn
                                shadowEnabled: true
                                shadowColor: window.primary
                                shadowBlur: window.applyHovered || window.activeFocusIndex === 4 ? 1.0 : 0.4
                                shadowOpacity: window.applyHovered || window.activeFocusIndex === 4 ? 0.5 : 0.15
                                shadowVerticalOffset: window.s(2)
                                z: -1
                                Behavior on shadowBlur { NumberAnimation { duration: Motion.moveMs } }
                                Behavior on shadowOpacity { NumberAnimation { duration: Motion.moveMs } }
                            }

                            Rectangle {
                                id: applyBtn
                                anchors.fill: parent
                                radius: window.s(14)
                                color: window.primary
                                Behavior on color { ColorAnimation { duration: Motion.moveMs } }

                                border.color: window.activeFocusIndex === 4 ? window.crust : "transparent"
                                Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                                border.width: window.activeFocusIndex === 4 ? window.s(2) : 0

                                scale: window.applyPressed ? 0.94 : (window.applyHovered || window.activeFocusIndex === 4 ? 1.04 : 1.0)
                                Behavior on scale { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.heroEasing } }

                                Rectangle {
                                    id: flashRect
                                    anchors.fill: parent
                                    radius: window.s(14)
                                    color: window.text
                                    opacity: 0.0
                                    PropertyAnimation on opacity {
                                        id: applyFlashAnim
                                        to: 0.0
                                        duration: Motion.settleMs
                                        easing.type: Motion.settleEasing
                                    }
                                }

                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: window.s(6)

                                    Text {
                                        font.family: "Iosevka Nerd Font"
                                        font.pixelSize: window.s(Typography.title)
                                        color: window.crust
                                        text: "󰸵"
                                    }

                                    Text {
                                        font.family: "JetBrains Mono"
                                        font.weight: Font.Black
                                        font.pixelSize: window.s(Typography.small)
                                        color: window.crust
                                        text: "Apply"
                                    }
                                }
                            }

                            MouseArea {
                                id: applyMa
                                anchors.fill: parent
                                z: 10
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onEntered: { window.applyHovered = true; window.activeFocusIndex = 4; }
                                onExited: window.applyHovered = false
                                onPressed: window.applyPressed = true
                                onReleased: window.applyPressed = false
                                onCanceled: window.applyPressed = false

                                onClicked: window.triggerApply()
                            }
                        }
                    }
                }
            }
        }
    }
}
