import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtCore
import Quickshell
import Quickshell.Io
import QtQuick.Window
import "../"

FocusScope {
    id: window
    focus: true

    property real layoutWidth
    property real layoutHeight
    width: layoutWidth
    height: layoutHeight

    // --- Responsive Scaling Logic ---
    Scaler {
        id: scaler
        currentWidth: Screen.width
    }
    
    readonly property real sf: scaler.baseScale

    function s(val) { 
        return Math.round(val * window.sf); 
    }

    // -------------------------------------------------------------------------
    // DYNAMIC MASTER WINDOW SCALING (Dimensions defined via WindowRegistry)
    // -------------------------------------------------------------------------
    property real targetMasterHeight: Math.min(Math.floor(Screen.height * 0.92), Math.round(510 * window.sf))
    property real targetMasterWidth: Math.min(Math.floor(Screen.width * 0.94), Math.round(1450 * window.sf))
    readonly property real orbitRx: Math.min(window.s(285), Math.max(window.s(180), (window.width - window.s(880)) / 2))
    readonly property real orbitRy: Math.min(window.s(175), Math.max(window.s(120), (window.height - window.s(160)) / 2))


    // -------------------------------------------------------------------------
    // KEYBOARD SHORTCUTS
    // -------------------------------------------------------------------------
    Shortcut { 
        sequence: "Left"
        enabled: window.visible && !window.locationEditorOpen
        onActivated: {
            if (calHover.hovered) {
                window.setMonthOffset(window.targetMonthOffset - 1);
            } else {
                window.setWeatherView(window.targetWeatherView - 1);
            }
        }
    }

    Shortcut { 
        sequence: "Right"
        enabled: window.visible && !window.locationEditorOpen
        onActivated: {
            if (calHover.hovered) {
                window.setMonthOffset(window.targetMonthOffset + 1);
            } else {
                window.setWeatherView(window.targetWeatherView + 1);
            }
        }
    }

    // -------------------------------------------------------------------------
    // COLORS (Dynamic Wallust Palette)
    // -------------------------------------------------------------------------
    readonly property color base: Theme.base
    readonly property color mantle: Theme.mantle
    readonly property color crust: Theme.crust
    readonly property color text: Theme.text
    readonly property color subtext1: Theme.subtext1
    readonly property color subtext0: Theme.subtext0
    readonly property color overlay2: Theme.overlay2
    readonly property color overlay1: Theme.overlay1
    readonly property color overlay0: Theme.overlay0
    readonly property color surface2: Theme.surface2
    readonly property color surface1: Theme.surface1
    readonly property color surface0: Theme.surface0
    
    readonly property color mauve: Theme.mauve
    readonly property color pink: Theme.pink
    readonly property color blue: Theme.blue
    readonly property color sapphire: Theme.sapphire
    readonly property color peach: Theme.peach
    readonly property color yellow: Theme.yellow
    readonly property color teal: Theme.teal
    readonly property color green: Theme.green
    readonly property color red: Theme.red

    readonly property color primary: Theme.primary

    readonly property string scriptsDir: Config.qsScriptsDir + "/calendar"

    // -------------------------------------------------------------------------
    // DYNAMIC THEME HARMONIZED COLORS
    // -------------------------------------------------------------------------
    readonly property color timeColor: {
        let src = Config.clockColorSource;
        if (src && src !== "auto" && window[src]) return window[src];
        return window.text;
    }

    readonly property color activeAccent: {
        let src = Config.accentColorSource;
        if (src && src !== "auto" && window[src]) return window[src];
        return window.primary;
    }

    readonly property color timeAccent: activeAccent

    readonly property color textAccent: window.activeAccent

    // -------------------------------------------------------------------------
    // STARTUP ANIMATION STATES
    // -------------------------------------------------------------------------
    property bool startupComplete: true
    property real introMain: 1.0
    property real introAmbient: 1.0
    property real introClock: 1.0
    property real introCalendar: 1.0
    property real introWeather: 1.0

    // Staggered intro animation disabled to prevent double-refresh and opening jitter.
    SequentialAnimation {
        running: false
        
        PauseAnimation { duration: 20 }

        ParallelAnimation {
            NumberAnimation { target: window; property: "introMain"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }

            SequentialAnimation {
                PauseAnimation { duration: Motion.staggerMs * 2 }
                NumberAnimation { target: window; property: "introAmbient"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
            }

            SequentialAnimation {
                PauseAnimation { duration: Motion.staggerMs * 3 }
                NumberAnimation { target: window; property: "introClock"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.heroEasing }
            }

            SequentialAnimation {
                PauseAnimation { duration: Motion.staggerMs * 4 }
                NumberAnimation { target: window; property: "introCalendar"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
            }

            SequentialAnimation {
                PauseAnimation { duration: Motion.staggerMs * 4 }
                NumberAnimation { target: window; property: "introWeather"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
            }
        }
        ScriptAction { script: window.startupComplete = true }
    }

    ParallelAnimation {
        id: exitAnim
        NumberAnimation { target: window; property: "introMain"; to: 0; duration: Motion.settleMs; easing.type: Motion.exitEasing }
        NumberAnimation { target: window; property: "introAmbient"; to: 0; duration: Motion.moveMs; easing.type: Motion.exitEasing }
        NumberAnimation { target: window; property: "introClock"; to: 0; duration: Motion.settleMs; easing.type: Motion.exitEasing }
        NumberAnimation { target: window; property: "introCalendar"; to: 0; duration: Motion.settleMs; easing.type: Motion.exitEasing }
        NumberAnimation { target: window; property: "introWeather"; to: 0; duration: Motion.settleMs; easing.type: Motion.exitEasing }
    }

    property real globalOrbitAngle: 0
    NumberAnimation on globalOrbitAngle {
        from: 0; to: Math.PI * 2; duration: 90000; loops: Animation.Infinite; running: window.visible && Config.animationsEnabled
    }

    // -------------------------------------------------------------------------
    // STATE & TIME (WITH SECOND PULSE)
    // -------------------------------------------------------------------------
    property var currentTime: new Date()
    
    property real secondPulse: 1.0
    NumberAnimation on secondPulse { 
        id: pulseReset 
        to: 1.0; duration: Motion.heroMs; easing.type: Motion.heroEasing; running: false 
    }

    function showWidget() {
        window.currentTime = new Date();
        window.monthOffset = 0;
        window.targetMonthOffset = 0;
        window.closeLocationEditor();
        updateCalendarGrid();
        if (!weatherRefreshProc.running) weatherRefreshProc.running = true;
    }

    onVisibleChanged: {
        if (!visible) return;
        if (!calendarModel || calendarModel.count === 0) showWidget();
        else if (!weatherRefreshProc.running) weatherRefreshProc.running = true;
    }

    Timer {
        interval: 1000; running: window.visible; repeat: true
        onTriggered: {
            window.currentTime = new Date();
            window.secondPulse = 1.06; 
            pulseReset.start();        
            
            if (window.currentTime.getHours() === 0 && window.currentTime.getMinutes() === 0 && window.currentTime.getSeconds() === 0) {
                updateCalendarGrid();
            }
        }
    }

    // -------------------------------------------------------------------------
    // WEATHER DATA & ELEGANT TRANSITIONS (3D ORBIT SPIN)
    // -------------------------------------------------------------------------
    property var weatherData: null
    property int weatherView: 0
    readonly property int maxWeatherView: window.weatherData && window.weatherData.forecast && window.weatherData.forecast.length > 0 ? window.weatherData.forecast.length - 1 : 4
    readonly property bool weatherAvailable: !!(window.weatherData && window.weatherData.available !== false && window.weatherData.forecast && window.weatherData.forecast.length > 0)
    readonly property var currentDayData: window.weatherAvailable && window.weatherData.forecast[window.weatherView] ? window.weatherData.forecast[window.weatherView] : null
    readonly property string tempUnitSymbol: window.weatherData && window.weatherData.temp_unit ? window.weatherData.temp_unit : "°C"
    readonly property string windUnitSymbol: window.weatherData && window.weatherData.wind_unit ? window.weatherData.wind_unit : "km/h"
    readonly property string activeUnit: window.weatherData && window.weatherData.unit ? window.weatherData.unit : "metric"
    readonly property string tempSuffix: window.activeUnit === "standard" ? "K" : "°"

    function parseNum(v) {
        if (v === undefined || v === null || v === "" || v === "--") return NaN;
        let n = Number(v);
        return isNaN(n) ? NaN : n;
    }

    property color activeWeatherHex: {
        if (!window.weatherData) return window.activeAccent;
        if (window.weatherView === 0 && window.weatherData.current_hex) return window.weatherData.current_hex;
        if (window.currentDayData && window.currentDayData.hex) return window.currentDayData.hex;
        return window.activeAccent;
    }

    readonly property string activeWeatherIcon: {
        if (!window.weatherData) return "";
        if (window.weatherView === 0 && window.weatherData.current_icon) return window.weatherData.current_icon;
        if (window.currentDayData && window.currentDayData.icon) return window.currentDayData.icon;
        return "";
    }

    readonly property string activeWeatherDesc: {
        if (!window.weatherData) return "";
        if (!window.weatherAvailable) return window.weatherData.current_desc || "Location unavailable";
        if (window.weatherView === 0 && window.weatherData.current_desc) return window.weatherData.current_desc;
        if (window.currentDayData && window.currentDayData.desc) return window.currentDayData.desc;
        return "";
    }

    property bool locationEditorOpen: false
    property bool citySearchDone: false
    readonly property string locationSource: window.weatherData && window.weatherData.location_source ? window.weatherData.location_source : "none"
    readonly property string locationMode: window.weatherData && window.weatherData.location_mode ? window.weatherData.location_mode : "auto"
    readonly property bool isApproxLocation: window.weatherAvailable && window.locationSource === "ip"

    readonly property string locationCity: {
        if (!window.weatherData) return "Locating...";
        let city = window.weatherData.location_name || "";
        return city !== "" ? city : (window.weatherAvailable ? "Unknown" : "Offline");
    }

    readonly property string locationCountry: window.weatherData && window.weatherData.country ? window.weatherData.country : ""

    readonly property string locationMetaTag: {
        if (!window.weatherData) return "";
        if (!window.weatherAvailable) return "Offline · click city to set";
        if (window.isApproxLocation) return "nearest ISP";
        return "";
    }

    function openLocationEditor() {
        window.locationEditorOpen = true;
        window.citySearchDone = false;
        cityResultsModel.clear();
        cityInput.text = "";
        cityInput.forceActiveFocus();
    }

    function closeLocationEditor() {
        window.locationEditorOpen = false;
        window.citySearchDone = false;
        citySearchTimer.stop();
        cityResultsModel.clear();
        cityInput.text = "";
        window.forceActiveFocus();
    }

    readonly property bool escapeHandled: window.locationEditorOpen
    function handleEscape() {
        if (window.locationEditorOpen) window.closeLocationEditor();
    }

    property int targetWeatherView: 0
    property real weatherContentOpacity: 1.0
    property real weatherContentOffset: 0.0
    property int weatherAnimDirection: 1
    
    property real transitionSpin: 0.0
    property real transitionScale: 1.0

    // -------------------------------------------------------------------------
    // TEMPERATURE LOGIC 
    // -------------------------------------------------------------------------
    readonly property string rawTargetTempStr: {
        if (!window.weatherData || !window.weatherAvailable) return "--";
        if (window.targetWeatherView === 0 && window.weatherData.current_temp !== undefined) {
            return String(window.weatherData.current_temp);
        }
        if (window.weatherData.forecast && window.weatherData.forecast[window.targetWeatherView]) {
            return String(window.weatherData.forecast[window.targetWeatherView].max);
        }
        return "--";
    }
    readonly property bool hasValidTemp: !isNaN(window.parseNum(window.rawTargetTempStr))
    property real targetTemp: window.hasValidTemp ? window.parseNum(window.rawTargetTempStr) : 0
    
    property real displayedTemp: targetTemp

    Behavior on displayedTemp {
        NumberAnimation {
            id: tempAnim
            duration: Motion.introMs
            easing.type: Motion.introEasing
        }
    }

    property bool isTempAnimating: tempAnim.running
    property color tempGlowColor: {
        if (!isTempAnimating || !window.startupComplete) return window.text;
        if (window.targetTemp > window.displayedTemp) return window.red;
        if (window.targetTemp < window.displayedTemp) return window.blue;
        return window.text; 
    }

    SequentialAnimation {
        id: weatherTransitionAnim
        ParallelAnimation {
            NumberAnimation { target: window; property: "weatherContentOpacity"; to: 0.0; duration: Motion.moveMs; easing.type: Motion.exitEasing }
            NumberAnimation { target: window; property: "weatherContentOffset"; to: Math.round(-40 * window.sf) * weatherAnimDirection; duration: Motion.moveMs; easing.type: Motion.exitEasing }
            NumberAnimation { target: window; property: "transitionSpin"; to: 180 * weatherAnimDirection; duration: Motion.settleMs; easing.type: Motion.exitEasing }
            NumberAnimation { target: window; property: "transitionScale"; to: 0.8; duration: Motion.settleMs; easing.type: Motion.exitEasing }
        }
        ScriptAction { 
            script: { 
                window.weatherView = window.targetWeatherView; 
                window.weatherContentOffset = Math.round(40 * window.sf) * weatherAnimDirection; 
                window.transitionSpin = -180 * weatherAnimDirection;
            } 
        }
        ParallelAnimation {
            NumberAnimation { target: window; property: "weatherContentOpacity"; to: 1.0; duration: Motion.settleMs; easing.type: Motion.settleEasing }
            NumberAnimation { target: window; property: "weatherContentOffset"; to: 0.0; duration: Motion.settleMs; easing.type: Motion.settleEasing }
            NumberAnimation { target: window; property: "transitionSpin"; to: 0.0; duration: Motion.heroMs; easing.type: Motion.heroEasing }
            NumberAnimation { target: window; property: "transitionScale"; to: 1.0; duration: Motion.heroMs; easing.type: Motion.heroEasing }
        }
    }

    function setWeatherView(idx) {
        if (idx < 0 || idx > window.maxWeatherView || !window.weatherAvailable) return;
        if (idx === window.targetWeatherView) return;

        if (weatherTransitionAnim.running) {
            weatherTransitionAnim.stop();
            window.weatherView = window.targetWeatherView;
        }

        window.weatherAnimDirection = idx > window.weatherView ? 1 : -1;
        window.targetWeatherView = idx;
        weatherTransitionAnim.start();
    }

    property int activeHourIndex: {
        if (window.weatherView !== 0 || !window.weatherAvailable || !window.weatherData.forecast[0] || !window.weatherData.forecast[0].hourly) return -1;

        let tzSec = parseInt(window.weatherData.timezone || "0");
        if (isNaN(tzSec)) tzSec = 0;
        let ch = new Date(window.currentTime.getTime() + tzSec * 1000).getUTCHours();
        let hrArr = window.weatherData.forecast[0].hourly.slice(0, 8);
        let bestIdx = -1;
        let minDiff = 999;

        for (let i = 0; i < hrArr.length; i++) {
            let h = hrArr[i].hour !== undefined ? Number(hrArr[i].hour) : parseInt((hrArr[i].time || "00:00").split(":")[0]);
            let diff = Math.abs(h - ch);
            if (diff > 12) diff = 24 - diff;
            if (diff < minDiff) {
                minDiff = diff;
                bestIdx = i;
            }
        }
        return bestIdx !== -1 ? bestIdx : 0;
    }

    FileView {
        id: weatherFileView
        path: Caching.getCacheDir("weather") + "/weather.json"
        watchChanges: true
        onLoaded: window.parseWeatherFile()
        onTextChanged: window.parseWeatherFile()
        onFileChanged: {
            weatherFileView.reload();
            window.parseWeatherFile();
        }
    }

    function parseWeatherFile() {
        let txt = (weatherFileView.text() || "").trim();
        if (txt !== "") {
            try {
                let parsed = JSON.parse(txt);
                window.weatherData = parsed;
                if (window.weatherView > window.maxWeatherView) {
                    window.weatherView = 0;
                    window.targetWeatherView = 0;
                }
            } catch(e) {}
        }
    }

    Process {
        id: weatherRefreshProc
        command: ["bash", window.scriptsDir + "/weather.sh", "--getdata"]
        running: true
        onExited: weatherFileView.reload()
    }

    ListModel { id: cityResultsModel }

    Process {
        id: citySearchProc
        property string query: ""
        command: ["bash", window.scriptsDir + "/weather.sh", "--search", query]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                cityResultsModel.clear();
                window.citySearchDone = true;
                try {
                    let rows = JSON.parse(this.text || "[]");
                    for (let i = 0; i < rows.length; i++) {
                        cityResultsModel.append(rows[i]);
                    }
                } catch(e) {}
            }
        }
    }

    Process {
        id: citySetProc
        property string lat: ""
        property string lon: ""
        property string city: ""
        property string cc: ""
        command: ["bash", window.scriptsDir + "/weather.sh", "--set-location", lat, lon, city, cc]
        running: false
        onExited: {
            weatherFileView.reload();
            window.closeLocationEditor();
        }
    }

    Process {
        id: cityAutoProc
        command: ["bash", window.scriptsDir + "/weather.sh", "--auto"]
        running: false
        onExited: {
            weatherFileView.reload();
            window.closeLocationEditor();
        }
    }

    // -------------------------------------------------------------------------
    // CALENDAR GRID LOGIC & TRANSITIONS
    // -------------------------------------------------------------------------
    property int monthOffset: 0
    property int targetMonthOffset: 0
    property string targetMonthName: ""
    ListModel { id: calendarModel }

    property real calendarContentOpacity: 1.0
    property real calendarContentOffset: 0.0
    property int calendarAnimDirection: 1

    SequentialAnimation {
        id: calendarTransitionAnim
        ParallelAnimation {
            NumberAnimation { target: window; property: "calendarContentOpacity"; to: 0.0; duration: Motion.moveMs; easing.type: Motion.exitEasing }
            NumberAnimation { target: window; property: "calendarContentOffset"; to: Math.round(-20 * window.sf) * calendarAnimDirection; duration: Motion.moveMs; easing.type: Motion.exitEasing }
        }
        ScriptAction {
            script: {
                window.monthOffset = window.targetMonthOffset;
                window.calendarContentOffset = Math.round(20 * window.sf) * calendarAnimDirection;
            }
        }
        ParallelAnimation {
            NumberAnimation { target: window; property: "calendarContentOpacity"; to: 1.0; duration: Motion.settleMs; easing.type: Motion.settleEasing }
            NumberAnimation { target: window; property: "calendarContentOffset"; to: 0.0; duration: Motion.settleMs; easing.type: Motion.settleEasing }
        }
    }

    function setMonthOffset(newOffset) {
        if (newOffset === window.targetMonthOffset) return;

        if (calendarTransitionAnim.running) {
            calendarTransitionAnim.stop();
            window.monthOffset = window.targetMonthOffset;
        }

        window.calendarAnimDirection = newOffset > window.targetMonthOffset ? 1 : -1;
        window.targetMonthOffset = newOffset;
        calendarTransitionAnim.start();
    }

    function updateCalendarGrid() {
        let d = new Date(window.currentTime.getTime());
        d.setDate(1);
        d.setMonth(d.getMonth() + window.monthOffset);

        let targetMonth = d.getMonth();
        let targetYear = d.getFullYear();

        let actualToday = new Date();
        let isRealCurrentMonth = (actualToday.getMonth() === targetMonth && actualToday.getFullYear() === targetYear);
        let todayDate = actualToday.getDate();

        window.targetMonthName = Qt.formatDateTime(d, "MMMM yyyy");

        let firstDay = new Date(targetYear, targetMonth, 1).getDay();
        firstDay = (firstDay === 0) ? 6 : firstDay - 1;

        let daysInMonth = new Date(targetYear, targetMonth + 1, 0).getDate();
        let daysInPrevMonth = new Date(targetYear, targetMonth, 0).getDate();

        calendarModel.clear();

        let batch = [];

        for (let i = firstDay - 1; i >= 0; i--) {
            batch.push({ dayNum: (daysInPrevMonth - i).toString(), isCurrentMonth: false, isToday: false, isWeekend: (batch.length % 7) >= 5 });
        }
        for (let i = 1; i <= daysInMonth; i++) {
            batch.push({ dayNum: i.toString(), isCurrentMonth: true, isToday: (isRealCurrentMonth && i === todayDate), isWeekend: (batch.length % 7) >= 5 });
        }
        let remaining = (7 - (batch.length % 7)) % 7;
        for (let i = 1; i <= remaining; i++) {
            batch.push({ dayNum: i.toString(), isCurrentMonth: false, isToday: false, isWeekend: (batch.length % 7) >= 5 });
        }

        calendarModel.append(batch);
    }

    onMonthOffsetChanged: updateCalendarGrid()

    Component.onCompleted: {
        updateCalendarGrid();
    }

    // -------------------------------------------------------------------------
    // UI LAYOUT
    // -------------------------------------------------------------------------
    Item {
        anchors.fill: parent
        scale: 0.95 + (0.05 * introMain)
        opacity: introMain

        Rectangle {
            id: mainCardRect
            anchors.fill: parent
            radius: Math.round(20 * window.sf)
            color: Qt.rgba(window.base.r, window.base.g, window.base.b, Config.effectivePopupOpacity)
            border.color: Config.effectiveBorderColor
            border.width: Config.effectiveBorderWidth
            clip: true

            // Anti-bleed base
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: Qt.rgba(window.crust.r, window.crust.g, window.crust.b, Config.antiBleedOpacity)
                z: -1
            }


            // =======================================================
            // AMBIENT WIDGET COLOR BLOBS
            // =======================================================
            Rectangle {
                width: parent.width * 0.5; height: width; radius: width / 2
                x: (parent.width * 0.75 - width / 2) + Math.cos(window.globalOrbitAngle * 1.5) * Math.round(350 * window.sf)
                y: (parent.height * 0.3 - height / 2) + Math.sin(window.globalOrbitAngle * 1.5) * Math.round(200 * window.sf)
                opacity: 0.025 * window.introAmbient
                color: window.activeWeatherHex
                Behavior on color { ColorAnimation { duration: Motion.introMs } }
            }

            Rectangle {
                width: parent.width * 0.6; height: width; radius: width / 2
                x: (parent.width * 0.25 - width / 2) + Math.sin(window.globalOrbitAngle * 1.2) * Math.round(-300 * window.sf)
                y: (parent.height * 0.7 - height / 2) + Math.cos(window.globalOrbitAngle * 1.2) * Math.round(-250 * window.sf)
                opacity: 0.02 * window.introAmbient
                color: window.timeColor
                Behavior on color { ColorAnimation { duration: Motion.introMs } }
            }

            Rectangle {
                width: parent.width * 0.45; height: width; radius: width / 2
                x: (parent.width * 0.5 - width / 2) + Math.cos(window.globalOrbitAngle * -1.8) * Math.round(400 * window.sf)
                y: (parent.height * 0.5 - height / 2) + Math.sin(window.globalOrbitAngle * -1.8) * Math.round(-350 * window.sf)
                opacity: 0.015 * window.introAmbient
                color: window.timeAccent
                Behavior on color { ColorAnimation { duration: Motion.introMs } }
            }

            // Big Parallax Weather Icon
            Text {
                id: heroIcon
                anchors.centerIn: parent
                text: window.activeWeatherIcon
                font.family: Theme.fontIcon
                font.pixelSize: Math.round(800 * window.sf)
                color: window.activeWeatherHex
                opacity: (0.03 + (0.008 * Math.sin(window.globalOrbitAngle * 4))) * window.introAmbient * window.weatherContentOpacity
                z: 0
                Behavior on color { ColorAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }
                
                property real drift: 0
                SequentialAnimation on drift {
                    loops: Animation.Infinite
                    running: window.visible && Config.animationsEnabled
                    NumberAnimation { to: Math.round(-12 * window.sf); duration: Motion.ambientMs * 2; easing.type: Motion.ambientEasing }
                    NumberAnimation { to: 0; duration: Motion.ambientMs * 2; easing.type: Motion.ambientEasing }
                }
                
                transform: [
                    Translate { y: heroIcon.drift }, 
                    Translate { x: window.weatherContentOffset * 2 } 
                ]
            }

            // =======================================================
            // CENTRAL HERO: CLOCK & READ-ONLY REVOLVING HOURLY ORBIT
            // =======================================================
            Item {
                id: centralHub
                anchors.centerIn: parent
                width: window.s(1); height: window.s(1)
                z: 5

                opacity: introClock
                scale: 0.85 + (0.15 * introClock)

                property real orbitBreath: 1.0
                SequentialAnimation on orbitBreath {
                    loops: Animation.Infinite
                    running: window.visible && Config.animationsEnabled
                    NumberAnimation { to: 1.01; duration: Motion.ambientMs * 1.2; easing.type: Motion.ambientEasing }
                    NumberAnimation { to: 1.0; duration: Motion.ambientMs * 1.2; easing.type: Motion.ambientEasing }
                }

                transform: Translate { y: window.s(18) * (1.0 - introClock) }

                Canvas {
                    id: orbitCanvas
                    z: -10
                    x: window.s(-400)
                    y: window.s(-200)
                    width: window.s(800)
                    height: window.s(400)
                    opacity: 0.16

                    scale: centralHub.orbitBreath

                    onWidthChanged: requestPaint()

                    onPaint: {
                        var ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        ctx.beginPath();
                        var currentRx = window.orbitRx;
                        var currentRy = window.orbitRy;
                        for (var i = 0; i <= Math.PI * 2; i += 0.05) {
                            var xx = width/2 + Math.cos(i) * currentRx;
                            var yy = height/2 + Math.sin(i) * currentRy;
                            if (i === 0) ctx.moveTo(xx, yy); else ctx.lineTo(xx, yy);
                        }
                        ctx.strokeStyle = window.textAccent;
                        ctx.lineWidth = Math.max(1, window.s(1));
                        ctx.setLineDash([window.s(2), window.s(10)]);
                        ctx.stroke();
                    }
                    Behavior on opacity { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }
                }

                // Core Clock
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: window.s(2)
                    z: 0
                    scale: 0.95 + (0.05 * window.secondPulse)

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: window.s(2)

                        Text {
                            text: Qt.formatTime(window.currentTime, "HH:mm")
                            font.family: Theme.fontMono
                            font.weight: Font.Bold
                            font.pixelSize: window.s(88)
                            color: window[Config.clockColorSource] || window.text
                        }

                        Text {
                            text: Qt.formatTime(window.currentTime, ":ss")
                            font.family: Theme.fontMono
                            font.weight: Font.DemiBold
                            font.pixelSize: window.s(30)
                            color: window.textAccent
                            Layout.alignment: Qt.AlignBaseline
                            opacity: window.secondPulse > 1.02 ? 1.0 : 0.65
                            Behavior on color { ColorAnimation { duration: Motion.introMs } }
                        }
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: Qt.formatDateTime(window.currentTime, "dddd, MMMM dd")
                        font.family: Theme.fontMono
                        font.weight: Font.Medium
                        font.pixelSize: window.s(Typography.subheading)
                        color: window.subtext0
                    }
                }

                // Read-only revolving hourly orbit
                Item {
                    anchors.fill: parent
                    opacity: window.weatherContentOpacity
                    scale: window.transitionScale
                    transform: Translate { x: window.weatherContentOffset * 1.5 }

                    Repeater {
                        id: hourRepeater
                        model: window.weatherAvailable && window.currentDayData && window.currentDayData.hourly ? window.currentDayData.hourly.slice(0, 8) : []

                        delegate: Item {
                            property int mCount: hourRepeater.count
                            property bool isToday: window.weatherView === 0
                            property bool isCurrentSlot: isToday && index === window.activeHourIndex

                            property real rx: window.orbitRx * centralHub.orbitBreath
                            property real ry: window.orbitRy * centralHub.orbitBreath

                            property int relIdx: isToday ? (index - window.activeHourIndex) : index
                            property real targetAngleDeg: {
                                let count = Math.max(1, mCount);
                                let step = 360 / count;
                                return isToday ? (90 + (relIdx * step)) : (index * step);
                            }

                            property real orbitOffset: isToday ? 0 : (window.globalOrbitAngle * (180 / Math.PI) * -0.6)
                            property real osc: isToday ? (Math.sin(window.globalOrbitAngle * 8 + index) * 3) : 0
                            property real rad: (targetAngleDeg + orbitOffset + osc + window.transitionSpin) * (Math.PI / 180)

                            x: Math.cos(rad) * rx - width/2
                            y: Math.sin(rad) * ry - height/2
                            z: isCurrentSlot ? window.s(150) : Math.sin(rad) * window.s(100)

                            scale: isCurrentSlot ? 1.08 : (0.96 + 0.05 * Math.sin(rad))
                            opacity: isCurrentSlot ? 1.0 : (0.85 + 0.15 * ((Math.sin(rad) + 1) / 2))

                            width: window.s(56); height: window.s(78)

                            Rectangle {
                                anchors.fill: parent
                                radius: window.s(12)
                                color: isCurrentSlot ? Theme.primary : "transparent"
                                Behavior on color { ColorAnimation { duration: Motion.moveMs } }

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: window.s(2)

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: modelData.time
                                        font.family: Theme.fontMono
                                        font.weight: Font.Medium
                                        font.pixelSize: window.s(Typography.caption)
                                        color: isCurrentSlot ? Theme.on_accent : Theme.subtext0
                                    }

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: modelData.icon || (window.currentDayData ? window.currentDayData.icon : "󰖐")
                                        font.family: Theme.fontIcon
                                        font.pixelSize: window.s(Typography.heading)
                                        color: isCurrentSlot ? Theme.on_accent : (modelData.hex || Theme.text)
                                    }

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: modelData.temp + window.tempSuffix
                                        font.family: Theme.fontMono
                                        font.weight: Font.DemiBold
                                        font.pixelSize: window.s(Typography.small)
                                        color: isCurrentSlot ? Theme.on_accent : Theme.text
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // =======================================================
            // LEFT WING: FLOATING GLASS CALENDAR
            // ==========================================
            Rectangle {
                id: calendarRect
                anchors.left: parent.left
                anchors.leftMargin: Math.round(36 * window.sf)
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round(340 * window.sf)
                height: Math.round(438 * window.sf)
                color: "transparent"
                radius: Math.round(14 * window.sf)
                border.color: "transparent"
                border.width: 0
                z: 10 

                opacity: introCalendar
                transform: Translate { x: Math.round(-40 * window.sf) * (1.0 - introCalendar) }

                HoverHandler { id: calHover }

                ColumnLayout {
                    anchors.fill: parent
                    spacing: window.s(10)

                    // Year Percentage Bar (shares top row baseline with city header)
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: window.s(32)
                        spacing: window.s(12)
                        
                        property int currentYear: window.currentTime.getFullYear()
                        property bool isLeapYear: (currentYear % 4 === 0 && currentYear % 100 !== 0) || (currentYear % 400 === 0)
                        property int daysInYear: isLeapYear ? 366 : 365
                        property int dayOfYear: Math.floor((window.currentTime - new Date(currentYear, 0, 0)) / (1000 * 60 * 60 * 24))
                        property real yearPct: dayOfYear / daysInYear
                        
                        Text {
                            text: parent.currentYear.toString()
                            font.family: Theme.fontMono
                            font.weight: Font.DemiBold
                            font.pixelSize: window.s(Typography.small)
                            color: window.subtext0
                        }
                        
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: window.s(3)
                            radius: window.s(2)
                            color: Qt.alpha(Theme.surface1, 0.45)
                            
                            Rectangle {
                                width: parent.width * parent.parent.yearPct
                                height: parent.height
                                radius: parent.radius
                                color: window.textAccent
                                Behavior on width { enabled: window.visible; NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing } }
                            }
                        }
                        
                        Text {
                            text: Math.round(parent.yearPct * 100).toString() + "%"
                            font.family: Theme.fontMono
                            font.weight: Font.DemiBold
                            font.pixelSize: window.s(Typography.small)
                            color: window.subtext0
                        }
                    }

                    // Month nav (symmetric pinned arrows; return-to-today sits beside title)
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: window.s(32)
                        spacing: window.s(12)

                        Rectangle {
                            Layout.preferredWidth: window.s(32)
                            Layout.preferredHeight: window.s(32)
                            radius: window.s(8)
                            color: prevMa.containsMouse ? Qt.alpha(window.surface1, 0.45) : "transparent"
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            Text {
                                anchors.centerIn: parent
                                text: ""
                                font.family: Theme.fontIcon
                                color: prevMa.containsMouse ? window.textAccent : window.text
                                font.pixelSize: window.s(Typography.title)
                                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            }
                            MouseArea { id: prevMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: window.setMonthOffset(window.targetMonthOffset - 1) }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: window.s(32)

                            Row {
                                anchors.centerIn: parent
                                spacing: window.s(6)
                                opacity: window.calendarContentOpacity
                                transform: Translate { x: window.calendarContentOffset }

                                Text {
                                    visible: window.targetMonthOffset !== 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰃭"
                                    font.family: Theme.fontIcon
                                    font.pixelSize: window.s(Typography.small)
                                    color: monthTitleMa.containsMouse ? window.textAccent : window.overlay1
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: window.targetMonthName.toUpperCase()
                                    font.family: Theme.fontMono
                                    font.weight: Font.DemiBold
                                    font.pixelSize: window.s(Typography.title)
                                    color: monthTitleMa.containsMouse && window.targetMonthOffset !== 0 ? window.textAccent : window.text
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                                }
                            }

                            MouseArea {
                                id: monthTitleMa
                                anchors.fill: parent
                                hoverEnabled: window.targetMonthOffset !== 0
                                cursorShape: window.targetMonthOffset !== 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: if (window.targetMonthOffset !== 0) window.setMonthOffset(0)
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: window.s(32)
                            Layout.preferredHeight: window.s(32)
                            radius: window.s(8)
                            color: nextMa.containsMouse ? Qt.alpha(window.surface1, 0.45) : "transparent"
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            Text {
                                anchors.centerIn: parent
                                text: ""
                                font.family: Theme.fontIcon
                                color: nextMa.containsMouse ? window.textAccent : window.text
                                font.pixelSize: window.s(Typography.title)
                                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            }
                            MouseArea { id: nextMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: window.setMonthOffset(window.targetMonthOffset + 1) }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: window.s(22)
                        spacing: window.s(4)
                        Repeater {
                            model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
                            Text {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                text: modelData
                                font.family: Theme.fontMono
                                font.weight: Font.Medium
                                font.pixelSize: window.s(Typography.caption)
                                color: index >= 5 ? Qt.alpha(window.textAccent, 0.8) : Theme.overlay1
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: Qt.alpha(Theme.surface1, 0.35)
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        GridLayout {
                            anchors.fill: parent
                            columns: 7
                            rowSpacing: window.s(6)
                            columnSpacing: window.s(4)

                            opacity: window.calendarContentOpacity
                            transform: Translate { x: window.calendarContentOffset }

                            Repeater {
                                model: calendarModel
                                Item {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.preferredWidth: 1
                                    Layout.preferredHeight: 1

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: window.s(38)
                                        height: window.s(38)
                                        radius: window.s(10)
                                        color: isToday
                                            ? window.textAccent
                                            : (dayMa.containsMouse ? Qt.alpha(window.surface1, 0.45) : "transparent")
                                        Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                                        Text {
                                            anchors.centerIn: parent
                                            text: dayNum
                                            font.family: Theme.fontMono
                                            font.weight: isToday ? Font.Bold : Font.Medium
                                            font.pixelSize: window.s(Typography.body)
                                            color: isToday
                                                ? Theme.on_accent
                                                : (isCurrentMonth
                                                    ? (isWeekend ? Theme.subtext0 : window.text)
                                                    : Qt.alpha(window.text, 0.28))
                                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                                        }
                                    }

                                    MouseArea { id: dayMa; anchors.fill: parent; hoverEnabled: true }
                                }
                            }
                        }
                    }
                }
            }

            // =======================================================
            // RIGHT WING: ORGANIC FLOATING WEATHER STATS
            // =======================================================
            Item {
                id: weatherWing
                anchors.right: parent.right
                anchors.rightMargin: Math.round(36 * window.sf)
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round(340 * window.sf)
                height: Math.round(438 * window.sf)
                z: 10 

                opacity: introWeather
                transform: Translate { x: Math.round(40 * window.sf) * (1.0 - introWeather) }

                ColumnLayout {
                    anchors.fill: parent
                    spacing: window.s(10)

                    // ROW 1: LOCATION (LEFT, clickable) + STATUS / ISP NOTE (RIGHT) — matches left wing year bar
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: window.s(32)
                        spacing: window.s(8)

                        Item {
                            id: locHeaderBox
                            Layout.fillWidth: true
                            Layout.preferredHeight: window.s(32)

                            Row {
                                id: locRow
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: window.s(6)

                                Text {
                                    id: locPin
                                    anchors.verticalCenter: locCityText.verticalCenter
                                    text: "󰍎"
                                    font.family: Theme.fontIcon
                                    font.pixelSize: window.s(Typography.title)
                                    color: window.locationEditorOpen || locMa.containsMouse || window.weatherAvailable ? window.textAccent : Theme.overlay0
                                }

                                Text {
                                    id: locCityText
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, Math.max(0, locHeaderBox.width - locPin.implicitWidth - (locCountry.visible ? locCountry.implicitWidth + locRow.spacing : 0) - locRow.spacing))
                                    text: window.locationCity
                                    font.family: Theme.fontMono
                                    font.weight: Font.DemiBold
                                    font.pixelSize: window.s(Typography.subheading)
                                    color: window.locationEditorOpen || locMa.containsMouse ? window.textAccent : (window.weatherAvailable ? Theme.text : Theme.overlay0)
                                    Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                                    elide: Text.ElideRight
                                }

                                Text {
                                    id: locCountry
                                    visible: window.locationCountry !== ""
                                    anchors.baseline: locCityText.baseline
                                    text: window.locationCountry
                                    font.family: Theme.fontMono
                                    font.weight: Font.Medium
                                    font.pixelSize: window.s(Typography.caption)
                                    color: Theme.overlay1
                                }
                            }

                            MouseArea {
                                id: locMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (window.locationEditorOpen) window.closeLocationEditor();
                                    else window.openLocationEditor();
                                }
                            }
                        }

                        Text {
                            visible: window.weatherData !== null
                            text: {
                                if (!window.weatherAvailable) return "OFFLINE";
                                if (window.isApproxLocation && window.weatherView === 0) return "nearest ISP";
                                return window.weatherView === 0 ? "LIVE" : "FORECAST";
                            }
                            font.family: Theme.fontMono
                            font.weight: Font.Medium
                            font.pixelSize: window.s(Typography.caption)
                            color: Theme.overlay1
                        }
                    }

                    // ROW 2: DAY NAVIGATION — aligned horizontally with left wing month nav
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: window.s(32)
                        spacing: window.s(12)
                        
                        Rectangle {
                            Layout.preferredWidth: window.s(32)
                            Layout.preferredHeight: window.s(32)
                            radius: window.s(8)
                            color: wPrevMa.containsMouse && window.targetWeatherView > 0 ? Qt.alpha(window.surface1, 0.45) : "transparent"
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            opacity: window.weatherAvailable && window.targetWeatherView > 0 ? 1.0 : 0.25

                            Text {
                                id: prevArrowIcon
                                anchors.centerIn: parent
                                text: ""
                                font.family: Theme.fontIcon
                                font.pixelSize: window.s(Typography.title)
                                color: wPrevMa.containsMouse && window.targetWeatherView > 0 ? window.textAccent : window.text
                                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            }

                            MouseArea {
                                id: wPrevMa
                                anchors.fill: parent
                                hoverEnabled: window.weatherAvailable && window.targetWeatherView > 0
                                cursorShape: window.weatherAvailable && window.targetWeatherView > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: window.setWeatherView(window.targetWeatherView - 1)
                            }
                        }
                        
                        Text {
                            Layout.fillWidth: true 
                            horizontalAlignment: Text.AlignHCenter 
                            text: {
                                if (!window.weatherData) return "LOADING...";
                                if (!window.weatherAvailable || !window.currentDayData) return "OFFLINE";
                                if (window.weatherView === 0) return window.currentDayData.day_full.toUpperCase();
                                return window.currentDayData.day_full.toUpperCase() + " · " + window.currentDayData.date.toUpperCase();
                            }
                            font.family: Theme.fontMono
                            font.weight: Font.DemiBold
                            font.pixelSize: window.s(Typography.title)
                            fontSizeMode: Text.Fit
                            minimumPixelSize: window.s(9)
                            color: window.text
                        }
                        
                        Rectangle {
                            Layout.preferredWidth: window.s(32)
                            Layout.preferredHeight: window.s(32)
                            radius: window.s(8)
                            color: wNextMa.containsMouse && window.targetWeatherView < window.maxWeatherView ? Qt.alpha(window.surface1, 0.45) : "transparent"
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            opacity: window.weatherAvailable && window.targetWeatherView < window.maxWeatherView ? 1.0 : 0.25

                            Text {
                                id: nextArrowIcon
                                anchors.centerIn: parent
                                text: ""
                                font.family: Theme.fontIcon
                                font.pixelSize: window.s(Typography.title)
                                color: wNextMa.containsMouse && window.targetWeatherView < window.maxWeatherView ? window.textAccent : window.text
                                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            }

                            MouseArea {
                                id: wNextMa
                                anchors.fill: parent
                                hoverEnabled: window.weatherAvailable && window.targetWeatherView < window.maxWeatherView
                                cursorShape: window.weatherAvailable && window.targetWeatherView < window.maxWeatherView ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: window.setWeatherView(window.targetWeatherView + 1)
                            }
                        }
                    }

                    // BAND 1: HERO WEATHER (open glass, no card box)
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: window.s(108)

                        RowLayout {
                            anchors.fill: parent
                            spacing: window.s(12)

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: window.s(3)

                                Text {
                                    text: window.activeWeatherIcon
                                    font.family: Theme.fontIcon
                                    font.pixelSize: window.s(42)
                                    color: window.activeWeatherHex
                                    opacity: window.weatherContentOpacity
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: window.activeWeatherDesc
                                    font.family: Theme.fontMono
                                    font.weight: Font.DemiBold
                                    font.pixelSize: window.s(Typography.body)
                                    color: window.textAccent
                                    elide: Text.ElideRight
                                    opacity: window.weatherContentOpacity
                                }

                                Text {
                                    Layout.fillWidth: true
                                    visible: window.weatherData !== null
                                    text: {
                                        if (!window.weatherAvailable || !window.currentDayData) return window.locationMetaTag;
                                        return "↑" + window.currentDayData.max + window.tempSuffix + "  ↓" + window.currentDayData.min + window.tempSuffix;
                                    }
                                    font.family: Theme.fontMono
                                    font.weight: Font.Medium
                                    font.pixelSize: window.s(Typography.caption)
                                    color: Theme.overlay1
                                    elide: Text.ElideRight
                                    opacity: window.weatherContentOpacity
                                }
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                                spacing: window.s(2)

                                Text {
                                    id: heroDigits
                                    Layout.alignment: Qt.AlignVCenter
                                    text: window.hasValidTemp ? String(Math.round(window.displayedTemp)) : "--"
                                    font.family: Theme.fontMono
                                    font.weight: Font.Bold
                                    font.pixelSize: window.s(54)
                                    color: window.tempGlowColor
                                    Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                }

                                Text {
                                    visible: window.hasValidTemp
                                    Layout.alignment: Qt.AlignTop
                                    Layout.topMargin: window.s(7)
                                    text: window.tempUnitSymbol
                                    font.family: Theme.fontMono
                                    font.weight: Font.DemiBold
                                    font.pixelSize: window.s(18)
                                    color: Theme.subtext0
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: Qt.alpha(Theme.surface1, 0.35)
                    }

                    // BAND 2: 4 METRIC GAUGES (open glass, no card box)
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: window.s(100)

                        RowLayout {
                            anchors.fill: parent
                            spacing: window.s(4)

                        Repeater {
                            model: 4

                            Item {
                                id: gaugeWrapper
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1
                                
                                scale: gaugeMa.containsMouse ? 1.08 : 1.0
                                Behavior on scale { NumberAnimation { duration: Motion.moveMs; easing.type: Motion.heroEasing } }

                                property var activeDay: window.currentDayData
                                property bool useLive: window.weatherAvailable && window.weatherView === 0

                                property string rawVal: {
                                    if (!window.weatherAvailable) return "--";
                                    if (useLive) {
                                        return index === 0 ? String(window.weatherData.current_wind) :
                                               index === 1 ? String(window.weatherData.current_humidity) :
                                               index === 2 ? String(window.weatherData.current_pop) :
                                                             String(window.weatherData.current_feels);
                                    }
                                    if (activeDay) {
                                        return index === 0 ? String(activeDay.wind) :
                                               index === 1 ? String(activeDay.humidity) :
                                               index === 2 ? String(activeDay.pop) :
                                                             String(activeDay.feels_like);
                                    }
                                    return "--";
                                }

                                property real numVal: window.parseNum(rawVal)
                                property bool hasNum: !isNaN(numVal)

                                property string gaugeIcon: index === 0 ? "󰖝" : index === 1 ? "󰖎" : index === 2 ? "󰖗" : "󰔏"
                                property string gaugeLbl: index === 0 ? "WIND" : index === 1 ? "HUMID" : index === 2 ? "RAIN" : "FEELS"

                                property string gaugeVal: !hasNum ? "--" : (
                                    index === 0 ? String(Math.round(numVal)) :
                                    index === 1 ? (Math.round(numVal) + "%") :
                                    index === 2 ? (Math.round(numVal) + "%") :
                                                  (Math.round(numVal) + window.tempSuffix)
                                )

                                property string gaugeSub: index === 0 && hasNum ? window.windUnitSymbol : ""

                                property real gaugeFill: !hasNum ? 0.0 : (
                                    index === 0 ? Math.max(0.0, Math.min(1.0, numVal / (window.activeUnit === "imperial" ? 55.0 : (window.activeUnit === "standard" ? 25.0 : 90.0)))) :
                                    index === 1 ? Math.max(0.0, Math.min(1.0, numVal / 100.0)) :
                                    index === 2 ? Math.max(0.0, Math.min(1.0, numVal / 100.0)) :
                                    window.activeUnit === "imperial" ? Math.max(0.0, Math.min(1.0, (numVal - 5.0) / 100.0)) :
                                    window.activeUnit === "standard" ? Math.max(0.0, Math.min(1.0, (numVal - 258.15) / 55.0)) :
                                                                       Math.max(0.0, Math.min(1.0, (numVal + 15.0) / 55.0))
                                )
                                
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: window.s(8)
                                    
                                    Item {
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.preferredWidth: window.s(64)
                                        Layout.preferredHeight: window.s(64)
                                        
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: width / 2
                                            color: Qt.alpha(Theme.surface1, 0.35)
                                            opacity: gaugeMa.containsMouse ? 0.65 : 0.0
                                            Behavior on opacity { NumberAnimation { duration: Motion.moveMs } }
                                        }

                                        Canvas {
                                            id: gaugeCanvas
                                            anchors.fill: parent
                                            rotation: -90 
                                            
                                            property real animProgress: gaugeWrapper.gaugeFill
                                            property color strokeStart: Theme.primary
                                            property color strokeEnd: Theme.accent
                                            
                                            Behavior on animProgress {
                                                NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing }
                                            }
                                            
                                            onAnimProgressChanged: requestPaint()
                                            onStrokeStartChanged: requestPaint()
                                            onStrokeEndChanged: requestPaint()
                                            onWidthChanged: requestPaint()
                                            Component.onCompleted: requestPaint()
                                            
                                            onPaint: {
                                                var ctx = getContext("2d");
                                                ctx.clearRect(0, 0, width, height);
                                                var r = width / 2;
                                                
                                                ctx.beginPath();
                                                ctx.arc(r, r, r - window.s(4), 0, 2 * Math.PI);
                                                ctx.strokeStyle = Qt.alpha(Theme.surface1, 0.65);
                                                ctx.lineWidth = window.s(3);
                                                ctx.stroke();
                                                
                                                if (animProgress > 0) {
                                                    ctx.beginPath();
                                                    ctx.arc(r, r, r - window.s(4), 0, animProgress * 2 * Math.PI);
                                                    var grad = ctx.createLinearGradient(0, 0, width, height);
                                                    grad.addColorStop(0, strokeStart);
                                                    grad.addColorStop(1, strokeEnd);
                                                    ctx.strokeStyle = grad;
                                                    ctx.lineWidth = window.s(3.5);
                                                    ctx.lineCap = "round";
                                                    ctx.stroke();
                                                }
                                            }
                                        }
                                        
                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: window.s(-2)

                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: gaugeWrapper.gaugeVal
                                                font.family: Theme.fontMono
                                                font.weight: Font.DemiBold
                                                font.pixelSize: window.s(Typography.small) 
                                                color: window.text
                                            }

                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                visible: gaugeWrapper.gaugeSub !== ""
                                                text: gaugeWrapper.gaugeSub
                                                font.family: Theme.fontMono
                                                font.weight: Font.Medium
                                                font.pixelSize: window.s(Typography.caption)
                                                color: window.overlay1
                                            }
                                        }
                                    }
                                    
                                    RowLayout {
                                        Layout.alignment: Qt.AlignHCenter
                                        spacing: window.s(4)
                                        
                                        Text { 
                                            text: gaugeWrapper.gaugeIcon
                                            font.family: Theme.fontIcon
                                            font.pixelSize: window.s(Typography.small)
                                            color: gaugeMa.containsMouse ? window.textAccent : window.overlay0
                                            Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                                        }
                                        Text { 
                                            text: gaugeWrapper.gaugeLbl
                                            font.family: Theme.fontMono
                                            font.weight: Font.Medium
                                            font.pixelSize: window.s(Typography.caption)
                                            color: window.overlay1
                                        }
                                    }
                                }
                                
                                MouseArea { id: gaugeMa; anchors.fill: parent; hoverEnabled: true }
                            }
                        }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: Qt.alpha(Theme.surface1, 0.35)
                    }

                    // BAND 3: 5-DAY FORECAST STRIP (open glass; active day highlighted)
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: window.s(104)
                        spacing: window.s(6)

                        Repeater {
                            model: window.weatherAvailable && window.weatherData && window.weatherData.forecast ? window.weatherData.forecast.slice(0, 5) : []

                            Rectangle {
                                property bool isActiveDay: index === window.targetWeatherView
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1
                                radius: window.s(10)
                                color: isActiveDay
                                    ? Theme.primary
                                    : (dayTileMa.containsMouse ? Qt.alpha(Theme.surface1, 0.35) : "transparent")
                                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: window.s(7)

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: index === 0 ? "Now" : modelData.day
                                        font.family: Theme.fontMono
                                        font.weight: Font.DemiBold
                                        font.pixelSize: window.s(Typography.caption)
                                        color: isActiveDay ? Theme.on_accent : Theme.subtext0
                                    }

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: index === 0 && window.weatherData.current_icon ? window.weatherData.current_icon : (modelData.icon || "󰖐")
                                        font.family: Theme.fontIcon
                                        font.pixelSize: window.s(Typography.display)
                                        color: isActiveDay ? Theme.on_accent : (index === 0 && window.weatherData.current_hex ? window.weatherData.current_hex : (modelData.hex || Theme.text))
                                    }

                                    ColumnLayout {
                                        Layout.alignment: Qt.AlignHCenter
                                        spacing: window.s(0)

                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: modelData.max + window.tempSuffix
                                            font.family: Theme.fontMono
                                            font.weight: Font.DemiBold
                                            font.pixelSize: window.s(Typography.small)
                                            color: isActiveDay ? Theme.on_accent : Theme.text
                                        }

                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: modelData.min + window.tempSuffix
                                            font.family: Theme.fontMono
                                            font.weight: Font.Medium
                                            font.pixelSize: window.s(Typography.caption)
                                            color: isActiveDay ? Qt.alpha(Theme.on_accent, 0.78) : Theme.overlay1
                                        }
                                    }
                                }

                                MouseArea {
                                    id: dayTileMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: window.setWeatherView(index)
                                }
                            }
                        }
                    }
                }
            }

            // COMPACT FLOATING LOCATION PICKER (matches system panel/card tokens)
            Rectangle {
                id: locationPopover
                parent: weatherWing
                anchors.top: parent.top
                anchors.topMargin: window.s(38)
                anchors.left: parent.left
                anchors.right: parent.right
                height: Math.min(Math.round(280 * window.sf), popoverCol.implicitHeight + Math.round(24 * window.sf))
                z: 50
                visible: window.locationEditorOpen
                radius: window.s(12)
                color: Qt.rgba(Theme.base.r, Theme.base.g, Theme.base.b, Math.max(0.92, Config.effectivePopupOpacity))
                border.color: Config.effectiveBorderColor
                border.width: Config.effectiveBorderWidth
                clip: true

                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: Qt.rgba(Theme.crust.r, Theme.crust.g, Theme.crust.b, Config.antiBleedOpacity)
                    z: -1
                }

                ColumnLayout {
                    id: popoverCol
                    anchors.fill: parent
                    anchors.margins: Math.round(12 * window.sf)
                    spacing: Math.round(8 * window.sf)

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Math.round(6 * window.sf)

                        TextField {
                            id: cityInput
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.round(32 * window.sf)
                            placeholderText: "Pin city..."
                            font.family: Theme.fontMono
                            font.pixelSize: Math.round(Typography.small * window.sf)
                            color: Theme.text
                            placeholderTextColor: Theme.overlay1
                            leftPadding: Math.round(10 * window.sf)
                            rightPadding: Math.round(10 * window.sf)
                            background: Rectangle {
                                radius: window.s(8)
                                color: Config.effectiveCardOpacity > 0 ? Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Config.effectiveCardOpacity) : "transparent"
                                border.color: cityInput.activeFocus ? window.textAccent : Qt.alpha(Theme.surface1, 0.45)
                                border.width: 1
                            }

                            Timer {
                                id: citySearchTimer
                                interval: 350
                                onTriggered: {
                                    let q = cityInput.text.trim();
                                    if (q.length >= 2) {
                                        citySearchProc.query = q;
                                        citySearchProc.running = false;
                                        citySearchProc.running = true;
                                    }
                                }
                            }

                            onTextEdited: {
                                let q = text.trim();
                                if (q.length >= 2) {
                                    window.citySearchDone = false;
                                    citySearchTimer.restart();
                                } else {
                                    citySearchTimer.stop();
                                    window.citySearchDone = false;
                                    cityResultsModel.clear();
                                }
                            }

                            onAccepted: {
                                let q = text.trim();
                                if (q.length >= 2) {
                                    citySearchTimer.stop();
                                    citySearchProc.query = q;
                                    citySearchProc.running = false;
                                    citySearchProc.running = true;
                                }
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: Math.round(54 * window.sf)
                            Layout.preferredHeight: Math.round(32 * window.sf)
                            radius: window.s(8)
                            color: window.locationMode === "auto"
                                ? Theme.primary
                                : (autoBtnMa.containsMouse ? Qt.alpha(Theme.surface1, 0.45) : (Config.effectiveCardOpacity > 0 ? Qt.rgba(Theme.surface0.r, Theme.surface0.g, Theme.surface0.b, Config.effectiveCardOpacity) : "transparent"))
                            border.color: window.locationMode === "auto" ? Theme.primary : Qt.alpha(Theme.surface1, 0.45)
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                            Text {
                                anchors.centerIn: parent
                                text: "Auto"
                                font.family: Theme.fontMono
                                font.weight: Font.DemiBold
                                font.pixelSize: Math.round(Typography.caption * window.sf)
                                color: window.locationMode === "auto" ? Theme.on_accent : Theme.text
                            }

                            MouseArea {
                                id: autoBtnMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!cityAutoProc.running) cityAutoProc.running = true;
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: cityResultsModel.count === 0
                        text: citySearchProc.running ? "Searching..." : (window.citySearchDone ? "No matching cities" : "Auto uses your nearest ISP gateway. Search 2+ letters to pin your exact city.")
                        font.family: Theme.fontMono
                        font.pixelSize: Math.round(Typography.caption * window.sf)
                        color: Theme.overlay1
                        wrapMode: Text.WordWrap
                    }

                    ListView {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(cityResultsModel.count * Math.round(34 * window.sf), Math.round(180 * window.sf))
                        visible: cityResultsModel.count > 0
                        clip: true
                        spacing: Math.round(4 * window.sf)
                        model: cityResultsModel

                        delegate: Rectangle {
                            width: ListView.view.width
                            height: Math.round(30 * window.sf)
                            radius: Math.round(8 * window.sf)
                            color: rowMa.containsMouse ? Qt.alpha(Theme.surface1, 0.45) : "transparent"
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: Math.round(10 * window.sf)
                                anchors.rightMargin: Math.round(10 * window.sf)
                                elide: Text.ElideRight
                                font.family: Theme.fontMono
                                font.pixelSize: Math.round(Typography.caption * window.sf)
                                color: Theme.text
                                text: {
                                    let parts = [model.name];
                                    if (model.admin1 && model.admin1 !== model.name) parts.push(model.admin1);
                                    if (model.country_code) parts.push(model.country_code);
                                    return parts.join(", ");
                                }
                            }

                            MouseArea {
                                id: rowMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (citySetProc.running) return;
                                    citySetProc.lat = String(model.latitude);
                                    citySetProc.lon = String(model.longitude);
                                    citySetProc.city = String(model.name);
                                    citySetProc.cc = String(model.country_code || "");
                                    citySetProc.running = true;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
