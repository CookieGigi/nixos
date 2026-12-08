import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import "../components"
import "../theme"
import "../services"

// Tray popup: the StatusNotifierItem list. Left click opens an item's
// DBusMenu (falls back to activate for menu-less items); middle click
// secondary-activates. Menus are browsed with a back row; TrayWidget
// toggles this popup under "tray".
PopupBase {
    id: root

    title: "Tray"
    popupId: "tray"
    popupWidth: 260

    // [] = the item list; otherwise the browsed DBusMenu levels,
    // [{ handle, title, icon, source }]; the last one is displayed.
    // The opener's refcounting emits the DBus "opened"/"closed" events
    // per level as the stack is pushed and popped.
    property var menuStack: []

    readonly property bool inMenu: menuStack.length > 0

    QsMenuOpener {
        id: menuOpener
        menu: root.menuStack.length > 0 ? root.menuStack[root.menuStack.length - 1].handle : null
    }

    function reset() {
        root.menuStack = [];
        itemList.resetCurrent();
        entryList.resetCurrent();
    }

    function pushMenu(item) {
        if (!item || !item.hasMenu)
            return;
        root.menuStack = root.menuStack.concat([
            {
                handle: item.menu,
                title: item.title,
                icon: item.icon,
                source: item
            }
        ]);
        entryList.resetCurrent();
    }

    function pushEntry(entry) {
        root.menuStack = root.menuStack.concat([
            {
                handle: entry,
                title: entry.text,
                icon: entry.icon,
                source: null
            }
        ]);
        entryList.resetCurrent();
    }

    function pop() {
        if (root.menuStack.length === 0)
            return;
        root.menuStack = root.menuStack.slice(0, -1);
        if (root.inMenu)
            entryList.resetCurrent();
        else
            itemList.resetCurrent();
    }

    Component.onCompleted: {
        controller.handleLeftRight = true;
        controller.navigateDown.connect(root.moveDown);
        controller.navigateUp.connect(root.moveUp);
        controller.navigateLeft.connect(root.pop);
        controller.navigateRight.connect(root.activateCurrent);
        controller.activate.connect(root.activateCurrent);
    }

    function moveDown() {
        if (root.inMenu)
            entryList.moveSelection(1);
        else
            itemList.moveSelection(1);
    }
    function moveUp() {
        if (root.inMenu)
            entryList.moveSelection(-1);
        else
            itemList.moveSelection(-1);
    }
    function activateCurrent() {
        if (root.inMenu)
            entryList.activateCurrent();
        else
            itemList.activateCurrent();
    }

    // The item whose menu is shown may vanish (app quit): back to the list.
    Connections {
        target: TrayStatus
        function onItemsChanged() {
            if (root.inMenu && TrayStatus.items.indexOf(root.menuStack[0].source) === -1)
                root.reset();
        }
    }

    onOpened: root.reset()
    onClosing: root.reset()

    implicitHeight: menuColumn.implicitHeight + 24

    content: ColumnLayout {
        id: menuColumn
        spacing: 4
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 12
        }

        // Header: "Tray" + count in list mode; back button + level title
        // in menu mode.
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Button {
                visible: root.inMenu
                implicitWidth: 22
                implicitHeight: 22
                Icon {
                    anchors.centerIn: parent
                    text: "\uf053"
                    accentColor: parent.isHover ? Theme.accentColor : Theme.text
                }
                onClicked: root.pop()
            }

            IconImage {
                visible: root.inMenu && source !== ""
                implicitSize: 20
                source: root.menuStack.length > 0 ? root.menuStack[root.menuStack.length - 1].icon : ""
            }

            StyledText {
                styledBold: true
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.inMenu ? root.menuStack[root.menuStack.length - 1].title : "Tray"
            }

            StyledText {
                visible: !root.inMenu
                styledColor: Theme.overlay0
                text: root.inMenu ? "" : "(" + TrayStatus.count + ")"
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Theme.surface0
        }

        ListView {
            id: itemList
            visible: !root.inMenu
            Layout.fillWidth: true
            implicitHeight: Math.min(6 * 46, contentHeight)

            model: TrayStatus.itemModel
            clip: true
            spacing: 2
            currentIndex: -1

            function itemAt(i) {
                return TrayStatus.items[i] ?? null;
            }
            function resetCurrent() {
                itemList.currentIndex = itemList.count > 0 ? 0 : -1;
            }
            function moveSelection(delta) {
                if (itemList.count === 0)
                    return;
                const i = (itemList.currentIndex + delta + itemList.count) % itemList.count;
                itemList.currentIndex = i;
                itemList.positionViewAtIndex(i, ListView.Contain);
            }
            function activateCurrent() {
                const item = itemAt(itemList.currentIndex);
                if (!item)
                    return;
                if (item.hasMenu)
                    root.pushMenu(item);
                else
                    item.activate();
            }

            delegate: Rectangle {
                id: trayRow

                required property var modelData
                required property int index

                readonly property var item: trayRow.modelData
                readonly property bool isCurrent: ListView.isCurrentItem

                width: itemList.width
                implicitHeight: 46
                radius: 6
                color: isCurrent ? Theme.popupItemHover : "transparent"

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 8
                        rightMargin: 8
                    }
                    spacing: 10

                    // Guards: modelData is briefly null while the list
                    // removes a delegate (item unregistered underneath).
                    IconImage {
                        implicitSize: 22
                        source: trayRow.item?.icon ?? ""
                    }

                    ColumnLayout {
                        spacing: 0
                        Layout.fillWidth: true

                        StyledText {
                            styledBold: true
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: trayRow.item?.title ?? ""
                            color: isCurrent ? Theme.accentColor : Theme.text
                        }
                        StyledText {
                            visible: (trayRow.item?.tooltipDescription ?? "") !== ""
                            styledSize: 11
                            styledColor: Theme.overlay0
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: trayRow.item?.tooltipDescription ?? ""
                        }
                    }

                    // Glanceable "needs attention" hint.
                    Rectangle {
                        visible: TrayStatus.needsAttention(trayRow.item)
                        Layout.alignment: Qt.AlignVCenter
                        width: 6
                        height: 6
                        radius: 3
                        color: Theme.peach
                    }

                    Icon {
                        visible: trayRow.item?.hasMenu ?? false
                        text: "\uf054"
                        accentColor: Theme.overlay1
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onEntered: itemList.currentIndex = trayRow.index
                    onClicked: mouse => {
                        if (mouse.button === Qt.LeftButton || mouse.button === Qt.RightButton) {
                            if (trayRow.item.hasMenu)
                                root.pushMenu(trayRow.item);
                            else
                                trayRow.item.activate();
                        } else if (mouse.button === Qt.MiddleButton) {
                            trayRow.item.secondaryActivate();
                        }
                    }
                }
            }
        }

        ListView {
            id: entryList
            visible: root.inMenu
            Layout.fillWidth: true
            implicitHeight: Math.min(6 * 36, contentHeight)

            model: menuOpener.children
            clip: true
            spacing: 2
            currentIndex: -1

            function entryAt(i) {
                return menuOpener.children.values[i] ?? null;
            }
            // Separators and disabled entries are skipped by navigation.
            function isSelectable(i) {
                const e = entryAt(i);
                return !!e && !e.isSeparator && e.enabled;
            }
            function resetCurrent() {
                for (let i = 0; i < entryList.count; i++) {
                    if (entryList.isSelectable(i)) {
                        entryList.currentIndex = i;
                        return;
                    }
                }
                entryList.currentIndex = -1;
            }
            function moveSelection(delta) {
                if (entryList.count === 0)
                    return;
                let i = entryList.currentIndex;
                for (let n = 0; n < entryList.count; n++) {
                    i = i + delta;
                    if (i < 0)
                        i = entryList.count - 1;
                    else if (i >= entryList.count)
                        i = 0;
                    if (entryList.isSelectable(i)) {
                        entryList.currentIndex = i;
                        entryList.positionViewAtIndex(i, ListView.Contain);
                        return;
                    }
                }
            }
            function activateCurrent() {
                const e = entryAt(entryList.currentIndex);
                if (!e)
                    return;
                if (e.hasChildren)
                    root.pushEntry(e);
                else {
                    e.triggered();
                    root.closePopup();
                }
            }

            onCountChanged: resetCurrent()

            delegate: Rectangle {
                id: entryRow

                required property var modelData
                required property int index

                readonly property bool isCurrent: ListView.isCurrentItem
                readonly property var entry: entryRow.modelData

                width: entryList.width
                implicitHeight: entry && entry.isSeparator ? 9 : 30
                radius: 6
                color: isCurrent && entry && !entry.isSeparator ? Theme.popupItemHover : "transparent"
                opacity: entry && entry.enabled ? 1 : 0.45

                Rectangle {
                    visible: entry && entry.isSeparator
                    anchors.centerIn: parent
                    width: parent.width - 8
                    height: 1
                    color: Theme.surface0
                }

                RowLayout {
                    visible: entry && !entry.isSeparator
                    anchors {
                        fill: parent
                        leftMargin: 8
                        rightMargin: 8
                    }
                    spacing: 8

                    // Checkbox / radio glyph, else the entry's own icon.
                    Icon {
                        visible: entry && entry.buttonType !== QsMenuButtonType.None
                        text: entry ? (entry.checkState === Qt.Checked ? (entry.buttonType === QsMenuButtonType.RadioButton ? "\uf192" : "\uf00c") : entry.checkState === Qt.PartiallyChecked ? "\uf068" : (entry.buttonType === QsMenuButtonType.RadioButton ? "\uf10c" : "\uf096")) : ""
                        accentColor: entry && entry.checkState !== Qt.Unchecked ? Theme.accentColor : Theme.text
                    }
                    IconImage {
                        visible: entry && entry.buttonType === QsMenuButtonType.None && source !== ""
                        implicitSize: 16
                        source: entry?.icon ?? ""
                    }

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: entry?.text ?? ""
                        color: isCurrent ? Theme.accentColor : Theme.text
                    }

                    Icon {
                        visible: entry && entry.hasChildren
                        text: "\uf054"
                        accentColor: Theme.overlay1
                    }
                }

                MouseArea {
                    visible: !entry.isSeparator
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: {
                        if (entry.enabled)
                            entryList.currentIndex = entryRow.index;
                    }
                    onClicked: {
                        if (!entry.enabled)
                            return;
                        if (entry.hasChildren)
                            root.pushEntry(entry);
                        else {
                            entry.triggered();
                            root.closePopup();
                        }
                    }
                }
            }
        }
    }
}
