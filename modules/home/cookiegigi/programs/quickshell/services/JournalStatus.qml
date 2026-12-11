pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// On-demand journal error status for the notification center's system
// row — the pull half of programs/journal-watch.nix. The push half is
// the journal-error-watch systemd user unit, which toasts each new
// error through mako so it lands as a card in that very center; this
// service only reports what the watcher watches: `journalctl -b -p err`
// minus the module's noise filter (the 2026-12-11 log sweep's triaged
// set), via the flake-managed `journal-errors` script. Queried when the
// center opens — no daemon, no polling (MailStatus pattern).
Singleton {
    id: root

    property int count: -1 // -1 = not checked / unavailable
    property string lastUnit: ""
    property string lastMessage: ""
    property string error: ""
    readonly property bool busy: query.running

    function check() {
        if (busy)
            return;
        query.running = true;
    }

    function openLog() {
        // The filtered error log in a terminal; foot runs the command
        // as its child, so no shell wrapper is needed.
        Quickshell.execDetached(["foot", "journal-errors", "--raw"]);
    }

    Process {
        id: query
        command: ["journal-errors"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const value = JSON.parse(text);
                    if (typeof value.count === "number") {
                        root.count = value.count;
                        root.lastUnit = value.last ? (value.last.unit ?? "") : "";
                        root.lastMessage = value.last ? (value.last.message ?? "") : "";
                        root.error = "";
                    } else {
                        root.count = -1;
                        root.error = "bad script output";
                    }
                } catch (e) {
                    root.count = -1;
                    root.error = "bad script output";
                }
            }
        }
    }
}
