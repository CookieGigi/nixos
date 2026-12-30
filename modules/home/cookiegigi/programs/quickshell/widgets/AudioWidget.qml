import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import "../theme"
import "../components"
import "../services"

// Combined audio widget (merges the old MediaWidget + VolumeWidget):
// volume icon + % always; while a player is active, also the playback
// icon + elided track title (the bar stretches to fit it — see Bar.qml's
// Layout.fillWidth binding). Click opens the combined audio popup.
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

        // ── Volume (always visible) ──
        Icon {
            text: Pipewire.defaultAudioSink?.audio.muted ? "󰝟" : ""
        }

        StyledText {
            text: Math.round((Pipewire.defaultAudioSink?.audio.volume ?? 0) * 100) + "%"
            styledBold: true
        }

        // ── Now playing (only while a player is active) ──
        Icon {
            visible: root.playing
            text: root.playing ? MprisService.playbackStateIcon(root.player) : ""
        }

        StyledText {
            visible: root.playing
            text: root.player != null ? (root.player.trackTitle != "" ? root.player.trackTitle : root.player.identity) : ""
            elide: Text.ElideRight
            Layout.fillWidth: true
            verticalAlignment: Text.AlignVCenter
        }
    }

    onClicked: {
        if (screen) {
            PopupRegistry.toggleMedia(screen);
        }
    }
}
