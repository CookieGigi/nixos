import QtQuick
import "../theme"
import "../components"
import "../services"

// Monitoring button: toggles the combined monitoring dashboard popup
// (Local | Server tabs) on this monitor. The dot preserves the old
// ServerWidget pill's glanceable reachability state after the merge —
// green up / red off / gray before the first ping, from the always-on
// 30 s ping in ServerStatus. Offline is a normal state (the server
// sleeps between backup windows), so this is an indicator, not an alarm.
Button {
    id: root

    property var screen: null

    readonly property color serverColor: ServerStatus.online ? Theme.green : ServerStatus.pingedAtS > 0 ? Theme.red : Theme.overlay0

    implicitHeight: iconText.implicitHeight + Theme.paddingV * 2
    implicitWidth: iconText.implicitWidth + Theme.paddingH * 2

    Icon {
        id: iconText
        anchors.centerIn: parent
        text: ""
        accentColor: root.isHover ? Theme.accentColor : Theme.text
    }

    Rectangle {
        width: 6
        height: 6
        radius: 3
        anchors {
            top: parent.top
            right: parent.right
            topMargin: 4
            rightMargin: 6
        }
        color: root.serverColor
    }

    onClicked: {
        if (root.screen) {
            PopupRegistry.toggleMonitor(root.screen);
        }
    }
}
