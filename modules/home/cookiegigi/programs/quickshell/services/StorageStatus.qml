pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Storage usage for the monitor popup.
//
// Live rows come from df every 10s while a consumer holds the service:
// the root tmpfs (/) and the whole btrfs filesystem (via /persist — every
// subvolume of one btrfs reports the same whole-fs numbers, so df rows
// for /nix or the home tree would just duplicate the disk row).
//
// Per-tree usage (home, nix store, persist) is NOT in df: btrfs shares the
// filesystem across subvolumes. Those numbers need a real walk, and the
// /nix/store walk takes minutes, so each tree is measured by a background
// idle-priority du, cached in memory with a measured-at timestamp, and
// re-scanned only when stale (or on explicit refresh). The popup shows the
// age next to every cached number — a minutes-old measurement is honest,
// a fake live one would not be.
Singleton {
    id: root

    // ── Consumer gating ───────────────────────────────────────
    property int _consumers: 0

    function acquire(): void {
        _consumers += 1;
        if (_consumers > 1)
            return;
        dfTimer.restart();
        _pollDf();
        _queueStaleScans(false);
    }

    function release(): void {
        _consumers = Math.max(0, _consumers - 1);
        if (_consumers === 0)
            dfTimer.stop();
        // Running du scans are deliberately left to finish: their result
        // outlives the popup, and they are idle-priority anyway.
    }

    // ── Live df rows ──────────────────────────────────────────
    property real rootTmpfsBytes: 0
    property real rootTmpfsUsed: 0
    property real diskBytes: 0
    property real diskUsed: 0

    // ── Cached du scans ───────────────────────────────────────
    property real homeBytes: -1
    property real homeMeasuredAt: 0
    property bool homeScanning: false
    property real storeBytes: -1
    property real storeMeasuredAt: 0
    property bool storeScanning: false
    property real persistRestBytes: -1
    property real persistRestMeasuredAt: 0
    property bool persistRestScanning: false

    // Persist = the @persist subvolume = home tree + everything else.
    readonly property real persistBytes: homeBytes >= 0 && persistRestBytes >= 0 ? homeBytes + persistRestBytes : -1
    readonly property bool persistScanning: homeScanning || persistRestScanning
    readonly property real persistMeasuredAt: Math.max(homeMeasuredAt, persistRestMeasuredAt)

    // Staleness thresholds: home/persist-rest scans are cheap (~20s / ~60s),
    // the store walk takes minutes on this machine — 24h is plenty for a
    // number that moves only when nixos-rebuild runs.
    readonly property real homeStaleMs: 3600000
    readonly property real storeStaleMs: 86400000
    readonly property real persistRestStaleMs: 3600000

    // Updated on every df tick so age bindings re-evaluate while the
    // popup is open even when the df numbers themselves do not change.
    property real nowMs: 0

    Timer {
        id: dfTimer
        interval: 10000
        repeat: true
        onTriggered: root._pollDf()
    }

    function _pollDf(): void {
        if (!dfQuery.running)
            dfQuery.running = true;
    }

    Process {
        id: dfQuery
        command: ["bash", "-c", `for p in / /persist; do
  set -- $(df -B1 --output=size,used $p | tail -n 1)
  echo fs $p $1 $2
done`]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                for (let i = 0; i < lines.length; i++) {
                    const p = lines[i].trim().split(/\s+/);
                    if (p.length < 4 || p[0] !== "fs")
                        continue;
                    const size = Number(p[2]);
                    const used = Number(p[3]);
                    if (!isFinite(size) || !isFinite(used))
                        continue;
                    if (p[1] === "/") {
                        rootTmpfsBytes = size;
                        rootTmpfsUsed = used;
                    } else if (p[1] === "/persist") {
                        diskBytes = size;
                        diskUsed = used;
                    }
                }
                root.nowMs = Date.now();
            }
        }
    }

    // ── Background du scans (sequential: no IO storm) ──────────
    readonly property var scanCommands: ({
        "home": ["bash", "-c", "nice -n 19 ionice -c 3 du -sx -B1 /persist/home/cookiegigi 2>/dev/null"],
        "store": ["bash", "-c", "nice -n 19 ionice -c 3 du -sx -B1 /nix/store 2>/dev/null"],
        "persistRest": ["bash", "-c", "nice -n 19 ionice -c 3 du -sx -B1 --exclude=home/cookiegigi /persist 2>/dev/null"]
    })

    property var _queue: []
    property string _scanning: ""

    // force=true → rescan everything (the refresh button); else only stale.
    function refreshScans(force: bool): void {
        _enqueue("persistRest", force);
        _enqueue("home", force);
        _enqueue("store", force);
        _runNextScan();
    }

    function _queueStaleScans(force: bool): void {
        refreshScans(force);
    }

    function _enqueue(id: string, force: bool): void {
        if (id === _scanning || _queue.indexOf(id) !== -1)
            return;
        if (!force && !_isStale(id))
            return;
        _queue.push(id);
    }

    function _isStale(id: string): bool {
        const measuredAt = _measuredAt(id);
        if (measuredAt === 0)
            return true;
        const staleMs = id === "store" ? storeStaleMs : id === "home" ? homeStaleMs : persistRestStaleMs;
        return Date.now() - measuredAt > staleMs;
    }

    function _measuredAt(id: string): real {
        return id === "store" ? storeMeasuredAt : id === "home" ? homeMeasuredAt : persistRestMeasuredAt;
    }

    function _setScanning(id: string, on: bool): void {
        if (id === "store")
            storeScanning = on;
        else if (id === "home")
            homeScanning = on;
        else if (id === "persistRest")
            persistRestScanning = on;
    }

    function _runNextScan(): void {
        if (_scanning !== "" || _queue.length === 0)
            return;
        _scanning = _queue.shift();
        _setScanning(_scanning, true);
        scanProcess.command = scanCommands[_scanning];
        scanProcess.running = true;
    }

    Process {
        id: scanProcess
        stdout: StdioCollector {
            onStreamFinished: root._scanDone(text)
        }
    }

    function _scanDone(text: string): void {
        const id = _scanning;
        if (id !== "") {
            _scanning = "";
            _setScanning(id, false);
            const bytes = Number(text.trim().split(/\s+/)[0]);
            if (isFinite(bytes) && bytes >= 0) {
                if (id === "store") {
                    storeBytes = bytes;
                    storeMeasuredAt = Date.now();
                } else if (id === "home") {
                    homeBytes = bytes;
                    homeMeasuredAt = Date.now();
                } else {
                    persistRestBytes = bytes;
                    persistRestMeasuredAt = Date.now();
                }
            }
            // A failed scan keeps the previous value; it stays stale and
            // is retried on the next popup open.
        }
        _runNextScan();
    }
}
