import QtQuick
import QtQuick.Layouts
import "../theme"

// One monitor-dashboard metric: icon + label + usage bar + right-aligned
// value. Set ratio to -1 for value-only rows (the bar is hidden and the
// value keeps its right edge). Label and value widths are fixed so bars
// align across rows.
RowLayout {
    id: root

    property string icon: ""
    property string label: ""
    property real ratio: -1
    property string value: ""
    property color fillColor: Theme.accentColor
    property int valueWidth: 210

    spacing: 8
    Layout.fillWidth: true

    Icon {
        text: root.icon
    }

    StyledText {
        text: root.label
        Layout.preferredWidth: 88
    }

    UsageBar {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        visible: root.ratio >= 0
        ratio: Math.max(0, Math.min(1, root.ratio))
        fillColor: root.fillColor
    }

    // Keeps values right-aligned on bar-less rows.
    Item {
        visible: root.ratio < 0
        Layout.fillWidth: true
    }

    StyledText {
        text: root.value
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignRight
        Layout.preferredWidth: root.valueWidth
    }
}
