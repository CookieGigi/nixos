pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.UPower

// Power-profiles-daemon state via quickshell's UPower service.
// Reactive — PowerProfiles emits profileChanged; no polling.
Singleton {
    id: root

    // PowerProfile enum values: PowerSaver / Balanced / Performance
    readonly property int profile: PowerProfiles.profile
    readonly property bool hasPerformance: PowerProfiles.hasPerformanceProfile

    readonly property string name: root.profileName(root.profile)

    function profileName(profile: int): string {
        switch (profile) {
        case PowerProfile.Performance:
            return "Performance";
        case PowerProfile.Balanced:
            return "Balanced";
        case PowerProfile.PowerSaver:
            return "Saver";
        default:
            return "?";
        }
    }

    function profileIcon(profile: int): string {
        switch (profile) {
        case PowerProfile.Performance:
            return "";
        case PowerProfile.Balanced:
            return "";
        case PowerProfile.PowerSaver:
            return "";
        default:
            return "";
        }
    }

    function setProfile(profile: int): void {
        if (profile === PowerProfile.Performance && !root.hasPerformance)
            return;
        PowerProfiles.profile = profile;
    }
}
