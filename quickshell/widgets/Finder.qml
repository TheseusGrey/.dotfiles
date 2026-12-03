import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.components as Tui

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
                const mods = root.modMaskToString(b.modmask || 0);
                const key = b.key || "";
                const combo = mods ? mods + " + " + key : key;
                const dispatcher = root.dispatcherName(b.dispatcher);
                const arg = b.arg == null ? "" : String(b.arg);
                const desc = b.description || root.dispatcherDescription(dispatcher, arg);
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
    function dispatcherName(raw) {
        const value = (raw || "").toLowerCase();
        const lua = /^hl\.dispatcher\(([^)]+)\)$/.exec(value);
        return lua ? lua[1] : value;
    }

    function modMaskToString(mask) {
        let parts = [];
        if (mask & 64) parts.push("super");
        if (mask & 1) parts.push("shift");
        if (mask & 4) parts.push("ctrl");
        if (mask & 8) parts.push("alt");
        return parts.join("+");
    }

    function dispatcherDescription(dispatcher, arg) {
        switch (dispatcher) {
            case "exec":
            case "exec_cmd":
                return arg ? arg.split("/").pop().split(" ")[0] : "run command";
            case "killactive":
            case "closewindow":
            case "close": return "close window";
            case "movefocus":
            case "focus": return "focus " + arg;
            case "workspace": return "workspace " + arg;
            case "movetoworkspace": return "move to ws " + arg;
            case "movewindow":
            case "move": return "move window " + arg;
            case "resizeactive":
            case "resize": return "resize window";
            case "togglefloating": return "toggle float";
            case "fullscreen": return "fullscreen";
            case "togglesplit":
            case "layout": return "toggle split";
            default: return dispatcher + (arg ? " " + arg : "");
        }
    }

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

    // ─── fzf-equivalent fuzzy matching ───────────────────────────────
    // Returns { score: number, indices: number[] } or null if no match.
    //
    // Scoring rules (modeled after fzf's algorithm):
    //   +1 per matched char
    //   +5 bonus for word boundary match (after space, -, _, /)
    //   +3 bonus for camelCase boundary (lowercase→uppercase)
    //   +consecutive*2 bonus for consecutive matched chars
    //   +10 bonus for first char match (prefix match)
    //   -1 penalty per gap between matches (max -3 per gap)
    //
    function fuzzyMatch(query, target) {
        if (query === "") return { score: 0, indices: [] };

        const q = query.toLowerCase();
        const t = target.toLowerCase();
        const tOrig = target;
        const qLen = q.length;
        const tLen = t.length;

        // Quick reject: query longer than target
        if (qLen > tLen) return null;

        // Quick check: all chars exist in target
        let checkIdx = 0;
        for (let i = 0; i < qLen; i++) {
            checkIdx = t.indexOf(q[i], checkIdx);
            if (checkIdx === -1) return null;
            checkIdx++;
        }

        // Full scoring pass with backtracking for optimal match
        const result = root.fuzzyMatchRecursive(q, t, tOrig, 0, 0, [], 0);
        return result;
    }

    function fuzzyMatchRecursive(query, targetLower, targetOrig, qi, ti, indices, depth) {
        if (depth > 10) return null;  // recursion limit
        if (qi === query.length) {
            // Score the match
            return { score: root.scoreMatch(indices, targetLower, targetOrig), indices: indices };
        }
        if (ti >= targetLower.length) return null;

        let bestResult = null;

        for (let i = ti; i < targetLower.length; i++) {
            if (targetLower[i] === query[qi]) {
                // Try matching here
                const newIndices = indices.concat([i]);
                const result = root.fuzzyMatchRecursive(query, targetLower, targetOrig, qi + 1, i + 1, newIndices, depth + 1);
                if (result && (!bestResult || result.score > bestResult.score)) {
                    bestResult = result;
                }
                // Only try the first few alternatives to keep performance sane
                if (depth > 3) break;
            }
        }
        return bestResult;
    }

    function scoreMatch(indices, targetLower, targetOrig) {
        let score = 0;
        let consecutive = 0;

        for (let i = 0; i < indices.length; i++) {
            const idx = indices[i];
            score += 1;  // base point per match

            // First char bonus
            if (idx === 0) score += 10;

            // Consecutive bonus
            if (i > 0 && idx === indices[i - 1] + 1) {
                consecutive++;
                score += consecutive * 2;
            } else {
                // Gap penalty (mild)
                if (i > 0) {
                    const gap = idx - indices[i - 1] - 1;
                    score -= Math.min(gap, 3);
                }
                consecutive = 0;
            }

            // Word boundary bonus
            if (idx === 0 || " -_/".indexOf(targetLower[idx - 1]) !== -1) {
                score += 5;
            }

            // CamelCase bonus
            if (idx > 0 && targetOrig[idx - 1] === targetOrig[idx - 1].toLowerCase()
                && targetOrig[idx] === targetOrig[idx].toUpperCase()
                && targetOrig[idx] !== targetOrig[idx].toLowerCase()) {
                score += 3;
            }
        }

        // Length penalty: prefer shorter targets (less noise)
        score -= Math.floor(targetLower.length / 10);

        return score;
    }

    // ─── Highlight rendering ─────────────────────────────────────────
    // Takes a string and array of matched indices, returns RichText HTML
    // with matched chars in the given highlight color (accent by default).
    function highlightMatch(text, indices, hlColor) {
        if (!indices || indices.length === 0) {
            return escapeHtml(text);
        }

        const indexSet = {};
        for (let i = 0; i < indices.length; i++) {
            indexSet[indices[i]] = true;
        }

        let result = "";
        let inHighlight = false;

        for (let i = 0; i < text.length; i++) {
            const isMatch = indexSet[i] === true;
            if (isMatch && !inHighlight) {
                result += '<span style="color:' + (hlColor || Theme.accent) + ';font-weight:bold">';
                inHighlight = true;
            } else if (!isMatch && inHighlight) {
                result += '</span>';
                inHighlight = false;
            }
            result += escapeHtml(text[i]);
        }
        if (inHighlight) result += '</span>';
        return result;
    }

    function escapeHtml(str) {
        return str.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }

    // ─── Filtering (all modes) ───────────────────────────────────────
    function updateFilter() {
        // Do no work while hidden. In particular, the desktop-entry scan emits
        // many incremental changes at login; ignoring them here keeps startup
        // cheap without changing what the finder shows once it is opened.
        if (!root.panelOpen) return;
        const items = getSourceItems();
        if (root.query === "") {
            // No query — show all items without highlighting
            let result = [];
            const limit = Math.min(items.length, 50);
            for (let i = 0; i < limit; i++) {
                result.push({
                    name: items[i].name,
                    subtitle: items[i].subtitle || "",
                    data: items[i],
                    matchIndices: []
                });
            }
            root.filteredItems = result;
        } else {
            let scored = [];
            for (let i = 0; i < items.length; i++) {
                const item = items[i];
                // Match against name primarily
                const nameResult = fuzzyMatch(root.query, item.name);
                // Also try matching against subtitle for better recall
                const subResult = item.subtitle ? fuzzyMatch(root.query, item.subtitle) : null;
                // Also try keywords (semicolon-separated, treated as space-separated terms)
                const kwResult = item.keywords ? fuzzyMatch(root.query, item.keywords.replace(/;/g, " ")) : null;

                let bestScore = 0;
                let bestIndices = [];
                let matchedField = "name";

                if (nameResult) {
                    bestScore = nameResult.score;
                    bestIndices = nameResult.indices;
                }
                if (subResult && subResult.score > bestScore) {
                    bestScore = subResult.score;
                    bestIndices = subResult.indices;
                    matchedField = "subtitle";
                }
                if (kwResult && kwResult.score > bestScore) {
                    // Keywords matched — show as name match (no highlight on keywords)
                    bestScore = kwResult.score;
                    bestIndices = [];
                    matchedField = "name";
                }

                if (bestScore > 0) {
                    scored.push({
                        name: item.name,
                        subtitle: item.subtitle || "",
                        data: item,
                        score: bestScore,
                        matchIndices: matchedField === "name" ? bestIndices : [],
                        subtitleIndices: matchedField === "subtitle" ? bestIndices : []
                    });
                }
            }
            scored.sort((a, b) => b.score - a.score);
            root.filteredItems = scored.slice(0, 50);
        }
        root.selectedIndex = 0;
    }

    function getSourceItems() {
        switch (root.currentMode) {
            case "apps":
                const entries = DesktopEntries.applications.values;
                let apps = [];
                for (let i = 0; i < entries.length; i++) {
                    const e = entries[i];
                    apps.push({
                        name: e.name,
                        subtitle: e.comment || e.genericName || "",
                        keywords: (e.keywords || []).join(";"),
                        entry: e,
                        type: "app"
                    });
                    // Include desktop actions as separate entries
                    if (e.actions && e.actions.length > 0) {
                        for (let j = 0; j < e.actions.length; j++) {
                            const action = e.actions[j];
                            apps.push({
                                name: e.name + " — " + action.name,
                                subtitle: "",
                                keywords: "",
                                entry: e,
                                action: action,
                                type: "app"
                            });
                        }
                    }
                }
                return apps;
            case "screenshot":
                return root.screenshotActions.map(a => ({
                    name: a.name,
                    subtitle: a.icon,
                    cmd: a.cmd,
                    type: "screenshot"
                }));
            case "keybinds":
                return root.allKeybinds.map(k => ({
                    name: k.name,
                    subtitle: k.subtitle,
                    dispatcher: k.dispatcher,
                    arg: k.arg,
                    type: "keybind"
                }));
            case "custom":
                return FinderServer.customItems.map(item => ({
                    name: item,
                    subtitle: "",
                    type: "custom"
                }));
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
                                    return root.escapeHtml(d.name);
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
                                    return root.escapeHtml(truncated);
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
            spacing: Tui.TuiMetrics.cellWidth * 0.75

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
