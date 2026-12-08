pragma Singleton
import QtQuick

// The one definition of the surface opacities that follow the light/dark mode
// (Super+L). Config and every popup read these; nothing else defines them.
Item {
    visible: false
    id: design


    readonly property bool light: Theme.themeMode === "light"
    readonly property bool glass: Theme.themeMode === "glass"
    readonly property bool solid: Config.isSolidMode

    // Popup panel background: light is a soft frost, glass is see-through, dark is the default.
    readonly property real panelOpacity: solid ? 1.0 : (glass ? 0.22 : (light ? 0.30 : Config.popupOpacity))
    // Card fill inside popups.
    readonly property real cardSurfaceOpacity: solid ? 1.0 : (glass ? 0.12 : Config.cardOpacity)
    // Backing behind popup content that must stay readable.
    readonly property real backingOpacity: solid ? 0.0 : (glass ? 0.06 : (light ? 0.18 : 0.04))

    // Same timing as the colour transition in Theme, so surfaces and ink move together.
    Behavior on panelOpacity { NumberAnimation { duration: Theme.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on cardSurfaceOpacity { NumberAnimation { duration: Theme.transitionMs; easing.type: Easing.OutCubic } }
    Behavior on backingOpacity { NumberAnimation { duration: Theme.transitionMs; easing.type: Easing.OutCubic } }
}
