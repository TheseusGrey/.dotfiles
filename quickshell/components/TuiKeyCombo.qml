import QtQuick
import QtQuick.Layouts
import qs.services
import qs.components as Tui

// TuiKeyCombo — a key chord drawn as individual keycaps joined by "+".
//
//   [super] + [shift] + [q]
//
// Splitting the chord makes each physical key visible, so a binding reads as
// keys-then-action instead of one ambiguous label.
RowLayout {
    id: root

    property string keys: ""
    property color capColor: Theme.bgElevated
    property color borderColor: Theme.border
    property color keyColor: Theme.textBright

    readonly property var parts: keys.split("+").filter(part => part.length > 0)

    spacing: 2

    Repeater {
        model: root.parts

        RowLayout {
            required property string modelData
            required property int index
            spacing: 2

            Tui.TuiText {
                visible: index > 0
                text: "+"
                textColor: Theme.textMuted
                variant: "small"
                Layout.alignment: Qt.AlignVCenter
            }

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: partText.implicitWidth + Tui.TuiMetrics.cellWidth * 0.7
                implicitHeight: Math.max(partText.implicitHeight + 4, Tui.TuiMetrics.lineHeight * 0.8)
                color: root.capColor
                border.width: 1
                border.color: root.borderColor

                Tui.TuiText {
                    id: partText
                    anchors.centerIn: parent
                    text: modelData
                    textColor: root.keyColor
                    variant: "small"
                    font.bold: true
                }
            }
        }
    }
}
