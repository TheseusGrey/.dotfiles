import QtQuick
import Quickshell
import Quickshell.Io
import qs.panels as Panels
import qs.services

// Shell entry point.
// Loads all panels and ensures singletons are initialized.
ShellRoot {
    id: root

    // Show the shell on the primary screen only (single-monitor friendly).
    // Binding to Quickshell.screens makes this re-evaluate on hotplug/KVM switch,
    // so panels are recreated when the display comes back instead of staying stale.
    readonly property var targetScreens: {
        const screens = Quickshell.screens;
        if (!screens || screens.length === 0) return [];
        for (let i = 0; i < screens.length; i++) {
            if (screens[i] && screens[i].primary)
                return [screens[i]];
        }
        return [screens[0]];
    }

    // Create the full frame as one per-screen unit to keep panel ordering stable.
    Variants {
        model: root.targetScreens
        Panels.ScreenFrame { }
    }

    Panels.LockScreen {}

    // Force singleton initialization (they have no visual component)
    Component.onCompleted: {
        // ShortcutHandler registers the IPC handler on creation
        void(ShortcutHandler);
        void(NotificationManager);
        void(FinderServer);
        void(PreviewQueue);
        Hyprsunset.reload();
    }
}
