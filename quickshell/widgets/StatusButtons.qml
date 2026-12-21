import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.services
import qs.components as Tui

// Status buttons row — the condensed top-bar right cluster.
// Shows pinned context buttons (configurable via PanelState.pinnedContexts).
// Drag pinned buttons left/right to reorder; the island header pin button
// controls which contexts are pinned.
RowLayout {
    id: root
    spacing: 4

    property string draggingContext: ""
    property int dropIndex: -1

    // ─── Live default-sink volume (native PipeWire) ─────────────────
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var sinkAudio: sink ? sink.audio : null
    readonly property real volume: sinkAudio ? sinkAudio.volume : 0
    readonly property bool volumeMuted: sinkAudio ? sinkAudio.muted : false

    PwObjectTracker {
        objects: root.sink ? [root.sink] : []
    }

    // ─── Wired/wireless detection ────────────────────────────────────
    property bool hasEthernet: false

    Process {
        id: netCheckProc
        command: ["nmcli", "-t", "-f", "TYPE,STATE", "device"]
        running: true

        property string buffer: ""

        stdout: SplitParser {
            onRead: data => {
                netCheckProc.buffer += data + "\n";
            }
        }

        onRunningChanged: {
            if (!running) {
                root.hasEthernet = netCheckProc.buffer.indexOf("ethernet:connected") !== -1;
                netCheckProc.buffer = "";
                netCheckTimer.start();
            }
        }
    }

    Timer {
        id: netCheckTimer
        interval: 10000
        repeat: false
        onTriggered: netCheckProc.running = true
    }

    function contextMeta(context) {
        switch (context) {
            case "volume":
                return {
                    text: (root.volumeMuted ? "󰖁" : root.volume > 0.66 ? "󰕾" : root.volume > 0.33 ? "󰖀" : "󰕿")
                        + " " + Math.round(root.volume * 100) + "%",
                    icon: false,
                    activeColor: Theme.utility
                };
            case "brightness":
                return { text: "󰃟", icon: true, activeColor: Theme.caution };
            case "wifi":
                return { text: root.hasEthernet ? "󰈀" : "󰖩", icon: true, activeColor: Theme.accent };
            case "bluetooth":
                return { text: "󰂯", icon: true, activeColor: Theme.accentSecondary };
            case "power":
                return { text: "󰐥", icon: true, activeColor: Theme.error };
            case "notifications":
                return { text: "󰂚", icon: true, activeColor: Theme.warning, badge: NotificationManager.count > 0 };
            case "keybinds":
                return { text: "󰌌", icon: true, activeColor: Theme.info };
            case "theme":
                return { text: "󰏘", icon: true, activeColor: Theme.info };
            case "defaults":
                return { text: "󰣆", icon: true, activeColor: Theme.accentSecondary };
            case "menu":
                return { text: "☰", icon: true, activeColor: Theme.accentSecondary };
            default:
                return { text: "?", icon: true, activeColor: Theme.accent };
        }
    }

    Repeater {
        model: PanelState.pinnedContexts

        delegate: Item {
            id: slot
            required property var modelData
            required property int index

            readonly property string context: String(modelData)
            readonly property var meta: root.contextMeta(context)
            readonly property bool dragging: root.draggingContext === context

            implicitWidth: btn.implicitWidth
            implicitHeight: btn.implicitHeight
            Layout.alignment: Qt.AlignVCenter
            z: dragging ? 50 : 1

            Tui.TuiButton {
                id: btn
                text: slot.meta.text
                fontSize: slot.meta.icon ? Theme.fontSizeIcon : Theme.fontSizeSmall
                active: PanelState.rightPanelContext === slot.context
                activeColor: slot.meta.activeColor
                opacity: slot.dragging ? 0.45 : 1.0
                onClicked: {
                    if (root.draggingContext === "")
                        PanelState.openRight(slot.context);
                }

                Text {
                    visible: !!slot.meta.badge
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: -2
                    anchors.rightMargin: -2
                    text: Theme.dotSmall
                    color: Theme.warning
                    font.pixelSize: Theme.fontSizeSmall
                    font.family: Theme.fontFamily
                }
            }

            // Drag handle overlay: press+drag to reorder, click passes through when no drag.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                hoverEnabled: true
                preventStealing: false
                property real pressX: 0
                property bool dragging: false

                onPressed: (mouse) => {
                    pressX = mouse.x;
                    dragging = false;
                }
                onPositionChanged: (mouse) => {
                    if (!pressed) return;
                    const dx = Math.abs(mouse.x - pressX);
                    if (!dragging && dx > 8) {
                        dragging = true;
                        root.draggingContext = slot.context;
                    }
                    if (dragging) {
                        const point = mapToItem(root, mouse.x, mouse.y);
                        let target = slot.index;
                        for (let i = 0; i < rowRepeaterCount(); i++) {
                            const item = rowItemAt(i);
                            if (!item) continue;
                            const mid = item.x + item.width / 2;
                            if (point.x < mid) { target = i; break; }
                            target = i;
                        }
                        root.dropIndex = target;
                    }
                }
                onReleased: {
                    if (dragging && root.draggingContext !== "" && root.dropIndex >= 0) {
                        PanelState.movePinned(root.draggingContext, root.dropIndex);
                    } else if (!dragging) {
                        PanelState.openRight(slot.context);
                    }
                    dragging = false;
                    root.draggingContext = "";
                    root.dropIndex = -1;
                }
                onCanceled: {
                    dragging = false;
                    root.draggingContext = "";
                    root.dropIndex = -1;
                }
            }

            // Drop indicator
            Rectangle {
                visible: root.draggingContext !== "" && root.dropIndex === index && root.draggingContext !== slot.context
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 2
                height: parent.height - 6
                radius: 1
                color: Theme.accent
            }
        }
    }

    // Helpers for drag target calculation (Repeater items are accessed by children order).
    function rowRepeaterCount() {
        let n = 0;
        for (let i = 0; i < root.children.length; i++) {
            const c = root.children[i];
            if (c && c.context !== undefined) n++;
        }
        return n;
    }
    function rowItemAt(idx) {
        let n = 0;
        for (let j = 0; j < root.children.length; j++) {
            const c = root.children[j];
            if (c && c.context !== undefined) {
                if (n === idx) return c;
                n++;
            }
        }
        return null;
    }
}
