//@ pragma UseQApplication
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import "../"

Item {
    id: root

    // =========================================================
    // --- MODULE CAPABILITIES EXPORT
    // =========================================================
    property int requestedLayoutTemplate: 1
    property bool isActiveTab: typeof isCurrentTarget !== "undefined" ? isCurrentTarget : true
    property string iconFont: "JetBrainsMono Nerd Font, Symbols Nerd Font, Iosevka Nerd Font"
    property string safeActiveEdge: typeof activeEdge !== "undefined" ? activeEdge : "left"

    // =========================================================
    // --- SCALING & DIMENSIONS
    // =========================================================
    function s(val) {
        return typeof scaleFunc === "function" ? scaleFunc(val) : val;
    }

    // baseW sets the inward extension. baseL sets the span along the edge.
    property real baseW: s(400)
    property real baseL: s(340)

    property real preferredWidth: safeActiveEdge === "bottom" ? baseL + 50 : baseW
    property real preferredExtraLength: safeActiveEdge === "bottom" ? baseW : baseL

    property real counterRotation: {
        if (safeActiveEdge === "right") return 180;
        if (safeActiveEdge === "bottom") return 90;
        return 0;
    }

    // =========================================================
    // --- WALLUST THEMING & STYLING (MINIMALIST)
    // =========================================================
    property color cBase: Theme.base
    property color cMantle: Theme.mantle
    property color cSurface0: Theme.surface0
    property color cSurface1: Theme.surface1
    property color cText: Theme.text
    property color cSubtext0: Theme.subtext0
    property color cMauve: Theme.mauve
    function alpha(color, a) {
        if (Config.isSolidMode) return color;
        return Qt.rgba(color.r, color.g, color.b, a);
    }

    // =========================================================
    // --- SAFE STATE CACHE
    // =========================================================
    QtObject {
        id: stateCache

        property int activeMode: 0 // 0: Timer, 1: Stopwatch, 2: Pomodoro

        // Timer State
        property real timerTargetEpoch: 0
        property int timerRemainingMs: 5 * 60 * 1000
        property int timerPresetMs: 5 * 60 * 1000

        // Stopwatch State
        property real swStartEpoch: 0
        property int swAccumulatedMs: 0

        // Pomodoro State
        property int pomoState: 0 // 0: Work, 1: Short Break, 2: Long Break
        property real pomoTargetEpoch: 0
        property int pomoRemainingMs: 25 * 60 * 1000

        property int pomoWorkLimit: 25
        property int pomoShortBreakLimit: 5
        property int pomoLongBreakLimit: 15
        property int pomoTargetSessions: 4
        property int pomoSessionsCount: 0
    }

    property var swLapData: []

    // =========================================================
    // --- NOTIFICATIONS & SOUND ALERTS
    // =========================================================
    property bool isAlarmBuzzing: false

    Process {
        id: notifyProc
    }

    Process {
        id: soundProc
    }

    readonly property string alarmSoundPath: Qt.resolvedUrl("sounds/alarm_beep.wav")

    Timer {
        id: alarmLoopTimer
        interval: 1000
        repeat: true
        running: root.isAlarmBuzzing
        onTriggered: {
            if (root.isAlarmBuzzing) {
                root.playSound(root.alarmSoundPath);
            }
        }
    }

    // Failsafe auto-silence after 3 minutes so unmanaged alarms do not ring indefinitely
    Timer {
        id: alarmSafetyTimeout
        interval: 180000
        repeat: false
        running: root.isAlarmBuzzing
        onTriggered: root.stopAlarm()
    }

    function playSound(soundPath) {
        soundProc.running = false;
        soundProc.command = ["pw-play", soundPath];
        soundProc.running = true;
    }

    function stopAlarm() {
        if (!root.isAlarmBuzzing) return;
        root.isAlarmBuzzing = false;
        soundProc.running = false;
        stateCache.timerTargetEpoch = 0;
        stateCache.timerRemainingMs = stateCache.timerPresetMs;
    }

    function triggerAlarm() {
        root.isAlarmBuzzing = true;
        root.playSound(root.alarmSoundPath);
        root.notify("Timer Finished", "preferences-system-time");

        // Slide the sidepopup widget open and switch to Timer tab (tab 2)
        if (typeof floatingWidget !== "undefined" && floatingWidget) {
            floatingWidget.activeIndex = 2;
            floatingWidget.showEdge("left");
        }
    }

    function notify(title, icon) {
        notifyProc.running = false; // Reset to allow sequential calls
        notifyProc.command = ["notify-send", "-a", "Timer", "-i", icon, title];
        notifyProc.running = true;
    }

    // =========================================================
    // --- GLOBAL SHORTCUTS
    // =========================================================
    function toggleActiveTabState() {
        if (!root.isActiveTab) return;
        if (root.isAlarmBuzzing) {
            root.stopAlarm();
            return;
        }
        let now = Date.now();

        if (stateCache.activeMode === 0) { // Timer
            if (stateCache.timerTargetEpoch > 0) {
                stateCache.timerTargetEpoch = 0; // Pause
            } else {
                if (stateCache.timerRemainingMs <= 0) stateCache.timerRemainingMs = stateCache.timerPresetMs;
                stateCache.timerTargetEpoch = now + stateCache.timerRemainingMs;
            }
        } else if (stateCache.activeMode === 1) { // Stopwatch
            if (stateCache.swStartEpoch > 0) {
                stateCache.swAccumulatedMs += (now - stateCache.swStartEpoch);
                stateCache.swStartEpoch = 0;
            } else {
                stateCache.swStartEpoch = now;
            }
        } else if (stateCache.activeMode === 2) { // Pomodoro
            if (stateCache.pomoTargetEpoch > 0) stateCache.pomoTargetEpoch = 0;
            else stateCache.pomoTargetEpoch = now + stateCache.pomoRemainingMs;
        }
    }

    property bool isTimerRunning: stateCache.timerTargetEpoch > 0
    property bool isTimerIdle: !isTimerRunning && !isAlarmBuzzing && stateCache.timerRemainingMs === stateCache.timerPresetMs

    // Visibility gate — `parent` is the Loader from Floating.qml whose `visible`
    // is bound to `index === activeIndex && expandProgress > 0.01`. Falling back
    // to true keeps the module functional if loaded outside that Loader.
    property bool widgetVisible: parent !== null && parent.visible !== undefined ? parent.visible : true
    property bool anyTimerActive: root.isAlarmBuzzing || stateCache.timerTargetEpoch > 0 || stateCache.swStartEpoch > 0 || stateCache.pomoTargetEpoch > 0
    property int hiddenWakeMs: 60000
    function computeHiddenWake() {
        let now = Date.now();
        let next = 3600000;
        if (stateCache.timerTargetEpoch > 0) next = Math.min(next, stateCache.timerTargetEpoch - now);
        if (stateCache.pomoTargetEpoch > 0) next = Math.min(next, stateCache.pomoTargetEpoch - now);
        root.hiddenWakeMs = Math.max(16, next + 5);
    }
    onWidgetVisibleChanged: if (!widgetVisible) computeHiddenWake()
    onAnyTimerActiveChanged: computeHiddenWake()

    property var interceptedShortcuts: {
        let arr = ["Return", "Enter"];
        if (stateCache.activeMode === 0 && isTimerIdle) {
            arr.push("Left", "Right", "Up", "Down");
        }
        return arr;
    }

    Shortcut { enabled: root.isActiveTab; sequence: "Return"; onActivated: root.toggleActiveTabState() }
    Shortcut { enabled: root.isActiveTab; sequence: "Enter"; onActivated: root.toggleActiveTabState() }

    // =========================================================
    // --- TIME FORMATTING HELPERS
    // =========================================================
    function formatTime(ms, includeMs) {
        if (ms < 0) ms = 0;
        let totalSeconds = Math.floor(ms / 1000);
        let hours = Math.floor(totalSeconds / 3600);
        let minutes = Math.floor((totalSeconds % 3600) / 60);
        let seconds = totalSeconds % 60;

        let out = "";
        if (hours > 0) out += hours.toString().padStart(2, '0') + ":";
        out += minutes.toString().padStart(2, '0') + ":" + seconds.toString().padStart(2, '0');

        if (includeMs) {
            let millis = Math.floor((ms % 1000) / 10);
            out += "." + millis.toString().padStart(2, '0');
        }
        return out;
    }

    // =========================================================
    // --- MASTER ORIENTATION CONTAINER
    // =========================================================
    Item {
        id: orientedRoot
        anchors.centerIn: parent
        width: (root.counterRotation % 180 !== 0) ? parent.height : parent.width
        height: (root.counterRotation % 180 !== 0) ? parent.width : parent.height
        rotation: root.counterRotation
        clip: true

        // --- GLOBAL TICKER ---
        // Visible: 32 ms for a smooth readout. Hidden: one wakeup at the next
        // timer/pomodoro deadline (the stopwatch derives elapsed time from its
        // start epoch, so it needs no ticks while hidden).
        Timer {
            id: globalTicker
            interval: root.widgetVisible ? 32 : root.hiddenWakeMs
            repeat: true
            running: root.anyTimerActive
            onTriggered: {
                let now = Date.now();
                if (!root.widgetVisible) Qt.callLater(root.computeHiddenWake);

                // Timer
                if (stateCache.timerTargetEpoch > 0) {
                    let rem = stateCache.timerTargetEpoch - now;
                    if (rem <= 0) {
                        stateCache.timerRemainingMs = 0;
                        stateCache.timerTargetEpoch = 0;
                        root.triggerAlarm();
                    } else {
                        stateCache.timerRemainingMs = rem;
                    }
                }

                // Stopwatch
                if (stateCache.swStartEpoch > 0) {
                    stopwatchView.currentDisplayMs = stateCache.swAccumulatedMs + (now - stateCache.swStartEpoch);
                } else {
                    stopwatchView.currentDisplayMs = stateCache.swAccumulatedMs;
                }

                // Pomodoro
                if (stateCache.pomoTargetEpoch > 0) {
                    let rem = stateCache.pomoTargetEpoch - now;
                    if (rem <= 0) {
                        stateCache.pomoTargetEpoch = 0;
                        stateCache.pomoRemainingMs = 0;

                        let phase = stateCache.pomoState; // Capture phase before it resets
                        root.playSound("/run/current-system/sw/share/sounds/freedesktop/stereo/complete.oga");
                        if (phase === 0) {
                            root.notify("Focus Complete", "face-smile");
                        } else {
                            root.notify("Break Over", "task-due");
                        }

                        pomodoroView.handleSessionComplete();
                    } else {
                        stateCache.pomoRemainingMs = rem;
                    }
                }
            }
        }

        // =========================================================
        // --- UI HEADER: MORPHING TAB BAR
        // =========================================================
        Rectangle {
            id: tabBar
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: root.s(15)
            width: root.s(280)
            height: root.s(36)
            radius: root.s(10)
            color: root.alpha(root.cSurface0, 0.40)
            border.width: 1
            border.color: root.alpha(root.cSurface1, 0.60)
            z: 10

            Rectangle {
                id: tabActiveHighlight
                y: root.s(2)
                height: root.s(32)
                radius: root.s(8)
                color: root.cMauve
                z: 0

                property int prevIdx: 0
                property int curIdx: stateCache.activeMode

                onCurIdxChanged: {
                    if (curIdx > prevIdx) { rightAnim.duration = Motion.enterMs; leftAnim.duration = Motion.heroMs; }
                    else if (curIdx < prevIdx) { leftAnim.duration = Motion.enterMs; rightAnim.duration = Motion.heroMs; }
                    prevIdx = curIdx;
                }

                property real stepSize: (parent.width - root.s(4)) / 3
                property real targetLeft: root.s(2) + (curIdx * stepSize)
                property real targetRight: targetLeft + stepSize

                property real actualLeft: targetLeft
                property real actualRight: targetRight

                Behavior on actualLeft { NumberAnimation { id: leftAnim; duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                Behavior on actualRight { NumberAnimation { id: rightAnim; duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                x: actualLeft
                width: actualRight - actualLeft
            }

            Row {
                anchors.fill: parent
                anchors.margins: root.s(2)
                z: 1

                Repeater {
                    model: ["Timer", "Stopwatch", "Pomodoro"]
                    Item {
                        width: (tabBar.width - root.s(4)) / 3
                        height: parent.height

                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            font.family: "JetBrains Mono"
                            font.bold: true
                            font.pixelSize: root.s(Typography.small)
                            color: stateCache.activeMode === index ? root.cMantle : root.cText
                            Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => stateCache.activeMode = index
                        }
                    }
                }
            }
        }

        // =========================================================
        // --- VIEW CONTAINERS ---
        // =========================================================
        Item {
            anchors.top: tabBar.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: root.s(15)

            // ---------------------------------------------------------
            // 1. TIMER VIEW
            // ---------------------------------------------------------
            Item {
                id: standardTimerView
                anchors.fill: parent
                visible: stateCache.activeMode === 0
                opacity: visible ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Motion.moveMs } }

                property int activeEditSegment: 1 // 0: H, 1: M, 2: S

                function adjustSegment(dir) {
                    let h = Math.floor(stateCache.timerPresetMs / 3600000);
                    let m = Math.floor((stateCache.timerPresetMs % 3600000) / 60000);
                    let sec = Math.floor((stateCache.timerPresetMs % 60000) / 1000);

                    if (activeEditSegment === 0) {
                        h = Math.max(0, Math.min(99, h + dir));
                    } else if (activeEditSegment === 1) {
                        m += dir;
                        if (m > 59) { m = 0; h++; }
                        else if (m < 0) { if (h > 0) { m = 59; h--; } else { m = 0; } }
                    } else if (activeEditSegment === 2) {
                        sec += dir;
                        if (sec > 59) {
                            sec = 0; m++;
                            if (m > 59) { m = 0; h++; }
                        } else if (sec < 0) {
                            if (m > 0) { sec = 59; m--; }
                            else if (h > 0) { sec = 59; m = 59; h--; }
                            else { sec = 0; }
                        }
                    }

                    let total = (h * 3600 + m * 60 + sec) * 1000;
                    stateCache.timerPresetMs = total;
                    stateCache.timerRemainingMs = total;
                }

                Shortcut { enabled: root.isActiveTab && stateCache.activeMode === 0 && root.isTimerIdle; sequence: "Left"; onActivated: standardTimerView.activeEditSegment = Math.max(0, standardTimerView.activeEditSegment - 1) }
                Shortcut { enabled: root.isActiveTab && stateCache.activeMode === 0 && root.isTimerIdle; sequence: "Right"; onActivated: standardTimerView.activeEditSegment = Math.min(2, standardTimerView.activeEditSegment + 1) }
                Shortcut { enabled: root.isActiveTab && stateCache.activeMode === 0 && root.isTimerIdle; sequence: "Up"; onActivated: standardTimerView.adjustSegment(1) }
                Shortcut { enabled: root.isActiveTab && stateCache.activeMode === 0 && root.isTimerIdle; sequence: "Down"; onActivated: standardTimerView.adjustSegment(-1) }

                component TimerSegment : Column {
                    property int value: 0
                    property bool isSelected: false
                    signal upClicked()
                    signal downClicked()
                    signal segmentClicked()

                    spacing: 0

                    property real upOffset: 0
                    property real downOffset: 0

                    SequentialAnimation on upOffset {
                        running: isSelected && root.isTimerIdle && root.widgetVisible && Config.animationsEnabled
                        loops: Animation.Infinite
                        NumberAnimation { to: -root.s(4); duration: Motion.heroMs; easing.type: Motion.heroEasing }
                        NumberAnimation { to: 0; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                    }
                    onIsSelectedChanged: if (!isSelected) { upOffset = 0; downOffset = 0; }

                    SequentialAnimation on downOffset {
                        running: isSelected && root.isTimerIdle && root.widgetVisible && Config.animationsEnabled
                        loops: Animation.Infinite
                        NumberAnimation { to: root.s(4); duration: Motion.heroMs; easing.type: Motion.heroEasing }
                        NumberAnimation { to: 0; duration: Motion.heroMs; easing.type: Motion.heroEasing }
                    }

                    Item { // UP ARROW
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: root.s(48); height: root.s(24)
                        Text {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: upOffset
                            text: "\uF077"
                            font.family: root.iconFont
                            color: isSelected ? root.cMauve : root.cSubtext0
                            font.pixelSize: root.s(Typography.title)
                            opacity: isSelected ? 1.0 : 0.2
                            Behavior on opacity { NumberAnimation { duration: Motion.moveMs } }
                            Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                        }
                        MouseArea { anchors.fill: parent; onClicked: (mouse) => upClicked(); cursorShape: Qt.PointingHandCursor }
                    }

                    Item { // DIGITS
                        width: root.s(68); height: root.s(68)
                        Text {
                            anchors.centerIn: parent
                            text: value.toString().padStart(2, '0')
                            font.family: "JetBrains Mono"
                            font.weight: Font.Black
                            font.pixelSize: root.s(54)
                            color: isSelected ? root.cMauve : root.cText
                            Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: (mouse) => segmentClicked()
                            cursorShape: Qt.PointingHandCursor
                        }
                    }

                    Item { // DOWN ARROW
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: root.s(48); height: root.s(24)
                        Text {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: downOffset
                            text: "\uF078"
                            font.family: root.iconFont
                            color: isSelected ? root.cMauve : root.cSubtext0
                            font.pixelSize: root.s(Typography.title)
                            opacity: isSelected ? 1.0 : 0.2
                            Behavior on opacity { NumberAnimation { duration: Motion.moveMs } }
                            Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                        }
                        MouseArea { anchors.fill: parent; onClicked: (mouse) => downClicked(); cursorShape: Qt.PointingHandCursor }
                    }
                }

                // Perfectly centers the content between the Tab Bar and the Controls
                Item {
                    anchors.top: parent.top
                    anchors.bottom: timerControlsRow.top
                    anchors.left: parent.left
                    anchors.right: parent.right

                    // Running Text Display
                    Text {
                        anchors.centerIn: parent
                        text: root.formatTime(stateCache.timerRemainingMs, false)
                        font.family: "JetBrains Mono"
                        font.weight: Font.Black
                        font.pixelSize: root.s(68)
                        color: root.isAlarmBuzzing ? Theme.red : (stateCache.timerRemainingMs === 0 && !root.isTimerRunning ? root.cMauve : root.cText)
                        Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                        visible: !root.isTimerIdle
                    }

                    // Floating Keyboard Editor (Visible when idle)
                    Row {
                        anchors.centerIn: parent
                        spacing: root.s(2)
                        visible: root.isTimerIdle

                        TimerSegment {
                            value: Math.floor(stateCache.timerPresetMs / 3600000)
                            isSelected: standardTimerView.activeEditSegment === 0
                            onUpClicked: { standardTimerView.activeEditSegment = 0; standardTimerView.adjustSegment(1); }
                            onDownClicked: { standardTimerView.activeEditSegment = 0; standardTimerView.adjustSegment(-1); }
                            onSegmentClicked: standardTimerView.activeEditSegment = 0
                        }

                        Text {
                            text: ":"
                            font.family: "JetBrains Mono"; font.weight: Font.Black; font.pixelSize: root.s(54)
                            color: root.alpha(root.cSubtext0, 0.4)
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        TimerSegment {
                            value: Math.floor((stateCache.timerPresetMs % 3600000) / 60000)
                            isSelected: standardTimerView.activeEditSegment === 1
                            onUpClicked: { standardTimerView.activeEditSegment = 1; standardTimerView.adjustSegment(1); }
                            onDownClicked: { standardTimerView.activeEditSegment = 1; standardTimerView.adjustSegment(-1); }
                            onSegmentClicked: standardTimerView.activeEditSegment = 1
                        }

                        Text {
                            text: ":"
                            font.family: "JetBrains Mono"; font.weight: Font.Black; font.pixelSize: root.s(54)
                            color: root.alpha(root.cSubtext0, 0.4)
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        TimerSegment {
                            value: Math.floor((stateCache.timerPresetMs % 60000) / 1000)
                            isSelected: standardTimerView.activeEditSegment === 2
                            onUpClicked: { standardTimerView.activeEditSegment = 2; standardTimerView.adjustSegment(1); }
                            onDownClicked: { standardTimerView.activeEditSegment = 2; standardTimerView.adjustSegment(-1); }
                            onSegmentClicked: standardTimerView.activeEditSegment = 2
                        }
                    }
                }

                RowLayout {
                    id: timerControlsRow
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: root.s(10)
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: root.s(20)

                    Rectangle {
                        width: root.s(50); height: root.s(50); radius: root.s(10)
                        color: root.alpha(root.cSurface0, 0.40); border.width: 1; border.color: root.alpha(root.cSurface1, 0.60)
                        Text { anchors.centerIn: parent; text: "\uF0E2"; font.family: root.iconFont; font.pixelSize: root.s(Typography.title); color: root.cText }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (!root.isTimerIdle) {
                                    // Stop and revert to preset
                                    stateCache.timerTargetEpoch = 0;
                                    stateCache.timerRemainingMs = stateCache.timerPresetMs;
                                } else {
                                    // Fully idle, so clear out the numbers
                                    stateCache.timerPresetMs = 0;
                                    stateCache.timerRemainingMs = 0;
                                }
                            }
                        }
                    }

                    Rectangle {
                        width: root.s(64); height: root.s(64); radius: root.s(10)
                        color: root.isAlarmBuzzing ? Theme.red : root.cMauve
                        Behavior on color { ColorAnimation { duration: Motion.moveMs } }
                        Text {
                            anchors.centerIn: parent
                            text: root.isAlarmBuzzing ? "\uF04D" : (root.isTimerRunning ? "\uF04C" : "\uF04B")
                            font.family: root.iconFont; font.pixelSize: root.s(Typography.display); color: root.cMantle
                            anchors.horizontalCenterOffset: (root.isTimerRunning || root.isAlarmBuzzing) ? 0 : root.s(2)
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (root.isAlarmBuzzing) root.stopAlarm();
                                else root.toggleActiveTabState();
                            }
                        }
                    }
                }
            }

            // ---------------------------------------------------------
            // 2. STOPWATCH VIEW
            // ---------------------------------------------------------
            Item {
                id: stopwatchView
                anchors.fill: parent
                visible: stateCache.activeMode === 1
                opacity: visible ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Motion.moveMs } }

                property bool isRunning: stateCache.swStartEpoch > 0
                property real currentDisplayMs: 0

                // Perfectly centers the content between the Tab Bar and the Controls
                Item {
                    id: swContentArea
                    anchors.top: parent.top
                    anchors.bottom: swControlsRow.top
                    anchors.left: parent.left
                    anchors.right: parent.right

                    Column {
                        anchors.centerIn: parent
                        spacing: root.s(15)

                        Text {
                            id: swTimeText
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.formatTime(stopwatchView.currentDisplayMs, true)
                            font.family: "JetBrains Mono"
                            font.weight: Font.Black
                            font.pixelSize: root.s(52)
                            color: root.cText
                        }

                        // Lap List
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: root.s(280)
                            // Dynamically cap the height to prevent overflowing the container
                            height: root.swLapData.length > 0 ? Math.min(root.s(130), swContentArea.height - swTimeText.height - root.s(15)) : 0
                            visible: root.swLapData.length > 0
                            color: "transparent"
                            clip: true

                            ListView {
                                id: lapList
                                anchors.fill: parent
                                model: root.swLapData.length
                                spacing: root.s(6)

                                delegate: Rectangle {
                                    width: lapList.width
                                    height: root.s(32)
                                    radius: root.s(10)
                                    color: root.alpha(root.cSurface0, 0.40)
                                    border.width: 1
                                    border.color: root.alpha(root.cSurface1, 0.60)

                                    property int trueIdx: root.swLapData.length - 1 - index
                                    property var lapItem: root.swLapData[trueIdx]

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: root.s(15); anchors.rightMargin: root.s(15)
                                        Text { text: "Lap " + (trueIdx + 1); color: root.cSubtext0; font.family: "JetBrains Mono"; font.pixelSize: root.s(Typography.small); font.bold: true; Layout.fillWidth: true }
                                        Text { text: lapItem ? "+" + root.formatTime(lapItem.diff, true) : ""; color: root.cMauve; font.family: "JetBrains Mono"; font.pixelSize: root.s(Typography.small) }
                                        Text { text: lapItem ? root.formatTime(lapItem.total, true) : ""; color: root.cText; font.family: "JetBrains Mono"; font.pixelSize: root.s(Typography.small); font.bold: true; Layout.alignment: Qt.AlignRight }
                                    }
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    id: swControlsRow
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: root.s(10)
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: root.s(20)

                    Rectangle {
                        width: root.s(50); height: root.s(50); radius: root.s(10)
                        color: root.alpha(root.cSurface0, 0.40); border.width: 1; border.color: root.alpha(root.cSurface1, 0.60)
                        Text {
                            anchors.centerIn: parent
                            text: stopwatchView.isRunning ? "\uF024" : "\uF0E2"
                            font.family: root.iconFont; font.pixelSize: root.s(Typography.title); color: root.cText
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (stopwatchView.isRunning) {
                                    let nowMs = stopwatchView.currentDisplayMs;
                                    let lastMs = root.swLapData.length > 0 ? root.swLapData[root.swLapData.length - 1].total : 0;
                                    let temp = root.swLapData.slice();
                                    temp.push({ total: nowMs, diff: nowMs - lastMs });
                                    root.swLapData = temp;
                                } else {
                                    stateCache.swStartEpoch = 0;
                                    stateCache.swAccumulatedMs = 0;
                                    root.swLapData = [];
                                    stopwatchView.currentDisplayMs = 0;
                                }
                            }
                        }
                    }

                    Rectangle {
                        width: root.s(64); height: root.s(64); radius: root.s(10)
                        color: root.cMauve
                        Text {
                            anchors.centerIn: parent
                            text: stopwatchView.isRunning ? "\uF04C" : "\uF04B"
                            font.family: root.iconFont; font.pixelSize: root.s(Typography.display); color: root.cMantle
                            anchors.horizontalCenterOffset: stopwatchView.isRunning ? 0 : root.s(2)
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => root.toggleActiveTabState()
                        }
                    }
                }
            }

            // ---------------------------------------------------------
            // 3. POMODORO VIEW
            // ---------------------------------------------------------
            Item {
                id: pomodoroView
                anchors.fill: parent
                visible: stateCache.activeMode === 2
                opacity: visible ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Motion.moveMs } }

                property bool isRunning: stateCache.pomoTargetEpoch > 0
                property bool showSettings: false

                function getPhaseColor() {
                    if (stateCache.pomoState === 0) return root.cMauve; // Work
                    if (stateCache.pomoState === 1) return Qt.rgba(166/255, 227/255, 161/255, 1.0); // Green / Short Break
                    return root.cSurface1; // Long Break
                }

                function getPhaseLabel() {
                    if (stateCache.pomoState === 0) return "FOCUS";
                    if (stateCache.pomoState === 1) return "SHORT BREAK";
                    return "LONG BREAK";
                }

                function handleSessionComplete() {
                    if (stateCache.pomoState === 0) { // Work finished
                        stateCache.pomoSessionsCount++;
                        if (stateCache.pomoSessionsCount >= stateCache.pomoTargetSessions) {
                            stateCache.pomoState = 2; // Long Break
                            stateCache.pomoSessionsCount = 0;
                            stateCache.pomoRemainingMs = stateCache.pomoLongBreakLimit * 60 * 1000;
                        } else {
                            stateCache.pomoState = 1; // Short break
                            stateCache.pomoRemainingMs = stateCache.pomoShortBreakLimit * 60 * 1000;
                        }
                    } else { // Break finished
                        stateCache.pomoState = 0; // Back to work
                        stateCache.pomoRemainingMs = stateCache.pomoWorkLimit * 60 * 1000;
                    }
                }

                // Perfectly centers the content between the Tab Bar and the Controls
                Item {
                    anchors.top: parent.top
                    anchors.bottom: pomoControlsRow.top
                    anchors.left: parent.left
                    anchors.right: parent.right

                    // Main Clock View
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: root.s(10)
                        visible: !pomodoroView.showSettings

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: pomodoroView.getPhaseLabel() + " (" + stateCache.pomoSessionsCount + "/" + stateCache.pomoTargetSessions + ")"
                            font.family: "JetBrains Mono"; font.bold: true; font.pixelSize: root.s(Typography.body)
                            color: pomodoroView.getPhaseColor()
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.formatTime(stateCache.pomoRemainingMs, false)
                            font.family: "JetBrains Mono"; font.weight: Font.Black; font.pixelSize: root.s(68)
                            color: root.cText
                        }
                    }

                    // Settings View
                    Rectangle {
                        anchors.centerIn: parent
                        width: root.s(280)
                        height: root.s(160)
                        radius: root.s(10)
                        color: root.alpha(root.cSurface0, 0.60)
                        border.width: 1
                        border.color: root.alpha(root.cSurface1, 0.60)
                        visible: pomodoroView.showSettings

                        Column {
                            anchors.centerIn: parent
                            spacing: root.s(12)

                            Repeater {
                                model: [
                                    { label: "Work (m)", target: "pomoWorkLimit", step: 5, min: 5, max: 60 },
                                    { label: "Short Break (m)", target: "pomoShortBreakLimit", step: 1, min: 1, max: 15 },
                                    { label: "Long Break (m)", target: "pomoLongBreakLimit", step: 5, min: 5, max: 45 },
                                    { label: "Sessions", target: "pomoTargetSessions", step: 1, min: 1, max: 10 }
                                ]
                                RowLayout {
                                    width: root.s(240)
                                    Text { text: modelData.label; color: root.cSubtext0; font.family: "JetBrains Mono"; font.pixelSize: root.s(Typography.small); Layout.fillWidth: true }
                                    Rectangle {
                                        width: root.s(24); height: root.s(24); radius: root.s(8); color: root.alpha(root.cSurface1, 0.60)
                                        Text { anchors.centerIn: parent; text: "-"; color: root.cText; font.family: "JetBrains Mono"; font.pixelSize: root.s(Typography.body) }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: (mouse) => stateCache[modelData.target] = Math.max(modelData.min, stateCache[modelData.target] - modelData.step) }
                                    }
                                    Text { text: stateCache[modelData.target]; color: root.cText; font.family: "JetBrains Mono"; font.bold: true; font.pixelSize: root.s(Typography.body); Layout.minimumWidth: root.s(24); horizontalAlignment: Text.AlignHCenter }
                                    Rectangle {
                                        width: root.s(24); height: root.s(24); radius: root.s(8); color: root.alpha(root.cSurface1, 0.60)
                                        Text { anchors.centerIn: parent; text: "+"; color: root.cText; font.family: "JetBrains Mono"; font.pixelSize: root.s(Typography.body) }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: (mouse) => stateCache[modelData.target] = Math.min(modelData.max, stateCache[modelData.target] + modelData.step) }
                                    }
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    id: pomoControlsRow
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: root.s(10)
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: root.s(20)

                    Rectangle {
                        width: root.s(50); height: root.s(50); radius: root.s(10)
                        color: root.alpha(root.cSurface0, 0.40); border.width: 1; border.color: root.alpha(root.cSurface1, 0.60)
                        Text { anchors.centerIn: parent; text: "\uF013"; font.family: root.iconFont; font.pixelSize: root.s(Typography.title); color: pomodoroView.showSettings ? root.cMauve : root.cText }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => pomodoroView.showSettings = !pomodoroView.showSettings
                        }
                    }

                    Rectangle {
                        width: root.s(64); height: root.s(64); radius: root.s(10)
                        color: pomodoroView.getPhaseColor()
                        Text {
                            anchors.centerIn: parent
                            text: pomodoroView.isRunning ? "\uF04C" : "\uF04B"
                            font.family: root.iconFont; font.pixelSize: root.s(Typography.display); color: root.cMantle
                            anchors.horizontalCenterOffset: pomodoroView.isRunning ? 0 : root.s(2)
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (pomodoroView.showSettings) pomodoroView.showSettings = false;
                                root.toggleActiveTabState();
                            }
                        }
                    }

                    Rectangle {
                        width: root.s(50); height: root.s(50); radius: root.s(10)
                        color: root.alpha(root.cSurface0, 0.40); border.width: 1; border.color: root.alpha(root.cSurface1, 0.60)
                        Text { anchors.centerIn: parent; text: "\uF051"; font.family: root.iconFont; font.pixelSize: root.s(Typography.title); color: root.cText } // Skip
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                stateCache.pomoTargetEpoch = 0;
                                root.notify("Session Skipped", "media-skip-forward");
                                pomodoroView.handleSessionComplete();
                            }
                        }
                    }
                }
            }
        }
    }
}
