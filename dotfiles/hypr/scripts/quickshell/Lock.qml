import QtQuick
import QtQuick.Window
import QtQuick.Effects
import QtMultimedia
import QtCore
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import Quickshell.Services.UPower

ShellRoot {
    id: root


    Theme { id: _theme }
    readonly property color base: _theme.base
    readonly property color crust: _theme.crust
    readonly property color mantle: _theme.mantle
    readonly property color text: _theme.text
    readonly property color subtext0: _theme.subtext0
    readonly property color overlay0: _theme.overlay0
    readonly property color overlay2: _theme.overlay2
    readonly property color surface0: _theme.surface0
    readonly property color surface1: _theme.surface1
    readonly property color surface2: _theme.surface2

    readonly property color primary: _theme.primary
    readonly property color mauve: _theme.mauve
    readonly property color red: _theme.red
    readonly property color peach: _theme.peach
    readonly property color blue: _theme.blue
    readonly property color green: _theme.green

    // Warm porcelain instead of pure white — stays readable without
    // blending into bright wallpaper regions.
    readonly property color lockText: "#F5EFE6"

    function safeFileText(fv) {
        if (!fv) return "";
        try {
            let t = typeof fv.text === "function" ? fv.text() : fv.text;
            return (t && typeof t === "string") ? t.trim() : "";
        } catch(e) {
            return "";
        }
    }

    QtObject {
        id: lockUI
        property bool failed: false
        property bool authenticating: false
        property string statusText: "Locked"
    }

    property string queuedPassword: ""

    function performQuit() {
        Qt.quit();
    }

    Component.onDestruction: {
        udevLockBatteryWatcher.running = false;
    }

    Timer {
        id: quitTimer
        interval: 100
        repeat: false
        onTriggered: root.performQuit()
    }

    // Fail-fast acquisition watchdog: if the compositor never confirms
    // the session lock (denied/failed ext-session-lock), quit loudly
    // instead of idling invisible forever with PAM waiting — that state
    // poisons is_locked and silently swallows every future lock attempt.
    // 5s is ~50x a healthy acquisition (<100ms); legit sessions always
    // hold the lock by then. Exit code 1 lets power.sh log the failsafe.
    Timer {
        id: lockAcquireWatchdog
        interval: 5000
        repeat: false
        running: true
        onTriggered: {
            if (!rootLock.locked) {
                console.error("QS_LOCK: session lock not acquired within 5s — quitting to unblock future attempts");
                Qt.exit(1);
            }
        }
    }

    Timer {
        id: testUnlockTimer
        interval: parseInt(Quickshell.env("QS_LOCK_TEST_UNLOCK_MS")) || 0
        running: interval > 0
        repeat: false
        onTriggered: {
            console.log("QS_LOCK_TEST: Test unlock timer fired, releasing session lock cleanly");
            rootLock.locked = false;
            quitTimer.start();
        }
    }

    PamContext {
        id: pam
        
        Component.onCompleted: pam.start()

        onCompleted: (result) => {
            lockUI.authenticating = false;
            if (result === PamResult.Success) {
                rootLock.locked = false;
                quitTimer.start();
            } else {
                lockUI.failed = true;
                lockUI.statusText = "Access Denied";
                if (typeof inputField !== "undefined" && inputField.text === "") {
                    passModel.clear();
                }
                pam.start();
            }
        }
    }

    Connections {
        target: pam
        function onResponseRequiredChanged() {
            if (pam.responseRequired && root.queuedPassword !== "") {
                pam.respond(root.queuedPassword);
                root.queuedPassword = "";
            }
        }
    }

    WlSessionLock {
        id: rootLock
        locked: true

        WlSessionLockSurface {
            id: surface

            Item {
                id: screenRoot
                anchors.fill: parent
                focus: true
                Keys.forwardTo: [inputField]

                Scaler {
                    id: scaler
                    currentWidth: screenRoot.width > 0 ? screenRoot.width : Screen.width
                }
                readonly property real sc: scaler.baseScale

                property string currentWallpaperPath: {
                    let envWp = Quickshell.env("CURRENT_WALLPAPER");
                    if (envWp && envWp.trim() !== "") {
                        let raw = envWp.trim();
                        return raw.startsWith("file://") ? raw : "file://" + raw;
                    }
                    return "";
                }
                property string currentWallpaperThumb: {
                    let envThumb = Quickshell.env("CURRENT_WALLPAPER_THUMB");
                    if (envThumb && envThumb.trim() !== "") {
                        let raw = envThumb.trim();
                        return raw.startsWith("file://") ? raw : "file://" + raw;
                    }
                    return "";
                }
                property string currentWallpaperExt: {
                    let p = currentWallpaperPath.toLowerCase();
                    let dot = p.lastIndexOf(".");
                    return dot !== -1 ? p.substring(dot + 1) : "";
                }
                readonly property bool isGifWallpaper: screenRoot.currentWallpaperExt === "gif"
                readonly property bool isVideoWallpaper: screenRoot.currentWallpaperExt === "mp4" ||
                                                         screenRoot.currentWallpaperExt === "mkv" ||
                                                         screenRoot.currentWallpaperExt === "mov" ||
                                                         screenRoot.currentWallpaperExt === "webm"
                readonly property bool isStaticWallpaper: !screenRoot.isGifWallpaper && !screenRoot.isVideoWallpaper && screenRoot.currentWallpaperPath !== ""

                property string batPct: "100"
                property string batStatus: "AC"
                property bool acOnline: false
                property string splashQuote: ""

                Process {
                    id: splashPoller
                    running: false
                    command: ["hyprctl", "splash"]
                    stdout: StdioCollector {
                        onStreamFinished: {
                            let q = this.text.trim();
                            if (q.length > 0) screenRoot.splashQuote = q;
                        }
                    }
                }

                Timer {
                    id: splashDeferTimer
                    interval: 1000
                    running: true
                    repeat: false
                    onTriggered: splashPoller.running = true
                }
                property string mediaStatus: "Stopped"

                readonly property real cornerMargin: Math.max(24, Math.round(28 * screenRoot.sc))
                readonly property bool isCharging: screenRoot.acOnline || screenRoot.batStatus === "Charging"
                readonly property string batIcon: {
                    let pct = parseInt(screenRoot.batPct) || 0;
                    if (screenRoot.isCharging) {
                        if (pct >= 90) return "󰂅";
                        if (pct >= 80) return "󰂋";
                        if (pct >= 60) return "󰂊";
                        if (pct >= 40) return "󰢞";
                        if (pct >= 20) return "󰂆";
                        return "󰢜";
                    }
                    if (pct >= 90) return "󰁹";
                    if (pct >= 80) return "󰂂";
                    if (pct >= 70) return "󰂁";
                    if (pct >= 60) return "󰂀";
                    if (pct >= 50) return "󰁿";
                    if (pct >= 40) return "󰁾";
                    if (pct >= 30) return "󰁽";
                    if (pct >= 20) return "󰁼";
                    if (pct >= 10) return "󰁻";
                    return "󰁺";
                }

                FileView {
                    id: lockMusicFileView
                    path: Caching.getRunDir("music") + "/music_info.json"
                    watchChanges: true
                    onLoadedChanged: screenRoot.updateMedia()
                    onTextChanged: screenRoot.updateMedia()
                    onFileChanged: {
                        lockMusicFileView.reload();
                        screenRoot.updateMedia();
                    }
                }

                function updateMedia() {
                    let txt = safeFileText(lockMusicFileView);
                    if (txt !== "") {
                        try {
                            let d = JSON.parse(txt);
                            if (d && typeof d === "object" && d.status && typeof d.status === "string") {
                                screenRoot.mediaStatus = d.status;
                            } else {
                                screenRoot.mediaStatus = "Stopped";
                            }
                        } catch(e) {
                            screenRoot.mediaStatus = "Stopped";
                        }
                    } else {
                        screenRoot.mediaStatus = "Stopped";
                    }
                }

                property real introState: 0.0
                property bool isPlayingIntro: true
                property bool hasBattery: false
                
                Component.onCompleted: {
                    screenRoot.syncLockBattery();
                    screenRoot.updateMedia();
                    introSequence.start();
                }

                function syncLockBattery() {
                    let d = UPower.displayDevice;
                    if (!d || !d.isPresent) {
                        screenRoot.hasBattery = false;
                        return;
                    }
                    screenRoot.hasBattery = true;
                    let pct = d.percentage <= 1.0 ? Math.round(d.percentage * 100) : Math.round(d.percentage);
                    screenRoot.batPct = "" + Math.max(0, Math.min(100, pct));
                    let state = d.state;
                    let stat = "Unknown";
                    if (state === 1) stat = "Charging";
                    else if (state === 2) stat = "Discharging";
                    else if (state === 3) stat = "Empty";
                    else if (state === 4) stat = "Fully charged";
                    else if (state === 5) stat = "Pending charge";
                    else if (state === 6) stat = "Pending discharge";
                    else stat = UPower.onBattery ? "Discharging" : "Charging";
                    screenRoot.batStatus = stat;
                    screenRoot.acOnline = !UPower.onBattery;
                }

                Connections {
                    target: UPower.displayDevice
                    function onReadyChanged() { screenRoot.syncLockBattery(); }
                    function onIsPresentChanged() { screenRoot.syncLockBattery(); }
                    function onPercentageChanged() { screenRoot.syncLockBattery(); }
                    function onStateChanged() { screenRoot.syncLockBattery(); }
                }

                Connections {
                    target: UPower
                    function onOnBatteryChanged() { screenRoot.syncLockBattery(); }
                }

                FileView {
                    id: wallFileFallback
                    path: Caching.currentWallpaperFile
                    onTextChanged: {
                        if (screenRoot.currentWallpaperPath === "") {
                            let raw = safeFileText(wallFileFallback);
                            if (raw !== "") {
                                let lower = raw.toLowerCase();
                                let dot = lower.lastIndexOf(".");
                                screenRoot.currentWallpaperExt = dot !== -1 ? lower.substring(dot + 1) : "";
                                screenRoot.currentWallpaperPath = raw.startsWith("file://") ? raw : "file://" + raw;
                            }
                        }
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    color: root.base
                    visible: screenRoot.currentWallpaperPath === ""
                }

                Image {
                    id: bgImage
                    anchors.fill: parent
                    source: screenRoot.isStaticWallpaper ? screenRoot.currentWallpaperPath : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: false
                    cache: true
                    visible: screenRoot.isStaticWallpaper
                }

                AnimatedImage {
                    id: bgGif
                    anchors.fill: parent
                    source: screenRoot.isGifWallpaper ? screenRoot.currentWallpaperPath : ""
                    fillMode: Image.PreserveAspectCrop
                    playing: screenRoot.isGifWallpaper
                    cache: false
                    visible: screenRoot.isGifWallpaper
                }

                Image {
                    id: bgVideoPoster
                    anchors.fill: parent
                    source: screenRoot.currentWallpaperThumb
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: false
                    cache: true
                    visible: screenRoot.isVideoWallpaper && screenRoot.currentWallpaperThumb !== ""
                }

                VideoOutput {
                    id: bgVideo
                    anchors.fill: parent
                    fillMode: VideoOutput.PreserveAspectCrop
                    visible: screenRoot.isVideoWallpaper
                }

                MediaPlayer {
                    id: bgVideoPlayer
                    source: screenRoot.isVideoWallpaper ? screenRoot.currentWallpaperPath : ""
                    loops: MediaPlayer.Infinite
                    videoOutput: bgVideo
                    audioOutput: AudioOutput { muted: true }
                    onSourceChanged: {
                        if (source !== "") {
                            play();
                        }
                    }
                }

                MultiEffect {
                    source: screenRoot.isGifWallpaper ? bgGif : bgImage
                    anchors.fill: parent
                    visible: !screenRoot.isVideoWallpaper
                    blurEnabled: true
                    blurMax: 64 * screenRoot.sc
                    blur: 1.0 * screenRoot.introState
                }

                Rectangle {
                    id: dimmer
                    anchors.fill: parent
                    color: "black"
                    opacity: 0.40 * screenRoot.introState
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: !screenRoot.isPlayingIntro
                    onClicked: (event) => {
                        inputField.forceActiveFocus();
                    }
                }

                Item {
                    anchors.fill: parent

                    // Top Right: Floating Clock & Date (Frameless, direct text)
                    Item {
                        id: clockCornerPill
                        anchors.top: parent.top
                        anchors.topMargin: screenRoot.cornerMargin
                        anchors.right: parent.right
                        anchors.rightMargin: screenRoot.cornerMargin
                        height: clockInnerRow.implicitHeight
                        width: clockInnerRow.implicitWidth
                        opacity: screenRoot.introState

                        Row {
                            id: clockInnerRow
                            anchors.right: parent.right
                            anchors.top: parent.top
                            spacing: Math.round(20 * screenRoot.sc)

                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Math.round(4 * screenRoot.sc)

                                Text {
                                    id: clockHours
                                    text: Qt.formatDateTime(new Date(), "hh")
                                    font.family: _theme.fontMono
                                    font.pixelSize: Math.round(52 * screenRoot.sc)
                                    font.weight: Font.Black
                                    color: root.primary
                                }

                                Text {
                                    text: ":"
                                    font.family: _theme.fontMono
                                    font.pixelSize: Math.round(52 * screenRoot.sc)
                                    font.weight: Font.Black
                                    color: Qt.rgba(root.lockText.r, root.lockText.g, root.lockText.b, 0.5)
                                }

                                Text {
                                    id: clockMinutes
                                    text: Qt.formatDateTime(new Date(), "mm")
                                    font.family: _theme.fontMono
                                    font.pixelSize: Math.round(52 * screenRoot.sc)
                                    font.weight: Font.Black
                                    color: root.lockText
                                }
                            }

                            // Subtle separator
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 1
                                height: Math.round(36 * screenRoot.sc)
                                color: Qt.rgba(255, 255, 255, 0.18)
                            }

                            Text {
                                id: dateText
                                anchors.verticalCenter: parent.verticalCenter
                                text: Qt.formatDateTime(new Date(), "ddd, MMM d")
                                font.family: _theme.fontMono
                                font.pixelSize: Math.round(22 * screenRoot.sc)
                                font.weight: Font.DemiBold
                                color: Qt.rgba(root.lockText.r, root.lockText.g, root.lockText.b, 0.90)
                            }
                        }

                        Timer {
                            interval: 1000
                            running: true
                            repeat: true
                            triggeredOnStart: true
                            onTriggered: {
                                let d = new Date();
                                clockHours.text = Qt.formatDateTime(d, "hh");
                                clockMinutes.text = Qt.formatDateTime(d, "mm");
                                dateText.text = Qt.formatDateTime(d, "ddd, MMM d");
                            }
                        }
                    }

                    // Bottom Left: Status / Quote Text (Prominent 18px text token)
                    Text {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: screenRoot.cornerMargin
                        anchors.left: parent.left
                        anchors.leftMargin: screenRoot.cornerMargin
                        text: screenRoot.splashQuote !== "" ? screenRoot.splashQuote : "Have a nice day!"
                        font.family: _theme.fontMono
                        font.pixelSize: Math.round(18 * screenRoot.sc)
                        font.weight: Font.DemiBold
                        color: Qt.rgba(root.lockText.r, root.lockText.g, root.lockText.b, 0.90)
                        width: Math.min(implicitWidth, parent.width * 0.45)
                        elide: Text.ElideRight
                        opacity: screenRoot.introState
                    }

                    // Bottom Right Cluster: [Play/Pause] [Password Pill] [Battery Pill]
                    Row {
                        id: bottomRightCluster
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: screenRoot.cornerMargin
                        anchors.right: parent.right
                        anchors.rightMargin: screenRoot.cornerMargin
                        spacing: Math.round(10 * screenRoot.sc)
                        height: Math.round(38 * screenRoot.sc)
                        opacity: screenRoot.introState

                        // 1. Play/Pause Media Control Button (Leftmost in cluster)
                        Rectangle {
                            id: mediaBtn
                            visible: screenRoot.mediaStatus !== "Stopped"
                            width: parent.height
                            height: parent.height
                            radius: height / 2
                            clip: true

                            color: mediaMouse.pressed
                                ? Qt.rgba(root.primary.r, root.primary.g, root.primary.b, 0.35)
                                : (mediaMouse.containsMouse
                                    ? Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.35)
                                    : Qt.rgba(root.base.r, root.base.g, root.base.b, Config.effectivePopupOpacity))
                            border.width: Config.effectiveBorderWidth
                            border.color: Config.isSolidMode ? Config.effectiveBorderColor : ((Config.borderWidth > 0 && Config.borderOpacity > 0) ? Qt.rgba(255, 255, 255, Config.borderOpacity) : "transparent")

                            scale: mediaMouse.pressed ? 0.94 : (mediaMouse.containsMouse ? 1.05 : 1.0)
                            Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                            // Anti-bleed base
                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                color: Qt.rgba(root.crust.r, root.crust.g, root.crust.b, Config.antiBleedOpacity)
                                z: -1
                            }

                            Text {
                                anchors.centerIn: parent
                                text: screenRoot.mediaStatus === "Playing" ? "󰏤" : "󰐊"
                                font.family: "Iosevka Nerd Font"
                                font.pixelSize: Math.round(16 * screenRoot.sc)
                                color: (screenRoot.mediaStatus === "Playing" || mediaMouse.containsMouse) ? root.primary : Qt.rgba(root.lockText.r, root.lockText.g, root.lockText.b, 0.85)
                                Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            }

                            MouseArea {
                                id: mediaMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    let runDir = Caching.getRunDir("music");
                                    let cmd = "playerctl play-pause && bash " + Quickshell.env("HOME") + "/.config/hypr/scripts/quickshell/music/music_info.sh > '" + runDir + "/music_info.json.tmp' && mv '" + runDir + "/music_info.json.tmp' '" + runDir + "/music_info.json'";
                                    Quickshell.execDetached(["bash", "-c", cmd]);
                                }
                            }
                        }

                        // 2. Password Input Pill (Center in cluster, compact fixed width)
                        Rectangle {
                            id: pinPill
                            width: Math.round(150 * screenRoot.sc)
                            height: parent.height
                            radius: height / 2
                            clip: true

                            color: lockUI.failed
                                ? Qt.rgba(root.red.r, root.red.g, root.red.b, 0.28)
                                : (lockUI.authenticating
                                    ? Qt.rgba(root.peach.r, root.peach.g, root.peach.b, 0.22)
                                    : (passModel.count > 0
                                        ? Qt.rgba(root.surface0.r, root.surface0.g, root.surface0.b, 0.32)
                                        : Qt.rgba(root.base.r, root.base.g, root.base.b, Config.effectivePopupOpacity)))
                            border.width: Config.effectiveBorderWidth
                            border.color: Config.isSolidMode ? Config.effectiveBorderColor : ((Config.borderWidth > 0 && Config.borderOpacity > 0) ? Qt.rgba(255, 255, 255, Config.borderOpacity) : "transparent")

                            scale: pinMouse.containsMouse ? 1.02 : (lockUI.authenticating ? 0.98 : 1.0)
                            Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                            // Anti-bleed base
                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                color: Qt.rgba(root.crust.r, root.crust.g, root.crust.b, Config.antiBleedOpacity)
                                z: -1
                            }

                            transform: Translate { x: shaker.offset }

                            Shake { id: shaker; amplitude: screenRoot.sc * 8 }

                            Connections {
                                target: lockUI
                                function onFailedChanged() {
                                    if (lockUI.failed) shaker.trigger();
                                }
                            }

                            // Placeholder when idle
                            Text {
                                id: placeholderText
                                anchors.centerIn: parent
                                visible: opacity > 0.01
                                opacity: (passModel.count === 0 && !lockUI.authenticating && !lockUI.failed) ? 1.0 : 0.0
                                text: "Password..."
                                font.family: _theme.fontMono
                                font.italic: true
                                font.weight: Font.Medium
                                font.pixelSize: Math.round(12 * screenRoot.sc)
                                color: Qt.rgba(root.lockText.r, root.lockText.g, root.lockText.b, 0.50)
                                Behavior on opacity { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                            }

                            // Status when authenticating
                            Text {
                                id: authenticatingText
                                anchors.centerIn: parent
                                visible: lockUI.authenticating
                                text: "Verifying..."
                                font.family: _theme.fontMono
                                font.weight: Font.Bold
                                font.pixelSize: Math.round(12 * screenRoot.sc)
                                color: root.peach

                                SequentialAnimation on opacity {
                                    running: lockUI.authenticating
                                    loops: Animation.Infinite
                                    NumberAnimation { from: 1.0; to: 0.5; duration: Motion.enterMs; easing.type: Motion.fadeEasing }
                                    NumberAnimation { from: 0.5; to: 1.0; duration: Motion.exitMs; easing.type: Motion.fadeEasing }
                                }
                            }

                            // Status when failed
                            Text {
                                id: failedText
                                anchors.centerIn: parent
                                visible: lockUI.failed && passModel.count === 0
                                text: "Access Denied"
                                font.family: _theme.fontMono
                                font.weight: Font.Bold
                                font.pixelSize: Math.round(12 * screenRoot.sc)
                                color: root.red
                            }

                            ListModel { id: passModel }

                            // Password dots with smooth horizontal layout (sized for 4-8 chars)
                            Item {
                                id: dotsContainer
                                anchors.centerIn: parent
                                readonly property real dotWidth: Math.round(8 * screenRoot.sc)
                                readonly property real dotGap: Math.max(2, Math.round(3 * screenRoot.sc))
                                width: Math.min(pinPill.width - 20 * screenRoot.sc,
                                                Math.max(0, passModel.count > 0 ? (passModel.count * dotWidth + (passModel.count - 1) * dotGap) : 0))
                                height: pinPill.height
                                visible: passModel.count > 0 && !lockUI.authenticating

                                Behavior on width {
                                    NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing }
                                }

                                ListView {
                                    id: dotsList
                                    anchors.fill: parent
                                    orientation: ListView.Horizontal
                                    interactive: false
                                    model: passModel
                                    spacing: dotsContainer.dotGap

                                    delegate: Item {
                                        width: dotsContainer.dotWidth
                                        height: pinPill.height

                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: Math.round(5 * screenRoot.sc)
                                            height: width
                                            radius: width / 2
                                            color: lockUI.failed ? root.red : root.primary
                                            antialiasing: true
                                        }
                                    }

                                    add: Transition {
                                        ParallelAnimation {
                                            NumberAnimation { property: "scale"; from: 0.1; to: 1.0; duration: Motion.enterMs; easing.type: Motion.enterEasing }
                                            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Motion.enterMs; easing.type: Motion.enterEasing }
                                        }
                                    }

                                    displaced: Transition {
                                        NumberAnimation { property: "x"; duration: Motion.fadeMs; easing.type: Motion.fadeEasing }
                                    }

                                    remove: Transition {
                                        ParallelAnimation {
                                            NumberAnimation { property: "scale"; to: 0.0; duration: Motion.fadeMs; easing.type: Motion.fadeEasing }
                                            NumberAnimation { property: "opacity"; to: 0.0; duration: Motion.fadeMs; easing.type: Motion.fadeEasing }
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: pinMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                enabled: !screenRoot.isPlayingIntro
                                onClicked: {
                                    inputField.forceActiveFocus();
                                }
                            }

                            TextInput {
                                id: inputField
                                anchors.fill: parent
                                opacity: 0
                                echoMode: TextInput.Normal
                                enabled: !screenRoot.isPlayingIntro

                                property string oldText: ""

                                validator: RegularExpressionValidator {
                                    regularExpression: /^[a-zA-Z0-9!@#$%^&*()_+\-=\[\]{};':",.<>\/?\\|`~]*$/
                                }

                                Component.onCompleted: forceActiveFocus()

                                onActiveFocusChanged: {
                                    if (!activeFocus && !screenRoot.isPlayingIntro) {
                                        forceActiveFocus();
                                    }
                                }

                                Keys.onPressed: (event) => {
                                    if (event.key === Qt.Key_Escape) {
                                        text = "";
                                        oldText = "";
                                        passModel.clear();
                                        lockUI.failed = false;
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_Space) {
                                        // Ignore space key completely (common wake key) so it never corrupts password
                                        event.accepted = true;
                                    } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && text.length === 0) {
                                        // Ignore Enter on empty to prevent spurious failed shake/flash
                                        event.accepted = true;
                                    }
                                }

                                onAccepted: {
                                    if (text.length > 0 && !lockUI.authenticating) {
                                        let pwd = text;
                                        text = "";
                                        oldText = "";
                                        passModel.clear();
                                        lockUI.authenticating = true;
                                        lockUI.statusText = "Authenticating...";
                                        lockUI.failed = false;
                                        if (pam.responseRequired) {
                                            pam.respond(pwd);
                                        } else {
                                            root.queuedPassword = pwd;
                                        }
                                    }
                                }

                                onTextChanged: {
                                    // Strip any whitespace characters immediately if injected via IME or paste
                                    if (/[\s]/.test(text)) {
                                        text = text.replace(/\s+/g, "");
                                        return;
                                    }

                                    if (text.length > 0) {
                                        lockUI.failed = false;
                                    }

                                    if (text !== oldText) {
                                        if (text.length > oldText.length) {
                                            let addBatch = [];
                                            for (let i = oldText.length; i < text.length; i++) {
                                                addBatch.push({ "isDot": true });
                                            }
                                            if (addBatch.length > 0) passModel.append(addBatch);
                                        } else if (text.length < oldText.length) {
                                            let diff = oldText.length - text.length;
                                            for (let i = 0; i < diff; i++) {
                                                passModel.remove(passModel.count - 1);
                                            }
                                        } else {
                                            passModel.clear();
                                            let rebuildBatch = [];
                                            for (let i = 0; i < text.length; i++) {
                                                rebuildBatch.push({ "isDot": true });
                                            }
                                            if (rebuildBatch.length > 0) passModel.append(rebuildBatch);
                                        }
                                        oldText = text;
                                    }
                                }
                            }
                        }

                        // 3. Battery Pill (Rightmost in cluster, corner aligned)
                        Rectangle {
                            id: batteryPill
                            visible: screenRoot.hasBattery
                            height: parent.height
                            width: batInnerRow.implicitWidth + Math.round(24 * screenRoot.sc)
                            radius: height / 2
                            clip: true

                            color: Qt.rgba(root.base.r, root.base.g, root.base.b, Config.effectivePopupOpacity)
                            border.width: Config.effectiveBorderWidth
                            border.color: Config.isSolidMode ? Config.effectiveBorderColor : ((Config.borderWidth > 0 && Config.borderOpacity > 0) ? Qt.rgba(255, 255, 255, Config.borderOpacity) : "transparent")

                            // Anti-bleed base
                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                color: Qt.rgba(root.crust.r, root.crust.g, root.crust.b, Config.antiBleedOpacity)
                                z: -1
                            }

                            Row {
                                id: batInnerRow
                                anchors.centerIn: parent
                                spacing: Math.round(6 * screenRoot.sc)

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    font.family: _theme.fontIcon
                                    font.pixelSize: Math.round(16 * screenRoot.sc)
                                    color: screenRoot.isCharging ? root.green : (parseInt(screenRoot.batPct) < 20 ? root.red : root.primary)
                                    text: screenRoot.batIcon
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: screenRoot.batPct + "%"
                                    font.family: _theme.fontMono
                                    font.weight: Font.Bold
                                    font.pixelSize: Math.round(13 * screenRoot.sc)
                                    color: root.lockText
                                }
                            }
                        }
                    }
                }

                SequentialAnimation {
                    id: introSequence
                    NumberAnimation { target: screenRoot; property: "introState"; from: 0.0; to: 1.0; duration: Motion.enterMs; easing.type: Motion.enterEasing }
                    PropertyAction { target: screenRoot; property: "isPlayingIntro"; value: false }
                    ScriptAction { script: { inputField.text = ""; inputField.forceActiveFocus(); } }
                }
            }
        }
    }


}
