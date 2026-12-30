pragma Singleton
import Quickshell
import QtQuick
import "../theme"

// Shared formatting / coloring helpers for the dashboard popups.
// Extracted from MonitorPopup + ServerPopup, where fmtBytes / fmtAge /
// usageColor / tempColor were duplicated verbatim (fmtDuration lived only
// in MonitorPopup). Domain-specific helpers (jobStatus*, scanSuffix in the
// local dashboard, fmtUptime / svcColor in the server dashboard) stay in
// their popups.
Singleton {
    id: root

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
}
