import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.components as Tui
import "finderLogic.js" as FinderLogic

// Finder — multi-mode fuzzy search launcher.
//
// Modes (Tab to cycle):
//   apps       — desktop applications (default)
//   screenshot — capture.sh screen actions
//   keybinds   — searchable Hyprland keybinds
//
// Features:
//   - fzf-equivalent fuzzy scoring (sequential match, word boundary bonus,
//     consecutive bonus, camelCase bonus)
//   - Character-level match highlighting via RichText <span> tags
//   - Arrow keys navigate, Enter activates, Escape closes
//   - Mode indicator in prompt area
//
Item {
    id: root

    // ─── Mode system ─────────────────────────────────────────────────
    // "custom" mode is NOT in the cycle list — it's only activated via FinderServer
    readonly property var modes: ["apps", "screenshot", "keybinds"]
    property int currentModeIndex: 0
    property string currentMode: modes[currentModeIndex]

    // External mode override (set by openFinder IPC via PanelState.finderRequestedMode)

    function cycleMode() {
        // Cannot cycle away from custom mode — Escape to cancel
        if (currentMode === "custom") return;
        currentModeIndex = (currentModeIndex + 1) % modes.length;
        currentMode = modes[currentModeIndex];
        query = "";
        searchInput.text = "";
        selectedIndex = 0;
        updateFilter();
    }

    // Set a specific mode by name (used by IPC openFinder)
    function setMode(mode) {
        if (mode === "custom") {
            // Custom mode is handled specially
            root.currentMode = "custom";
            return;
        }
        const idx = modes.indexOf(mode);
        if (idx !== -1) {
            currentModeIndex = idx;
            root.currentMode = modes[idx];
        }
    }

    // ─── Common state ────────────────────────────────────────────────
    property var filteredItems: []   // [{name, subtitle, data, matchIndices}]
    property int selectedIndex: 0
    property string query: ""

    // ─── Apps data (native DesktopEntries API) ─────────────────────
    // Uses Quickshell's built-in DesktopEntries singleton which properly
    // scans all XDG directories, handles OnlyShowIn/NotShowIn, NoDisplay,
    // localization, and desktop actions per the freedesktop spec.
    //
    // The scan is kicked off once at startup to warm the cache, but the
    // incremental valuesChanged signals are ignored until the finder is
    // actually open. Otherwise the login-time scan rebuilds the whole results
    // list dozens of times while the shell is still coming up.
    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            if (root.panelOpen && root.currentMode === "apps") root.updateFilter();
        }
    }

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() {
            if (root.panelOpen && root.currentMode === "apps") root.updateFilter();
        }
    }

    // ─── Screenshot data ─────────────────────────────────────────────
    readonly property var screenshotActions: [
        { name: "Screenshot Region",  icon: "", cmd: "hyprshot -m region --clipboard-only" },
        { name: "Screenshot Screen",  icon: "", cmd: "hyprshot -m output" },
        { name: "Screenshot Window",  icon: "", cmd: "hyprshot -m window" },
        { name: "Color Picker",       icon: "󰃉", cmd: "hyprpicker | wl-copy -n" },
        { name: "Screen Record",      icon: "", cmd: "notify-send 'Not implemented'" }
    ]

    // ─── Keybinds data ───────────────────────────────────────────────
    property var allKeybinds: []
    property bool keybindsLoaded: false

    // Keybinds come from the shared, on-demand Keybinds service rather than a
    // private hyprctl process. That service is primed at shell startup, so
    // entering keybinds mode here is normally instant.
    Connections {
        target: Keybinds
        function onBindsChanged() {
            root.parseKeybinds(Keybinds.binds);
        }
    }

    function parseKeybinds(parsed) {
        try {
            let result = [];
            for (let i = 0; i < parsed.length; i++) {
                const b = parsed[i];
                const mods = FinderLogic.modMaskToString(b.modmask || 0);
                const key = b.key || "";
                const combo = mods ? mods + " + " + key : key;
                const dispatcher = FinderLogic.dispatcherName(b.dispatcher);
                const arg = b.arg == null ? "" : String(b.arg);
                const desc = b.description || FinderLogic.dispatcherDescription(dispatcher, arg);
                result.push({
                    name: combo,
                    subtitle: desc,
                    dispatcher: dispatcher,
                    arg: arg
                });
            }
            root.allKeybinds = result;
            root.keybindsLoaded = true;
        } catch (e) {
            root.allKeybinds = [];
        }
        if (root.panelOpen && root.currentMode === "keybinds") root.updateFilter();
    }

    // Hyprland reports `focus` for hyprlang and `HL.Dispatcher(focus)` for lua.

    // ─── Initialization ──────────────────────────────────────────────
    Component.onCompleted: {
        // Warm the XDG desktop-entry scan once so the first open already has
        // an app list. The change signals are gated on panelOpen, so this no
        // longer triggers a storm of re-filters while the shell starts up.
        void(DesktopEntries.applications.values);
        // QML reload while the popup is already open: no visibility edge will
        // fire, so start the session explicitly.
        if (root.panelOpen) root.beginSession();
    }

    // ─── FinderServer integration (custom mode) ──────────────────────
    Connections {
        target: FinderServer
        function onCustomRequestReceived() {
            // Switch to custom mode when a socket request arrives
            root.currentMode = "custom";
            root.query = "";
            root.selectedIndex = 0;
            if (PanelState.finderVisible) {
                searchInput.text = "";
                root.updateFilter();
                root.beginFocus();
            }
        }
    }

    // FinderPopup deletes and recreates its backing window on hide/show, but
    // this widget is never destroyed, so its Item.visible does NOT track the
    // popup. Driving the session from the shell state is the actual open/close
    // edge and always fires exactly once per open.
    readonly property bool panelOpen: PanelState.finderVisible

    onPanelOpenChanged: {
        if (panelOpen) root.beginSession();
        else root.endSession();
    }

    function beginSession() {
        searchInput.text = "";
        root.query = "";
        root.selectedIndex = 0;
        // Normally already primed by PanelKeys at startup; this covers a QML
        // reload where that request never happened. request() is idempotent.
        Keybinds.request();
        // If there's a pending custom request, stay in custom mode
        if (FinderServer.hasPendingRequest) {
            root.currentMode = "custom";
        } else if (PanelState.finderRequestedMode !== "") {
            root.setMode(PanelState.finderRequestedMode);
            PanelState.finderRequestedMode = "";
        } else {
            root.currentModeIndex = 0;
            root.currentMode = modes[0];
        }
        // Population: the async sources (desktop-entry scan, hyprctl binds)
        // can still be loading on an early open and land right as the window
        // appears. Poll briefly until items appear (their own change signals
        // back this up if the load takes longer), so the list is never blank.
        populateAttempts = 0;
        populateTimer.start();
        root.beginFocus();
    }

    function endSession() {
        // Panel closed — if custom mode was active, cancel the request
        if (root.currentMode === "custom" && FinderServer.hasPendingRequest) {
            FinderServer.resolveCancelled();
        }
        focusTimer.stop();
        populateTimer.stop();
    }

    function beginFocus() {
        // Deferred focus: a freshly-shown layer surface needs a compositor
        // round-trip before it can reliably accept keyboard focus (especially
        // the very first open). Retry briefly, but stop as soon as Qt grants
        // focus — see focusTimer.
        focusAttempts = 0;
        focusTimer.start();
    }

    property int focusAttempts: 0
    property int populateAttempts: 0

    // Redraws the list while the current mode's source may still be loading,
    // stopping as soon as items appear (or after a short cap — the mode's own
    // change signal re-filters if the load is any slower).
    Timer {
        id: populateTimer
        interval: 40
        repeat: true
        onTriggered: {
            root.updateFilter();
            if (root.filteredItems.length > 0 || ++root.populateAttempts >= 10) {
                stop();
            }
        }
    }

    // Deferred keyboard focus so the input is typeable the moment the layer
    // surface is committed. Stop as soon as Qt reports activeFocus instead of
    // calling forceActiveFocus for a fixed 1.2 s — on warm opens focus lands on
    // the first attempt, and the extra calls only caused focus churn.
    Timer {
        id: focusTimer
        interval: 30
        repeat: true
        onTriggered: {
            if (!PanelState.finderVisible) {
                stop();
                return;
            }
            searchInput.forceActiveFocus();
            if (searchInput.activeFocus || ++root.focusAttempts >= 12) stop();
        }
    }

    // ─── Highlighting (pure logic in finderLogic.js) ────────────────
    function highlightMatch(text, indices, hlColor) { return FinderLogic.highlightMatch(text, indices, hlColor || Theme.accent); }

    // ─── Filtering (all modes) ───────────────────────────────────────
    function updateFilter() {
        // Do no work while hidden. In particular, the desktop-entry scan emits
        // many incremental changes at login; ignoring them here keeps startup
        // cheap without changing what the finder shows once it is opened.
        if (!root.panelOpen) return;
        root.filteredItems = FinderLogic.filterItems(root.query, getSourceItems(), 50);
        root.selectedIndex = 0;
    }

    function getSourceItems() {
        switch (root.currentMode) {
            case "apps":
                return FinderLogic.appItems(DesktopEntries.applications.values || []);
            case "screenshot":
                return root.screenshotActions.map(a => ({ name: a.name, subtitle: a.icon, cmd: a.cmd, type: "screenshot" }));
            case "keybinds":
                return root.allKeybinds.map(k => ({ name: k.name, subtitle: k.subtitle, dispatcher: k.dispatcher, arg: k.arg, type: "keybind" }));
            case "custom":
                return FinderServer.customItems.map(item => ({ name: item, subtitle: "", type: "custom" }));
            default:
                return [];
        }
    }

    // ─── Activation ──────────────────────────────────────────────────
    Process {
        id: launchProc
        running: false
    }

    function activateItem(item) {
        const data = item.data;
        switch (data.type) {
            case "app":
                if (data.action) {
                    // Desktop action — execute action's command
                    data.action.execute();
                } else {
                    // Main entry — use native execute()
                    data.entry.execute();
                }
                PanelState.closeAll();
                break;
            case "screenshot":
                launchProc.command = ["sh", "-c", data.cmd + " &"];
                launchProc.running = true;
                PanelState.closeAll();
                break;
            case "keybind":
                // For keybinds, just close — it's informational
                // (user is searching to remember what a key does)
                PanelState.closeAll();
                break;
            case "custom":
                // Send selection back to the socket client
                FinderServer.resolveSelection(data.name);
                PanelState.closeAll();
                break;
        }
    }

    function activateSelected() {
        if (root.filteredItems.length > 0 && root.selectedIndex < root.filteredItems.length) {
            activateItem(root.filteredItems[root.selectedIndex]);
        }
    }

    // ─── Layout ──────────────────────────────────────────────────────
    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.itemSpacing

        // ─── Mode indicator (Tab to switch) ──────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            // Custom mode indicator (replaces normal mode tabs)
            Tui.TuiText {
                visible: root.currentMode === "custom"
                text: "[" + (FinderServer.customPrompt || "select") + "]"
                textColor: Theme.accent
                font.bold: true
                font.pixelSize: Theme.fontSizeSmall
            }

            // Normal mode tabs (hidden during custom mode)
            Repeater {
                model: root.currentMode !== "custom" ? root.modes : []

                Tui.TuiText {
                    required property var modelData
                    required property int index
                    text: {
                        const label = modelData;
                        return index === root.currentModeIndex
                            ? "[" + label + "]"
                            : " " + label + " ";
                    }
                    textColor: {
                        if (index !== root.currentModeIndex) return Theme.textMuted;
                        // Each mode gets its own color
                        switch (modelData) {
                            case "apps": return Theme.success;       // tertiary
                            case "screenshot": return Theme.warning; // primary
                            case "keybinds": return Theme.caution;   // secondary
                            default: return Theme.accent;
                        }
                    }
                    font.bold: index === root.currentModeIndex
                    font.pixelSize: Theme.fontSizeSmall
                }
            }

            Item { Layout.fillWidth: true }

            Tui.TuiText {
                visible: root.currentMode !== "custom"
                text: "tab:mode"
                textColor: Theme.utility
                font.pixelSize: Theme.fontSizeSmall
            }

            Tui.TuiText {
                visible: root.currentMode === "custom"
                text: "esc:cancel"
                textColor: Theme.error
                font.pixelSize: Theme.fontSizeSmall
            }
        }

        // ─── Search input ────────────────────────────────────────────
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: searchRow.implicitHeight + 8

            Rectangle {
                anchors.fill: parent
                color: Theme.bgElevated
            }

            RowLayout {
                id: searchRow
                anchors.fill: parent
                anchors.margins: 4
                spacing: 6

                // Prompt character
                Tui.TuiText {
                    text: ">"
                    textColor: {
                        switch (root.currentMode) {
                            case "apps": return Theme.success;       // tertiary
                            case "screenshot": return Theme.warning; // primary
                            case "keybinds": return Theme.caution;   // secondary
                            case "custom": return Theme.accent;
                            default: return Theme.accent;
                        }
                    }
                    font.bold: true
                }

                TextInput {
                    id: searchInput
                    Layout.fillWidth: true
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    selectByMouse: true
                    selectionColor: Theme.bgHover
                    selectedTextColor: Theme.textBright
                    activeFocusOnTab: false
                    // Let Qt hand focus to the input as soon as the backing
                    // window becomes active; the retry timer in beginFocus()
                    // covers the compositor round-trip.
                    focus: PanelState.finderVisible
                    verticalAlignment: Text.AlignVCenter
                    clip: true

                    // Block caret — matches the shell's TUI input style.
                    cursorDelegate: Rectangle {
                        width: Tui.TuiMetrics.cellWidth
                        radius: 0
                        color: Theme.accent
                    }

                    onTextChanged: {
                        root.query = text;
                        root.updateFilter();
                    }

                    Keys.onUpPressed: {
                        if (root.selectedIndex > 0) root.selectedIndex--;
                        ensureVisible();
                    }
                    Keys.onDownPressed: {
                        if (root.selectedIndex < root.filteredItems.length - 1) root.selectedIndex++;
                        ensureVisible();
                    }
                    Keys.onReturnPressed: root.activateSelected()
                    Keys.onEnterPressed: root.activateSelected()
                    Keys.onEscapePressed: {
                        if (root.currentMode === "custom") {
                            FinderServer.resolveCancelled();
                        }
                        PanelState.closeAll();
                    }
                    Keys.onTabPressed: event => {
                        event.accepted = true;
                        root.cycleMode();
                    }
                }
            }
        }

        // ─── Match count ─────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Tui.TuiText {
                text: root.filteredItems.length + "/" + getSourceItems().length
                textColor: Theme.utility
                font.pixelSize: Theme.fontSizeSmall
            }

            Item { Layout.fillWidth: true }

            Tui.TuiText {
                visible: root.query !== ""
                text: "matching: \"" + root.query + "\""
                textColor: Theme.textMuted
                font.pixelSize: Theme.fontSizeSmall
                font.italic: true
            }
        }

        // ─── Results list ────────────────────────────────────────────
        Flickable {
            id: resultsFlickable
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: resultColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: resultColumn
                width: parent.width
                spacing: 0

                Repeater {
                    model: root.filteredItems

                    Item {
                        id: resultItem
                        required property var modelData
                        required property int index

                        Layout.fillWidth: true
                        Layout.preferredHeight: resultRow.implicitHeight + 6

                        readonly property bool isSelected: index === root.selectedIndex

                        // Selection background — solid inverse-accent block,
                        // matching the shell's TuiMenuItem.selected style.
                        Rectangle {
                            anchors.fill: parent
                            visible: resultItem.isSelected
                            radius: 0
                            color: Theme.accent
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: !resultItem.isSelected && resultMouse.containsMouse
                            radius: 0
                            color: Theme.bgHover
                        }

                        RowLayout {
                            id: resultRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 4
                            anchors.rightMargin: 4
                            spacing: 8

                            // Selection indicator
                            Tui.TuiText {
                                text: resultItem.isSelected ? ">" : " "
                                textColor: resultItem.isSelected ? Theme.onAccent : Theme.accentSecondary
                                font.bold: true
                            }

                            // Name with match highlighting
                            Text {
                                text: {
                                    // Re-render so highlight pops in either state:
                                    // accent on dark bg, dark-on-accent when selected.
                                    const d = resultItem.modelData;
                                    if (d.matchIndices && d.matchIndices.length > 0) {
                                        return root.highlightMatch(d.name, d.matchIndices,
                                            resultItem.isSelected ? Theme.bg : Theme.accent);
                                    }
                                    return FinderLogic.escapeHtml(d.name);
                                }
                                textFormat: Text.RichText
                                color: resultItem.isSelected ? Theme.onAccent : Theme.textPrimary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSize
                                font.bold: resultItem.isSelected
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }

                            // Subtitle (comment/description)
                            Text {
                                visible: resultItem.modelData.subtitle !== ""
                                text: {
                                    const d = resultItem.modelData;
                                    if (d.subtitleIndices && d.subtitleIndices.length > 0) {
                                        return root.highlightMatch(d.subtitle, d.subtitleIndices,
                                            resultItem.isSelected ? Theme.bg : Theme.accent);
                                    }
                                    const s = d.subtitle || "";
                                    const truncated = s.length > 30 ? s.substring(0, 30) + "…" : s;
                                    return FinderLogic.escapeHtml(truncated);
                                }
                                textFormat: Text.RichText
                                color: resultItem.isSelected ? Theme.onAccent : Theme.textMuted
                                opacity: resultItem.isSelected ? 0.75 : 1.0
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                font.italic: true
                                Layout.maximumWidth: 160
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: resultMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.selectedIndex = resultItem.index;
                                root.activateSelected();
                            }
                        }
                    }
                }
            }
        }

        // ─── Help bar (key-hint chips, matching FooterHints) ────────
        RowLayout {
            Layout.fillWidth: true
            spacing: Tui.TuiMetrics.cellWidth * 0.5

            Repeater {
                model: root.helpHints[root.currentMode] || []
                Tui.TuiKeyHint {
                    required property var modelData
                    key: modelData[0]
                    label: modelData[1]
                }
            }

            Item { Layout.fillWidth: true }
        }
    }

    // ─── Per-mode help hints for the chip bar ───────────────────────
    readonly property var helpHints: ({
        "apps": [
            ["↑↓", "navigate"], ["enter", "launch"], ["tab", "mode"], ["esc", "close"]
        ],
        "screenshot": [
            ["↑↓", "navigate"], ["enter", "capture"], ["tab", "mode"], ["esc", "close"]
        ],
        "keybinds": [
            ["↑↓", "navigate"], ["tab", "mode"], ["esc", "close"]
        ],
        "custom": [
            ["↑↓", "navigate"], ["enter", "select"], ["esc", "cancel"]
        ]
    })

    // ─── Scroll helper ───────────────────────────────────────────────
    function ensureVisible() {
        // Approximate item height and scroll to keep selected visible
        const itemHeight = 26;  // approximate row height
        const viewHeight = resultsFlickable.height;
        const targetY = root.selectedIndex * itemHeight;

        if (targetY < resultsFlickable.contentY) {
            resultsFlickable.contentY = targetY;
        } else if (targetY + itemHeight > resultsFlickable.contentY + viewHeight) {
            resultsFlickable.contentY = targetY + itemHeight - viewHeight;
        }
    }
}
