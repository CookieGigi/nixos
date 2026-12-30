import QtQuick
import "../theme"
import "../components"
import "../services"

// Battery widget: icon-only pill, color-coded by charge level (discrete
// steps matching the battery icons — a continuous gradient would read
// worse at a glance). The percentage text left the bar; details stay in
// the battery popup (click). The icon keeps its state color even on
// hover: the color IS the charge-level information.
Button {
    id: root

    property var screen: null

    property string icon: ""
    property color stateColor: Theme.text

    implicitHeight: iconText.implicitHeight + Theme.paddingV * 2
    implicitWidth: iconText.implicitWidth + Theme.paddingH * 2

    Connections {
        target: BatteryStatus
        function onUpdated(): void {
            root.update();
        }
    }

    Component.onCompleted: {
        root.update();
    }

    function update(): void {
        if (!BatteryStatus.ready) {
            root.icon = "";
            root.stateColor = Theme.overlay0;
            return;
        }

        if (isNaN(BatteryStatus.percentage) || BatteryStatus.percentage < 0) {
            root.icon = "";
            root.stateColor = Theme.red;
            return;
        }

        if (BatteryStatus.full) {
            root.icon = "";
            root.stateColor = Theme.green;
        } else if (BatteryStatus.charging) {
            root.icon = "";
            root.stateColor = Theme.text;
        } else {
            if (BatteryStatus.percentage <= 10) {
                root.icon = "";
                root.stateColor = Theme.red;
            } else if (BatteryStatus.percentage <= 25) {
                root.icon = "";
                root.stateColor = Theme.peach;
            } else if (BatteryStatus.percentage <= 50) {
                root.icon = "";
                root.stateColor = Theme.yellow;
            } else if (BatteryStatus.percentage <= 75) {
                root.icon = "";
                root.stateColor = Theme.teal;
            } else {
                root.icon = "";
                root.stateColor = Theme.teal;
            }
        }
    }

    Icon {
        id: iconText
        anchors.centerIn: parent
        text: root.icon
        accentColor: root.stateColor
    }

    onClicked: {
        if (screen) {
            PopupRegistry.toggleBattery(screen);
        }
    }
}
