import QtQuick
import QtQuick.Layouts
import "../components"
import "../theme"
import "../services"

// Server dashboard: the homelab box (hosts/server) as a remote companion
// to the local MonitorPopup. Connectivity rows come from the always-on
// ping in services/ServerStatus.qml; resources, storage pools and service
// states are one ssh round-trip per tick, polled only while this popup is
// open (acquire/release, like MonitorPopup). Offline is a normal state —
// the server sleeps between backup windows — so it gets an explicit
// offline view instead of a wall of stale numbers.
PopupBase {
    id: root

    title: "Server"
    popupId: "server"
    popupWidth: 640
    alignment: "right"

    implicitHeight: contentColumn.implicitHeight + 24

    onOpened: {
        ServerStatus.acquire();
    }
    onClosing: {
        ServerStatus.release();
    }

    // ── Formatting / coloring helpers ─────────────────────────
    function fmtBytes(b: real): string {
        if (!(b >= 0))
            return "…";
        const g = 1024 * 1024 * 1024;
        if (b >= g * 1024)
            return (b / (g * 1024)).toFixed(1) + " TB";
        if (b >= g)
            return (b / g).toFixed(1) + " GB";
        if (b >= g / 1024)
            return (b / (g / 1024)).toFixed(1) + " MB";
        return Math.round(b / 1024) + " KiB";
    }

    function fmtAge(s: real): string {
        if (!(s >= 0))
            return "never";
        if (s < 60)
            return Math.floor(s) + "s ago";
        if (s < 3600)
            return Math.floor(s / 60) + " min ago";
        if (s < 86400)
            return Math.floor(s / 3600) + " h ago";
        return Math.floor(s / 86400) + " d ago";
    }

    function fmtUptime(s: real): string {
        if (!(s > 0))
            return "—";
        const d = Math.floor(s / 86400);
        const h = Math.floor((s % 86400) / 3600);
        const m = Math.floor((s % 3600) / 60);
        if (d > 0)
            return d + "d " + h + "h";
        if (h > 0)
            return h + "h " + m + "m";
        return m + "m";
    }

    function usageColor(ratio: real): color {
        return ratio >= 0.85 ? Theme.red : ratio >= 0.6 ? Theme.yellow : Theme.teal;
    }

    function tempColor(c: real): color {
        if (!(c >= 0))
            return Theme.overlay0;
        return c >= 90 ? Theme.red : c >= 70 ? Theme.peach : c >= 55 ? Theme.yellow : Theme.green;
    }

    function svcColor(state: string): color {
        if (state === "active")
            return Theme.green;
        if (state === "failed")
            return Theme.red;
        if (state === "activating" || state === "reloading")
            return Theme.teal;
        return Theme.overlay0;
    }

    content: ColumnLayout {
        id: contentColumn
        anchors {
            fill: parent
            margins: 12
        }
        spacing: 10

        // ═══ Connectivity (ping — alive whenever the bar is) ═══
        StyledText {
            text: "CONNECTIVITY"
            styledColor: Theme.accentColor
            styledBold: true
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Icon {
                text: "●"
                accentColor: ServerStatus.online ? Theme.green : Theme.red
            }

            StyledText {
                text: "Ping 192.168.1.49"
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                text: ServerStatus.online ? ServerStatus.latencyMs.toFixed(1) + " ms" : "no answer"
                styledColor: ServerStatus.online ? Theme.green : Theme.red
            }
        }

        RowLayout {
            visible: !ServerStatus.online && ServerStatus.lastSeenS > 0
            Layout.fillWidth: true
            spacing: 8

            Icon {
                text: "●"
                accentColor: Theme.overlay0
            }

            StyledText {
                text: "Last seen"
                styledColor: Theme.overlay1
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                text: root.fmtAge(ServerStatus.pingedAtS - ServerStatus.lastSeenS)
                styledColor: Theme.overlay1
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Icon {
                text: "●"
                accentColor: ServerStatus.sshOk ? Theme.green : Theme.red
            }

            StyledText {
                text: "SSH (metrics)"
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                text: ServerStatus.sshOk ? "ok" : "no"
                styledColor: ServerStatus.sshOk ? Theme.green : Theme.red
            }
        }

        RowLayout {
            visible: ServerStatus.sshOk
            Layout.fillWidth: true
            spacing: 8

            Icon {
                text: "●"
                accentColor: ServerStatus.resticPortOk ? Theme.green : Theme.red
            }

            StyledText {
                text: "Backup REST :8200"
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                text: ServerStatus.resticPortOk ? "listening" : "down"
                styledColor: ServerStatus.resticPortOk ? Theme.green : Theme.red
            }
        }

        MetricRow {
            label: "Uptime"
            ratio: -1
            value: ServerStatus.sshOk ? root.fmtUptime(ServerStatus.uptimeS) : "—"
        }

        MetricRow {
            label: "Load"
            ratio: ServerStatus.cores > 0 && isFinite(ServerStatus.load1) ? ServerStatus.load1 / ServerStatus.cores : -1
            value: ServerStatus.sshOk && isFinite(ServerStatus.load1) ? ServerStatus.load1.toFixed(2) + " · " + ServerStatus.load5.toFixed(2) : "—"
            fillColor: root.usageColor(ServerStatus.cores > 0 ? ServerStatus.load1 / ServerStatus.cores : -1)
        }

        // ═══ Remote sections (need the ssh metrics source alive) ═══
        ColumnLayout {
            visible: ServerStatus.sshOk
            Layout.fillWidth: true
            spacing: 10

            // ═══ Resources ═══
            StyledText {
                text: "RESOURCES"
                styledColor: Theme.accentColor
                styledBold: true
            }

            MetricRow {
                label: "CPU"
                ratio: ServerStatus.cpuPercent / 100
                value: ServerStatus.cpuPercent >= 0 ? Math.round(ServerStatus.cpuPercent) + "%" : "…"
                fillColor: root.usageColor(ServerStatus.cpuPercent / 100)
            }

            MetricRow {
                label: "RAM"
                ratio: ServerStatus.ramPercent / 100
                value: ServerStatus.ramPercent >= 0 ? root.fmtBytes(ServerStatus.ramUsedBytes) + " / " + root.fmtBytes(ServerStatus.ramTotalBytes) : "…"
                fillColor: root.usageColor(ServerStatus.ramPercent / 100)
            }

            MetricRow {
                visible: ServerStatus.swapTotalBytes > 0
                label: "Swap"
                ratio: ServerStatus.swapPercent / 100
                value: root.fmtBytes(ServerStatus.swapUsedBytes) + " / " + root.fmtBytes(ServerStatus.swapTotalBytes)
                fillColor: root.usageColor(ServerStatus.swapPercent / 100)
            }

            MetricRow {
                label: "CPU temp"
                ratio: ServerStatus.cpuTempC >= 0 ? ServerStatus.cpuTempC / 100 : -1
                value: ServerStatus.cpuTempC >= 0 ? Math.round(ServerStatus.cpuTempC) + "°C" : "—"
                fillColor: root.tempColor(ServerStatus.cpuTempC)
            }

            MetricRow {
                label: "NVMe temp"
                ratio: ServerStatus.nvmeTempC >= 0 ? ServerStatus.nvmeTempC / 100 : -1
                value: ServerStatus.nvmeTempC >= 0 ? Math.round(ServerStatus.nvmeTempC) + "°C" : "—"
                fillColor: root.tempColor(ServerStatus.nvmeTempC)
            }

            MetricRow {
                label: "GPU"
                ratio: ServerStatus.gpuAvailable ? ServerStatus.gpuUtilPercent / 100 : -1
                value: ServerStatus.gpuAvailable ? Math.round(ServerStatus.gpuUtilPercent) + "% · " + Math.round(ServerStatus.gpuTempC) + "°C" : "—"
                fillColor: root.usageColor(ServerStatus.gpuUtilPercent / 100)
            }

            MetricRow {
                label: "VRAM"
                ratio: ServerStatus.gpuMemTotalMb > 0 ? ServerStatus.gpuMemUsedMb / ServerStatus.gpuMemTotalMb : -1
                value: ServerStatus.gpuAvailable ? Math.round(ServerStatus.gpuMemUsedMb) + " / " + Math.round(ServerStatus.gpuMemTotalMb) + " MiB" : "—"
                fillColor: root.usageColor(ServerStatus.gpuMemTotalMb > 0 ? ServerStatus.gpuMemUsedMb / ServerStatus.gpuMemTotalMb : -1)
            }

            // ═══ Storage ═══
            StyledText {
                text: "STORAGE"
                styledColor: Theme.accentColor
                styledBold: true
            }

            MetricRow {
                label: "NVMe pool"
                ratio: ServerStatus.nvmeBytes > 0 ? ServerStatus.nvmeUsed / ServerStatus.nvmeBytes : -1
                value: ServerStatus.nvmeBytes > 0 ? root.fmtBytes(ServerStatus.nvmeUsed) + " / " + root.fmtBytes(ServerStatus.nvmeBytes) : "…"
                fillColor: root.usageColor(ServerStatus.nvmeBytes > 0 ? ServerStatus.nvmeUsed / ServerStatus.nvmeBytes : -1)
            }

            MetricRow {
                label: "HDD pool"
                ratio: ServerStatus.hddBytes > 0 ? ServerStatus.hddUsed / ServerStatus.hddBytes : -1
                value: ServerStatus.hddBytes > 0 ? root.fmtBytes(ServerStatus.hddUsed) + " / " + root.fmtBytes(ServerStatus.hddBytes) : "…"
                fillColor: root.usageColor(ServerStatus.hddBytes > 0 ? ServerStatus.hddUsed / ServerStatus.hddBytes : -1)
            }

            // ═══ Services ═══
            StyledText {
                text: "SERVICES"
                styledColor: Theme.accentColor
                styledBold: true
            }

            Repeater {
                model: ServerStatus.serviceNames

                RowLayout {
                    id: svcRow
                    Layout.fillWidth: true
                    spacing: 8

                    // Positional match against the ssh probe's is-active
                    // list; "" = no state parsed (yet).
                    readonly property string svcState: index < ServerStatus.servicesStates.length ? ServerStatus.servicesStates[index] : ""

                    Icon {
                        text: "●"
                        accentColor: root.svcColor(svcRow.svcState)
                    }

                    StyledText {
                        text: modelData
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    StyledText {
                        text: svcRow.svcState === "" ? "…" : svcRow.svcState
                        styledColor: root.svcColor(svcRow.svcState)
                    }
                }
            }
        }

        // ═══ Offline view ═══
        RowLayout {
            visible: !ServerStatus.sshOk
            Layout.fillWidth: true
            spacing: 8

            Icon {
                text: "●"
                accentColor: Theme.red
            }

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: "server offline — resources, storage and services need it up. The ping keeps watching; the bar pill flips green the moment it answers."
                styledColor: Theme.overlay1
            }
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: "ping 192.168.1.49 every 30 s · ssh metrics every 5 s while this popup is open · NVMe pool: /data /persist /nix · HDD pool: /media /backup /downloads (btrfs whole-fs numbers)"
            styledColor: Theme.overlay0
            styledSize: 12
        }
    }
}
