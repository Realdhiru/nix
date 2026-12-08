pragma Singleton
import QtQuick

// One type scale for every shell surface. Values are base sizes in px; a widget
// scales them with its own Scaler, the same way it scales its geometry.
QtObject {
    readonly property int caption: 11
    readonly property int keycap: 12
    readonly property int body: 13
    readonly property int title: 16
    readonly property int heading: 20
    readonly property string mono: "JetBrainsMono Nerd Font"
}
