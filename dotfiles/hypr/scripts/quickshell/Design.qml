pragma Singleton
import QtQuick

// Surface opacities for every popup. The values come from theme.json (written by
// wallust/theme.sh), so this file holds no mode logic and no numbers.
Item {
    visible: false
    id: design

    readonly property bool light: Theme.themeMode === "light"
    readonly property bool glass: Theme.themeMode === "glass"
    readonly property bool solid: Theme.solid

    property real panelOpacity: Theme.surfaces.panel
    property real cardSurfaceOpacity: Theme.surfaces.card
    property real backingOpacity: Theme.surfaces.backing

    // Same timing as the colour transition in Theme, so surfaces and ink move together.
    Behavior on panelOpacity { NumberAnimation { duration: Theme.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on cardSurfaceOpacity { NumberAnimation { duration: Theme.transitionMs; easing.type: Motion.settleEasing } }
    Behavior on backingOpacity { NumberAnimation { duration: Theme.transitionMs; easing.type: Motion.settleEasing } }
}
