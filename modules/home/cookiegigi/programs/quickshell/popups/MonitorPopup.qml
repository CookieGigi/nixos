import QtQuick
import QtQuick.Layouts
import Quickshell
import "../components"
import "../theme"
import "../services"

// Monitoring dashboard: live system metrics, storage usage, and the backup
// state contract (docs/backup-monitoring.md). Polling lives in the
// services and is gated on this popup being open (acquire/release), so the
// closed dashboard costs nothing. Storage rows that need a full disk walk
// (home / nix store / persist) are cached background du scans — the popup
// shows each number with its measured-at age.
PopupBase {
    id: root

    title: "Monitor"
    popupId: "monitor"
    popupWidth: 720
    alignment: "right"

    implicitHeight: contentColumn.implicitHeight + 24

    onOpened: {
        SystemStatus.acquire();
        StorageStatus.acquire();
        BackupStatus.acquire();
    }
    onClosing: {
        SystemStatus.release();
        StorageStatus.release();
        BackupStatus.release();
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

    function fmtDuration(s: real): string {
        if (!(s > 0))
            return "";
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        return h > 0 ? h + "h " + m + "m" : m + "m";
    }

    function usageColor(ratio: real): color {
        return ratio >= 0.85 ? Theme.red : ratio >= 0.6 ? Theme.yellow : Theme.teal;
    }

    function tempColor(c: real): color {
        if (!(c >= 0))
            return Theme.overlay0;
        return c >= 90 ? Theme.red : c >= 70 ? Theme.peach : c >= 55 ? Theme.yellow : Theme.green;
    }

    function jobStatusColor(status: string): color {
        switch (status) {
        case "ok":
            return Theme.green;
        case "warn":
            return Theme.yellow;
        case "running":
            return Theme.teal;
        case "fail":
            return Theme.red;
        case "waiting":
            return Theme.peach;
        default:
            return Theme.overlay0;
        }
    }

    function jobStatusIcon(status: string): string {
        switch (status) {
        case "ok":
            return "";
        case "warn":
            return "";
        case "running":
            return "";
        case "fail":
            return "";
        case "waiting":
            return "";
        default:
            return "?";
        }
    }

    function jobStatusText(job: var): string {
        if (!job.status)
            return "no backup state recorded yet";
        const now = BackupStatus.polledAtS;
        const since = job.last_success_ts ? fmtAge(now - job.last_success_ts) : "never";
        switch (job.status) {
        case "running":
            return "in progress · started " + (job.started_at ? fmtAge(now - job.started_at) : "?");
        case "ok":
            return "done · " + fmtDuration(job.duration_s) + " · last success " + since;
        case "warn":
            return "done with warnings · last success " + since;
        case "fail":
            return (job.consecutive_failures || 0) + " consecutive failures · last success " + since;
        case "waiting":
            return "waiting for server (away) · last success " + since;
        default:
            return job.status;
        }
    }

    // Age suffix for cached du values ("· 5 min ago" / "· measuring…").
    function scanSuffix(scanning: bool, measuredAt: real): string {
        if (scanning)
            return " · measuring…";
        return " · " + fmtAge((StorageStatus.nowMs - measuredAt) / 1000);
    }

    content: ColumnLayout {
        id: contentColumn
        anchors {
            fill: parent
            margins: 12
        }
        spacing: 10

        // ═══ Resources ═══
        StyledText {
            text: "RESOURCES"
            styledColor: Theme.accentColor
            styledBold: true
        }

        // Full-width rows (like the storage section): a 2-column grid left
        // only ~54px of bar per cell and reflowed the pairing whenever the
        // swap row hid itself (this machine has no swap), scrambling
        // which metrics shared a row. Single column keeps every bar the
        // same width and a hidden row just disappears.
        MetricRow {
            icon: ""
            label: "CPU"
            ratio: SystemStatus.cpuPercent / 100
            value: SystemStatus.cpuPercent >= 0 ? Math.round(SystemStatus.cpuPercent) + "%" : "…"
            fillColor: root.usageColor(SystemStatus.cpuPercent / 100)
        }

        MetricRow {
            icon: ""
            label: "RAM"
            ratio: SystemStatus.ramPercent / 100
            value: SystemStatus.ramPercent >= 0 ? root.fmtBytes(SystemStatus.ramUsedBytes) + " / " + root.fmtBytes(SystemStatus.ramTotalBytes) : "…"
            fillColor: root.usageColor(SystemStatus.ramPercent / 100)
        }

        MetricRow {
            visible: SystemStatus.swapTotalBytes > 0
            icon: ""
            label: "Swap"
            ratio: SystemStatus.swapPercent / 100
            value: root.fmtBytes(SystemStatus.swapUsedBytes) + " / " + root.fmtBytes(SystemStatus.swapTotalBytes)
            fillColor: root.usageColor(SystemStatus.swapPercent / 100)
        }

        MetricRow {
            icon: ""
            label: "dGPU"
            ratio: SystemStatus.dgpuAvailable ? SystemStatus.dgpuUtilPercent / 100 : -1
            value: SystemStatus.dgpuAvailable ? Math.round(SystemStatus.dgpuUtilPercent) + "% · " + Math.round(SystemStatus.dgpuTempC) + "°C" : "—"
            fillColor: root.usageColor(SystemStatus.dgpuUtilPercent / 100)
        }

        MetricRow {
            icon: ""
            label: "VRAM"
            ratio: SystemStatus.dgpuMemTotalMb > 0 ? SystemStatus.dgpuMemUsedMb / SystemStatus.dgpuMemTotalMb : -1
            value: SystemStatus.dgpuAvailable ? Math.round(SystemStatus.dgpuMemUsedMb) + " / " + Math.round(SystemStatus.dgpuMemTotalMb) + " MiB" : "—"
            fillColor: root.usageColor(SystemStatus.dgpuMemTotalMb > 0 ? SystemStatus.dgpuMemUsedMb / SystemStatus.dgpuMemTotalMb : -1)
        }

        MetricRow {
            icon: ""
            label: "iGPU"
            ratio: SystemStatus.igpuBoostMhz > 0 ? SystemStatus.igpuFreqMhz / SystemStatus.igpuBoostMhz : -1
            value: SystemStatus.igpuFreqMhz >= 0 ? SystemStatus.igpuFreqMhz + " / " + SystemStatus.igpuBoostMhz + " MHz" : "—"
            fillColor: root.usageColor(SystemStatus.igpuBoostMhz > 0 ? SystemStatus.igpuFreqMhz / SystemStatus.igpuBoostMhz : -1)
        }

        MetricRow {
            icon: ""
            label: "CPU temp"
            ratio: SystemStatus.cpuTempC >= 0 ? SystemStatus.cpuTempC / 100 : -1
            value: SystemStatus.cpuTempC >= 0 ? Math.round(SystemStatus.cpuTempC) + "°C" : "—"
            fillColor: root.tempColor(SystemStatus.cpuTempC)
        }

        MetricRow {
            icon: ""
            label: "NVMe temp"
            ratio: SystemStatus.nvmeTempC >= 0 ? SystemStatus.nvmeTempC / 100 : -1
            value: SystemStatus.nvmeTempC >= 0 ? Math.round(SystemStatus.nvmeTempC) + "°C" : "—"
            fillColor: root.tempColor(SystemStatus.nvmeTempC)
        }

        MetricRow {
            icon: ""
            label: "Fan CPU"
            ratio: -1
            value: SystemStatus.fan1Rpm >= 0 ? SystemStatus.fan1Rpm + " RPM" : "—"
        }

        MetricRow {
            icon: ""
            label: "Fan GPU"
            ratio: -1
            value: SystemStatus.fan2Rpm >= 0 ? SystemStatus.fan2Rpm + " RPM" : "—"
        }

        // ═══ Storage ═══
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                text: "STORAGE"
                styledColor: Theme.accentColor
                styledBold: true
            }

            Item {
                Layout.fillWidth: true
            }

            // Force a rescan of the du-measured trees (small ones first).
            Item {
                implicitWidth: refreshIcon.implicitWidth
                implicitHeight: refreshIcon.implicitHeight

                Icon {
                    id: refreshIcon
                    anchors.fill: parent
                    text: ""
                    accentColor: refreshMouse.containsMouse ? Theme.accentColor : Theme.overlay1
                }

                MouseArea {
                    id: refreshMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: StorageStatus.refreshScans(true)
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: "disk / tmpfs / nix store rows are live; home / persist are background scans (bars show share of the disk). nix store size is logical (from the nix db) — hardlinked files count once per path"
            styledColor: Theme.overlay0
            styledSize: 12
        }

        MetricRow {
            icon: ""
            label: "Disk (btrfs)"
            ratio: StorageStatus.diskBytes > 0 ? StorageStatus.diskUsed / StorageStatus.diskBytes : -1
            value: StorageStatus.diskBytes > 0 ? root.fmtBytes(StorageStatus.diskUsed) + " / " + root.fmtBytes(StorageStatus.diskBytes) : "…"
            fillColor: root.usageColor(StorageStatus.diskBytes > 0 ? StorageStatus.diskUsed / StorageStatus.diskBytes : -1)
        }

        MetricRow {
            icon: ""
            label: "Root tmpfs"
            ratio: StorageStatus.rootTmpfsBytes > 0 ? StorageStatus.rootTmpfsUsed / StorageStatus.rootTmpfsBytes : -1
            value: StorageStatus.rootTmpfsBytes > 0 ? root.fmtBytes(StorageStatus.rootTmpfsUsed) + " / " + root.fmtBytes(StorageStatus.rootTmpfsBytes) : "…"
            fillColor: root.usageColor(StorageStatus.rootTmpfsBytes > 0 ? StorageStatus.rootTmpfsUsed / StorageStatus.rootTmpfsBytes : -1)
        }

        MetricRow {
            icon: ""
            label: "Persist"
            ratio: StorageStatus.persistBytes >= 0 && StorageStatus.diskBytes > 0 ? StorageStatus.persistBytes / StorageStatus.diskBytes : -1
            value: StorageStatus.persistBytes >= 0 ? root.fmtBytes(StorageStatus.persistBytes) + root.scanSuffix(StorageStatus.persistScanning, StorageStatus.persistMeasuredAt) : (StorageStatus.persistScanning ? "measuring…" : "not measured yet")
            fillColor: root.usageColor(StorageStatus.persistBytes >= 0 && StorageStatus.diskBytes > 0 ? StorageStatus.persistBytes / StorageStatus.diskBytes : -1)
        }

        MetricRow {
            icon: ""
            label: "Home"
            ratio: StorageStatus.homeBytes >= 0 && StorageStatus.diskBytes > 0 ? StorageStatus.homeBytes / StorageStatus.diskBytes : -1
            value: StorageStatus.homeBytes >= 0 ? root.fmtBytes(StorageStatus.homeBytes) + root.scanSuffix(StorageStatus.homeScanning, StorageStatus.homeMeasuredAt) : (StorageStatus.homeScanning ? "measuring…" : "not measured yet")
            fillColor: root.usageColor(StorageStatus.homeBytes >= 0 && StorageStatus.diskBytes > 0 ? StorageStatus.homeBytes / StorageStatus.diskBytes : -1)
        }

        MetricRow {
            icon: ""
            label: "Nix store"
            ratio: -1
            value: StorageStatus.storeLogicalBytes >= 0 ? root.fmtBytes(StorageStatus.storeLogicalBytes) + " · " + Math.round(StorageStatus.storePathCount / 1000) + "k paths" : "—"
        }

        // ═══ Backup ═══
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                text: "BACKUP"
                styledColor: Theme.accentColor
                styledBold: true
            }

            Item {
                Layout.fillWidth: true
            }

            Button {
                id: backupButton

                implicitWidth: 110
                implicitHeight: 30
                enabled: BackupStatus.restic.status !== "running"
                opacity: enabled ? 1.0 : 0.5
                onClicked: Quickshell.execDetached(["systemctl", "--user", "start", "--no-block", "restic-backup.service"])

                StyledText {
                    anchors.centerIn: parent
                    text: backupButton.enabled ? "Run file sync" : "Running…"
                    styledColor: !backupButton.enabled ? Theme.overlay0 : backupButton.isHover ? Theme.accentColor : Theme.text
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Icon {
                    text: root.jobStatusIcon(BackupStatus.restic.status)
                    accentColor: root.jobStatusColor(BackupStatus.restic.status)
                }

                StyledText {
                    text: "File sync"
                    styledBold: true
                }

                Item {
                    Layout.fillWidth: true
                }

                StyledText {
                    text: root.jobStatusText(BackupStatus.restic)
                    styledColor: root.jobStatusColor(BackupStatus.restic.status)
                }
            }

            StyledText {
                visible: !!BackupStatus.restic.last_error || (BackupStatus.restic.consecutive_failures || 0) > 0
                Layout.fillWidth: true
                Layout.leftMargin: 22
                wrapMode: Text.Wrap
                styledColor: Theme.maroon
                text: "last error: " + (BackupStatus.restic.last_error || "unit failed (see journal)") + " · " + (BackupStatus.restic.consecutive_failures || 0) + " in a row"
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Icon {
                    text: root.jobStatusIcon(BackupStatus.mail.status)
                    accentColor: root.jobStatusColor(BackupStatus.mail.status)
                }

                StyledText {
                    text: "Mail + profile"
                    styledBold: true
                }

                Item {
                    Layout.fillWidth: true
                }

                StyledText {
                    text: root.jobStatusText(BackupStatus.mail)
                    styledColor: root.jobStatusColor(BackupStatus.mail.status)
                }
            }

            StyledText {
                visible: !!BackupStatus.mail.last_error || (BackupStatus.mail.consecutive_failures || 0) > 0
                Layout.fillWidth: true
                Layout.leftMargin: 22
                wrapMode: Text.Wrap
                styledColor: Theme.maroon
                text: "last error: " + (BackupStatus.mail.last_error || "unit failed (see journal)") + " · " + (BackupStatus.mail.consecutive_failures || 0) + " in a row"
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Icon {
                text: BackupStatus.freshness.alerting === true ? "" : ""
                accentColor: BackupStatus.freshness.alerting === true ? Theme.red : Theme.green
            }

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: BackupStatus.freshness.alerting === true ? "freshness check alerting since " + root.fmtAge(BackupStatus.polledAtS - (BackupStatus.freshness.last_alert_ts || 0)) : "freshness check: backups fresh"
                styledColor: BackupStatus.freshness.alerting === true ? Theme.red : Theme.overlay1
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: "state: ~/.local/state/backup-monitor · written by backup.nix, read-only here"
            styledColor: Theme.overlay0
            styledSize: 12
        }
    }
}
