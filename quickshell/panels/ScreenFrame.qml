import QtQuick
import qs.panels as Panels

// Per-screen shell frame. Created once per target screen so window creation
// order is deterministic (important for exclusive-zone/layout ordering) and so
// all panels rebind/recreate together on monitor hotplug (KVM switch).
QtObject {
    id: root

    required property var modelData
    readonly property var targetScreen: modelData

    // Commit side rails first, then the bars. Same-layer layer-shell surfaces
    // stack in commit order, so top/bottom paint over the rail ends instead of
    // leaving gaps at the corners. The bars still reserve their full edges.
    property var _left: Panels.LeftPanel { screen: root.targetScreen }
    property var _right: Panels.RightPanel { screen: root.targetScreen }
    property var _bottom: Panels.BottomBorder { screen: root.targetScreen }
    property var _top: Panels.TopPanel { screen: root.targetScreen }
    property var _island: Panels.DynamicIsland { screen: root.targetScreen }
    property var _finder: Panels.FinderPopup { screen: root.targetScreen }
    property var _date: Panels.DatePopup { screen: root.targetScreen }
    property var _notifications: Panels.NotificationPopup { screen: root.targetScreen }
    property var _osd: Panels.OsdOverlay { screen: root.targetScreen }
    property var _toast: Panels.ToastOverlay { screen: root.targetScreen }
}
