import QtQuick

// Lazy popup loader used by Bar.qml instead of direct popup declarations:
//   - Instantiates the popup window (a PopupBase component) on first open
//     rather than at shell startup, then keeps it alive so popup state
//     survives and reopening is instant.
//   - Keeps isOpen in sync both ways with the loaded popup and re-exposes
//     title and controller, so PopupRegistry and widgets can treat it
//     exactly like a directly declared popup.
//
// The popup is created closed and flipped to the current isOpen state right
// after creation, so PopupBase's visible-change path (opened()) fires the
// same way as with eager popups.
Item {
    id: root

    // Popup component to instantiate on first open. Must be a PopupBase.
    property Component popupComponent: null

    // Passed to the popup at creation (see PopupBase).
    property var screen: null
    property var anchorWidget: null
    property string alignment: "center"

    // Visibility state, driven by PopupRegistry like on a real popup.
    property bool isOpen: false

    // Loaded popup state, forwarded until the popup exists.
    readonly property string title: _popup ? _popup.title : ""
    readonly property var controller: _popup ? _popup.controller : null

    property var _popup: null

    onIsOpenChanged: {
        if (_popup) {
            if (_popup.isOpen !== isOpen)
                _popup.isOpen = isOpen;
            return;
        }
        if (!isOpen || !popupComponent)
            return;
        _popup = popupComponent.createObject(root, {
            "screen": screen,
            "anchorWidget": anchorWidget,
            "alignment": alignment
        });
        // Created closed, so this flip fires PopupBase's opened().
        _popup.isOpen = isOpen;
    }

    // The popup also closes itself (Escape, click-outside, item activation)
    // by flipping its own isOpen. PopupRegistry and widgets track this
    // loader, so mirror the popup's state back into isOpen.
    Connections {
        target: root._popup
        function onIsOpenChanged() {
            if (root._popup && root._popup.isOpen !== root.isOpen)
                root.isOpen = root._popup.isOpen;
        }
    }
}
