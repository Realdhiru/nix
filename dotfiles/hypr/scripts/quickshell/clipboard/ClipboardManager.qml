import QtQuick
import QtQuick.Window
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import "../"

FocusScope {
    id: window
    focus: true
    readonly property bool isPopupActive: Config.isPopupOpen && Config.activeWidget === "clipboard"


    Scaler {
        id: scaler
        currentWidth: Screen.width
    }
    
    function s(val) { 
        return scaler.s(val); 
    }

    
    readonly property color base: Theme.base
    readonly property color crust: Theme.crust
    readonly property color text: Theme.text
    readonly property color subtext0: Theme.subtext0
    readonly property color surface0: Theme.surface0
    readonly property color surface1: Theme.surface1
    readonly property color surface2: Theme.surface2
    readonly property color mauve: Theme.mauve
    readonly property color primary: Theme.primary

    property var allClips: []
    
    property int currentOffset: 0
    property int fetchLimit: 24 
    property bool isLoading: false
    property bool hasMore: true
    
    property int navDuration: 0
    property bool previewMode: false
    readonly property bool escapeHandled: previewMode || searchInput.text !== ""
    property bool previewAnimationDone: false
    property string fullTextPreview: ""
    property int pendingIndex: -1

    property real layoutWidth: width

    property bool isInitialLoad: true

    // -------------------------------------------------------------------------
    // GLOBAL SHORTCUT INTERCEPTIONS
    // Decoupled from TextField to prevent native QML text-cursor swallowing
    // -------------------------------------------------------------------------
    Shortcut {
        sequence: "Tab"
        enabled: window.visible
        onActivated: {
            if (searchInput.activeFocus) {
                clipList.forceActiveFocus();
                if (clipList.currentIndex < 0 && clipModel.count > 0) clipList.currentIndex = 0;
            } else {
                searchInput.forceActiveFocus();
            }
        }
    }

    Shortcut {
        sequence: "Right"
        enabled: window.visible && !searchInput.activeFocus
        onActivated: {
            window.previewMode = false;
            window.navDuration = 250; 
            window.pendingIndex = -1;
            
            let targetIdx = clipList.currentIndex + 1;
            if (targetIdx < clipModel.count) { 
                clipList.currentIndex = targetIdx; 
            } else if (window.hasMore) {
                window.pendingIndex = targetIdx;
                window.loadMore();
            }
        }
    }

    Shortcut {
        sequence: "Left"
        enabled: window.visible && !searchInput.activeFocus
        onActivated: {
            window.previewMode = false;
            window.navDuration = 250;
            window.pendingIndex = -1;
            
            if (clipList.currentIndex > 0) { clipList.currentIndex--; }
        }
    }

    Shortcut {
        sequence: "Down"
        enabled: window.visible && !searchInput.activeFocus
        onActivated: {
            if (window.previewMode && textPreviewFlickable.visible) {
                textPreviewFlickable.contentY = Math.min(textPreviewFlickable.contentY + window.s(60), Math.max(0, textPreviewFlickable.contentHeight - textPreviewFlickable.height));
            } else {
                window.previewMode = false;
                window.navDuration = 250;
                window.pendingIndex = -1;
                
                let targetIdx = clipList.currentIndex + mainBg.cols;
                if (targetIdx < clipModel.count) {
                    clipList.currentIndex = targetIdx;
                } else if (window.hasMore) {
                    window.pendingIndex = targetIdx;
                    window.loadMore();
                } else {
                    clipList.currentIndex = clipModel.count - 1;
                }
            }
        }
    }

    Shortcut {
        sequence: "Up"
        enabled: window.visible && !searchInput.activeFocus
        onActivated: {
            if (window.previewMode && textPreviewFlickable.visible) {
                textPreviewFlickable.contentY = Math.max(textPreviewFlickable.contentY - window.s(60), 0);
            } else {
                window.previewMode = false;
                window.navDuration = 250;
                window.pendingIndex = -1;
                
                if (clipList.currentIndex - mainBg.cols >= 0) {
                    clipList.currentIndex -= mainBg.cols;
                } else {
                    searchInput.forceActiveFocus();
                }
            }
        }
    }

    Shortcut {
        sequence: "Return"
        enabled: window.visible
        onActivated: {
            if (clipList.currentIndex >= 0 && clipList.currentIndex < clipModel.count) {
                let entry = clipModel.get(clipList.currentIndex);
                copyToClipboard(entry.id, entry.type === "image");
            }
        }
    }

    // ESC closes via deterministic key bubbling, exactly like Main.qml's
    // master window (global Shortcut → switchWidget("hidden")) and the
    // widgetStack Keys.onEscapePressed handler. A competing
    // Shortcut{sequence:"Escape"} here used to fight Main's identical
    // shortcut in the same window (ambiguous, unreliable), and shelled out
    // to qs_manager.sh instead of closing directly.
    function handleEscape() {
        if (window.previewMode) window.previewMode = false;
    }

    Keys.onEscapePressed: (event) => {
        if (window.previewMode) {
            window.handleEscape();
            event.accepted = true;
        }
        // Otherwise: deliberately NOT accepted — the event bubbles to the
        // widgetStack handler in Main.qml, which hides the widget.
    }

    onPreviewModeChanged: {
        if (!previewMode) {
            fullTextPreview = "";
            previewAnimationDone = false;
        }
    }

    Process {
        id: fullTextFetcher
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                window.fullTextPreview = this.text;
            }
        }
    }

    function updatePreviewText() {
        window.fullTextPreview = "";
        let item = clipModel.get(clipList.currentIndex);
        if (item && item.type === "text") {
            fullTextFetcher.command = ["cliphist", "decode", item.id.toString()];
            fullTextFetcher.running = true;
        }
    }

    Process {
        id: clipFetcher
        running: false
        command: ["bash", Config.qsScriptsDir + "/clipboard/clip_fetcher.sh", window.currentOffset.toString(), window.fetchLimit.toString(), Caching.getCacheDir("clipboard")]
        
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (this.text && this.text.trim().length > 0) {
                        let newItems = JSON.parse(this.text);
                        
                        if (newItems.length < window.fetchLimit) {
                            window.hasMore = false;
                        }
                        
                        if (window.currentOffset === 0) {
                            let isDifferent = window.allClips.length !== newItems.length;
                            if (!isDifferent) {
                                for (let i = 0; i < newItems.length; i++) {
                                    if (window.allClips[i].id !== newItems[i].id) {
                                        isDifferent = true;
                                        break;
                                    }
                                }
                            }

                            if (isDifferent || window.allClips.length === 0) {
                                window.allClips = newItems;
                                window.filterClips(searchInput.text);
                            }
                        } else {
                            window.appendClips(newItems);
                        }
                    }
                } catch(e) {
                    console.warn("Error parsing clipboard list: ", e);
                } finally {
                    window.isLoading = false;
                    window.isInitialLoad = false;
                }
            }
        }
    }

    ListModel {
        id: clipModel
    }

    function loadMore() {
        if (isLoading || !hasMore) return;
        isLoading = true;
        currentOffset += fetchLimit;
        clipFetcher.command = ["bash", Config.qsScriptsDir + "/clipboard/clip_fetcher.sh", window.currentOffset.toString(), window.fetchLimit.toString(), Caching.getCacheDir("clipboard")];
        clipFetcher.running = true;
    }

    function appendClips(newItems) {
        let q = (searchInput.text || "").trim().toLowerCase();
        let batch = [];

        for (let i = 0; i < newItems.length; i++) {
            let item = newItems[i];
            if (q === "" || (item.content && item.content.toLowerCase().includes(q))) {
                batch.push(item);
            }
        }

        allClips = allClips.concat(newItems);

        if (batch.length > 0) clipModel.append(batch);

        if (window.pendingIndex !== -1) {
            if (window.pendingIndex < clipModel.count) {
                clipList.currentIndex = window.pendingIndex;
            } else {
                clipList.currentIndex = clipModel.count - 1;
            }
            window.pendingIndex = -1;
        }
    }

    function filterClips(query) {
        clipList.currentIndex = -1;
        clipList.positionViewAtBeginning();

        let q = (query || "").trim().toLowerCase();
        clipModel.clear();

        let batch = [];
        for (let i = 0; i < allClips.length; i++) {
            let item = allClips[i];
            if (q === "" || (item.content && item.content.toLowerCase().includes(q))) {
                batch.push(item);
            }
        }
        if (batch.length > 0) clipModel.append(batch);
        if (clipModel.count > 0) clipList.currentIndex = 0;
    }

    // Serialized paste: exactly one Process; the close fires
    // after wl-copy takes ownership of the selection.
    Process {
        id: pasteProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {}
        }
        onExited: {
            Config.requestWidgetCommand("close", "", "");
        }
    }

    function copyToClipboard(id, isImage) {
        if (pasteProc.running) return;
        let mime = isImage ? "image/png" : "text/plain;charset=utf-8";
        pasteProc.command = ["bash", "-c", "cliphist decode " + id + " | wl-copy --type " + mime];
        pasteProc.running = true;
    }

    // Full open-time state reset + refetch. Called from showWidget() on
    // EVERY open (Main.qml invokes showWidget per open), because
    // onVisibleChanged fires only once per cached-widget lifetime.
    function onShow() {
        if (window.allClips.length === 0) {
            window.isInitialLoad = true;
        }

        focusTimer.restart();
        introPhaseAnim.restart();
        window.navDuration = 0;
        window.previewMode = false;
        window.previewAnimationDone = false;
        window.fullTextPreview = "";
        window.pendingIndex = -1;
        searchInput.text = "";

        window.currentOffset = 0;
        window.hasMore = true;
        window.isLoading = true;
        // Supersede any stale in-flight fetch before rebinding.
        if (clipFetcher.running) {
            clipFetcher.running = false;
        }
        clipFetcher.command = ["bash", Config.qsScriptsDir + "/clipboard/clip_fetcher.sh", "0", window.fetchLimit.toString(), Caching.getCacheDir("clipboard")];
        clipFetcher.running = true;
    }

    // Close-time cleanup. Kept on the once-per-lifetime
    // onVisibleChanged path; onShow() performs its own full reset.
    function onClose() {
        searchInput.text = "";
        window.pendingIndex = -1;

        window.filterClips("");
        if (clipModel.count > 0) {
            clipList.currentIndex = 0;
            clipList.positionViewAtBeginning();
        }
    }

    function showWidget() {
        window.onShow();
    }

    Timer {
        id: focusTimer
        interval: 16
        running: false
        repeat: false
        onTriggered: {
            clipList.forceActiveFocus();
            if (clipList.currentIndex < 0 && clipModel.count > 0) clipList.currentIndex = 0;
        }
    }

    Connections {
        target: window
        function onVisibleChanged() {
            if (!window.visible) {
                window.onClose();
            }
        }
    }

    property real globalOrbitAngle: 0
    NumberAnimation on globalOrbitAngle {
        from: 0; to: Math.PI * 2; duration: 90000; loops: Animation.Infinite; running: window.isPopupActive && Config.animationsEnabled
    }

    property real introPhase: 0
    NumberAnimation on introPhase {
        id: introPhaseAnim
        from: 0; to: 1; duration: Motion.heroMs; easing.type: Motion.heroEasing; running: true 
    }

    Rectangle {
        id: mainBg
        width: layoutWidth
        
        property real searchHeight: window.s(65)
        property real separatorHeight: 1
        
        property int cols: 3
        property real cellH: window.s(145) 
        
        property real maxVisibleRows: 4 
        property real visibleRows: maxVisibleRows
        property real animatedListHeight: visibleRows * cellH
        property real animatedMargins: window.s(20)

        height: searchHeight + separatorHeight + animatedMargins + animatedListHeight

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter

        radius: window.s(14)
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


        transform: Translate { y: (window.introPhase - 1) * window.s(60) }
        opacity: window.introPhase

        Rectangle {
            width: parent.width * 0.8; height: width; radius: width / 2
            x: (parent.width / 2 - width / 2) + Math.cos(window.globalOrbitAngle * 2) * window.s(150)
            y: (parent.height / 2 - height / 2) + Math.sin(window.globalOrbitAngle * 2) * window.s(100)
            opacity: 0.08
            color: window.mauve
            Behavior on color { ColorAnimation { duration: Motion.introMs } }
        }
        
        Rectangle {
            width: parent.width * 0.9; height: width; radius: width / 2
            x: (parent.width / 2 - width / 2) + Math.sin(window.globalOrbitAngle * 1.5) * window.s(-150)
            y: (parent.height / 2 - height / 2) + Math.cos(window.globalOrbitAngle * 1.5) * window.s(-100)
            opacity: 0.06
            color: window.primary
            Behavior on color { ColorAnimation { duration: Motion.introMs } }
        }

        Rectangle {
            id: headerArea
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: mainBg.searchHeight
            color: "transparent"
            
            RowLayout {
                anchors.fill: parent
                anchors.margins: window.s(15)
                anchors.leftMargin: window.s(20)
                anchors.rightMargin: window.s(20)
                spacing: window.s(15)

                Item {
                    width: window.s(18)
                    height: window.s(18)

                    Text {
                        anchors.centerIn: parent
                        text: "󰅌"
                        font.family: "Iosevka Nerd Font"
                        font.pixelSize: window.s(Typography.subheading)
                        color: searchInput.activeFocus ? window.mauve : window.subtext0
                        
                        opacity: !window.previewMode ? 1 : 0
                        scale: !window.previewMode ? 1 : 0.5
                        rotation: !window.previewMode ? 0 : -90
                        
                        Behavior on opacity { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.heroEasing } }
                        Behavior on rotation { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.heroEasing } }
                        Behavior on color { ColorAnimation { duration: Motion.fadeMs } }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "󰈈"
                        font.family: "Iosevka Nerd Font"
                        font.pixelSize: window.s(Typography.subheading)
                        color: window.mauve
                        
                        opacity: window.previewMode ? 1 : 0
                        scale: window.previewMode ? 1 : 0.5
                        rotation: window.previewMode ? 0 : 90
                        
                        Behavior on opacity { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        Behavior on scale { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.heroEasing } }
                        Behavior on rotation { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.heroEasing } }
                    }
                }

                TextField {
                    id: searchInput
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    background: Item {} 
                    color: window.text
                    font.family: "JetBrains Mono"
                    font.pixelSize: window.s(Typography.title)
                    
                    placeholderText: "Search"
                    placeholderTextColor: window.subtext0 
                    
                    verticalAlignment: TextInput.AlignVCenter
                    focus: true

                    Keys.onPressed: (event) => {
                        if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
                            clipList.forceActiveFocus();
                            if (clipList.currentIndex < 0 && clipModel.count > 0) clipList.currentIndex = 0;
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            if (clipModel.count > 0 && clipList.currentIndex >= 0 && clipList.currentIndex < clipModel.count) {
                                let item = clipModel.get(clipList.currentIndex);
                                if (item && item.id) window.copyToClipboard(item.id, item.type === "image");
                            }
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Escape) {
                            if (searchInput.text !== "") {
                                searchInput.text = "";
                                event.accepted = true;
                            }
                        }
                    }

                    onTextChanged: {
                        if (window.previewMode) { window.previewMode = false; }
                        window.pendingIndex = -1;
                        filterClips(text);
                    }
                }
            }
        }

        Rectangle {
            id: separatorLine
            anchors.top: headerArea.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: mainBg.separatorHeight
            color: Qt.rgba(window.surface2.r, window.surface2.g, window.surface2.b, 0.75)
        }

        GridView {
            id: clipList
            anchors.top: separatorLine.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: mainBg.animatedMargins / 2
            anchors.bottomMargin: mainBg.animatedMargins / 2
            anchors.leftMargin: window.s(10)
            anchors.rightMargin: window.s(10)
            height: mainBg.animatedListHeight
            
            clip: true
            model: clipModel

            cellWidth: Math.floor((mainBg.width - window.s(20)) / mainBg.cols)
            cellHeight: mainBg.cellH
            
            currentIndex: 0
            boundsBehavior: Flickable.StopAtBounds

            highlightFollowsCurrentItem: false

            populate: Transition {
                NumberAnimation { property: "opacity"; from: 1; to: 1; duration: 0 }
            }
            
            add: Transition {
                id: addTrans
                SequentialAnimation {
                    PropertyAction { property: "opacity"; value: 0 }
                    PropertyAction { property: "scale"; value: 0.8 }
                    PauseAnimation { duration: 10 }
                    ParallelAnimation {
                        NumberAnimation { property: "opacity"; to: 1; duration: Motion.moveMs; easing.type: Motion.moveEasing }
                        NumberAnimation { property: "scale"; to: 1; duration: Motion.settleMs; easing.type: Motion.heroEasing }
                    }
                }
            }
            
            displaced: Transition {
                NumberAnimation { properties: "x,y"; duration: Motion.settleMs; easing.type: Motion.settleEasing }
            }
            
            onContentYChanged: {
                if (contentY + height >= contentHeight - window.s(80)) {
                    window.loadMore();
                }
            }

            Behavior on contentY {
                enabled: window.navDuration > 0
                NumberAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing }
            }

            onCurrentIndexChanged: {
                if (currentIndex >= 0 && clipList.model !== null) {
                    if (currentIndex >= clipModel.count - (mainBg.cols * 2)) {
                        window.loadMore();
                    }
                    
                    let row = Math.floor(currentIndex / mainBg.cols);
                    let targetTop = row * mainBg.cellH;
                    let targetBottom = targetTop + mainBg.cellH;

                    if (window.navDuration > 0) {
                        if (targetTop < contentY) {
                            contentY = targetTop;
                        } else if (targetBottom > contentY + height) {
                            contentY = targetBottom - height;
                        }
                    } else {
                        positionViewAtIndex(currentIndex, GridView.Contain);
                    }
                }
            }

            ScrollBar.vertical: ScrollBar {
                active: true
                policy: ScrollBar.AsNeeded
                contentItem: Rectangle {
                    implicitWidth: window.s(4)
                    radius: window.s(2)
                    color: window.surface2
                    opacity: 0.5
                }
            }

            highlight: Item {
                z: 0 
                Rectangle {
                    id: activeHighlight
                    width: clipList.cellWidth - window.s(10)
                    height: clipList.cellHeight - window.s(10)
                    radius: window.s(8)
                    color: window.mauve

                    property int curIdx: clipList.currentIndex
                    property real targetX: curIdx === -1 || clipList.model === null ? 0 : (curIdx % mainBg.cols) * clipList.cellWidth
                    property real targetY: curIdx === -1 || clipList.model === null ? 0 : Math.floor(curIdx / mainBg.cols) * clipList.cellHeight

                    Behavior on x { enabled: window.navDuration > 0; NumberAnimation { duration: window.navDuration; easing.type: Motion.moveEasing } }
                    Behavior on y { enabled: window.navDuration > 0; NumberAnimation { duration: window.navDuration; easing.type: Motion.moveEasing } }

                    x: targetX + window.s(5)
                    y: targetY + window.s(5)
                    opacity: clipList.count > 0 && clipList.currentIndex >= 0 && clipList.model !== null ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Motion.settleMs } }
                }
            }

            delegate: Item {
                id: delegateRoot
                width: clipList.cellWidth
                height: clipList.cellHeight
                
                z: index === clipList.currentIndex ? 50 : 1
                
                Rectangle {
                    id: cardBg
                    x: window.s(5)
                    y: window.s(5)
                    width: parent.width - window.s(10)
                    height: parent.height - window.s(10)
                    
                    radius: window.s(8)
                    
                    color: ma.containsMouse && index !== clipList.currentIndex ? Qt.rgba(window.surface1.r, window.surface1.g, window.surface1.b, Config.isSolidMode ? 0.85 : 0.55) : "transparent"
                    Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }

                    Rectangle {
                        z: 2
                        x: window.s(8)
                        y: window.s(8)
                        width: window.s(22)
                        height: window.s(22)
                        radius: window.s(8)
                        
                        color: index === clipList.currentIndex ? window.crust : Qt.rgba(window.surface1.r, window.surface1.g, window.surface1.b, 0.90)
                        Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                        
                        Text {
                            anchors.centerIn: parent
                            text: (index + 1)
                            font.family: "JetBrains Mono"
                            font.pixelSize: window.s(Typography.small)
                            font.weight: Font.Bold
                            color: index === clipList.currentIndex ? window.mauve : window.text
                            Behavior on color { ColorAnimation { duration: Motion.moveMs; easing.type: Motion.moveEasing } }
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: window.s(4)
                        visible: model.type === "image"
                        color: "transparent"
                        radius: window.s(8)
                        clip: true
                        
                        Image {
                            anchors.fill: parent
                            source: model.type === "image" ? "file://" + model.content : ""
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true 
                            cache: true
                            smooth: true
                            mipmap: true
                        }
                    }

                    Item {
                        anchors.fill: parent
                        anchors.margins: window.s(12)
                        anchors.topMargin: window.s(36)
                        visible: model.type === "text"
                        clip: true

                        Text {
                            id: clipText
                            anchors.fill: parent
                            text: model.content
                            font.family: "JetBrains Mono"
                            font.pixelSize: window.s(Typography.body)
                            font.weight: index === clipList.currentIndex ? Font.Bold : Font.Medium
                            color: index === clipList.currentIndex ? window.base : window.text
                            wrapMode: Text.Wrap
                            elide: Text.ElideRight
                            verticalAlignment: Text.AlignTop
                            maximumLineCount: 4 
                            
                            property real textShift: index === clipList.currentIndex ? window.s(4) : 0
                            transform: Translate { x: clipText.textShift }
                            Behavior on textShift { NumberAnimation { duration: Motion.heroMs; easing.type: Motion.heroEasing } }
                            Behavior on color { ColorAnimation { duration: Motion.settleMs; easing.type: Motion.settleEasing } }
                        }
                    }

                    MouseArea {
                        id: ma
                        anchors.fill: parent
                        hoverEnabled: !window.previewMode
                        enabled: !window.previewMode
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: (mouse) => {
                            window.navDuration = 250;
                            clipList.currentIndex = index;
                            
                            if (mouse.button === Qt.RightButton) {
                                window.previewMode = true;
                                window.updatePreviewText();
                            } else {
                                copyToClipboard(model.id, model.type === "image");
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            id: previewMorph
            z: 100
            
            property var curItem: clipList.currentIndex >= 0 && clipModel.count > 0 ? clipModel.get(clipList.currentIndex) : null
            property int curIdx: clipList.currentIndex !== -1 ? clipList.currentIndex : 0
            
            property real gridX: window.s(10)
            property real gridY: mainBg.searchHeight + mainBg.separatorHeight + mainBg.animatedMargins / 2
            property real gridW: mainBg.width - window.s(20)
            property real gridH: mainBg.animatedListHeight
            
            property real startX: gridX + (curIdx % mainBg.cols) * clipList.cellWidth + window.s(5)
            property real startY: gridY + Math.floor(curIdx / mainBg.cols) * clipList.cellHeight - clipList.contentY + window.s(5)
            property real startW: clipList.cellWidth - window.s(10)
            property real startH: clipList.cellHeight - window.s(10)
            
            color: Config.isSolidMode
                ? window.base
                : Qt.rgba(window.base.r, window.base.g, window.base.b, Config.effectivePopupOpacity > 0 ? Math.min(0.92, Config.effectivePopupOpacity + 0.50) : 0.85)
            border.color: window.mauve
            border.width: window.previewMode ? window.s(2) : 0
            Behavior on border.width { NumberAnimation { duration: Motion.fadeMs } }
            clip: true
            
            Image {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: window.s(20)
                
                source: (previewMorph.curItem && previewMorph.curItem.type === "image") ? "file://" + previewMorph.curItem.content : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true 
                visible: previewMorph.curItem && previewMorph.curItem.type === "image"
                
                opacity: window.previewMode ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.fadeMs;  } }
            }
            
            Flickable {
                id: textPreviewFlickable
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: window.s(20)
                
                contentWidth: width
                contentHeight: textPreviewContent.paintedHeight
                clip: true
                
                Behavior on contentY { NumberAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                
                visible: previewMorph.curItem && previewMorph.curItem.type === "text"
                opacity: window.previewMode ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.fadeMs;  } }
                
                TextEdit {
                    id: textPreviewContent
                    width: parent.width
                    
                    text: {
                        if (!window.previewMode || !previewMorph.curItem || previewMorph.curItem.type !== "text") return "";
                        
                        if (window.fullTextPreview !== "") {
                            if (!window.previewAnimationDone && window.fullTextPreview.length > 3000) {
                                return window.fullTextPreview.substring(0, 3000);
                            }
                            return window.fullTextPreview;
                        }
                        
                        return previewMorph.curItem.content; 
                    }
                    
                    color: window.text
                    font.family: "JetBrains Mono"
                    font.pixelSize: window.s(Typography.body)
                    wrapMode: TextEdit.Wrap
                    readOnly: true
                    selectByMouse: true
                    selectionColor: window.surface2
                    selectedTextColor: window.mauve
                }
            }
            
            states: [
                State {
                    name: "hidden"
                    when: !window.previewMode
                    PropertyChanges { 
                        target: previewMorph; 
                        opacity: 0; 
                        x: previewMorph.startX; 
                        y: previewMorph.startY; 
                        width: previewMorph.startW; 
                        height: previewMorph.startH; 
                        radius: window.s(8) 
                    }
                },
                State {
                    name: "visible"
                    when: window.previewMode
                    PropertyChanges { 
                        target: previewMorph; 
                        opacity: 1; 
                        x: previewMorph.gridX; 
                        y: previewMorph.gridY; 
                        width: previewMorph.gridW; 
                        height: previewMorph.gridH; 
                        radius: window.s(14) 
                    }
                }
            ]
            
            transitions: [
                Transition {
                    from: "hidden"; to: "visible"
                    SequentialAnimation {
                        ParallelAnimation {
                            NumberAnimation { target: previewMorph; property: "opacity"; duration: Motion.fadeMs } 
                            NumberAnimation { properties: "x,y,width,height,radius"; duration: Motion.settleMs; easing.type: Motion.settleEasing } 
                        }
                        ScriptAction { script: { window.previewAnimationDone = true; } }
                    }
                },
                Transition {
                    from: "visible"; to: "hidden"
                    ParallelAnimation {
                        NumberAnimation { properties: "x,y,width,height,radius"; duration: Motion.moveMs; easing.type: Motion.moveEasing } 
                        SequentialAnimation {
                            PauseAnimation { duration: Motion.staggerMs * 2 }
                            NumberAnimation { target: previewMorph; property: "opacity"; to: 0; duration: Motion.fadeMs }
                        }
                    }
                }
            ]
        }
    }
}