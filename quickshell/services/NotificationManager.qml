pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

Singleton {
    id: root

    property alias server: _server
    readonly property var notifications: _server.trackedNotifications
    readonly property int count: _server.trackedNotifications.values.length

    // Signal emitted for each new notification (for popup/toast system)
    signal notificationPosted(var notification)

    NotificationServer {
        id: _server
        keepOnReload: true
        bodySupported: true
        actionsSupported: true
    }

    // ─── Notification sound ─────────────────────────────────────────
    // Defaults to on; the notification panel can mute it. The value is
    // persisted so the choice survives restarts. Loading is deferred because
    // a Process started straight from a singleton's Component.onCompleted
    // never launches in this quickshell version.
    property bool soundEnabled: true

    readonly property string qsh: Quickshell.env("HOME") + "/.local/bin/qsh"

    readonly property string normalSound: "/usr/share/sounds/freedesktop/stereo/message-new-instant.oga"
    readonly property string criticalSound: "/usr/share/sounds/freedesktop/stereo/dialog-warning.oga"

    Timer {
        id: soundLoadTimer
        interval: 100
        repeat: false
        onTriggered: soundLoadProc.running = true
    }

    Process {
        id: soundLoadProc
        command: [root.qsh, "settings", "get", "notifications.soundEnabled"]

        stdout: SplitParser {
            onRead: data => {
                const value = data.trim();
                if (value === "true" || value === "false")
                    root.soundEnabled = value === "true";
            }
        }
    }

    function setSoundEnabled(value) {
        const next = !!value;
        if (next === root.soundEnabled) return;
        root.soundEnabled = next;

        // Share the brightness script's settings lock so a concurrent write
        // cannot lose the other app's key during the read-modify-write.
        Quickshell.execDetached(["sh", "-c",
            'exec 9>"${XDG_RUNTIME_DIR:-/tmp}/brightnesscontrol.lock"; flock 9; '
                + '"' + root.qsh + '" settings set notifications.soundEnabled '
                + (next ? "true" : "false")]);
    }

    function toggleSound() {
        root.setSoundEnabled(!root.soundEnabled);
    }

    function playSound(notification) {
        if (!root.soundEnabled) return;
        const critical = notification.urgency === NotificationUrgency.Critical;
        Quickshell.execDetached(["paplay", critical ? root.criticalSound : root.normalSound]);
    }

    Component.onCompleted: soundLoadTimer.restart()

    Connections {
        target: _server
        function onNotification(notification) {
            notification.tracked = true;
            root.playSound(notification);
            root.notificationPosted(notification);
        }
    }

    function clearAll() {
        const notifs = _server.trackedNotifications.values;
        for (let i = notifs.length - 1; i >= 0; i--) {
            notifs[i].dismiss();
        }
    }

    function dismiss(notification) {
        notification.dismiss();
    }
}
