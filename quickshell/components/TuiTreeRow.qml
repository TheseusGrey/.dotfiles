import QtQuick
import QtQuick.Layouts
import qs.services
import qs.components as Tui

// Tree-list row: glyph + clickable label + optional trailing text.
// Used by device/network lists (volume, brightness, wifi, bluetooth).
RowLayout {
    id: root

    property int index: 0
    property int count: 1
    property string label: ""
    property string trailingText: ""
    property bool active: false
    property color activeColor: Theme.accent
    property color glyphColor: Theme.accentSecondary
    property color trailingColor: Theme.textMuted
    property int maxLabelLength: 28

    signal clicked()

    spacing: 6

    Tui.TuiText {
        text: root.index === root.count - 1 ? Theme.treeEnd : Theme.treeBranch
        textColor: root.glyphColor
    }

    Tui.TuiButton {
        text: {
            const name = root.label;
            return name.length > root.maxLabelLength ? name.substring(0, root.maxLabelLength - 1) + "…" : name;
        }
        active: root.active
        activeColor: root.activeColor
        onClicked: root.clicked()
        Layout.fillWidth: true
    }

    Tui.TuiText {
        visible: root.trailingText !== ""
        text: root.trailingText
        textColor: root.trailingColor
    }
}
