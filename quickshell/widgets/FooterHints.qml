import QtQuick
import QtQuick.Layouts
import qs.services
import qs.components as Tui

// Footer key hints — the bottom strip of the TUI frame.
// Content is context-aware:
//   - idle: the primary SUPER+ shortcut group behind one shared SUPER cap
//   - right panel open / finder open: hints for the active context
//
// Pairing rules:
//   - every key is a filled keycap and its label sits directly beside it
//   - bindings are separated by a wide gap, never by a dot between key and
//     label
//   - the shared SUPER modifier is a distinct accent cap, followed by a rule,
//     so the shortcut group reads as one unit
Item {
    id: root

    // ─── Idle: primary SUPER+ group (curated from hyprland.lua) ─────
    readonly property var superGroup: [
        { key: "space", label: "launcher" },
        { key: "t",     label: "terminal" },
        { key: "b",     label: "browser" },
        { key: "e",     label: "files" },
        { key: "p",     label: "panel" },
        { key: "w",     label: "close" },
        { key: "s",     label: "screenshot" },
        { key: "c",     label: "controls" },
        { key: "1-9",   label: "workspaces" }
    ]

    // ─── Per-context hint sets (right panel / finder) ────────────────
    // Panel hints come from PanelKeys, the same map the dispatcher uses, so
    // the footer always describes keys that actually work.

    // Which hint set is showing: empty → SUPER group.
    readonly property var activeHints: {
        if (PanelState.finderVisible) {
            return [
                { key: "type",  label: "filter" },
                { key: "enter", label: "launch" },
                { key: "esc",   label: "close" }
            ];
        }
        if (PanelState.rightPanelContext !== "") {
            return PanelKeys.hintsFor(
                PanelState.rightPanelContext,
                PanelState.rightPanelCanGoBack
            );
        }
        return [];
    }

    readonly property bool showingSuperGroup: root.activeHints.length === 0

    RowLayout {
        id: hintRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tui.TuiMetrics.cellWidth * 1.15
        clip: true

        // ─── Shared SUPER modifier, then a rule separating it from the
        //      shortcut caps it applies to.
        Tui.TuiKeyHint {
            visible: root.showingSuperGroup
            key: "SUPER"
            modifier: true
        }

        Rectangle {
            visible: root.showingSuperGroup
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: 1
            implicitHeight: Tui.TuiMetrics.lineHeight * 0.62
            color: Theme.borderFaint
        }

        Repeater {
            model: root.showingSuperGroup ? root.superGroup : root.activeHints

            Tui.TuiKeyHint {
                required property var modelData
                key: modelData.key
                label: modelData.label
            }
        }
    }
}
