import QtQuick
import "../theme"

// Styled background pill. Widgets that extend this must set their own
// implicitWidth / implicitHeight based on their content + Theme padding.
Rectangle {
    id: root

    property int paddingV: Theme.paddingV
    property int paddingH: Theme.paddingH

    property bool isHover: false

    // Background is restColor at rest, hoverColor while hovered. Consumers
    // needing a custom background set these properties, not color: directly
    // (an external color: assignment would silently break the hover binding).
    property color restColor: Theme.containerAlpha
    property color hoverColor: Theme.containerHover

    // Cursor shape while hovered. Clickable consumers set this (Button sets
    // Qt.PointingHandCursor); plain pills keep the default arrow.
    property int cursorShape: Qt.ArrowCursor

    signal clicked

    topLeftRadius: 0
    topRightRadius: 0
    bottomLeftRadius: Theme.containerRadius
    bottomRightRadius: Theme.containerRadius
    color: root.isHover ? root.hoverColor : root.restColor

    MouseArea {
        id: clickArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.cursorShape

        onEntered: {
            isHover = true;
        }
        onExited: {
            isHover = false;
        }
        onClicked: {
            root.clicked();
        }
    }
}
