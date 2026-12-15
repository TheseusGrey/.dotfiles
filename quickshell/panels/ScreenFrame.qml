import QtQuick
import qs.panels as Panels

// Per-screen shell frame. Created once per target screen so window creation
// order is deterministic (important for exclusive-zone/layout ordering) and so
// all panels rebind/recreate together on monitor hotplug (KVM switch).
QtObject {
    id: root

    required property var modelData
    readonly property var targetScreen: modelData

    // Preserve original creation order (affects exclusive-zone layout).
    // Top is created before side rails so it spans full width; bottom is
    // created after side rails so it sits between them.
    property var _top: Panels.TopPanel { screen: root.targetScreen }
    property var _left: Panels.LeftPanel { screen: root.targetScreen }
    property var _right: Panels.RightPanel { screen: root.targetScreen }
    property var _island: Panels.DynamicIsland { screen: root.targetScreen }
    property var _bottom: Panels.BottomBorder { screen: root.targetScreen }
    property var _finder: Panels.FinderPopup { screen: root.targetScreen }
    property var _date: Panels.DatePopup { screen: root.targetScreen }
    property var _notifications: Panels.NotificationPopup { screen: root.targetScreen }
    property var _osd: Panels.OsdOverlay { screen: root.targetScreen }
    property var _toast: Panels.ToastOverlay { screen: root.targetScreen }
}
