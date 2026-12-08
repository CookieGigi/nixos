pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Read-only consumer of the backup monitoring contract written by
// modules/home/cookiegigi/programs/backup.nix (docs/backup-monitoring.md):
// ~/.local/state/backup-monitor/{restic,mail,freshness}.json, one writer
// per file, atomic tmp+mv writes. Missing files are an expected state —
// "no backup recorded yet" — the freshness check toasts about it; this
// service just reports it. Polled every 10s while a consumer (the monitor
// popup) holds the service.
Singleton {
    id: root

    property int _consumers: 0

    // Parsed job state, replaced wholesale on every poll so bindings
    // re-evaluate. {} = no state file / unparsable.
    property var restic: ({})
    property var mail: ({})
    property var freshness: ({})

    // Wall clock (epoch seconds) of the last poll; the popup uses it as
    // "now" for the time-since-last-success displays.
    property real polledAtS: 0

    function acquire(): void {
        _consumers += 1;
        if (_consumers > 1)
            return;
        pollTimer.restart();
        _poll();
    }

    function release(): void {
        _consumers = Math.max(0, _consumers - 1);
        if (_consumers === 0)
            pollTimer.stop();
    }

    Timer {
        id: pollTimer
        interval: 10000
        repeat: true
        onTriggered: root._poll()
    }

    function _poll(): void {
        if (!query.running)
            query.running = true;
    }

    Process {
        id: query
        command: ["bash", "-c", `state=$HOME/.local/state/backup-monitor
for f in restic mail freshness; do
  echo == $f
  cat $state/$f.json 2>/dev/null || echo {}
done`]
        stdout: StdioCollector {
            onStreamFinished: root.parse(text)
        }
    }

    function _parseObj(s: string): var {
        try {
            const o = JSON.parse(s);
            return o && typeof o === "object" ? o : {};
        } catch (e) {
            return {};
        }
    }

    function parse(text: string): void {
        const jobs = {
            restic: [],
            mail: [],
            freshness: []
        };
        let cur = null;
        const lines = text.split("\n");
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            if (line.indexOf("== ") === 0) {
                const name = line.slice(3).trim();
                cur = jobs.hasOwnProperty(name) ? name : null;
                continue;
            }
            if (cur !== null)
                jobs[cur].push(line);
        }
        restic = _parseObj(jobs.restic.join("\n"));
        mail = _parseObj(jobs.mail.join("\n"));
        freshness = _parseObj(jobs.freshness.join("\n"));
        polledAtS = Math.floor(Date.now() / 1000);
    }
}
