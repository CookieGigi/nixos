import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import "../theme"
import "../components"
import "../services"

// Combined audio widget (merges the old MediaWidget + VolumeWidget).
// Per user call (2026-12-31): volume icon + % always; while a player is
// active the playback icon sits immediately right of the volume icon.
// No track title in the bar (it lives in the audio popup). Click opens
// the combined audio popup.
Button {
    id: root

    property var screen: null
    property var player: MprisService.primaryPlayer
    readonly property bool playing: player != null && player.playbackState != MprisPlaybackState.Stopped

    // Bind the default audio sink so volume/mute properties are available.
    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink]
    }

    implicitHeight: row.implicitHeight + Theme.paddingV * 2
    implicitWidth: row.implicitWidth + Theme.paddingH * 2

    RowLayout {
        id: row
        anchors {
            fill: parent
            leftMargin: Theme.paddingH
            rightMargin: Theme.paddingH
            topMargin: Theme.paddingV
            bottomMargin: Theme.paddingV
        }
        spacing: 6

        // Volume (always visible)
        Icon {
            text: Pipewire.defaultAudioSink?.audio.muted ? "󰝟" : ""
        }

        // Playback state (only while a player is active), immediately
        // right of the volume icon per user call
        Icon {
            visible: root.playing
            text: root.playing ? MprisService.playbackStateIcon(root.player) : ""
        }

        StyledText {
            text: Math.round((Pipewire.defaultAudioSink?.audio.volume ?? 0) * 100) + "%"
            styledBold: true
        }
    }

    onClicked: {
        if (screen) {
            PopupRegistry.toggleMedia(screen);
        }
    }
}
