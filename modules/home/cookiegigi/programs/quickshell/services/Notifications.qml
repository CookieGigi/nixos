pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Mako remains the notification server; the center shows live and dismissed
// notifications in one merged list (a notification lives in exactly one of
// mako's two lists, so no dedup is needed). The bar badge counts the merged
// list, so everything is polled idle; mode only matters to open centers.
// Deleting: mako has no per-entry history API. Live notifications are
// deleted for real via `makoctl dismiss --no-history`; dismissed ones are
// hidden through an id filter persisted in the runtime dir — which lives
// exactly as long as mako's in-memory history: one login session.
Singleton {
    id: root

    property var active: []
    property var history: []
    property bool quiet: false
    property int openCenters: 0
    property string error: ""
    readonly property bool available: liveQuery.ok
    readonly property bool busy: mutation.running

    // Merged live+dismissed list shown by the center and counted by the bar
    // badge, with deleted (hidden) entries filtered out.
    property var hidden: []
    readonly property string hiddenPath: Quickshell.env("XDG_RUNTIME_DIR") + "/quickshell/notifications-hidden.txt"
    readonly property var all: {
        const decorate = (items, fromHistory) => {
            const out = [];
            for (let i = 0; i < items.length; i++) {
                const n = items[i];
                if (fromHistory && root.hidden.indexOf(n.id) !== -1)
                    continue;
                out.push({
                    app_name: n.app_name,
                    summary: n.summary,
                    body: n.body,
                    id: n.id,
                    urgency: n.urgency,
                    actions: n.actions,
                    history: fromHistory
                });
            }
            return out;
        };
        return decorate(active, false).concat(decorate(history, true));
    }

    function refresh() {
        if (!liveQuery.running)
            liveQuery.running = true;
        if (!historyQuery.running)
            historyQuery.running = true;
        if (!modeQuery.running)
            modeQuery.running = true;
    }

    function run(args) {
        if (busy || !available)
            return;
        error = "";
        mutation.command = ["makoctl"].concat(args);
        mutation.running = true;
    }

    // Deleting a dismissed notification: mako has no per-entry history API,
    // so the id joins the hidden set that filters `all`, persisted to the
    // runtime dir (same lifetime as mako's in-memory history: one login).
    function hide(id) {
        if (hidden.indexOf(id) !== -1)
            return;
        hidden = hidden.concat([id]);
        hiddenWriter.command = ["sh", "-c", "printf %s \"$1\" > \"$2\"", "qs", hidden.join(","), hiddenPath];
        hiddenWriter.running = true;
    }

    component Query: Process {
        id: query
        property bool ok: false
        property bool json: true
        signal result(var value)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const value = query.json ? JSON.parse(text) : text.trim().split(/\s+/);
                    if (!Array.isArray(value))
                        throw new Error("Expected a list");
                    query.ok = true;
                    query.result(value);
                } catch (e) {
                    query.ok = false;
                }
            }
        }
        onExited: (code, status) => {
            if (code !== 0 || status !== 0)
                query.ok = false;
        }
    }

    Query {
        id: liveQuery
        command: ["makoctl", "list", "-j"]
        onResult: value => {
            if (JSON.stringify(root.active) !== JSON.stringify(value))
                root.active = value;
        }
    }
    Query {
        id: historyQuery
        command: ["makoctl", "history", "-j"]
        onResult: value => {
            if (JSON.stringify(root.history) !== JSON.stringify(value))
                root.history = value;
        }
    }
    Query {
        id: modeQuery
        command: ["makoctl", "mode"]
        json: false
        onResult: value => root.quiet = value.includes("do-not-disturb")
    }
    Process {
        id: mutation
        onExited: (code, status) => {
            if (code !== 0 || status !== 0)
                root.error = "Could not update notification. It may have expired.";
            root.refresh();
        }
    }
    FileView {
        id: hiddenView
        path: root.hiddenPath
        preload: true
        onLoaded: {
            const raw = text().trim();
            if (raw !== "")
                root.hidden = raw.split(",").filter(s => s !== "").map(Number);
        }
    }
    Process {
        id: hiddenWriter
        onExited: (code, status) => {
            if (code !== 0 || status !== 0)
                root.error = "Could not persist deleted notifications.";
        }
    }
    Timer {
        interval: root.openCenters > 0 ? 1000 : 5000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }
    Component.onCompleted: root.refresh()
}
