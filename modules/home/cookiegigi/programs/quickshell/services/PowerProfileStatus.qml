pragma Singleton
import QtQuick
import Quickshell.Services.UPower

// Power-profiles-daemon state via quickshell's UPower service.
// Reactive — PowerProfiles emits profileChanged; no polling.
Singleton {
    id: root

    // PowerProfile enum values: PowerSaver / Balanced / Performance
    readonly property int profile: PowerProfiles.profile
    readonly property bool hasPerformance: PowerProfiles.hasPerformanceProfile

    readonly property string name: root.profileName(root.profile)
    readonly property string icon: root.profileIcon(root.profile)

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
            return "";
        case PowerProfile.Balanced:
            return "";
        case PowerProfile.PowerSaver:
            return "";
        default:
            return "";
        }
    }

    // Cycle Saver → Balanced → Performance → Saver, skipping Performance
    // when the daemon does not offer it (hasPerformanceProfile = false).
    function cycle(): void {
        if (root.profile === PowerProfile.PowerSaver) {
            PowerProfiles.profile = PowerProfile.Balanced;
        } else if (root.profile === PowerProfile.Balanced && root.hasPerformance) {
            PowerProfiles.profile = PowerProfile.Performance;
        } else {
            PowerProfiles.profile = PowerProfile.PowerSaver;
        }
    }
}
