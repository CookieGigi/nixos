import QtQuick
import Quickshell.Services.UPower
import "../theme"
import "../components"
import "../services"

// Power-profile widget: shows the active power-profiles-daemon profile;
// click cycles Saver → Balanced → Performance. When PPD is absent (e.g. a
// dry run before switching), the profile stays at its Balanced default.
Percentage {
    id: root

    icon: PowerProfileStatus.icon
    value: PowerProfileStatus.name
    accentColor: root.profileAccent(PowerProfileStatus.profile)

    function profileAccent(profile: int): color {
        switch (profile) {
        case PowerProfile.Performance:
            return Theme.peach;
        case PowerProfile.PowerSaver:
            return Theme.green;
        default:
            return Theme.text;
        }
    }

    onClicked: PowerProfileStatus.cycle()
}
