import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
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

    readonly property bool escapeHandled: searchResultsList.visible || citySearchInput.text !== ""

    function showWidget() {
        window.forceActiveFocus();
        citySearchInput.forceActiveFocus();
    }

    function handleEscape() {
        if (searchResultsList.visible) searchResultsList.visible = false;
        else if (citySearchInput.text !== "") citySearchInput.text = "";
    }

    Keys.onEscapePressed: (event) => {
        if (searchResultsList.visible) {
            window.handleEscape();
            event.accepted = true;
        }
        // Otherwise event bubbles to Main.qml to close the window
    }

    Scaler {
        id: scaler
        currentWidth: Screen.width
    }
    function s(val) { return scaler.s(val); }

    readonly property string scriptsDir: Config.qsScriptsDir + "/calendar"

    // Colors (Dynamic Wallust Theme)
    property color base: Theme.base
    property color mantle: Theme.mantle
    property color crust: Theme.crust
    property color text: Theme.text
    property color subtext0: Theme.subtext0
    property color overlay0: Theme.overlay0
    property color surface0: Theme.surface0
    property color surface1: Theme.surface1
    property color surface2: Theme.surface2
    
    property color lavender: Theme.lavender
    property color blue: Theme.blue
    property color primary: Theme.primary

    Process {
        id: searchCityProc
        property string query: ""
        command: ["bash", window.scriptsDir + "/search_city.sh", query]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                searchResultsModel.clear();
                try {
                    let json = JSON.parse(this.text);
                    for (let i = 0; i < json.length; i++) {
                        searchResultsModel.append(json[i]);
                    }
                    searchResultsList.visible = true;
                } catch(e) {}
            }
        }
    }

    ListModel { id: searchResultsModel }

    Rectangle {
        id: mainCardRect
        anchors.fill: parent
        color: Qt.rgba(window.base.r, window.base.g, window.base.b, Config.effectivePopupOpacity)
        border.color: Config.effectiveBorderColor
        border.width: Config.effectiveBorderWidth
        radius: s(20)
        clip: true

        // Anti-bleed base
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Qt.rgba(window.crust.r, window.crust.g, window.crust.b, Config.antiBleedOpacity)
            z: -1
        }


        ColumnLayout {
            anchors.fill: parent
            anchors.margins: s(20)
            spacing: s(15)

            RowLayout {
                Layout.fillWidth: true
                spacing: s(10)
                
                Text {
                    font.family: "Iosevka Nerd Font"
                    font.pixelSize: s(Typography.display)
                    color: window.lavender
                    text: ""
                }

                Text {
                    Layout.fillWidth: true
                    font.family: "JetBrains Mono"
                    font.pixelSize: s(Typography.title)
                    font.weight: Font.Bold
                    color: window.text
                    text: "Weather Setup"
                }
            }

            Text {
                Layout.fillWidth: true
                font.family: "JetBrains Mono"
                font.pixelSize: s(Typography.small)
                color: window.subtext0
                text: "Please enter your OpenWeatherMap API key and search for a default city."
                wrapMode: Text.WordWrap
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: s(10)

                TextField {
                    id: apiKeyInput
                    Layout.fillWidth: true
                    Layout.preferredHeight: s(36)
                    placeholderText: "API Key (e.g. abc123def456...)"
                    font.family: "JetBrains Mono"
                    font.pixelSize: s(Typography.small)
                    color: window.text
                    placeholderTextColor: window.overlay0
                    background: Rectangle {
                        color: Qt.rgba(window.text.r, window.text.g, window.text.b, 0.08)
                        radius: s(20)
                        border.color: apiKeyInput.activeFocus ? window.lavender : "transparent"
                        Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        border.width: Config.borderWidth
                    }
                    leftPadding: s(15)
                    rightPadding: s(15)
                }

                TextField {
                    id: citySearchInput
                    Layout.fillWidth: true
                    Layout.preferredHeight: s(36)
                    placeholderText: "Search city..."
                    font.family: "JetBrains Mono"
                    font.pixelSize: s(Typography.small)
                    color: window.text
                    placeholderTextColor: window.overlay0
                    background: Rectangle {
                        color: Qt.rgba(window.text.r, window.text.g, window.text.b, 0.08)
                        radius: s(20)
                        border.color: citySearchInput.activeFocus ? window.lavender : "transparent"
                        Behavior on border.color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }
                        border.width: Config.borderWidth
                    }
                    leftPadding: s(15)
                    rightPadding: s(15)

                    Keys.onEscapePressed: (event) => {
                        if (searchResultsList.visible) {
                            searchResultsList.visible = false;
                            event.accepted = true;
                        } else if (text !== "") {
                            text = "";
                            event.accepted = true;
                        } else {
                            focus = false;
                            window.forceActiveFocus();
                        }
                    }

                    Timer {
                        id: searchDebouncer
                        interval: 400
                        onTriggered: {
                            if (citySearchInput.text.length > 2) {
                                searchCityProc.query = citySearchInput.text;
                                searchCityProc.running = false;
                                searchCityProc.running = true;
                            }
                        }
                    }

                    onTextEdited: {
                        if (text.length > 2) {
                            searchDebouncer.restart();
                        } else {
                            searchDebouncer.stop();
                            searchResultsList.visible = false;
                            searchResultsModel.clear();
                        }
                    }
                }
                
                // Hidden City ID input to store the selection
                Text {
                    id: cityIdInput
                    visible: false
                    text: ""
                }

                Rectangle {
                    Layout.preferredWidth: s(80)
                    Layout.preferredHeight: s(36)
                    radius: s(20)
                    color: saveMa.containsMouse ? window.primary : window.lavender
                    Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                    Text {
                        anchors.centerIn: parent
                        font.family: "JetBrains Mono"
                        font.pixelSize: s(Typography.small)
                        font.weight: Font.Bold
                        color: window.base
                        text: "Save"
                    }

                    MouseArea {
                        id: saveMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (cityIdInput.text.length > 0) {
                                Quickshell.execDetached(["bash", window.scriptsDir + "/set_city.sh", cityIdInput.text]);
                                Config.requestWidgetCommand("close", "", "");
                            }
                        }
                    }
                }
            }

            ListView {
                id: searchResultsList
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(count * s(40), s(160))
                model: searchResultsModel
                visible: false
                clip: true
                spacing: s(4)

                delegate: Rectangle {
                    width: searchResultsList.width
                    height: s(36)
                    radius: s(8)
                    color: itemMa.containsMouse ? Qt.rgba(window.text.r, window.text.g, window.text.b, 0.18) : Qt.rgba(window.text.r, window.text.g, window.text.b, 0.08)
                    Behavior on color { ColorAnimation { duration: Motion.fadeMs; easing.type: Motion.fadeEasing } }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: s(15)
                        text: model.name + ", " + model.country
                        font.family: "JetBrains Mono"
                        font.pixelSize: s(Typography.small)
                        color: window.text
                    }

                    MouseArea {
                        id: itemMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            searchResultsList.visible = false;
                            citySearchInput.text = model.name + ", " + model.country;
                            cityIdInput.text = model.id;
                        }
                    }
                }
            }
        }
    }
}
