import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import "../components"
import "../theme"
import "../services"

PopupBase {
    id: root
    title: "Battery"
    popupId: "battery"
    popupWidth: 250
    implicitHeight: contentColumn.implicitHeight + 24

    content: ColumnLayout {
        id: contentColumn
        anchors {
            fill: parent
            margins: 12
        }
        spacing: 8

        LabelValue {
            label: "Percentage"
            value: BatteryStatus.ready ? BatteryStatus.percentage + "%" : "N/A"
        }

        LabelValue {
            label: "Status"
            value: {
                if (!BatteryStatus.ready)
                    return "N/A";
                switch (BatteryStatus.status) {
                case UPowerDeviceState.FullyCharged:
                    return "Fully Charged";
                case UPowerDeviceState.Charging:
                    return "Charging";
                case UPowerDeviceState.Discharging:
                    return "Discharging";
                case UPowerDeviceState.Empty:
                    return "Empty";
                case UPowerDeviceState.PendingCharge:
                    return "Pending Charge";
                case UPowerDeviceState.PendingDischarge:
                    return "Pending Discharge";
                default:
                    return "Unknown";
                }
            }
        }

        LabelValue {
            visible: BatteryStatus.ready && BatteryStatus.timeToEmpty > 0
            label: "Time to Empty"
            value: formatTime(BatteryStatus.timeToEmpty)
        }

        LabelValue {
            visible: BatteryStatus.ready && BatteryStatus.timeToFull > 0
            label: "Time to Full"
            value: formatTime(BatteryStatus.timeToFull)
        }

        Repeater {
            model: [
                {
                    value: PowerProfile.PowerSaver
                },
                {
                    value: PowerProfile.Balanced
                },
                {
                    value: PowerProfile.Performance
                }
            ]

            Rectangle {
                required property var modelData

                readonly property bool isActive: PowerProfileStatus.profile === modelData.value
                readonly property bool isAvailable: modelData.value !== PowerProfile.Performance || PowerProfileStatus.hasPerformance

                Layout.fillWidth: true
                implicitHeight: 32
                radius: 6
                color: rowMouse.containsMouse ? Theme.popupItemHover : "transparent"
                opacity: isAvailable ? 1.0 : 0.4

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 8
                        rightMargin: 8
                    }
                    spacing: 8

                    Icon {
                        visible: isActive
                        text: "2"
                        accentColor: Theme.accentColor
                    }

                    Icon {
                        text: PowerProfileStatus.profileIcon(modelData.value)
                        accentColor: isActive ? Theme.accentColor : Theme.text
                    }

                    StyledText {
                        text: PowerProfileStatus.profileName(modelData.value)
                        styledColor: isActive ? Theme.accentColor : Theme.text
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: isAvailable
                    onClicked: PowerProfileStatus.setProfile(modelData.value)
                }
            }
        }
    }

    function formatTime(seconds) {
        if (seconds <= 0)
            return "";
        const h = Math.floor(seconds / 3600);
        const m = Math.floor((seconds % 3600) / 60);
        return h + "h " + m + "m";
    }
}
