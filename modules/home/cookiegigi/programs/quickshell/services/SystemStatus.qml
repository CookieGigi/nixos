pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Live system metrics for the monitor popup: CPU, RAM, swap, temperatures,
// fans and both GPUs, read from /proc and /sys with one bash per tick.
// hwmon indices move between boots, so sensors are discovered by driver
// name (coretemp / nvme / dell_smm), never by number.
//
// Polling is consumer-gated: the popup calls acquire() on open and
// release() on close — nothing runs while nobody is looking. The NVIDIA
// query sits on a slower timer on purpose: nvidia-smi briefly powers the
// dGPU up, so it must not be poked at CPU-poll speed. There is no iGPU
// load sensor on this hardware; the i915 current/boost GT frequency is
// the honest proxy.
Singleton {
    id: root

    // ── Consumer gating ───────────────────────────────────────
    property int _consumers: 0

    function acquire(): void {
        _consumers += 1;
        if (_consumers > 1)
            return;
        sysTimer.restart();
        gpuTimer.restart();
        _poll();
    }

    function release(): void {
        _consumers = Math.max(0, _consumers - 1);
        if (_consumers === 0) {
            sysTimer.stop();
            gpuTimer.stop();
        }
    }

    function _poll(): void {
        if (!sysQuery.running)
            sysQuery.running = true;
        if (!gpuQuery.running)
            gpuQuery.running = true;
    }

    // ── Public state (−1 / NaN = no sample yet) ───────────────
    property real cpuPercent: -1
    property real ramPercent: -1
    property real ramUsedBytes: NaN
    property real ramTotalBytes: NaN
    property real swapPercent: -1
    property real swapUsedBytes: NaN
    property real swapTotalBytes: NaN
    property real cpuTempC: NaN // coretemp "Package id 0"
    property real nvmeTempC: NaN
    property real fan1Rpm: -1 // dell_smm fan1 (CPU fan; 0 = off)
    property real fan2Rpm: -1 // dell_smm fan2 (GPU fan; 0 = off)
    property int igpuFreqMhz: -1
    property int igpuBoostMhz: -1
    property bool dgpuAvailable: false
    property real dgpuUtilPercent: -1
    property real dgpuMemUsedMb: NaN
    property real dgpuMemTotalMb: NaN
    property real dgpuTempC: NaN

    // Previous /proc/stat sample for the usage delta.
    property real _prevBusy: -1
    property real _prevTotal: -1

    Timer {
        id: sysTimer
        interval: 2000
        repeat: true
        onTriggered: {
            if (!sysQuery.running)
                sysQuery.running = true;
        }
    }

    Timer {
        id: gpuTimer
        interval: 10000
        repeat: true
        onTriggered: {
            if (!gpuQuery.running)
                gpuQuery.running = true;
        }
    }

    Process {
        id: sysQuery
        command: ["bash", "-c", `head -n 1 /proc/stat
grep -E "^(MemTotal|MemAvailable|SwapTotal|SwapFree):" /proc/meminfo
for d in /sys/class/hwmon/hwmon*; do
  n=$(cat $d/name 2>/dev/null)
  case $n in
    coretemp) echo cputemp $(cat $d/temp1_input 2>/dev/null) ;;
    nvme) echo nvmetemp $(cat $d/temp1_input 2>/dev/null) ;;
    dell_smm) echo fan1 $(cat $d/fan1_input 2>/dev/null); echo fan2 $(cat $d/fan2_input 2>/dev/null) ;;
  esac
done
echo igpu $(cat /sys/class/drm/card*/device/gt_cur_freq_mhz 2>/dev/null | head -n 1) $(cat /sys/class/drm/card*/device/gt_boost_freq_mhz 2>/dev/null | head -n 1)`]
        stdout: StdioCollector {
            onStreamFinished: root.parseSys(text)
        }
    }

    Process {
        id: gpuQuery
        command: ["nvidia-smi", "--query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu", "--format=csv,noheader,nounits"]
        stdout: StdioCollector {
            onStreamFinished: root.parseGpu(text)
        }
    }

    function _num(s): real {
        return s === undefined || s === "" ? NaN : Number(s);
    }

    function parseSys(text: string): void {
        let memTotal = 0;
        let memAvail = 0;
        let swapTotal = 0;
        let swapFree = 0;
        const lines = text.split("\n");
        for (let i = 0; i < lines.length; i++) {
            const p = lines[i].trim().split(/\s+/);
            if (p.length < 2)
                continue;
            if (p[0] === "cpu") {
                // Fields: user nice system idle iowait irq softirq steal
                // (guest/guest_nice are already folded into user/nice).
                const v = p.slice(1).map(Number);
                if (v.length < 8 || v.some(x => !isFinite(x)))
                    continue;
                let total = 0;
                for (let j = 0; j < 8; j++)
                    total += v[j];
                const busy = total - v[3] - v[4];
                if (_prevTotal >= 0 && total > _prevTotal)
                    cpuPercent = Math.round(1000 * (busy - _prevBusy) / (total - _prevTotal)) / 10;
                _prevBusy = busy;
                _prevTotal = total;
            } else if (p[0] === "MemTotal:") {
                memTotal = Number(p[1]);
            } else if (p[0] === "MemAvailable:") {
                memAvail = Number(p[1]);
            } else if (p[0] === "SwapTotal:") {
                swapTotal = Number(p[1]);
            } else if (p[0] === "SwapFree:") {
                swapFree = Number(p[1]);
            } else if (p[0] === "cputemp") {
                cpuTempC = _num(p[1]) / 1000;
            } else if (p[0] === "nvmetemp") {
                nvmeTempC = _num(p[1]) / 1000;
            } else if (p[0] === "fan1") {
                fan1Rpm = _num(p[1]);
            } else if (p[0] === "fan2") {
                fan2Rpm = _num(p[1]);
            } else if (p[0] === "igpu") {
                if (p.length >= 2)
                    igpuFreqMhz = _num(p[1]);
                if (p.length >= 3)
                    igpuBoostMhz = _num(p[2]);
            }
        }
        if (memTotal > 0) {
            ramTotalBytes = memTotal * 1024;
            ramUsedBytes = (memTotal - memAvail) * 1024;
            ramPercent = Math.round(1000 * (memTotal - memAvail) / memTotal) / 10;
        }
        swapTotalBytes = swapTotal * 1024;
        swapUsedBytes = (swapTotal - swapFree) * 1024;
        swapPercent = swapTotal > 0 ? Math.round(1000 * (swapTotal - swapFree) / swapTotal) / 10 : 0;
    }

    function parseGpu(text: string): void {
        const p = text.trim().split(",");
        if (p.length < 4) {
            dgpuAvailable = false;
            return;
        }
        dgpuUtilPercent = _num(p[0].trim());
        dgpuMemUsedMb = _num(p[1].trim());
        dgpuMemTotalMb = _num(p[2].trim());
        dgpuTempC = _num(p[3].trim());
        dgpuAvailable = isFinite(dgpuUtilPercent) && isFinite(dgpuTempC);
    }
}
