pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Reads are event-driven: the kernel notifies file watchers when the sysfs
// node is written (verified on this kernel with quickshell 0.3.2), so no
// polling process is spawned. Writes still go through brightnessctl, which
// handles the sysfs permissions; niri keybind writes are picked up by the
// watch as well. If a future kernel stops notifying, the pill merely goes
// stale until the popup opens (refresh() reloads on demand).
Singleton {
    id: root

    property bool ready: false
    property int percentage: 0
    property int _requestedPercentage: -1
    property int _rawBrightness: -1
    property int _maxBrightness: -1

    function refresh(): void {
        brightnessView.reload();
        maxBrightnessView.reload();
    }

    function setPercentage(value: int): void {
        root._requestedPercentage = Math.max(0, Math.min(100, Math.round(value)));
        root.percentage = root._requestedPercentage;
    }

    function updatePercentage(): void {
        if (root._rawBrightness < 0 || root._maxBrightness <= 0)
            return;
        root.percentage = Math.max(0, Math.min(100, Math.round(root._rawBrightness * 100 / root._maxBrightness)));
        root.ready = true;
    }

    // intel_backlight is the only backlight device on this host; if the path
    // ever disappears the widgets fall back to their "?%"/"Unavailable" state.
    FileView {
        id: brightnessView
        path: "/sys/class/backlight/intel_backlight/brightness"
        preload: true
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const raw = parseInt(text().trim());
            if (Number.isFinite(raw) && raw >= 0) {
                root._rawBrightness = raw;
                root.updatePercentage();
            } else {
                root.ready = false;
            }
        }
    }

    FileView {
        id: maxBrightnessView
        path: "/sys/class/backlight/intel_backlight/max_brightness"
        preload: true
        onLoaded: {
            const max = parseInt(text().trim());
            if (Number.isFinite(max) && max > 0) {
                root._maxBrightness = max;
                root.updatePercentage();
            } else {
                root.ready = false;
            }
        }
    }

    Process {
        id: setBrightnessProcess
        command: ["brightnessctl", "--class=backlight", "set", root._requestedPercentage + "%"]

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "") {
                    console.warn("brightnessctl set:", text.trim());
                }
            }
        }
    }

    Timer {
        interval: 100
        running: true
        repeat: true

        onTriggered: {
            if (root._requestedPercentage >= 0 && !setBrightnessProcess.running) {
                setBrightnessProcess.command = ["brightnessctl", "--class=backlight", "set", root._requestedPercentage + "%"];
                root._requestedPercentage = -1;
                setBrightnessProcess.running = true;
            }
        }
    }

    Component.onCompleted: root.refresh()
}
