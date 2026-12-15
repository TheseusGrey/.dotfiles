import QtQuick
import QtQuick.Layouts
import qs.services
import qs.components as Tui

// Icon + slider + trailing value row used by volume/brightness panels.
RowLayout {
    id: root

    property string icon: ""
    property color iconColor: Theme.accent
    property real value: 0.0
    property color filledColor: Theme.accent
    property string valueText: ""
    property color valueColor: Theme.textPrimary

    signal valueCommitted(real v)

    spacing: 6

    Tui.TuiText {
        text: root.icon
        textColor: root.iconColor
        font.pixelSize: Theme.fontSizeLarge
    }

    Tui.TuiSlider {
        Layout.fillWidth: true
        value: root.value
        filledColor: root.filledColor
        onValueCommitted: v => root.valueCommitted(v)
    }

    Tui.TuiText {
        text: root.valueText
        textColor: root.valueColor
    }
}
