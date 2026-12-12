pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Homelab server status (hosts/server, the box the laptop's backups ride
// on — reachable as the ssh alias `server`, IP 192.168.1.49 like the
// networking.hosts entry in core-desktop.nix). Two probes, two
// lifecycles:
//
// - Reachability: one ICMP ping every 30 s for the whole session — the
//   bar pill shows it on every monitor, so this is the singleton's one
//   fixed cost. Offline is a normal state here, not an alarm: the server
//   sleeps between backup windows (docs/backup-monitoring.md).
// - Metrics: one ssh round-trip per 5 s tick, consumer-gated exactly
//   like SystemStatus — the server popup acquires on open, nothing runs
//   while it is closed. Non-interactive ssh over the `server` alias
//   (key-based, the same path the zsh hermes-tui alias uses) runs one
//   bash script server-side that emits every number the dashboard
//   shows. Nothing it reads needs root: /proc, /sys, df,
//   `systemctl is-active` and nvidia-smi are world-readable on the box.
Singleton {
    id: root

    // ── Reachability (always on) ───────────────────────────────
    property bool online: false
    property real latencyMs: -1
    property real lastSeenS: 0
    property real pingedAtS: 0

    Component.onCompleted: pingTimer.start()

    Timer {
        id: pingTimer
        interval: 30000
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!pingQuery.running)
                pingQuery.running = true;
        }
    }

    Process {
        id: pingQuery
        // `|| true`: a lost packet is a state to parse, not a crash.
        command: ["bash", "-c", "ping -c1 -W2 192.168.1.49 2>/dev/null || true"]
        stdout: StdioCollector {
            onStreamFinished: root.parsePing(text)
        }
    }

    function parsePing(text: string): void {
        pingedAtS = Math.floor(Date.now() / 1000);
        const m = text.match(/time=([0-9.]+) ?ms/);
        if (m) {
            online = true;
            latencyMs = Number(m[1]);
            lastSeenS = pingedAtS;
        } else {
            online = false;
            latencyMs = -1;
        }
    }

    // ── Metrics (consumer-gated; the popup holds the service) ──
    property int _consumers: 0

    function acquire(): void {
        _consumers += 1;
        if (_consumers > 1)
            return;
        metricsTimer.restart();
        _pollMetrics();
    }

    function release(): void {
        _consumers = Math.max(0, _consumers - 1);
        if (_consumers === 0)
            metricsTimer.stop();
    }

    Timer {
        id: metricsTimer
        interval: 5000
        repeat: true
        onTriggered: root._pollMetrics()
    }

    function _pollMetrics(): void {
        if (!metricsQuery.running)
            metricsQuery.running = true;
        // Fresh latency for the popup's connectivity rows.
        if (!pingQuery.running)
            pingQuery.running = true;
    }

    // ── Public state (−1 / NaN = no sample yet) ────────────────
    property bool sshOk: false
    property real polledAtS: 0
    property real cpuPercent: -1
    property real ramPercent: -1
    property real ramUsedBytes: NaN
    property real ramTotalBytes: NaN
    property real swapPercent: -1
    property real swapUsedBytes: NaN
    property real swapTotalBytes: NaN
    property real cpuTempC: NaN // k10temp Tctl (Ryzen)
    property real nvmeTempC: NaN
    property real uptimeS: -1
    property real load1: NaN
    property real load5: NaN
    property real cores: -1
    property bool gpuAvailable: false
    property real gpuUtilPercent: -1
    property real gpuMemUsedMb: NaN
    property real gpuMemTotalMb: NaN
    property real gpuTempC: NaN
    property real nvmeBytes: 0
    property real nvmeUsed: 0
    property real hddBytes: 0
    property real hddUsed: 0
    property bool resticPortOk: false
    property var servicesStates: []

    // Must stay in the same order as the `systemctl is-active` line in
    // metricsQuery below — states are parsed positionally.
    readonly property var serviceNames: [
        "restic-rest-server",
        "caddy",
        "blocky",
        "authelia",
        "jellyfin",
        "immich-server",
        "paperless",
        "home-assistant",
        "grafana",
        "prometheus",
        "podman-llama"
    ]

    Process {
        id: metricsQuery
        // One ssh, one marker per fact. The cpu delta needs two
        // /proc/stat samples 1 s apart, so an open popup gets a real
        // CPU number on the very first tick instead of a "…" until the
        // next one.
        command: ["bash", "-c", `ssh -o ConnectTimeout=4 -o BatchMode=yes -o StrictHostKeyChecking=accept-new server bash -s <<'REMOTE'
echo cpu1 $(head -n 1 /proc/stat)
sleep 1
echo cpu2 $(head -n 1 /proc/stat)
grep -E "^(MemTotal|MemAvailable|SwapTotal|SwapFree):" /proc/meminfo
echo cores $(nproc)
echo load $(cut -d" " -f1,2 /proc/loadavg)
echo uptime $(cut -d" " -f1 /proc/uptime)
for d in /sys/class/hwmon/hwmon*; do
  n=$(cat $d/name 2>/dev/null)
  case $n in
    k10temp) echo cputemp $(cat $d/temp1_input 2>/dev/null) ;;
    nvme) echo nvmetemp $(cat $d/temp1_input 2>/dev/null) ;;
  esac
done
for p in /data /backup; do
  set -- $(df -B1 --output=size,used $p | tail -n 1)
  echo fs $p $1 $2
done
echo gpu $(nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits 2>/dev/null)
systemctl is-active restic-rest-server caddy blocky authelia jellyfin immich-server paperless home-assistant grafana prometheus podman-llama 2>/dev/null | while read st; do echo svc $st; done
echo resticport $(timeout 3 bash -c "</dev/tcp/127.0.0.1/8200" 2>/dev/null && echo ok || echo down)
REMOTE`]
        stdout: StdioCollector {
            onStreamFinished: root.parseMetrics(text)
        }
    }

    function _num(s): real {
        return s === undefined || s === "" ? NaN : Number(s);
    }

    // busy/total of one `cpu1 cpu 47315 0 …` line (fields after the marker).
    function _cpuStat(p): var {
        const v = p.slice(2).map(Number);
        if (v.length < 8 || v.some(x => !isFinite(x)))
            return null;
        let total = 0;
        for (let j = 0; j < 8; j++)
            total += v[j];
        return {
            busy: total - v[3] - v[4],
            total: total
        };
    }

    function parseMetrics(text: string): void {
        // No output = ssh got no answer (box off, or away from home):
        // keep the last numbers but mark the source dead, so the popup
        // flips to its offline view.
        if (text.indexOf("cpu1 ") !== 0) {
            sshOk = false;
            return;
        }
        sshOk = true;
        polledAtS = Math.floor(Date.now() / 1000);

        let memTotal = 0;
        let memAvail = 0;
        let swapTotal = 0;
        let swapFree = 0;
        let cpu1 = null;
        let cpu2 = null;
        const svc = [];
        const lines = text.split("\n");
        for (let i = 0; i < lines.length; i++) {
            const p = lines[i].trim().split(/\s+/);
            if (p.length < 2)
                continue;
            if (p[0] === "cpu1") {
                cpu1 = p;
            } else if (p[0] === "cpu2") {
                cpu2 = p;
            } else if (p[0] === "MemTotal:") {
                memTotal = Number(p[1]);
            } else if (p[0] === "MemAvailable:") {
                memAvail = Number(p[1]);
            } else if (p[0] === "SwapTotal:") {
                swapTotal = Number(p[1]);
            } else if (p[0] === "SwapFree:") {
                swapFree = Number(p[1]);
            } else if (p[0] === "cores") {
                cores = _num(p[1]);
            } else if (p[0] === "load") {
                load1 = _num(p[1]);
                load5 = _num(p[2]);
            } else if (p[0] === "uptime") {
                uptimeS = _num(p[1]);
            } else if (p[0] === "cputemp") {
                cpuTempC = _num(p[1]) / 1000;
            } else if (p[0] === "nvmetemp") {
                nvmeTempC = _num(p[1]) / 1000;
            } else if (p[0] === "fs") {
                const size = Number(p[2]);
                const used = Number(p[3]);
                if (isFinite(size) && isFinite(used)) {
                    if (p[1] === "/data") {
                        nvmeBytes = size;
                        nvmeUsed = used;
                    } else if (p[1] === "/backup") {
                        hddBytes = size;
                        hddUsed = used;
                    }
                }
            } else if (p[0] === "gpu") {
                const g = p.slice(1).join(" ").split(",");
                if (g.length >= 4) {
                    gpuUtilPercent = _num(g[0].trim());
                    gpuMemUsedMb = _num(g[1].trim());
                    gpuMemTotalMb = _num(g[2].trim());
                    gpuTempC = _num(g[3].trim());
                    gpuAvailable = isFinite(gpuUtilPercent) && isFinite(gpuTempC);
                }
            } else if (p[0] === "svc") {
                svc.push(p[1]);
            } else if (p[0] === "resticport") {
                resticPortOk = p[1] === "ok";
            }
        }

        const s1 = _cpuStat(cpu1);
        const s2 = _cpuStat(cpu2);
        if (s1 !== null && s2 !== null && s2.total > s1.total)
            cpuPercent = Math.round(1000 * (s2.busy - s1.busy) / (s2.total - s1.total)) / 10;
        if (memTotal > 0) {
            ramTotalBytes = memTotal * 1024;
            ramUsedBytes = (memTotal - memAvail) * 1024;
            ramPercent = Math.round(1000 * (memTotal - memAvail) / memTotal) / 10;
        }
        swapTotalBytes = swapTotal * 1024;
        swapUsedBytes = (swapTotal - swapFree) * 1024;
        swapPercent = swapTotal > 0 ? Math.round(1000 * (swapTotal - swapFree) / swapTotal) / 10 : 0;
        servicesStates = svc;
    }
}
