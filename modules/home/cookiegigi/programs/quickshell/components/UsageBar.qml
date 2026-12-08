import QtQuick
import "../theme"

// Thin usage bar for the monitor popup.
// ratio: 0.0–1.0 (out-of-range values are clamped); fillColor: bar color.
Rectangle {
    id: root

    property real ratio: 0
    property color fillColor: Theme.accentColor

    implicitWidth: 80
    implicitHeight: 8
    radius: 4
    color: Theme.surface0

    Rectangle {
        anchors {
            left: parent.left
            top: parent.top
            bottom: parent.bottom
        }
        width: Math.max(0, Math.min(1, root.ratio)) * parent.width
        radius: 4
        color: root.fillColor
    }
}
