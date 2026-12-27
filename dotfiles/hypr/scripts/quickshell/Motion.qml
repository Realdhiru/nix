pragma Singleton
import QtQuick

QtObject {
    readonly property int enterMs: 200
    readonly property int exitMs: 140
    readonly property int moveMs: 220
    readonly property int fadeMs: 140
    readonly property int swapOutMs: 90

    readonly property int enterEasing: Easing.OutQuart
    readonly property int exitEasing: Easing.InQuad
    readonly property int moveEasing: Easing.OutQuint
    readonly property int fadeEasing: Easing.InOutQuad

    readonly property int holdMs: 700
    readonly property int holdEasing: Easing.Linear

    readonly property int ambientMs: 3200
    readonly property int ambientEasing: Easing.InOutSine

    readonly property int settleMs: 300
    readonly property int settleEasing: Easing.OutCubic

    readonly property int heroMs: 360
    readonly property int heroEasing: Easing.OutCubic

    readonly property int introMs: 300
    readonly property int introEasing: Easing.OutQuart
    readonly property int staggerMs: 35

    readonly property int flowMs: 800
    readonly property int flowEasing: Easing.Linear

    readonly property real marqueeMsPerPx: 30
    readonly property int marqueePauseMs: 2500
}

