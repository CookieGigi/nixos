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
