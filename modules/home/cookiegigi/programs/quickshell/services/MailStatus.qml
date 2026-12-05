pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// On-demand mail status for the notification center's Mail row, plus a
// lightweight watchdog for the mail engine. The unread count comes from the
// flake-managed mail-unread script (password from pass at runtime; STATUS
// is read-only, so checking never marks mail as seen); Thunderbird, the
// background engine parked on the "mail" workspace, is watched with a cheap
// pgrep every 30s. When the engine stops, one toast — routed through mako
// so it lands in this very center — warns that new mail is no longer being
// checked; clicking that card (a mail card) restarts the engine.
Singleton {
    id: root

    property int unread: -1 // -1 = not checked / unavailable
    property string error: ""
    property bool running: false
    readonly property bool available: unread >= 0
    readonly property bool busy: unreadQuery.running || runningQuery.running

    function check() {
        if (busy)
            return;
        root.error = "";
        unreadQuery.running = true;
        runningQuery.running = true;
    }

    function openMail() {
        if (!root.running)
            Quickshell.execDetached(["thunderbird"]);
        // Either way, reveal the "mail" workspace (the niri window-rule
        // sends Thunderbird there). When TB was started just now, re-check
        // once it has had time to come up.
        focusWorkspace.running = true;
        if (!root.running)
            recheckTimer.start();
    }

    Process {
        id: unreadQuery
        command: ["mail-unread"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const value = JSON.parse(text);
                    if (typeof value.error === "string") {
                        root.unread = -1;
                        root.error = value.error;
                    } else if (typeof value.unread === "number") {
                        root.unread = value.unread;
                        root.error = "";
                    } else {
                        root.unread = -1;
                        root.error = "bad script output";
                    }
                } catch (e) {
                    root.unread = -1;
                    root.error = "bad script output";
                }
            }
        }
    }

    Process {
        id: runningQuery
        command: ["pgrep", "-f", "\\.thunderbird-wrapped"]
        onExited: (code, status) => {
            const up = code === 0 && status === 0;
            // Only the running → stopped transition toasts: no storm at
            // login or while TB was simply never started.
            if (root.running && !up) {
                engineToast.command = ["notify-send", "-a", "thunderbird", "Mail notifications stopped", "Thunderbird is not running — new mail is no longer being checked. Click to restart."];
                engineToast.running = true;
            }
            root.running = up;
        }
    }

    // Engine watchdog: cheap pgrep on a timer; also keeps the Mail row's
    // engine state fresh between popup opens.
    Timer {
        interval: 30000
        running: true
        repeat: true
        onTriggered: {
            if (!runningQuery.running)
                runningQuery.running = true;
        }
    }

    Process {
        id: focusWorkspace
        command: ["niri", "msg", "action", "focus-workspace", "mail"]
    }

    Process {
        id: engineToast
    }

    Timer {
        id: recheckTimer
        interval: 8000
        repeat: false
        onTriggered: root.check()
    }
}
