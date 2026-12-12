import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../services"
import "../widgets"
import "../popups"
import "../components"

// Per-monitor bar: transparent top panel with pill widgets.
// Each monitor gets its own instance via Variants.
Scope {
    id: root

    required property var modelData

    readonly property real columnWidth: barRow.width / 3 - 16

    PanelWindow {
        id: barWindow
        screen: modelData

        anchors {
            top: true
            left: true
            right: true
        }

        exclusiveZone: implicitHeight
        implicitHeight: 36
        color: "transparent"
        surfaceFormat.opaque: false

        // Popups: declared as components and instantiated lazily by
        // PopupLoader on first open (kept alive afterwards). The loaders
        // forward isOpen/title/controller, so PopupRegistry and widgets
        // treat them exactly like direct popup declarations.
        Component {
            id: appLauncherComponent
            AppLauncher {}
        }
        PopupLoader {
            id: appLauncher
            popupComponent: appLauncherComponent
            screen: modelData
            anchorWidget: titleWidget
            alignment: "center"
        }

        Component {
            id: powerMenuComponent
            PowerMenu {}
        }
        PopupLoader {
            id: powerMenu
            popupComponent: powerMenuComponent
            screen: modelData
            anchorWidget: powerWidget
            alignment: "right"
        }

        Component {
            id: networkMenuComponent
            NetworkMenu {}
        }
        PopupLoader {
            id: networkMenu
            popupComponent: networkMenuComponent
            screen: modelData
            anchorWidget: networkWidget
            alignment: "center"
        }

        Component {
            id: bluetoothMenuComponent
            BluetoothMenu {}
        }
        PopupLoader {
            id: bluetoothMenu
            popupComponent: bluetoothMenuComponent
            screen: modelData
            anchorWidget: bluetoothWidget
            alignment: "center"
        }

        Component {
            id: calendarPopupComponent
            CalendarPopup {}
        }
        PopupLoader {
            id: calendarPopup
            popupComponent: calendarPopupComponent
            screen: modelData
            anchorWidget: clockWidget
            alignment: "left"
        }

        Component {
            id: prayerPopupComponent
            PrayerPopup {}
        }
        PopupLoader {
            id: prayerPopup
            popupComponent: prayerPopupComponent
            screen: modelData
            anchorWidget: prayerWidget
            alignment: "left"
        }

        Component {
            id: mediaPopupComponent
            MediaPopup {}
        }
        PopupLoader {
            id: mediaPopup
            popupComponent: mediaPopupComponent
            screen: modelData
            anchorWidget: mediaWidget
            alignment: "center"
        }

        Component {
            id: volumePopupComponent
            VolumePopup {}
        }
        PopupLoader {
            id: volumePopup
            popupComponent: volumePopupComponent
            screen: modelData
            anchorWidget: volumeWidget
            alignment: "center"
        }

        Component {
            id: brightnessPopupComponent
            BrightnessPopup {}
        }
        PopupLoader {
            id: brightnessPopup
            popupComponent: brightnessPopupComponent
            screen: modelData
            anchorWidget: brightnessWidget
            alignment: "center"
        }

        Component {
            id: batteryPopupComponent
            BatteryPopup {}
        }
        PopupLoader {
            id: batteryPopup
            popupComponent: batteryPopupComponent
            screen: modelData
            anchorWidget: batteryWidget
            alignment: "right"
        }

        Component {
            id: notificationCenterComponent
            NotificationCenter {}
        }
        PopupLoader {
            id: notificationCenter
            popupComponent: notificationCenterComponent
            screen: modelData
            anchorWidget: notificationWidget
            alignment: "left"
        }

        Component {
            id: trayPopupComponent
            TrayPopup {}
        }
        PopupLoader {
            id: trayPopup
            popupComponent: trayPopupComponent
            screen: modelData
            anchorWidget: trayWidget
            alignment: "left"
        }

        Component {
            id: monitorPopupComponent
            MonitorPopup {}
        }
        PopupLoader {
            id: monitorPopup
            popupComponent: monitorPopupComponent
            screen: modelData
            anchorWidget: monitorWidget
            alignment: "right"
        }

        Component {
            id: serverPopupComponent
            ServerPopup {}
        }
        PopupLoader {
            id: serverPopup
            popupComponent: serverPopupComponent
            screen: modelData
            anchorWidget: serverWidget
            alignment: "right"
        }

        FlexboxLayout {
            id: barRow
            direction: FlexboxLayout.Row
            justifyContent: FlexboxLayout.JustifySpaceBetween
            alignItems: FlexboxLayout.AlignCenter
            columnGap: 16
            anchors {
                fill: parent
                leftMargin: 16
                rightMargin: 16
            }

            // Left: clock + prayer + notifications + tray
            FlexboxLayout {
                justifyContent: FlexboxLayout.JustifyStart
                columnGap: 8
                Layout.preferredWidth: columnWidth
                Layout.maximumWidth: columnWidth
                Layout.fillHeight: true
                ClockWidget {
                    id: clockWidget
                    Layout.fillHeight: true
                    screen: modelData
                }
                PrayerWidget {
                    id: prayerWidget
                    Layout.fillHeight: true
                    screen: modelData
                }
                NotificationWidget {
                    id: notificationWidget
                    Layout.fillHeight: true
                    screen: modelData
                }
                TrayWidget {
                    id: trayWidget
                    Layout.fillHeight: true
                    screen: modelData
                }
            }

            // Center: window title (clickable → launcher, or search input when open)
            FlexboxLayout {
                justifyContent: FlexboxLayout.JustifyCenter
                Layout.fillWidth: true
                Layout.fillHeight: true
                WindowTitleWidget {
                    id: titleWidget
                    Layout.fillHeight: true
                    screen: modelData
                }
            }

            // Right: system info widgets
            FlexboxLayout {
                id: rightLayout
                columnGap: 8
                justifyContent: FlexboxLayout.JustifyEnd
                clip: true
                Layout.maximumWidth: columnWidth
                Layout.preferredWidth: columnWidth
                Layout.fillHeight: true

                MediaWidget {
                    id: mediaWidget
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    screen: modelData
                }
                VolumeWidget {
                    id: volumeWidget
                    Layout.fillHeight: true
                    screen: modelData
                }
                BrightnessWidget {
                    id: brightnessWidget
                    Layout.fillHeight: true
                    screen: modelData
                }
                NetworkWidget {
                    id: networkWidget
                    screen: modelData
                    Layout.fillHeight: true
                }
                BluetoothWidget {
                    id: bluetoothWidget
                    screen: modelData
                    Layout.fillHeight: true
                }
                BatteryWidget {
                    id: batteryWidget
                    Layout.fillHeight: true
                    screen: modelData
                }
                ServerWidget {
                    id: serverWidget
                    screen: modelData
                    Layout.fillHeight: true
                }
                MonitorWidget {
                    id: monitorWidget
                    screen: modelData
                    Layout.fillHeight: true
                }
                PowerWidget {
                    id: powerWidget
                    screen: modelData
                    Layout.fillHeight: true
                }
            }
        }
    }

    Component.onCompleted: {
        PopupRegistry.register(modelData, "launcher", appLauncher);
        PopupRegistry.register(modelData, "power", powerMenu);
        PopupRegistry.register(modelData, "network", networkMenu);
        PopupRegistry.register(modelData, "bluetooth", bluetoothMenu);
        PopupRegistry.register(modelData, "calendar", calendarPopup);
        PopupRegistry.register(modelData, "prayer", prayerPopup);
        PopupRegistry.register(modelData, "media", mediaPopup);
        PopupRegistry.register(modelData, "volume", volumePopup);
        PopupRegistry.register(modelData, "brightness", brightnessPopup);
        PopupRegistry.register(modelData, "battery", batteryPopup);
        PopupRegistry.register(modelData, "notifications", notificationCenter);
        PopupRegistry.register(modelData, "tray", trayPopup);
        PopupRegistry.register(modelData, "monitor", monitorPopup);
        PopupRegistry.register(modelData, "server", serverPopup);
    }
}
