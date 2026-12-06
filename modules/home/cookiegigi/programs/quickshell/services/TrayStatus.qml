pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray

// StatusNotifierItem tray. Quickshell hosts the SNI watcher, so items
// register and unregister live — no polling. Wraps SystemTray so the bar
// badge (TrayWidget) and the item list (TrayPopup) share one view of it.
Singleton {
    id: root

    // Live SNI items, in registration order (what other trays show).
    // itemModel is the ObjectModel for Repeater/ListView delegates,
    // items the plain array for lookups and length checks.
    readonly property var itemModel: SystemTray.items
    readonly property var items: SystemTray.items.values
    readonly property int count: items.length

    // NeedsAttention is the only status worth surfacing in the bar.
    function needsAttention(item) {
        return item && item.status === Status.NeedsAttention;
    }

    // Reading status inside the loop keeps this binding live per item.
    readonly property bool anyNeedsAttention: {
        for (const item of root.items) {
            if (item.status === Status.NeedsAttention)
                return true;
        }
        return false;
    }
}
