import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "components"
import "theme"

// Fullscreen lockscreen using the same wallpaper, clock, and centered card
// layout as the greeter, without instantiating the bar or its widgets.
Rectangle {
    id: root

    required property var context
    required property var screen

    color: Theme.base

    property bool monitorsOff: false

    Process {
        id: powerOffProc
        command: ["@niri@", "msg", "action", "power-off-monitors"]
        onExited: root.monitorsOff = true
    }

    Process {
        id: powerOnProc
        command: ["@niri@", "msg", "action", "power-on-monitors"]
        onExited: root.monitorsOff = false
    }

    Timer {
        id: inactivityTimer
        interval: 30000
        repeat: false
        running: true
        onTriggered: {
            if (!root.monitorsOff) {
                powerOffProc.running = false;
                powerOffProc.running = true;
            }
        }
    }

    function registerActivity() {
        inactivityTimer.restart();
        if (root.monitorsOff) {
            powerOnProc.running = false;
            powerOnProc.running = true;
        }
    }

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
    }

    Image {
        anchors.fill: parent
        // Bundled into the lockscreen config by quickshell/default.nix.
        source: "wallpaper.jpg"
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
    }

    Rectangle {
        anchors.fill: parent
        color: "#40000000"
    }

    ColumnLayout {
        anchors {
            top: parent.top
            topMargin: 64
            horizontalCenter: parent.horizontalCenter
        }
        spacing: 8

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: Qt.formatDateTime(clock.date, "hh:mm")
            styledSize: 72
            styledBold: true
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: Qt.formatDateTime(clock.date, "dddd d MMMM")
            styledSize: 20
            styledColor: Theme.subtext1
        }
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: cardColumn.implicitWidth + 48
        height: cardColumn.implicitHeight + 48
        radius: 12
        color: Theme.containerAlpha
        border.width: 1
        border.color: root.context.showFailure ? Theme.red : Theme.popupBorder

        ColumnLayout {
            id: cardColumn
            anchors.centerIn: parent
            spacing: 12

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: "Welcome back"
                styledSize: 18
                styledBold: true
            }

            ColumnLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 4

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Password"
                    styledSize: 12
                    styledColor: Theme.subtext0
                }

                TextField {
                    id: passwordBox
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 320
                    padding: 10
                    enabled: !root.context.unlockInProgress
                    echoMode: TextInput.Password
                    inputMethodHints: Qt.ImhSensitiveData
                    color: Theme.text
                    placeholderTextColor: Theme.subtext0
                    font {
                        family: Theme.fontFamily
                        pixelSize: Theme.pixelSize
                    }
                    background: Rectangle {
                        color: Theme.surface0
                        radius: 6
                        border.color: root.context.showFailure ? Theme.red : (passwordBox.activeFocus ? Theme.teal : Theme.surface1)
                        border.width: 1
                    }
                    onTextEdited: root.context.currentText = text
                    onAccepted: root.context.tryUnlock()

                    Connections {
                        target: root.context
                        function onCurrentTextChanged() {
                            passwordBox.text = root.context.currentText;
                        }
                        function onShowFailureChanged() {
                            if (root.context.showFailure)
                                passwordBox.forceActiveFocus();
                        }
                    }
                }
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                visible: root.context.showFailure
                text: "Authentication failed"
                styledColor: Theme.red
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: {
            root.registerActivity();
            passwordBox.forceActiveFocus();
        }
        onWheel: {
            root.registerActivity();
            passwordBox.forceActiveFocus();
        }
        z: -1
    }

    Keys.onPressed: event => {
        root.registerActivity();
        if (!root.context.unlockInProgress)
            passwordBox.forceActiveFocus();
        event.accepted = false;
    }

    focus: true
    Component.onCompleted: {
        forceActiveFocus();
        if (root.screen && root.screen.primary)
            passwordBox.forceActiveFocus();
    }
}
