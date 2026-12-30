import QtQuick
import QtQuick.Layouts
import Quickshell
import "../components"
import "../theme"
import "../services"

// Combined monitoring dashboard (merges the old MonitorPopup + ServerPopup):
// Local tab = live system metrics, storage usage, and the backup state
// contract (docs/backup-monitoring.md); Server tab = the homelab box
// (hosts/server) with connectivity, resources, storage pools and service
// states. Polling is per-tab and gated on this popup being open
// (acquire/release), so the closed dashboard costs nothing and the Local
// tab never spawns ssh polling of the sleeping server. Storage rows that
// need a full disk walk (home / nix store / persist) are cached background
// du scans — the popup shows each number with its measured-at age.
PopupBase {
    id: root

    title: "Monitoring"
    popupId: "monitor"
    popupWidth: 720
    alignment: "right"

    // ── Tab state + per-tab polling ───────────────────────────
    // Only the visible tab's services are acquired. The always-on 30 s
    // ping in ServerStatus is independent of this.
    property string activeTab: "local"
    property string _acquiredTab: ""

    function selectTab(tab: string): void {
        activeTab = tab;
    }

    // Registry alias semantics: same tab → close (toggle off), other
    // tab → switch without closing.
    function toggleTab(tab: string): void {
        if (activeTab === tab)
            closePopup();
        else
            activeTab = tab;
    }

    function _acquire(tab: string): void {
        if (tab === "server") {
            ServerStatus.acquire();
        } else {
            SystemStatus.acquire();
            StorageStatus.acquire();
            BackupStatus.acquire();
        }
    }

    function _release(tab: string): void {
        if (tab === "server") {
            ServerStatus.release();
        } else {
            SystemStatus.release();
            StorageStatus.release();
            BackupStatus.release();
        }
    }

    onOpened: {
        _acquiredTab = activeTab;
        _acquire(activeTab);
    }
    onClosing: {
        if (_acquiredTab !== "")
            _release(_acquiredTab);
        _acquiredTab = "";
    }
    onActiveTabChanged: {
        if (!isOpen || _acquiredTab === activeTab)
            return;
        if (_acquiredTab !== "")
            _release(_acquiredTab);
        _acquiredTab = activeTab;
        _acquire(activeTab);
    }

    // Height follows the ACTIVE tab (the two dashboards differ a lot);
    // 34 = content margins 12+12 + column spacing 10.
    implicitHeight: tabHeader.implicitHeight + (activeTab === "server" ? serverColumn.implicitHeight : localColumn.implicitHeight) + 34

    // Left/Right switch tabs (Up/Down/Enter/Escape belong to PopupKeyController).
    onUnhandledKeyPressed: event => {
        if (event.key === Qt.Key_Left) {
            selectTab("local");
            event.accepted = true;
        } else if (event.key === Qt.Key_Right) {
            selectTab("server");
            event.accepted = true;
        }
    }

    // ── Formatting / coloring helpers ─────────────────────────
    // fmtBytes / fmtAge / fmtDuration / usageColor / tempColor live in
    // services/FormatUtils.qml (shared by both tabs). Domain-specific
    // helpers stay here.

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
        const since = job.last_success_ts ? FormatUtils.fmtAge(now - job.last_success_ts) : "never";
        switch (job.status) {
        case "running":
            return "in progress · started " + (job.started_at ? FormatUtils.fmtAge(now - job.started_at) : "?");
        case "ok":
            return "done · " + FormatUtils.fmtDuration(job.duration_s) + " · last success " + since;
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
        return " · " + FormatUtils.fmtAge((StorageStatus.nowMs - measuredAt) / 1000);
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

        // ── Tab header ──
        RowLayout {
            id: tabHeader
            Layout.fillWidth: true
            spacing: 8

            Button {
                id: localTabButton
                implicitWidth: 90
                implicitHeight: 28
                onClicked: root.selectTab("local")

                StyledText {
                    anchors.centerIn: parent
                    text: "Local"
                    styledBold: root.activeTab === "local"
                    styledColor: root.activeTab === "local" ? Theme.accentColor : localTabButton.isHover ? Theme.accentColor : Theme.overlay1
                }
            }

            Button {
                id: serverTabButton
                implicitWidth: 90
                implicitHeight: 28
                onClicked: root.selectTab("server")

                StyledText {
                    anchors.centerIn: parent
                    text: "Server"
                    styledBold: root.activeTab === "server"
                    styledColor: root.activeTab === "server" ? Theme.accentColor : serverTabButton.isHover ? Theme.accentColor : Theme.overlay1
                }
            }

            Item {
                Layout.fillWidth: true
            }

            // Server reachability mirror (same state as the bar pill dot).
            Icon {
                text: "●"
                accentColor: ServerStatus.online ? Theme.green : ServerStatus.pingedAtS > 0 ? Theme.red : Theme.overlay0
            }
        }

        StackLayout {
            id: stack
            Layout.fillWidth: true
            currentIndex: root.activeTab === "server" ? 1 : 0

            // ══════════ Local tab ══════════
            ColumnLayout {
                id: localColumn
                Layout.fillWidth: true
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
                    fillColor: FormatUtils.usageColor(SystemStatus.cpuPercent / 100)
                }

                MetricRow {
                    icon: ""
                    label: "RAM"
                    ratio: SystemStatus.ramPercent / 100
                    value: SystemStatus.ramPercent >= 0 ? FormatUtils.fmtBytes(SystemStatus.ramUsedBytes) + " / " + FormatUtils.fmtBytes(SystemStatus.ramTotalBytes) : "…"
                    fillColor: FormatUtils.usageColor(SystemStatus.ramPercent / 100)
                }

                MetricRow {
                    visible: SystemStatus.swapTotalBytes > 0
                    icon: ""
                    label: "Swap"
                    ratio: SystemStatus.swapPercent / 100
                    value: FormatUtils.fmtBytes(SystemStatus.swapUsedBytes) + " / " + FormatUtils.fmtBytes(SystemStatus.swapTotalBytes)
                    fillColor: FormatUtils.usageColor(SystemStatus.swapPercent / 100)
                }

                MetricRow {
                    icon: ""
                    label: "dGPU"
                    ratio: SystemStatus.dgpuAvailable ? SystemStatus.dgpuUtilPercent / 100 : -1
                    value: SystemStatus.dgpuAvailable ? Math.round(SystemStatus.dgpuUtilPercent) + "% · " + Math.round(SystemStatus.dgpuTempC) + "°C" : "—"
                    fillColor: FormatUtils.usageColor(SystemStatus.dgpuUtilPercent / 100)
                }

                MetricRow {
                    icon: ""
                    label: "VRAM"
                    ratio: SystemStatus.dgpuMemTotalMb > 0 ? SystemStatus.dgpuMemUsedMb / SystemStatus.dgpuMemTotalMb : -1
                    value: SystemStatus.dgpuAvailable ? Math.round(SystemStatus.dgpuMemUsedMb) + " / " + Math.round(SystemStatus.dgpuMemTotalMb) + " MiB" : "—"
                    fillColor: FormatUtils.usageColor(SystemStatus.dgpuMemTotalMb > 0 ? SystemStatus.dgpuMemUsedMb / SystemStatus.dgpuMemTotalMb : -1)
                }

                MetricRow {
                    icon: ""
                    label: "iGPU"
                    ratio: SystemStatus.igpuBoostMhz > 0 ? SystemStatus.igpuFreqMhz / SystemStatus.igpuBoostMhz : -1
                    value: SystemStatus.igpuFreqMhz >= 0 ? SystemStatus.igpuFreqMhz + " / " + SystemStatus.igpuBoostMhz + " MHz" : "—"
                    fillColor: FormatUtils.usageColor(SystemStatus.igpuBoostMhz > 0 ? SystemStatus.igpuFreqMhz / SystemStatus.igpuBoostMhz : -1)
                }

                MetricRow {
                    icon: ""
                    label: "CPU temp"
                    ratio: SystemStatus.cpuTempC >= 0 ? SystemStatus.cpuTempC / 100 : -1
                    value: SystemStatus.cpuTempC >= 0 ? Math.round(SystemStatus.cpuTempC) + "°C" : "—"
                    fillColor: FormatUtils.tempColor(SystemStatus.cpuTempC)
                }

                MetricRow {
                    icon: ""
                    label: "NVMe temp"
                    ratio: SystemStatus.nvmeTempC >= 0 ? SystemStatus.nvmeTempC / 100 : -1
                    value: SystemStatus.nvmeTempC >= 0 ? Math.round(SystemStatus.nvmeTempC) + "°C" : "—"
                    fillColor: FormatUtils.tempColor(SystemStatus.nvmeTempC)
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
                    value: StorageStatus.diskBytes > 0 ? FormatUtils.fmtBytes(StorageStatus.diskUsed) + " / " + FormatUtils.fmtBytes(StorageStatus.diskBytes) : "…"
                    fillColor: FormatUtils.usageColor(StorageStatus.diskBytes > 0 ? StorageStatus.diskUsed / StorageStatus.diskBytes : -1)
                }

                MetricRow {
                    icon: ""
                    label: "Root tmpfs"
                    ratio: StorageStatus.rootTmpfsBytes > 0 ? StorageStatus.rootTmpfsUsed / StorageStatus.rootTmpfsBytes : -1
                    value: StorageStatus.rootTmpfsBytes > 0 ? FormatUtils.fmtBytes(StorageStatus.rootTmpfsUsed) + " / " + FormatUtils.fmtBytes(StorageStatus.rootTmpfsBytes) : "…"
                    fillColor: FormatUtils.usageColor(StorageStatus.rootTmpfsBytes > 0 ? StorageStatus.rootTmpfsUsed / StorageStatus.rootTmpfsBytes : -1)
                }

                MetricRow {
                    icon: ""
                    label: "Persist"
                    ratio: StorageStatus.persistBytes >= 0 && StorageStatus.diskBytes > 0 ? StorageStatus.persistBytes / StorageStatus.diskBytes : -1
                    value: StorageStatus.persistBytes >= 0 ? FormatUtils.fmtBytes(StorageStatus.persistBytes) + root.scanSuffix(StorageStatus.persistScanning, StorageStatus.persistMeasuredAt) : (StorageStatus.persistScanning ? "measuring…" : "not measured yet")
                    fillColor: FormatUtils.usageColor(StorageStatus.persistBytes >= 0 && StorageStatus.diskBytes > 0 ? StorageStatus.persistBytes / StorageStatus.diskBytes : -1)
                }

                MetricRow {
                    icon: ""
                    label: "Home"
                    ratio: StorageStatus.homeBytes >= 0 && StorageStatus.diskBytes > 0 ? StorageStatus.homeBytes / StorageStatus.diskBytes : -1
                    value: StorageStatus.homeBytes >= 0 ? FormatUtils.fmtBytes(StorageStatus.homeBytes) + root.scanSuffix(StorageStatus.homeScanning, StorageStatus.homeMeasuredAt) : (StorageStatus.homeScanning ? "measuring…" : "not measured yet")
                    fillColor: FormatUtils.usageColor(StorageStatus.homeBytes >= 0 && StorageStatus.diskBytes > 0 ? StorageStatus.homeBytes / StorageStatus.diskBytes : -1)
                }

                MetricRow {
                    icon: ""
                    label: "Nix store"
                    ratio: -1
                    value: StorageStatus.storeLogicalBytes >= 0 ? FormatUtils.fmtBytes(StorageStatus.storeLogicalBytes) + " · " + Math.round(StorageStatus.storePathCount / 1000) + "k paths" : "—"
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
                        text: BackupStatus.freshness.alerting === true ? "freshness check alerting since " + FormatUtils.fmtAge(BackupStatus.polledAtS - (BackupStatus.freshness.last_alert_ts || 0)) : "freshness check: backups fresh"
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

            // ══════════ Server tab ══════════
            ColumnLayout {
                id: serverColumn
                Layout.fillWidth: true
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
                        text: FormatUtils.fmtAge(ServerStatus.pingedAtS - ServerStatus.lastSeenS)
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
                    fillColor: FormatUtils.usageColor(ServerStatus.cores > 0 ? ServerStatus.load1 / ServerStatus.cores : -1)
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
                        fillColor: FormatUtils.usageColor(ServerStatus.cpuPercent / 100)
                    }

                    MetricRow {
                        label: "RAM"
                        ratio: ServerStatus.ramPercent / 100
                        value: ServerStatus.ramPercent >= 0 ? FormatUtils.fmtBytes(ServerStatus.ramUsedBytes) + " / " + FormatUtils.fmtBytes(ServerStatus.ramTotalBytes) : "…"
                        fillColor: FormatUtils.usageColor(ServerStatus.ramPercent / 100)
                    }

                    MetricRow {
                        visible: ServerStatus.swapTotalBytes > 0
                        label: "Swap"
                        ratio: ServerStatus.swapPercent / 100
                        value: FormatUtils.fmtBytes(ServerStatus.swapUsedBytes) + " / " + FormatUtils.fmtBytes(ServerStatus.swapTotalBytes)
                        fillColor: FormatUtils.usageColor(ServerStatus.swapPercent / 100)
                    }

                    MetricRow {
                        label: "CPU temp"
                        ratio: ServerStatus.cpuTempC >= 0 ? ServerStatus.cpuTempC / 100 : -1
                        value: ServerStatus.cpuTempC >= 0 ? Math.round(ServerStatus.cpuTempC) + "°C" : "—"
                        fillColor: FormatUtils.tempColor(ServerStatus.cpuTempC)
                    }

                    MetricRow {
                        label: "NVMe temp"
                        ratio: ServerStatus.nvmeTempC >= 0 ? ServerStatus.nvmeTempC / 100 : -1
                        value: ServerStatus.nvmeTempC >= 0 ? Math.round(ServerStatus.nvmeTempC) + "°C" : "—"
                        fillColor: FormatUtils.tempColor(ServerStatus.nvmeTempC)
                    }

                    MetricRow {
                        label: "GPU"
                        ratio: ServerStatus.gpuAvailable ? ServerStatus.gpuUtilPercent / 100 : -1
                        value: ServerStatus.gpuAvailable ? Math.round(ServerStatus.gpuUtilPercent) + "% · " + Math.round(ServerStatus.gpuTempC) + "°C" : "—"
                        fillColor: FormatUtils.usageColor(ServerStatus.gpuUtilPercent / 100)
                    }

                    MetricRow {
                        label: "VRAM"
                        ratio: ServerStatus.gpuMemTotalMb > 0 ? ServerStatus.gpuMemUsedMb / ServerStatus.gpuMemTotalMb : -1
                        value: ServerStatus.gpuAvailable ? Math.round(ServerStatus.gpuMemUsedMb) + " / " + Math.round(ServerStatus.gpuMemTotalMb) + " MiB" : "—"
                        fillColor: FormatUtils.usageColor(ServerStatus.gpuMemTotalMb > 0 ? ServerStatus.gpuMemUsedMb / ServerStatus.gpuMemTotalMb : -1)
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
                        value: ServerStatus.nvmeBytes > 0 ? FormatUtils.fmtBytes(ServerStatus.nvmeUsed) + " / " + FormatUtils.fmtBytes(ServerStatus.nvmeBytes) : "…"
                        fillColor: FormatUtils.usageColor(ServerStatus.nvmeBytes > 0 ? ServerStatus.nvmeUsed / ServerStatus.nvmeBytes : -1)
                    }

                    MetricRow {
                        label: "HDD pool"
                        ratio: ServerStatus.hddBytes > 0 ? ServerStatus.hddUsed / ServerStatus.hddBytes : -1
                        value: ServerStatus.hddBytes > 0 ? FormatUtils.fmtBytes(ServerStatus.hddUsed) + " / " + FormatUtils.fmtBytes(ServerStatus.hddBytes) : "…"
                        fillColor: FormatUtils.usageColor(ServerStatus.hddBytes > 0 ? ServerStatus.hddUsed / ServerStatus.hddBytes : -1)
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
                        text: "server offline — resources, storage and services need it up. The ping keeps watching; the bar dot flips green the moment it answers."
                        styledColor: Theme.overlay1
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: "ping 192.168.1.49 every 30 s · ssh metrics every 5 s while the Server tab is active · NVMe pool: /data /persist /nix · HDD pool: /media /backup /downloads (btrfs whole-fs numbers)"
                    styledColor: Theme.overlay0
                    styledSize: 12
                }
            }
        }
    }
}
