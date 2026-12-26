import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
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
    
    function s(val) { 
        return scaler.s(val); 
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
    
    readonly property color mauve: Theme.mauve
    readonly property color pink: Theme.pink
    readonly property color red: Theme.red
    readonly property color peach: Theme.peach
    readonly property color yellow: Theme.yellow
    readonly property color green: Theme.green
    readonly property color sapphire: Theme.sapphire
    readonly property color blue: Theme.blue
    readonly property color primary: Theme.primary

    readonly property var monthNames: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    // -------------------------------------------------------------------------
    // STATE & POLLING PATHS
    // -------------------------------------------------------------------------
    property var globalDate: new Date()
    property var appDate: new Date()
    readonly property var activeDate: window.selectedAppClass === "" ? window.globalDate : window.appDate

    property string selectedDateStr: ""
    property string selectedAppClass: "" 
    property string selectedAppName: ""
    property string selectedAppIcon: ""
    property int totalSeconds: 0
    property int averageSeconds: 0
    property int yesterdaySeconds: 0
    property string weekRangeStr: ""
    property string liveActiveApp: "Desktop"
    
    // UI State for Week Overview
    property bool isWeekView: false
    readonly property bool escapeHandled: selectedAppClass !== "" || isWeekView
    
    property var topApps: []
    property var weekData: []
    property real maxWeekTotal: 1 
    property var monthData: []
    property real maxMonthTotal: 1
    
    // Week Overview specific data
    property var weekAppsData: []
    property var weekHeatmapData: [[],[],[],[],[],[],[]]
    property real maxWeekHour: 1
    property string peakUsageHours: "N/A"

    // 48 blocks for 30-minute intervals (2 bars per hour)
    property var hourlyData: new Array(48).fill(0)
    property real maxHourlyTotal: 1
    
    // Animation properties
    property real animatedTotalSeconds: 0
    Behavior on animatedTotalSeconds {
        NumberAnimation { duration: Motion.introMs; easing.type: Motion.introEasing }
    }
    onTotalSecondsChanged: {
        animatedTotalSeconds = totalSeconds;
    }

    // --- ENHANCED UI NAVIGATION FOCUS STATES ---
    property real weekViewFocus: window.isWeekView ? 1.0 : 0.0
    Behavior on weekViewFocus {
        NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing }
    }

    property real appViewFocus: window.selectedAppClass !== "" ? 1.0 : 0.0
    Behavior on appViewFocus {
        NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing }
    }

    property bool isFirstLoad: true
    readonly property bool isTodaySelected: window.selectedDateStr === getIsoDate(new Date())

    readonly property string scriptsDir: Config.qsScriptsDir + "/focustime"
    readonly property string stateFilePath: Caching.getRunDir("focustime") + "/focustime_state.json"

    // --- INSTANTaneous INITIALIZATION FOR SMOOTH OPENING ---
    property real introMain: 1.0
    property real introHeader: 1.0
    property real introStats: 1.0
    property real introMidLeft: 1.0
    property real introMidRight: 1.0
    property real introBottom: 1.0
    property real introAppBars: 1.0

    // Staggered intro animation disabled to eliminate opening jitter and pop-in lag.
    ParallelAnimation {
        running: false

        // Base window fades, scales slightly
        NumberAnimation { target: window; property: "introMain"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }

        // Header drops down
        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 1 }
            NumberAnimation { target: window; property: "introHeader"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.heroEasing }
        }

        // Stats Row scales and springs up
        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 3 }
            NumberAnimation { target: window; property: "introStats"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.heroEasing }
        }

        // Mid Charts slide in from opposite sides
        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 4 }
            NumberAnimation { target: window; property: "introMidLeft"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
        }
        
        // Universal Bar Fill starts early, runs slow and smooth
        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 3 } // Starts slightly before the charts finish entering
            NumberAnimation { target: window; property: "introAppBars"; from: 0; to: 1.0; duration: 1300; easing.type: Motion.moveEasing }
        }
        
        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 5 }
            NumberAnimation { target: window; property: "introMidRight"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
        }

        // Bottom List / Chart sweeps up with internal cascading
        SequentialAnimation {
            PauseAnimation { duration: Motion.staggerMs * 6 }
            NumberAnimation { target: window; property: "introBottom"; from: 0; to: 1.0; duration: Motion.introMs; easing.type: Motion.introEasing }
        }
    }

    Component.onCompleted: {
        requestDataUpdate();
    }

    function showWidget() {
        window.requestDataUpdate();
        window.parseLiveState();
    }

    // Clean, unified exit animation for when an action is clicked
    ParallelAnimation {
        id: exitAnim
        NumberAnimation { target: window; property: "introMain"; to: 0; duration: Motion.settleMs; easing.type: Motion.exitEasing }
        NumberAnimation { target: window; property: "introHeader"; to: 0; duration: Motion.settleMs; easing.type: Motion.exitEasing }
        NumberAnimation { target: window; property: "introStats"; to: 0; duration: Motion.settleMs; easing.type: Motion.exitEasing }
        NumberAnimation { target: window; property: "introMidLeft"; to: 0; duration: Motion.moveMs; easing.type: Motion.exitEasing }
        NumberAnimation { target: window; property: "introMidRight"; to: 0; duration: Motion.moveMs; easing.type: Motion.exitEasing }
        NumberAnimation { target: window; property: "introBottom"; to: 0; duration: Motion.fadeMs; easing.type: Motion.exitEasing }
        NumberAnimation { target: window; property: "introAppBars"; to: 0; duration: Motion.moveMs; easing.type: Motion.exitEasing }
    }

    property real globalOrbitAngle: 0
    NumberAnimation on globalOrbitAngle {
        from: 0; to: Math.PI * 2; duration: 120000; loops: Animation.Infinite; running: window.visible && Config.animationsEnabled
    }

    // --- SHARED DATA INGESTION ---
    function updateFromData(data) {
        window.selectedDateStr = data.selected_date;
        window.totalSeconds = data.total || 0;
        window.averageSeconds = data.average || 0;
        window.yesterdaySeconds = data.yesterday || 0;
        window.weekRangeStr = data.week_range || "";
        window.liveActiveApp = data.current || "Unknown";

        if (window.isFirstLoad) firstLoadTimer.start();

        window.topApps = data.apps || [];
        syncAppsModel();

        window.weekAppsData = data.week_apps || [];
        syncWeekAppsModel();

        // Calculate maximum hourly segment and Peak Usage for the week heatmap
        window.weekHeatmapData = data.week_heatmap || [[],[],[],[],[],[],[]];
        let mwh = 1;
        let hourSums = new Array(24).fill(0);
        
        for (let i = 0; i < 7; i++) {
            if (!window.weekHeatmapData[i]) continue;
            for (let j = 0; j < 24; j++) {
                if (window.weekHeatmapData[i][j] > mwh) mwh = window.weekHeatmapData[i][j];
                hourSums[j] += window.weekHeatmapData[i][j];
            }
        }
        window.maxWeekHour = mwh;

        // Custom Peak Hours Block Calculation (One UI Style)
        let max2HourVal = -1;
        let peakStart = 0;
        for (let h = 0; h < 23; h++) {
            let current2H = hourSums[h] + hourSums[h+1];
            if (current2H > max2HourVal) {
                max2HourVal = current2H;
                peakStart = h;
            }
        }
        
        function formatAMPM(hour) {
            let ampm = hour >= 12 ? 'PM' : 'AM';
            let h12 = hour % 12;
            h12 = h12 ? h12 : 12;
            return h12 + ' ' + ampm;
        }
        
        if (max2HourVal > 0) {
            window.peakUsageHours = formatAMPM(peakStart) + " - " + formatAMPM(peakStart + 2);
        } else {
            window.peakUsageHours = "N/A";
        }

        let parsedWeek = data.week || [];
        if (JSON.stringify(window.weekData) !== JSON.stringify(parsedWeek)) {
            window.weekData = parsedWeek;
            syncWeekModel();
        }

        let parsedMonth = data.month || [];
        if (JSON.stringify(window.monthData) !== JSON.stringify(parsedMonth)) {
            window.monthData = parsedMonth;
            syncMonthModel();
        }

        window.hourlyData = data.hourly || new Array(48).fill(0);
        let currentMaxHour = 1;
        for(let i=0; i<48; i++) {
            if (window.hourlyData[i] > currentMaxHour) currentMaxHour = window.hourlyData[i];
        }
        window.maxHourlyTotal = currentMaxHour;
    }

    // --- DATA FETCHING ROUTING ---
    function requestDataUpdate() {
        let cmd = ["get_stats", getIsoDate(window.activeDate)];
        if (window.selectedAppClass !== "") {
            cmd.push("--app");
            cmd.push(window.selectedAppClass);
        }
        statsPoller.command = cmd;
        if (statsPoller.running) statsPoller.rerun = true;
        else statsPoller.running = true;
    }

    // --- LIVE FILE READER (For Real-Time State) ---
    FileView {
        id: liveStateFileView
        path: window.stateFilePath
        watchChanges: true
        onFileChanged: {
            liveStateFileView.reload();
            if (window.visible) {
                window.parseLiveState();
            }
        }
        onTextChanged: {
            if (window.visible) {
                window.parseLiveState();
            }
        }
    }

    function parseLiveState() {
        let raw = (liveStateFileView.text() || "").trim();
        if (raw === "") return;
        try {
            let data = JSON.parse(raw);
            if (data.current_app_title && data.current_app_title !== "") {
                window.liveActiveApp = data.current_app_title;
            } else if (data.current_app_class && data.current_app_class !== "") {
                window.liveActiveApp = data.current_app_class;
            }
            if (window.selectedAppClass === "" && window.isTodaySelected && typeof data.today_total === "number") {
                window.totalSeconds = data.today_total;
            }
        } catch(e) {}
    }

    // --- NATIVE RUST STATS FETCHER (For History & Specific Apps) ---
    Process {
        id: statsPoller
        property bool rerun: false
        onExited: {
            if (rerun) { rerun = false; running = true; }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                let raw = this.text.trim();
                if (raw === "") return;
                try {
                    let data = JSON.parse(raw);
                    window.updateFromData(data);
                } catch(e) {}
            }
        }
    }

    // --- DATE HELPERS ---
    function getIsoDate(d) {
        let z = d.getTimezoneOffset() * 60000;
        return (new Date(d - z)).toISOString().slice(0, 10);
    }

    function getFancyDate(d) {
        let monthName = window.monthNames[d.getMonth()];
        let dateNum = d.getDate();
        let isToday = getIsoDate(d) === getIsoDate(new Date());
        return isToday ? "Today" : `${monthName} ${dateNum}`;
    }

    readonly property bool nextBlocked: {
        let t = new Date();
        let a = new Date(window.activeDate);
        if (window.isWeekView) {
            let m = new Date(a); m.setDate(a.getDate() - ((a.getDay() + 6) % 7));
            let tm = new Date(t); tm.setDate(t.getDate() - ((t.getDay() + 6) % 7));
            return getIsoDate(m) >= getIsoDate(tm);
        }
        return getIsoDate(a) >= getIsoDate(t);
    }

    function changeDay(offsetDays) {
        let d = new Date(window.activeDate);
        d.setDate(d.getDate() + offsetDays);
        if (offsetDays > 0 && window.nextBlocked) return;
        let now = new Date();
        if (d > now) d = now;
        if (getIsoDate(d) === getIsoDate(window.activeDate)) return;
        if (window.selectedAppClass === "") {
            window.globalDate = d;
        } else {
            window.appDate = d;
        }
        window.isFirstLoad = true; 
        window.requestDataUpdate();
    }
    
    function changeToDate(clickedDateStr) {
        if (!clickedDateStr) return;
        let currentIso = getIsoDate(window.activeDate);
        if (clickedDateStr === currentIso) return;
        let dCurrent = new Date(currentIso + "T12:00:00");
        let dClicked = new Date(clickedDateStr + "T12:00:00");
        let diffDays = Math.round((dClicked - dCurrent) / (1000 * 60 * 60 * 24));
        if (diffDays !== 0) changeDay(diffDays);
    }

    Timer {
        id: firstLoadTimer
        interval: 1000
        onTriggered: window.isFirstLoad = false
    }

    ListModel { id: appListModel }
    ListModel { id: weekAppListModel }
    ListModel { id: weekListModel }
    ListModel { id: monthListModel }

    function syncAppsModel() {
        let batch = [];
        for (let i = 0; i < window.topApps.length; i++) {
            let app = window.topApps[i];
            if (i < appListModel.count) {
                appListModel.setProperty(i, "name", app.name);
                appListModel.setProperty(i, "appClass", app.class);
                appListModel.setProperty(i, "icon", app.icon || "");
                appListModel.setProperty(i, "seconds", app.seconds);
                appListModel.setProperty(i, "percent", app.percent);
            } else {
                batch.push({
                    name: app.name,
                    appClass: app.class,
                    icon: app.icon || "",
                    seconds: app.seconds,
                    percent: app.percent,
                    idx: i
                });
            }
        }
        if (batch.length > 0) appListModel.append(batch);
        while (appListModel.count > window.topApps.length) {
            appListModel.remove(appListModel.count - 1);
        }
    }

    function syncWeekAppsModel() {
        let batch = [];
        for (let i = 0; i < window.weekAppsData.length; i++) {
            let app = window.weekAppsData[i];
            if (i < weekAppListModel.count) {
                weekAppListModel.setProperty(i, "name", app.name);
                weekAppListModel.setProperty(i, "appClass", app.class);
                weekAppListModel.setProperty(i, "icon", app.icon || "");
                weekAppListModel.setProperty(i, "seconds", app.seconds);
                weekAppListModel.setProperty(i, "percent", app.percent);
            } else {
                batch.push({
                    name: app.name,
                    appClass: app.class,
                    icon: app.icon || "",
                    seconds: app.seconds,
                    percent: app.percent,
                    idx: i
                });
            }
        }
        if (batch.length > 0) weekAppListModel.append(batch);
        while (weekAppListModel.count > window.weekAppsData.length) {
            weekAppListModel.remove(weekAppListModel.count - 1);
        }
    }

    function syncWeekModel() {
        let currentMax = 1;
        for (let i = 0; i < window.weekData.length; i++) {
            if (window.weekData[i].total > currentMax) currentMax = window.weekData[i].total;
        }
        window.maxWeekTotal = currentMax;

        let batch = [];
        for (let i = 0; i < window.weekData.length; i++) {
            let w = window.weekData[i];
            if (i < weekListModel.count) {
                weekListModel.setProperty(i, "dateStr", w.date);
                weekListModel.setProperty(i, "dayName", w.day);
                weekListModel.setProperty(i, "total", w.total);
                weekListModel.setProperty(i, "isTarget", w.is_target);
            } else {
                batch.push({
                    dateStr: w.date,
                    dayName: w.day,
                    total: w.total,
                    isTarget: w.is_target
                });
            }
        }
        if (batch.length > 0) weekListModel.append(batch);
        while (weekListModel.count > window.weekData.length) {
            weekListModel.remove(weekListModel.count - 1);
        }
    }

    function syncMonthModel() {
        let currentMax = 1;
        for (let i = 0; i < window.monthData.length; i++) {
            if (window.monthData[i].total > currentMax) currentMax = window.monthData[i].total;
        }
        window.maxMonthTotal = currentMax;

        let batch = [];
        for (let i = 0; i < window.monthData.length; i++) {
            let m = window.monthData[i];
            if (i < monthListModel.count) {
                monthListModel.setProperty(i, "dateStr", m.date);
                monthListModel.setProperty(i, "total", m.total);
                monthListModel.setProperty(i, "isTarget", m.is_target);
            } else {
                batch.push({
                    dateStr: m.date,
                    total: m.total,
                    isTarget: m.is_target
                });
            }
        }
        if (batch.length > 0) monthListModel.append(batch);
        while (monthListModel.count > window.monthData.length) {
            monthListModel.remove(monthListModel.count - 1);
        }
    }

    function formatTimeLarge(secs) {
        let h = Math.floor(secs / 3600);
        let m = Math.floor((secs % 3600) / 60);
        if (h > 0) return h + "h " + m + "m";
        return m + "m";
    }

    function formatTimeList(secs) {
        let h = Math.floor(secs / 3600);
        let m = Math.floor((secs % 3600) / 60);
        if (h > 0) return h + "h " + m.toString().padStart(2, '0') + "m";
        return m + "m";
    }

    // -------------------------------------------------------------------------
    // KEYBOARD SHORTCUTS
    // -------------------------------------------------------------------------
    Shortcut { sequence: "Left"; enabled: window.visible; onActivated: changeDay(window.isWeekView ? -7 : -1) }
    Shortcut { sequence: "Right"; enabled: window.visible; onActivated: changeDay(window.isWeekView ? 7 : 1) }
    Shortcut { sequence: "Home"; enabled: window.visible; onActivated: changeDay(-7) }
    Shortcut { sequence: "End"; enabled: window.visible; onActivated: changeDay(7) }
    
    // Escape key handling: intercepts if in a sub-view (app detail or week view)
    // to step back; otherwise leaves event unaccepted to bubble to Main.qml
    function handleEscape() {
        if (window.selectedAppClass !== "") {
            window.selectedAppClass = "";
            window.selectedAppName = "";
            window.selectedAppIcon = "";
            window.requestDataUpdate();
        } else if (window.isWeekView) {
            window.isWeekView = false;
        }
    }

    Keys.onEscapePressed: (event) => {
        if (window.escapeHandled) {
            window.handleEscape();
            event.accepted = true;
        }
    }

    // -------------------------------------------------------------------------
    // UI LAYOUT
    // -------------------------------------------------------------------------
    Item {
        anchors.fill: parent
        scale: 0.97 + (0.03 * introMain)
        opacity: introMain

        Rectangle {
            id: mainCardRect
            anchors.fill: parent
            radius: window.s(20)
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


            Rectangle {
                width: parent.width * 1.2; height: width; radius: width / 2
                x: (parent.width / 2 - width / 2) + Math.cos(window.globalOrbitAngle * 2) * window.s(150)
                y: (parent.height / 2 - height / 2) + Math.sin(window.globalOrbitAngle * 2) * window.s(100)
                opacity: 0.015
                color: window.mauve
            }
            Rectangle {
                width: parent.width * 1.1; height: width; radius: width / 2
                x: (parent.width / 2 - width / 2) + Math.sin(window.globalOrbitAngle * 1.5) * window.s(-150)
                y: (parent.height / 2 - height / 2) + Math.cos(window.globalOrbitAngle * 1.5) * window.s(-100)
                opacity: 0.010
                color: window.primary
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: window.s(24)
                spacing: window.s(16)

                // ==========================================
                // 1. HEADER
                // ==========================================
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: window.s(4)
                    Layout.preferredHeight: window.s(40)

                    opacity: introHeader
                    transform: Translate { y: window.s(-20) * (1 - introHeader) }
                    
                    // Left Buttons (Overlapped to prevent layout shifting)
                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: window.s(4)

                        // Wrapper to hold Back and Week buttons in the exact same 40x40 footprint
                        Item {
                            Layout.preferredWidth: window.s(40)
                            Layout.preferredHeight: window.s(40)

                            // Universal Return Arrow (Back to Daily / App List)
                            Rectangle {
                                anchors.fill: parent
                                radius: window.s(20)
                                color: backMa.containsMouse ? window.surface1 : "transparent"
                                opacity: (window.selectedAppClass !== "" || window.isWeekView) ? 1.0 : 0.0
                                visible: opacity > 0
                                Behavior on opacity { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                                Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                                
                                Text { anchors.centerIn: parent; font.family: "Iosevka Nerd Font"; text: "󰁍"; color: window.text; font.pixelSize: window.s(Typography.subheading) }
                                MouseArea { 
                                    id: backMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; 
                                    onClicked: { 
                                        if (window.selectedAppClass !== "") {
                                            window.selectedAppClass = ""; 
                                            window.selectedAppName = ""; 
                                            window.selectedAppIcon = ""; 
                                            window.requestDataUpdate(); 
                                        } else if (window.isWeekView) {
                                            window.isWeekView = false;
                                        }
                                    } 
                                }
                            }

                            // Week View Open Button
                            Rectangle {
                                anchors.fill: parent
                                radius: window.s(20)
                                color: weekMa.containsMouse ? window.surface1 : "transparent"
                                opacity: (window.selectedAppClass === "" && !window.isWeekView) ? 1.0 : 0.0
                                visible: opacity > 0
                                Behavior on opacity { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                                Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                                
                                Text { anchors.centerIn: parent; font.family: "Iosevka Nerd Font"; text: "󰃭"; color: window.text; font.pixelSize: window.s(Typography.subheading) }
                                MouseArea { 
                                    id: weekMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; 
                                    onClicked: window.isWeekView = true 
                                }
                            }
                        }

                        // Prev Week/Day Arrow
                        Rectangle {
                            Layout.preferredWidth: window.s(40)
                            Layout.preferredHeight: window.s(40)
                            radius: window.s(20)
                            color: prevWeekMa.containsMouse ? window.surface1 : "transparent"
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                            Text { anchors.centerIn: parent; font.family: "Iosevka Nerd Font"; text: "󰅁"; color: window.text; font.pixelSize: window.s(Typography.subheading) }
                            MouseArea { id: prevWeekMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: changeDay(window.isWeekView ? -7 : -1) }
                        }
                    }                   
                    // Title Area
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignHCenter
                        spacing: window.s(8)
                        
                        Item { Layout.fillWidth: true } // Left Spacer

                        Image {
                            property bool active: window.selectedAppClass !== "" && window.selectedAppIcon !== "" && !window.isWeekView
                            property real animWidth: active ? window.s(20) : 0
                            Behavior on animWidth { NumberAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }

                            source: window.selectedAppIcon === "" ? "" : (window.selectedAppIcon.startsWith("/") ? "file://" + window.selectedAppIcon : "image://icon/" + window.selectedAppIcon)
                            sourceSize: Qt.size(window.s(20), window.s(20))
                            Layout.preferredWidth: animWidth
                            Layout.preferredHeight: window.s(20)
                            Layout.alignment: Qt.AlignVCenter
                            Layout.rightMargin: active ? window.s(8) : 0
                            opacity: animWidth / window.s(20.0)
                            visible: animWidth > 0
                            fillMode: Image.PreserveAspectFit
                            clip: true
                        }

                        Text {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            font.family: "JetBrains Mono"
                            font.weight: Font.DemiBold
                            font.pixelSize: window.s(Typography.subheading)
                            color: window.text
                            text: window.isWeekView ? (window.weekRangeStr !== "" ? window.weekRangeStr : "Week Overview") : (window.selectedAppClass !== "" ? `${window.selectedAppName} - ${window.getFancyDate(window.activeDate)}` : window.getFancyDate(window.activeDate))
                        }

                        Item { Layout.fillWidth: true } // Right Spacer
                    }

                    // Next Week/Day Arrow
                    Rectangle {
                        Layout.preferredWidth: window.s(40)
                        Layout.preferredHeight: window.s(40)
                        radius: window.s(20)
                        opacity: window.nextBlocked ? 0.3 : 1.0
                        Behavior on opacity { NumberAnimation { duration: Motion.fadeMs } }
                        color: nextWeekMa.containsMouse && !window.nextBlocked ? window.surface1 : "transparent"
                        Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                        Text { anchors.centerIn: parent; font.family: "Iosevka Nerd Font"; text: "󰅂"; color: window.text; font.pixelSize: window.s(Typography.subheading) }
                        MouseArea { id: nextWeekMa; anchors.fill: parent; hoverEnabled: true; enabled: !window.nextBlocked; cursorShape: Qt.PointingHandCursor; onClicked: changeDay(window.isWeekView ? 7 : 1) }
                    }
                }

                // ==========================================
                // MASTER VIEW CONTAINER
                // Smoothly handles Daily vs Week layout transitions
                // ==========================================
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // ==========================================
                    // NORMAL DAILY & APP VIEW WRAPPER
                    // ==========================================
                    ColumnLayout {
                        id: dailyViewWrapper
                        anchors.fill: parent
                        spacing: window.s(16)
                        
                        opacity: 1.0 - window.weekViewFocus
                        visible: opacity > 0
                        transform: Translate { x: window.s(-40) * window.weekViewFocus }
                        scale: 0.95 + (0.05 * (1.0 - window.weekViewFocus)) // Smooth fluid scale backward

                        // ==========================================
                        // 1.5 TOTAL TIME DISPLAY + AVERAGES (3 BOXES)
                        // ==========================================
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: window.s(90)
                            Layout.maximumHeight: window.s(90) 
                            Layout.minimumHeight: window.s(90)
                            spacing: window.s(16)

                            opacity: introStats
                            transform: Translate { y: window.s(30) * (1 - introStats) }

                            // LEFT: Daily Average (2/7 weight = 200)
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: window.s(200)
                                radius: window.s(14)
                                color: Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : "transparent"
                                border.color: Qt.alpha(window.surface1, 0.3)
                                border.width: Config.borderWidth

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: window.s(2)
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        font.family: "JetBrains Mono"
                                        font.weight: Font.DemiBold
                                        font.pixelSize: window.s(Typography.body)
                                        color: window.subtext0
                                        text: "Daily average"
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        font.family: "JetBrains Mono"
                                        font.weight: Font.Bold
                                        font.pixelSize: window.s(Typography.heading)
                                        color: window.text
                                        text: window.formatTimeList(window.averageSeconds)
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        font.family: "JetBrains Mono"
                                        font.weight: Font.Medium
                                        font.pixelSize: window.s(Typography.small)
                                        color: window.overlay0
                                        text: window.weekRangeStr
                                        visible: window.weekRangeStr !== ""
                                    }
                                }
                            }

                            // CENTER: Usage Time (3/7 weight = 300)
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: window.s(300)
                                radius: window.s(14)
                                color: Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : "transparent"
                                border.color: Qt.alpha(window.surface1, 0.3)
                                border.width: Config.borderWidth

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 0
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        font.family: "JetBrains Mono"
                                        font.weight: Font.Black
                                        font.pixelSize: window.s(36)
                                        color: window.text
                                        text: window.formatTimeLarge(window.animatedTotalSeconds)
                                    }
                                }
                            }

                            // RIGHT: vs Yesterday Increase (2/7 weight = 200)
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: window.s(200)
                                radius: window.s(14)
                                color: Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : "transparent"
                                border.color: Qt.alpha(window.surface1, 0.3)
                                border.width: Config.borderWidth

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: window.s(8)
                                    
                                    // Trend Row
                                    RowLayout {
                                        Layout.alignment: Qt.AlignHCenter
                                        spacing: window.s(8)
                                        visible: !(window.totalSeconds === 0 && window.yesterdaySeconds === 0) && window.totalSeconds !== window.yesterdaySeconds
                                        
                                        Text {
                                            font.family: "JetBrains Mono"
                                            font.weight: Font.Black
                                            font.pixelSize: window.s(28)
                                            color: {
                                                let diff = window.totalSeconds - window.yesterdaySeconds;
                                                return diff > 0 ? window.peach : window.green;
                                            }
                                            text: (window.totalSeconds - window.yesterdaySeconds) > 0 ? "↑" : "↓"
                                        }
                                        
                                        Text {
                                            font.family: "JetBrains Mono"
                                            font.weight: Font.Bold
                                            font.pixelSize: window.s(28)
                                            color: {
                                                let diff = window.totalSeconds - window.yesterdaySeconds;
                                                return diff > 0 ? window.peach : window.green;
                                            }
                                            text: {
                                                let diff = window.totalSeconds - window.yesterdaySeconds;
                                                return window.formatTimeList(Math.abs(diff));
                                            }
                                        }
                                    }

                                    // No Data / Same fallback
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        font.family: "JetBrains Mono"
                                        font.weight: Font.DemiBold
                                        font.pixelSize: window.s(Typography.title)
                                        color: window.overlay0
                                        text: (window.totalSeconds === 0 && window.yesterdaySeconds === 0) ? "No data" : "Same time"
                                        visible: (window.totalSeconds === 0 && window.yesterdaySeconds === 0) || window.totalSeconds === window.yesterdaySeconds
                                    }
                                }
                            }
                        }

                        // ==========================================
                        // 2. MIDDLE CHARTS (Week + Heatmap)
                        // ==========================================
                        RowLayout {
                            id: middleSection
                            Layout.fillWidth: true
                            Layout.preferredHeight: window.s(160)
                            Layout.fillHeight: false
                            spacing: window.s(16)

                            // LEFT: Weekly Close-Knit Bar Chart
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: window.s(400) 
                                radius: window.s(14)
                                color: Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : "transparent"
                                border.color: Qt.alpha(window.surface1, 0.3)
                                border.width: Config.borderWidth

                                opacity: introMidLeft
                                transform: Translate { x: window.s(-30) * (1 - introMidLeft) }

                                RowLayout {
                                    anchors.centerIn: parent
                                    height: parent.height - window.s(32)
                                    spacing: window.s(12) 

                                    Repeater {
                                        model: weekListModel
                                        delegate: Item {
                                            Layout.fillHeight: true
                                            Layout.preferredWidth: window.s(45) 

                                            MouseArea {
                                                id: barMa
                                                anchors.fill: parent
                                                enabled: model.total !== -1
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    window.changeToDate(model.dateStr);
                                                }
                                            }

                                            Item {
                                                anchors.bottom: dayLbl.top
                                                anchors.bottomMargin: window.s(8)
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                visible: model.total !== -1
                                                width: window.s(45) 
                                                // Tied strictly to the introAppBars multiplier for fluid simultaneous fill
                                                height: Math.max(window.s(4), (parent.height - window.s(25)) * (model.total / Math.max(window.maxWeekTotal, 1)) * window.introAppBars)
                                                Behavior on height { 
                                                    // ONLY enable reactive behavior after the startup cascade is fully complete
                                                    enabled: window.introAppBars === 1.0 
                                                    NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } 
                                                }

                                                Rectangle {
                                                    anchors.fill: parent
                                                    radius: window.s(4) 
                                                    color: Qt.rgba(window.text.r, window.text.g, window.text.b, 0.08)
                                                    visible: !model.isTarget
                                                    opacity: barMa.containsMouse ? 0.7 : 1.0
                                                    Behavior on opacity { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                                                    Behavior on color { ColorAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                                                }

                                                Rectangle {
                                                    anchors.fill: parent
                                                    radius: window.s(4) 
                                                    visible: model.isTarget
                                                    opacity: barMa.containsMouse ? 0.7 : 1.0
                                                    Behavior on opacity { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                                                    color: window.primary
                                                }
                                            }

                                            Text {
                                                id: dayLbl
                                                anchors.bottom: parent.bottom
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                font.family: "JetBrains Mono"
                                                font.weight: Font.DemiBold
                                                font.pixelSize: window.s(Typography.small)
                                                color: model.isTarget ? window.text : window.overlay0
                                                text: model.dayName 
                                                Behavior on color { ColorAnimation { duration: Motion.settleMs } }
                                            }
                                        }
                                    }
                                }
                            }

                            // RIGHT: Calendar Month Heatmap
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: window.s(300)
                                radius: window.s(14)
                                color: Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : "transparent"
                                border.color: Qt.alpha(window.surface1, 0.3)
                                border.width: Config.borderWidth

                                opacity: introMidRight
                                transform: Translate { x: window.s(30) * (1 - introMidRight) }

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: window.s(12)
                                    spacing: window.s(8)

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        font.family: "JetBrains Mono"
                                        font.weight: Font.DemiBold
                                        font.pixelSize: window.s(Typography.body)
                                        color: window.text
                                        text: window.monthNames[window.activeDate.getMonth()]
                                    }

                                    Grid {
                                        Layout.alignment: Qt.AlignCenter
                                        columns: 7 
                                        flow: Grid.LeftToRight 
                                        spacing: window.s(6) 

                                        Repeater {
                                            model: monthListModel
                                            delegate: Rectangle {
                                                width: window.s(18) 
                                                height: window.s(18) 
                                                radius: window.s(4)
                                                color: model.total === -1 ? "transparent" : (model.total === 0 ? Qt.rgba(window.text.r, window.text.g, window.text.b, 0.08) : Qt.rgba(window.mauve.r, window.mauve.g, window.mauve.b, Math.min(1.0, 0.3 + 0.7 * (model.total / window.maxMonthTotal))))
                                                Behavior on color { ColorAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }

                                                border.color: model.isTarget ? window.text : "transparent"
                                                border.width: model.isTarget ? 1 : 0
                                                Behavior on border.color { ColorAnimation { duration: Motion.settleMs } }
                                                
                                                visible: model.total !== -1

                                                // Slight animated bounce upon load
                                                scale: 0.7 + (0.3 * introMidRight)

                                                MouseArea {
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    enabled: model.total !== -1
                                                    onClicked: {
                                                        if (model.total !== -1) {
                                                            window.changeToDate(model.dateStr);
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
                        // 3. BOTTOM CARD (App List OR Hourly Chart)
                        // Uses appViewFocus to smoothly transition natively
                        // ==========================================
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true 
                            radius: window.s(14)
                            color: Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : "transparent"
                            border.color: Qt.alpha(window.surface1, 0.3)
                            border.width: Config.borderWidth

                            opacity: introBottom
                            transform: Translate { y: window.s(30) * (1 - introBottom) }
                            
                            Item {
                                anchors.fill: parent

                                // --- VIEW A: App List ---
                                ListView {
                                    id: appList
                                    anchors.fill: parent
                                    anchors.margins: window.s(8)
                                    anchors.topMargin: window.s(12)
                                    anchors.bottomMargin: window.s(12)
                                    
                                    opacity: 1.0 - window.appViewFocus
                                    visible: opacity > 0
                                    transform: Translate { x: window.s(-30) * window.appViewFocus }
                                    scale: 0.95 + (0.05 * (1.0 - window.appViewFocus)) // Native slide-and-scale

                                    model: appListModel
                                    interactive: true 
                                    clip: true        
                                    spacing: window.s(2)
                                    
                                    move: Transition { NumberAnimation { properties: "x,y"; duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                                    
                                    ScrollBar.vertical: ScrollBar {
                                        active: appList.moving || appList.movingVertically
                                        width: window.s(4)
                                        policy: ScrollBar.AsNeeded
                                        contentItem: Rectangle { implicitWidth: window.s(4); radius: window.s(2); color: window.surface2 }
                                    }
                                    
                                    delegate: Rectangle {
                                        width: ListView.view.width
                                        height: window.s(58) 
                                        color: "transparent"
                                        radius: window.s(10)

                                        // Micro-staggering cascading animation inside the list
                                        opacity: introBottom
                                        transform: Translate { y: (index * window.s(12)) * (1 - introBottom) }

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: window.s(10)
                                            color: rowMa.containsMouse ? window.surface1 : "transparent"
                                            Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                                        }

                                        MouseArea {
                                            id: rowMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                window.selectedAppClass = model.appClass;
                                                window.selectedAppName = model.name;
                                                window.selectedAppIcon = model.icon;
                                                window.appDate = new Date(); // Always start app view on today
                                                window.requestDataUpdate();
                                            }
                                        }

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: window.s(16)
                                            anchors.rightMargin: window.s(16)
                                            anchors.topMargin: window.s(10)
                                            anchors.bottomMargin: window.s(10)
                                            spacing: window.s(6)

                                            RowLayout {
                                                Layout.fillWidth: true
                                                
                                                Image {
                                                    visible: model.icon !== ""
                                                    source: (model.icon && model.icon !== "") ? (model.icon.startsWith("/") ? "file://" + model.icon : "image://icon/" + model.icon) : ""
                                                    sourceSize: Qt.size(window.s(20), window.s(20))
                                                    Layout.preferredWidth: window.s(20)
                                                    Layout.preferredHeight: window.s(20)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    Layout.rightMargin: window.s(8)
                                                    fillMode: Image.PreserveAspectFit
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    font.family: "JetBrains Mono"
                                                    font.weight: Font.DemiBold
                                                    font.pixelSize: window.s(Typography.title)
                                                    color: window.text
                                                    text: model.name
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    font.family: "JetBrains Mono"
                                                    font.weight: Font.Medium
                                                    font.pixelSize: window.s(Typography.body)
                                                    color: window.subtext0
                                                    text: window.formatTimeList(model.seconds)
                                                }
                                            }

                                            Item {
                                                Layout.fillWidth: true
                                                height: window.s(10)
                                                Rectangle { anchors.fill: parent; radius: window.s(4); color: Qt.rgba(window.text.r, window.text.g, window.text.b, 0.08) }
                                                Rectangle {
                                                    height: parent.height
                                                    // Tied to the synchronized app bars state
                                                    width: Math.max(window.s(10), parent.width * (model.percent / 100.0) * window.introAppBars)
                                                    radius: window.s(4)
                                                    color: window.primary
                                                    Behavior on width { 
                                                        enabled: window.introAppBars === 1.0
                                                        NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } 
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // --- VIEW B: 24-Hour App Activity Chart (Now 48 chunks / 30 mins) ---
                                ColumnLayout {
                                    id: appChartWrapper
                                    anchors.fill: parent
                                    anchors.margins: window.s(16)
                                    spacing: window.s(12)

                                    opacity: window.appViewFocus
                                    visible: opacity > 0
                                    transform: Translate { x: window.s(30) * (1 - window.appViewFocus) }
                                    scale: 0.95 + (0.05 * window.appViewFocus) // Native slide-and-scale zoom in

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        font.family: "JetBrains Mono"
                                        font.weight: Font.DemiBold
                                        font.pixelSize: window.s(Typography.body)
                                        color: window.text
                                        text: "Daily usage"
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        spacing: window.s(4) 

                                        Repeater {
                                            model: 48 // 2 bars per hour (30 min intervals)
                                            delegate: Item {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true

                                                Rectangle {
                                                    anchors.bottom: parent.bottom
                                                    width: parent.width
                                                    // Actively grow from ground up tied to introAppBars
                                                    height: Math.max(window.s(4), parent.height * (window.hourlyData[index] / Math.max(window.maxHourlyTotal, 1)) * window.introAppBars)
                                                    radius: window.s(2)
                                                    color: window.hourlyData[index] > 0 ? window.primary : window.surface0
                                                    
                                                    Behavior on height { 
                                                        enabled: window.introAppBars === 1.0
                                                        NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } 
                                                    }
                                                    Behavior on color { ColorAnimation { duration: Motion.settleMs } }

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        onEntered: { parent.opacity = 0.7 }
                                                        onExited: { parent.opacity = 1.0 }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // X-Axis Labels 24h
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { font.family: "JetBrains Mono"; font.weight: Font.Medium; font.pixelSize: window.s(Typography.small); color: window.overlay0; text: "00:00" }
                                        Item { Layout.fillWidth: true }
                                        Text { font.family: "JetBrains Mono"; font.weight: Font.Medium; font.pixelSize: window.s(Typography.small); color: window.overlay0; text: "06:00" }
                                        Item { Layout.fillWidth: true }
                                        Text { font.family: "JetBrains Mono"; font.weight: Font.Medium; font.pixelSize: window.s(Typography.small); color: window.overlay0; text: "12:00" }
                                        Item { Layout.fillWidth: true }
                                        Text { font.family: "JetBrains Mono"; font.weight: Font.Medium; font.pixelSize: window.s(Typography.small); color: window.overlay0; text: "18:00" }
                                        Item { Layout.fillWidth: true }
                                        Text { font.family: "JetBrains Mono"; font.weight: Font.Medium; font.pixelSize: window.s(Typography.small); color: window.overlay0; text: "23:00" }
                                    }
                                }
                            }
                        }
                    } // End of Daily View Wrapper

                    // ==========================================
                    // WEEK VIEW WRAPPER
                    // ==========================================
                    ColumnLayout {
                        id: weekViewWrapper
                        anchors.fill: parent
                        spacing: window.s(16)

                        opacity: window.weekViewFocus
                        visible: opacity > 0
                        transform: Translate { x: window.s(40) * (1 - window.weekViewFocus) }
                        scale: 0.95 + (0.05 * window.weekViewFocus) // Fluid zoom in on activation

                        // ─────────────────────────────────────────
                        // Week Heatmap Card
                        // ─────────────────────────────────────────
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: window.s(260)
                            radius: window.s(14)
                            color: Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : "transparent"
                            border.color: Qt.alpha(window.surface1, 0.3)
                            border.width: Config.borderWidth

                            opacity: introMidLeft
                            transform: Translate { y: window.s(20) * (1 - introMidLeft) }

                            // Outer RowLayout: splits [Heatmap+Xaxis] (left) and [Stats] (right)
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: window.s(16)
                                spacing: window.s(16)

                                // LEFT SIDE: Heatmap + X-Axis
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: window.s(6)

                                    // 7 day rows of 24 hour cells
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        spacing: window.s(4)

                                        Repeater {
                                            model: 7
                                            delegate: RowLayout {
                                                property int dayIndex: index
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                spacing: window.s(8)

                                                opacity: introMidLeft
                                                transform: Translate { x: window.s(-20) * (1 - introMidLeft) + (dayIndex * window.s(5) * (1 - introMidLeft)) }

                                                Text {
                                                    text: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][dayIndex]
                                                    font.family: "JetBrains Mono"
                                                    font.weight: Font.Normal
                                                    font.pixelSize: window.s(Typography.small)
                                                    color: window.subtext0
                                                    Layout.preferredWidth: window.s(75)
                                                    verticalAlignment: Text.AlignVCenter
                                                }

                                                // Clip wrapper for rounded edges on the unified continuous bar
                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true
                                                    radius: window.s(10)
                                                    color: "transparent"
                                                    clip: true

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        spacing: 0

                                                        Repeater {
                                                            model: 24
                                                            delegate: Rectangle {
                                                                Layout.fillWidth: true
                                                                Layout.fillHeight: true
                                                                radius: 0
                                                                
                                                                property real val: (window.weekHeatmapData[dayIndex] && window.weekHeatmapData[dayIndex][index]) ? window.weekHeatmapData[dayIndex][index] : 0
                                                                property real intensity: Math.min(1.0, 0.2 + 0.8 * (val / Math.max(window.maxWeekHour, 1)))
                                                                color: val === 0 ? window.surface0 : Qt.rgba(window.mauve.r, window.mauve.g, window.mauve.b, intensity)

                                                                // Staggered animated popup matrix effect for the heatmap cells
                                                                scale: window.isWeekView ? 1.0 : 0.5
                                                                Behavior on scale {
                                                                    NumberAnimation {
                                                                        duration: Motion.settleMs + (dayIndex * 30) + (index * 10)
                                                                        easing.type: Motion.heroEasing
                                                                    }
                                                                }
                                                                Behavior on color { ColorAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }

                                                                MouseArea {
                                                                    anchors.fill: parent
                                                                    hoverEnabled: true
                                                                    onEntered: parent.opacity = 0.7
                                                                    onExited: parent.opacity = 1.0
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // X-axis labels
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 0 // Crucial for exact alignment with heatmap blocks
                                        
                                        // Spacer matches the day-name label width + spacing exactly
                                        Item { Layout.preferredWidth: window.s(75 + 8) }

                                        Text { font.family: "JetBrains Mono"; font.weight: Font.Medium; font.pixelSize: window.s(Typography.small); color: window.overlay0; text: "00:00"; Layout.alignment: Qt.AlignLeft }
                                        Item { Layout.fillWidth: true }
                                        Text { font.family: "JetBrains Mono"; font.weight: Font.Medium; font.pixelSize: window.s(Typography.small); color: window.overlay0; text: "06:00"; Layout.alignment: Qt.AlignHCenter }
                                        Item { Layout.fillWidth: true }
                                        Text { font.family: "JetBrains Mono"; font.weight: Font.Medium; font.pixelSize: window.s(Typography.small); color: window.overlay0; text: "12:00"; Layout.alignment: Qt.AlignHCenter }
                                        Item { Layout.fillWidth: true }
                                        Text { font.family: "JetBrains Mono"; font.weight: Font.Medium; font.pixelSize: window.s(Typography.small); color: window.overlay0; text: "18:00"; Layout.alignment: Qt.AlignHCenter }
                                        Item { Layout.fillWidth: true }
                                        Text { font.family: "JetBrains Mono"; font.weight: Font.Medium; font.pixelSize: window.s(Typography.small); color: window.overlay0; text: "23:00"; Layout.alignment: Qt.AlignRight }
                                    }
                                }

                                // RIGHT SIDE: Stats Column
                                ColumnLayout {
                                    Layout.preferredWidth: window.s(120)
                                    Layout.fillHeight: true
                                    spacing: window.s(12)

                                    // Daily Average box
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: window.s(10)
                                        color: window.surface0

                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: window.s(4)
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                font.family: "JetBrains Mono"
                                                font.weight: Font.Medium
                                                font.pixelSize: window.s(Typography.small)
                                                color: window.subtext0
                                                text: "Daily average"
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                font.family: "JetBrains Mono"
                                                font.weight: Font.Bold
                                                font.pixelSize: window.s(Typography.subheading)
                                                color: window.text
                                                text: window.formatTimeList(window.averageSeconds)
                                            }
                                        }
                                    }

                                    // Peak Hours box
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: window.s(10)
                                        color: window.surface0

                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: window.s(4)
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                font.family: "JetBrains Mono"
                                                font.weight: Font.Medium
                                                font.pixelSize: window.s(Typography.small)
                                                color: window.subtext0
                                                text: "Peak hours"
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                font.family: "JetBrains Mono"
                                                font.weight: Font.Bold
                                                font.pixelSize: window.s(Typography.body)
                                                color: window.text
                                                text: window.peakUsageHours
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Week Top Apps Card
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: window.s(14)
                            color: Config.effectiveCardOpacity > 0 ? Qt.rgba(window.surface0.r, window.surface0.g, window.surface0.b, Config.effectiveCardOpacity) : "transparent"
                            border.color: Qt.alpha(window.surface1, 0.3)
                            border.width: Config.borderWidth

                            opacity: introBottom
                            transform: Translate { y: window.s(30) * (1 - introBottom) }

                            ListView {
                                id: weekAppList
                                anchors.fill: parent
                                anchors.margins: window.s(8)
                                anchors.topMargin: window.s(12)
                                anchors.bottomMargin: window.s(12)
                                model: weekAppListModel
                                interactive: true 
                                clip: true        
                                spacing: window.s(2)
                                
                                move: Transition { NumberAnimation { properties: "x,y"; duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                                
                                ScrollBar.vertical: ScrollBar {
                                    active: weekAppList.moving || weekAppList.movingVertically
                                    width: window.s(4)
                                    policy: ScrollBar.AsNeeded
                                    contentItem: Rectangle { implicitWidth: window.s(4); radius: window.s(2); color: window.surface2 }
                                }
                                
                                delegate: Rectangle {
                                    width: ListView.view.width
                                    height: window.s(58) 
                                    color: "transparent"
                                    radius: window.s(10)

                                    opacity: introBottom
                                    transform: Translate { y: (index * window.s(12)) * (1 - introBottom) }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: window.s(10)
                                        color: weekRowMa.containsMouse ? window.surface1 : "transparent"
                                        Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                                    }

                                    MouseArea {
                                        id: weekRowMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            window.selectedAppClass = model.appClass;
                                            window.selectedAppName = model.name;
                                            window.selectedAppIcon = model.icon;
                                            window.appDate = new Date(); 
                                            window.isWeekView = false;
                                            window.requestDataUpdate();
                                        }
                                    }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: window.s(16)
                                        anchors.rightMargin: window.s(16)
                                        anchors.topMargin: window.s(10)
                                        anchors.bottomMargin: window.s(10)
                                        spacing: window.s(6)

                                        RowLayout {
                                            Layout.fillWidth: true
                                            
                                            Image {
                                                visible: model.icon !== ""
                                                source: (model.icon && model.icon !== "") ? (model.icon.startsWith("/") ? "file://" + model.icon : "image://icon/" + model.icon) : ""
                                                sourceSize: Qt.size(window.s(20), window.s(20))
                                                Layout.preferredWidth: window.s(20)
                                                Layout.preferredHeight: window.s(20)
                                                Layout.alignment: Qt.AlignVCenter
                                                Layout.rightMargin: window.s(8)
                                                fillMode: Image.PreserveAspectFit
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                font.family: "JetBrains Mono"
                                                font.weight: Font.DemiBold
                                                font.pixelSize: window.s(Typography.title)
                                                color: window.text
                                                text: model.name
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                font.family: "JetBrains Mono"
                                                font.weight: Font.Medium
                                                font.pixelSize: window.s(Typography.body)
                                                color: window.subtext0
                                                text: window.formatTimeList(model.seconds)
                                            }
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                            height: window.s(10)
                                            Rectangle { anchors.fill: parent; radius: window.s(4); color: Qt.rgba(window.text.r, window.text.g, window.text.b, 0.08) }
                                            Rectangle {
                                                height: parent.height
                                                width: Math.max(window.s(10), parent.width * (model.percent / 100.0) * window.introAppBars)
                                                radius: window.s(4)
                                                color: window.primary
                                                Behavior on width { 
                                                    enabled: window.introAppBars === 1.0
                                                    NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } 
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } // End Week View Wrapper
                } // End Container Item
            }
        }
    }
}
