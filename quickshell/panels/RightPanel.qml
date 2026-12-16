import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.components as Tui

// Empty right-edge panel placeholder.
// The context-panel functionality moved to the DynamicIsland (top-center drop-down).
// This panel is intentionally kept as an empty reserved strip so the right edge
// remains available for future use without reworking layout/zones.
PanelWindow {
    id: root

    anchors.top: true
    anchors.right: true
    anchors.bottom: true

    // ShellPanel-style margin (PanelWindow uses margins.*, not anchors.*Margin).
    margins.top: Theme.topPanelHeight

    implicitWidth: Theme.rightPanelCollapsed
    exclusiveZone: Theme.rightPanelCollapsed
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "shell-right"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // Empty frame / placeholder.
    Tui.TuiPanel {
        anchors.fill: parent
        borderTop: false
        borderRight: false
        borderBottom: false
    }
}
