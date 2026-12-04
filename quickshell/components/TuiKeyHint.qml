import QtQuick
import QtQuick.Layouts
import qs.services
import qs.components as Tui

// TuiKeyHint — a keycap plus its action label:  [space] launcher
//
// The key is drawn as a compact bordered cap and the label sits immediately
// beside it, so a key is never separated from the action it triggers. Set
// `modifier: true` for a shared modifier cap such as SUPER.
Item {
    id: root

    property string key: ""
    property string label: ""
    property bool modifier: false
    property color bracketColor: Theme.border
    property color keyColor: Theme.textBright
    property color labelColor: Theme.textMuted

    // Compact by default: the cap hugs its text and the label sits right next
    // to it, so a hint strip stays dense instead of floating apart.
    property real capHorizontalPadding: Tui.TuiMetrics.cellWidth * 0.55
    property real keyLabelSpacing: Tui.TuiMetrics.cellWidth * 0.25

    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight

    RowLayout {
        id: row
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: root.keyLabelSpacing

        Rectangle {
            id: cap
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: keyText.implicitWidth + root.capHorizontalPadding
            implicitHeight: Math.max(keyText.implicitHeight + 4, Tui.TuiMetrics.lineHeight * 0.82)
            radius: 0
            color: root.modifier ? Theme.accent : Theme.bgElevated
            border.width: 1
            border.color: root.modifier ? Theme.accent : root.bracketColor

            Tui.TuiText {
                id: keyText
                anchors.centerIn: parent
                text: root.key
                textColor: root.modifier ? Theme.onAccent : root.keyColor
                variant: "small"
                font.bold: true
            }
        }

        Tui.TuiText {
            visible: root.label !== ""
            text: root.label
            textColor: root.labelColor
            variant: "small"
            Layout.alignment: Qt.AlignVCenter
            elide: Text.ElideRight
            Layout.maximumWidth: 160
        }
    }
}
