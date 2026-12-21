pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property string qsh: Quickshell.env("HOME") + "/.local/bin/qsh"

    // Which panel is currently active (empty = none)
    // Values: "left", "right", ""
    property string activePanel: ""

    // What content the dynamic island / right context panel should show.
    // Values: "volume", "brightness", "wifi", "bluetooth", "power", "notifications", "keybinds", "menu", "theme", "defaults", ""
    property string rightPanelContext: ""

    // Last expanded context, used by toggleRight() so the panel reopens where
    // it was left instead of always resetting to the menu.
    property string lastRightContext: "menu"

    // Requested finder mode (set before opening finder, consumed by Finder on visible)
    // Values: "apps", "screenshot", "keybinds", "" (empty = default/apps)
    property string finderRequestedMode: ""

    // Whether the floating Finder popup is visible
    property bool finderVisible: false

    // Whether the date hover popup is visible
    property bool datePopupVisible: false

    // Guard: while true the right panel must not auto-close (e.g. during
    // theme wallpaper/sync operations whose IPC churn can clear the focus grab).
    property bool themeProcessRunning: false

    // Whether left panel is expanded
    property bool leftExpanded: false

    // Theme switcher: whether colours are synced to the active wallpaper.
    // When true, picking a wallpaper re-derives the palette from it; when
    // false, the colour scheme is chosen from a preset instead.
    // Persisted in settings.json (key "theme.syncedToWallpaper") so it survives
    // sessions and can be shared by other tools.
    property bool themeSyncedToWallpaper: true

    // Persisted matugen material scheme type (default scheme-expressive).
    // Decoupled from themeSyncedToWallpaper; applies to image theming.
    property string themeScheme: "scheme-expressive"

    // Pinned context buttons shown in the top-right status cluster.
    // Order matters (supports drag/drop reorder in StatusButtons).
    property var pinnedContexts: ["volume", "wifi", "notifications", "menu"]
    property bool pinnedContextsLoaded: false

    // ─── Theme result toasts ─────────────────────────────────────────
    // Consumed by ToastOverlay. `error` selects the toast's border colour.
    signal toastRequested(string title, string body, bool error)

    function showToast(title: string, body: string, error: bool) {
        toastRequested(title, body, !!error);
    }

    // Re-read theme settings after a successful qsh apply. The panel must not
    // optimistically flip toggles: qsh only persists state after generation
    // succeeds.
    function reloadSettings() {
        getProc.command = [root.qsh, "settings", "get", "theme.syncedToWallpaper"];
        getProc.running = true;
        schemeProc.command = [root.qsh, "settings", "get", "theme.scheme"];
        schemeProc.running = true;
        pinnedProc.command = [root.qsh, "settings", "get", "panel.pinnedContexts"];
        pinnedProc.running = true;
    }

    function savePinnedContexts() {
        const value = JSON.stringify(root.pinnedContexts || []);
        setPinnedProc.command = [root.qsh, "settings", "set", "panel.pinnedContexts", value];
        setPinnedProc.running = true;
    }

    function isPinned(context: string): bool {
        return (root.pinnedContexts || []).indexOf(context) !== -1;
    }

    function togglePinned(context: string) {
        if (!context) return;
        const list = (root.pinnedContexts || []).slice();
        const idx = list.indexOf(context);
        if (idx === -1) list.push(context);
        else list.splice(idx, 1);
        // Never allow an empty bar; keep menu available.
        if (list.length === 0) list.push("menu");
        root.pinnedContexts = list;
        savePinnedContexts();
    }

    function movePinned(context: string, toIndex: int) {
        const list = (root.pinnedContexts || []).slice();
        const from = list.indexOf(context);
        if (from === -1) return;
        let dest = Math.max(0, Math.min(toIndex, list.length - 1));
        if (from === dest) return;
        list.splice(from, 1);
        if (dest > list.length) dest = list.length;
        list.splice(dest, 0, context);
        root.pinnedContexts = list;
        savePinnedContexts();
    }

    // Set the sync pref and persist it for future sessions.
    function setSyncedToWallpaper(value: bool) {
        themeSyncedToWallpaper = !!value;
        setProc.command = [root.qsh, "settings", "set", "theme.syncedToWallpaper", themeSyncedToWallpaper ? "true" : "false"];
        setProc.running = true;
    }

    // Loads the persisted values on startup (before any UX reads them).
    Component.onCompleted: reloadSettings()

    Process {
        id: getProc
        running: false
        stdout: SplitParser {
            onRead: data => {
                const v = data.trim();
                // Missing/empty means "keep the default synced-on state".
                if (v !== "") root.themeSyncedToWallpaper = (v !== "false");
            }
        }
    }

    Process {
        id: schemeProc
        running: false
        stdout: SplitParser {
            onRead: data => {
                const v = data.trim();
                if (v) root.themeScheme = v;
            }
        }
    }

    Process {
        id: setProc
        running: false
    }

    Process {
        id: pinnedProc
        running: false
        stdout: SplitParser {
            onRead: data => {
                const v = (data || "").trim();
                if (!v) return;
                try {
                    const parsed = JSON.parse(v);
                    if (Array.isArray(parsed) && parsed.length > 0) {
                        const allowed = ["volume", "brightness", "wifi", "bluetooth", "power", "notifications", "keybinds", "menu", "theme", "defaults"];
                        const cleaned = [];
                        for (let i = 0; i < parsed.length; i++) {
                            const item = String(parsed[i]);
                            if (allowed.indexOf(item) !== -1 && cleaned.indexOf(item) === -1)
                                cleaned.push(item);
                        }
                        if (cleaned.length > 0)
                            root.pinnedContexts = cleaned;
                    }
                } catch (e) {
                    // Ignore malformed persisted value and keep defaults.
                }
                root.pinnedContextsLoaded = true;
            }
        }
        onRunningChanged: {
            if (!running && !root.pinnedContextsLoaded)
                root.pinnedContextsLoaded = true;
        }
    }

    Process {
        id: setPinnedProc
        running: false
    }

    // ─── OSD signals ─────────────────────────────────────────────────
    // These are emitted by IPC and consumed by OsdOverlay via Connections
    signal osdRequested(type: string, value: real, muted: bool)

    // Lock screen signal
    signal lockRequested()

    function showOsd(type: string, value: real, muted: bool) {
        osdRequested(type, value, muted || false);
    }

    function requestLock() {
        lockRequested();
    }

    function toggleLeft() {
        if (leftExpanded) {
            leftExpanded = false;
            if (activePanel === "left") activePanel = "";
        } else {
            leftExpanded = true;
            activePanel = "left";
            // Close right if open
            rightPanelContext = "";
            // Close finder if open
            finderVisible = false;
        }
    }

    // Show a context unconditionally (used by panel keyboard navigation and
    // the section menu). Unlike openRight(), selecting the already-visible
    // context does not close the panel.
    function showRight(context: string) {
        if (context === "") return;
        rightPanelContext = context;
        activePanel = "right";
        lastRightContext = context;
        // Collapse left if expanded
        leftExpanded = false;
        // Close finder if open
        finderVisible = false;
    }

    function openRight(context: string) {
        if (activePanel === "right" && rightPanelContext === context) {
            // Toggle off if same context clicked again
            closeRight();
        } else {
            showRight(context);
        }
    }

    function toggleRight() {
        if (rightPanelContext !== "") {
            closeRight();
        } else {
            // Always open to the base menu (super+p entry point).
            showRight("menu");
        }
    }

    function closeRight() {
        rightPanelContext = "";
        if (activePanel === "right") activePanel = "";
    }

    // Return to the context menu list (keeps the right panel open).
    function goBackToMenu() {
        if (activePanel !== "right") {
            activePanel = "right";
            leftExpanded = false;
        }
        rightPanelContext = "menu";
        lastRightContext = "menu";
    }

    // True while the right panel is showing an actual sub-content (not the
    // menu list itself), so the header can offer a back button.
    readonly property bool rightPanelCanGoBack: activePanel === "right" && rightPanelContext !== "" && rightPanelContext !== "menu"

    function toggleFinder() {
        if (finderVisible) {
            closeFinder();
        } else {
            finderVisible = true;
            // Close other panels / overlays
            rightPanelContext = "";
            leftExpanded = false;
            activePanel = "";
            datePopupVisible = false;
        }
    }

    function openFinder(mode: string) {
        finderRequestedMode = mode;
        finderVisible = true;
        // Close other panels / overlays
        rightPanelContext = "";
        leftExpanded = false;
        activePanel = "";
        datePopupVisible = false;
    }

    function closeFinder() {
        finderVisible = false;
    }

    function closeAll() {
        activePanel = "";
        rightPanelContext = "";
        leftExpanded = false;
        finderVisible = false;
        datePopupVisible = false;
    }

    function closeDatePopup() {
        datePopupVisible = false;
    }
}
