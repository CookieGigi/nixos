import QtQuick
import "../components"
import "../services"
import "../theme"

// Tray badge: count of registered StatusNotifierItems. The icons
// themselves live in the TrayPopup (PopupRegistry id "tray"), not in
// the bar. Peach accent while any item needs attention.
Percentage {
    property var screen: null

    visible: TrayStatus.count > 0
    icon: "\uf00a"
    value: String(TrayStatus.count)
    accentColor: TrayStatus.anyNeedsAttention ? Theme.peach : Theme.teal
    onClicked: PopupRegistry.toggle(screen, "tray")
}
