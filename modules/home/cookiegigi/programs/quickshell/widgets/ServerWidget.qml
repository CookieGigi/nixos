import QtQuick
import QtQuick.Layouts
import "../theme"
import "../components"
import "../services"

// Server pill: reachability of the homelab box at a glance — green "up"
// when the last ping answered, red "off" when it did not. Offline is a
// normal state (the server sleeps between backup windows), so this is an
// indicator, not an alarm; the dashboard popup behind the click has the
// details.
Button {
    id: root

    property var screen: null

    // Overlay gray only before the very first ping lands; binary after.
    readonly property color stateColor: root.isHover ? Theme.accentColor : ServerStatus.online ? Theme.green : ServerStatus.pingedAtS > 0 ? Theme.red : Theme.overlay0

    implicitWidth: serverLayout.implicitWidth + Theme.paddingH * 2
    implicitHeight: serverLayout.implicitHeight + Theme.paddingV * 2

    RowLayout {
        id: serverLayout
        anchors.centerIn: parent
        spacing: 6

        Icon {
            text: "\uf233" // nf-fa-server
            accentColor: root.stateColor
        }

        StyledText {
            text: ServerStatus.online ? "up" : ServerStatus.pingedAtS > 0 ? "off" : "…"
            styledBold: true
            color: root.stateColor
        }
    }

    onClicked: {
        if (root.screen)
            PopupRegistry.toggleServer(root.screen);
    }
}
