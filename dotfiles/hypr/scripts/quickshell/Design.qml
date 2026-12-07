pragma Singleton
import QtQuick

// The one definition of the surface opacities that follow the light/dark mode
// (Super+L). Config and every popup read these; nothing else defines them.
Item {
    visible: false
    id: design

    Theme { id: _theme }

    readonly property bool light: _theme.themeMode === "light"
    readonly property bool solid: Config.isSolidMode

    // Popup panel background.
    readonly property real panelOpacity: solid ? 1.0 : (light ? 0.30 : Config.popupOpacity)
    // Card fill inside popups.
    readonly property real cardSurfaceOpacity: solid ? 1.0 : Config.cardOpacity
    // Dark backing behind popup content that must stay readable.
    readonly property real backingOpacity: solid ? 0.0 : (light ? 0.18 : 0.04)
}
