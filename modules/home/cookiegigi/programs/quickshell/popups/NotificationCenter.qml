import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import "../components"
import "../services"
import "../theme"

PopupBase {
    id: root
    title: "Notifications"
    popupId: "notifications"
    popupWidth: 420
    implicitHeight: Math.max(1, Math.min(600, (screen?.height ?? 720) - marginTop - 24))
    property bool countedOpen: false
    // Merged live+dismissed list with deleted entries filtered out — the
    // service owns the merging (see services/Notifications.qml).
    readonly property var entries: Notifications.all

    onOpened: {
        if (countedOpen)
            return;
        countedOpen = true;
        Notifications.openCenters++;
        Notifications.refresh();
        MailStatus.check();
        JournalStatus.check();
    }
    onClosing: {
        if (countedOpen)
            Notifications.openCenters--;
        countedOpen = false;
    }
    Component.onDestruction: {
        if (countedOpen)
            Notifications.openCenters--;
    }
    controller.onNavigateDown: list.contentY = Math.min(Math.max(0, list.contentHeight - list.height), list.contentY + 80)
    controller.onNavigateUp: list.contentY = Math.max(0, list.contentY - 80)

    component Chip: Controls.Button {
        id: chip
        property bool selected: false
        hoverEnabled: true
        padding: 8
        verticalPadding: 5
        // Controls.Button sets no cursor of its own; a HoverHandler adds the
        // pointing hand without intercepting clicks (disabled chips keep the arrow).
        HoverHandler {
            cursorShape: Qt.PointingHandCursor
            enabled: chip.enabled
        }
        contentItem: StyledText {
            text: chip.text
            textFormat: Text.PlainText
            styledSize: 11
            styledBold: chip.selected
            color: !chip.enabled ? Theme.overlay0 : chip.selected ? Theme.crust : Theme.text
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 7
            color: chip.selected ? Theme.teal : chip.hovered ? Theme.surface1 : Theme.surface0
            border.width: chip.visualFocus ? 1 : 0
            border.color: Theme.teal
        }
    }

    content: ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            StyledText {
                Layout.fillWidth: true
                text: "Notifications"
                styledSize: 12
                styledBold: true
            }
            Chip {
                text: Notifications.quiet ? "\uf1f6" : "\uf0f3"
                selected: Notifications.quiet
                enabled: Notifications.available && !Notifications.busy
                onClicked: Notifications.run(["mode", "-t", "do-not-disturb"])
                Accessible.name: Notifications.quiet ? "Unmute notifications" : "Mute notifications"
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: Accessible.name
            }
        }

        // Mail pipeline status (see services/MailStatus.qml): Thunderbird
        // checks IMAP in the background and mako carries its alerts; the
        // state is queried on demand when the center opens — no daemon.
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                text: "\uf0e0"
                styledSize: 11
                color: MailStatus.running ? Theme.teal : Theme.peach
            }
            StyledText {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                styledSize: 11
                styledBold: MailStatus.unread > 0
                wrapMode: Text.Wrap
                color: !MailStatus.running || MailStatus.unread < 0 ? Theme.peach : MailStatus.busy ? Theme.overlay0 : MailStatus.unread > 0 ? Theme.text : Theme.subtext0
                text: {
                    if (MailStatus.busy)
                        return "Checking mail...";
                    if (!MailStatus.running)
                        return "Thunderbird is not running — mail notifications are off";
                    if (MailStatus.unread < 0)
                        return MailStatus.error !== "" ? "Unread count unavailable: " + MailStatus.error : "Unread count unavailable";
                    return MailStatus.unread > 0 ? MailStatus.unread + " unread in Posteo inbox" : "No unread mail";
                }
            }
            Chip {
                text: MailStatus.running ? "Open" : "Start"
                onClicked: {
                    MailStatus.openMail();
                    root.closePopup();
                }
                Accessible.name: MailStatus.running ? "Open Thunderbird" : "Start Thunderbird"
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: Accessible.name
            }
        }

        // System errors this boot (see services/JournalStatus.qml): the
        // push side is the journal-error-watch unit toasting each new
        // error through mako into this very center; this row is the
        // on-demand summary — journalctl -p err minus the module's
        // noise filter, so recurring triaged boot chatter is not
        // re-counted here.
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                text: JournalStatus.count > 0 ? "\uf071" : "\uf00c"
                styledSize: 11
                color: JournalStatus.count > 0 ? Theme.peach : Theme.teal
            }
            StyledText {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                styledSize: 11
                styledBold: JournalStatus.count > 0
                wrapMode: Text.Wrap
                color: JournalStatus.count > 0 ? Theme.text : Theme.subtext0
                text: {
                    if (JournalStatus.busy || JournalStatus.count < 0)
                        return "Checking journal...";
                    if (JournalStatus.error !== "")
                        return "Journal unavailable: " + JournalStatus.error;
                    if (JournalStatus.count === 0)
                        return "No system errors this boot";
                    const last = JournalStatus.lastUnit !== "" ? " — last: " + JournalStatus.lastUnit + ": " + JournalStatus.lastMessage : "";
                    return JournalStatus.count + " system error" + (JournalStatus.count === 1 ? "" : "s") + " this boot" + last;
                }
            }
            Chip {
                text: "View"
                visible: JournalStatus.count > 0
                onClicked: {
                    JournalStatus.openLog();
                    root.closePopup();
                }
                Accessible.name: "Open the filtered error log in a terminal"
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: Accessible.name
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: !Notifications.available || Notifications.error !== ""
            text: !Notifications.available ? "Cannot reach Mako. Retrying automatically..." : Notifications.error
            color: Theme.peach
            styledSize: 11
            wrapMode: Text.Wrap
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width
                visible: root.entries.length === 0 && Notifications.available
                spacing: 8
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: "\uf0f3"
                    styledSize: 20
                    color: Theme.teal
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: "All caught up"
                    styledSize: 12
                    styledBold: true
                }
                StyledText {
                    Layout.fillWidth: true
                    text: "Nothing needs your attention right now."
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    styledSize: 11
                    color: Theme.subtext0
                }
            }

            ListView {
                id: list
                anchors.fill: parent
                clip: true
                spacing: 10
                model: root.entries
                boundsBehavior: Flickable.StopAtBounds
                Controls.ScrollBar.vertical: Controls.ScrollBar {}
                delegate: Rectangle {
                    id: card
                    required property var modelData
                    readonly property bool isMail: (card.modelData.app_name || "").toLowerCase() === "thunderbird"
                    // The card itself is the click target: mako can only
                    // invoke actions while a notification is active, so mail
                    // cards fall back to focusing Thunderbird (works for
                    // dismissed ones too).
                    readonly property bool clickable: card.isMail || (!card.modelData.history && (card.modelData.actions || {})["default"] !== undefined)
                    width: list.width - 10
                    implicitHeight: cardContent.implicitHeight + 20
                    radius: 10
                    color: Theme.mantle
                    border.color: modelData.urgency === "critical" ? Theme.peach : Theme.surface0

                    MouseArea {
                        anchors.fill: parent
                        enabled: card.clickable
                        cursorShape: Qt.PointingHandCursor
                        // Declared before the content, so the chip buttons
                        // stacked above keep their clicks.
                        onClicked: {
                            if (!card.modelData.history && (card.modelData.actions || {})["default"] !== undefined)
                                Notifications.run(["invoke", "-n", String(card.modelData.id), "default"]);
                            else
                                MailStatus.openMail();
                            root.closePopup();
                        }
                    }

                    ColumnLayout {
                        id: cardContent
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 6
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.fillWidth: true
                                text: (card.modelData.app_name || "System").toUpperCase()
                                textFormat: Text.PlainText
                                styledSize: 10
                                font.letterSpacing: 1
                                color: card.modelData.urgency === "critical" ? Theme.peach : Theme.teal
                                elide: Text.ElideRight
                            }
                            Chip {
                                visible: !card.modelData.history
                                text: "Dismiss"
                                enabled: Notifications.available && !Notifications.busy
                                onClicked: Notifications.run(["dismiss", "-n", String(card.modelData.id)])
                            }
                            Chip {
                                text: "Delete"
                                enabled: Notifications.available && !Notifications.busy
                                // Live: mako deletes for real (dismiss without
                                // history). Dismissed: no mako API — the
                                // service hides the id from the merged list.
                                onClicked: {
                                    if (card.modelData.history)
                                        Notifications.hide(card.modelData.id);
                                    else
                                        Notifications.run(["dismiss", "-n", String(card.modelData.id), "-h"]);
                                }
                                Accessible.name: "Delete notification"
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: card.modelData.summary || "Notification"
                            textFormat: Text.PlainText
                            styledSize: 12
                            styledBold: true
                            wrapMode: Text.Wrap
                        }
                        StyledText {
                            Layout.fillWidth: true
                            visible: text.length > 0
                            text: card.modelData.body || ""
                            // Never interpret notification-supplied HTML or load remote images.
                            textFormat: Text.PlainText
                            styledSize: 10
                            color: Theme.subtext0
                            wrapMode: Text.Wrap
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            visible: !card.modelData.history
                            Repeater {
                                // The default action is invoked by clicking
                                // the card itself — no dedicated chip needed.
                                model: card.modelData.history ? [] : Object.keys(card.modelData.actions || {}).filter(a => a !== "default")
                                Chip {
                                    required property string modelData
                                    width: Math.min(implicitWidth, parent.width)
                                    text: card.modelData.actions[modelData] || "Open"
                                    enabled: Notifications.available && !Notifications.busy
                                    onClicked: Notifications.run(["invoke", "-n", String(card.modelData.id), modelData])
                                }
                            }
                        }
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: "ESC close / UP-DOWN scroll"
            styledSize: 9
            color: Theme.overlay1
            wrapMode: Text.Wrap
        }
    }
}
