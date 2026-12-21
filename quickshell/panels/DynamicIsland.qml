import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.components as Tui
import qs.widgets as Widgets

// Dynamic Island — a centered drop-down panel below the top bar.
// Replaces the right-side context panel: clicking a status button (or using
// IPC shortcuts) drops the island down from the top center with the matching
// context content. It keeps the same TUI frame chrome as the rest of the shell.
PanelWindow {
    id: root

    anchors.top: true
    anchors.left: true
    anchors.right: true

    // Sit just below the top bar.
    margins.top: Theme.topPanelHeight + 12

    readonly property bool isOpen: PanelState.rightPanelContext !== ""
    readonly property string contextTitle: PanelKeys.titleFor(PanelState.rightPanelContext)

    // Compact menu, wider for content-heavy panels.
    readonly property int preferredIslandWidth: {
        switch (PanelState.rightPanelContext) {
            case "theme":         return 760;
            case "keybinds":      return 640;
            case "defaults":      return 620;
            case "notifications": return 520;
            case "wifi":          return 500;
            case "bluetooth":     return 500;
            default:              return 440;
        }
    }

    // Ensure header (title + section buttons + pin/back) and key-hint row
    // don't clip; clamp to screen so the island stays on-screen.
    readonly property int maxIslandWidth: root.screen
        ? Math.max(360, root.screen.width - 48)
        : 900
    readonly property int headerNeededWidth: headerRow.implicitWidth + (Theme.borderWidth + Theme.panelPadding) * 2 + 8
    readonly property int hintsNeededWidth: keyHints.implicitWidth + (Theme.borderWidth + Theme.panelPadding) * 2 + 8
    readonly property int islandWidth: Math.min(
        root.maxIslandWidth,
        Math.max(root.preferredIslandWidth, root.headerNeededWidth, root.hintsNeededWidth)
    )

    // Preferred content height per context (before clamping to screen).
    function preferredContentHeight() {
        switch (PanelState.rightPanelContext) {
            case "menu":          return 260;
            case "volume":        return 420;
            case "brightness":    return 220;
            case "wifi":          return 460;
            case "bluetooth":     return 420;
            case "power":         return 300;
            case "notifications": return 420;
            case "keybinds":      return 520;
            case "theme":         return 700;
            case "defaults":      return 420;
            default:              return 320;
        }
    }

    // Header + paddings + fixed keyhints bar chrome inside the frame.
    readonly property int islandChrome: (Theme.borderWidth + Theme.panelPadding) * 2
        + headerRow.implicitHeight + Theme.panelPadding // header (measured)
        + (Tui.TuiMetrics.lineHeight + Theme.itemSpacing + 10) // keyhints bar
        + (Theme.itemSpacing * 3) + 12

    readonly property int maxIslandHeight: root.screen
        ? Math.max(300, root.screen.height - Theme.topPanelHeight - 48)
        : 760

    readonly property int islandHeight: Math.min(
        root.maxIslandHeight,
        Math.max(220, root.preferredContentHeight() + root.islandChrome)
    )

    // Shadow (matches FinderPopup / hyprland decoration.shadow).
    readonly property int shadowOffsetX: 10
    readonly property int shadowOffsetY: 10
    readonly property color shadowColor: "#bf000000"

    implicitHeight: islandHeight + 40
    exclusionMode: ExclusionMode.Ignore
    visible: isOpen
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "shell-island"
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // ─── Focus grab: close on click outside ──────────────────────────
    // Same delayed-arm pattern as FinderPopup: Hyprland can clear a grab that
    // is taken before the layer surface is mapped.
    property bool grabArmed: false

    // ─── Keyboard navigation ─────────────────────────────────────────
    property int keyFocusAttempts: 0

    function activeWidget() { return contentLoader.item; }

    function moveSection(delta) {
        const sections = PanelKeys.sections;
        if (sections.length === 0) return;
        let index = -1;
        for (let i = 0; i < sections.length; i++) {
            if (sections[i].context === PanelState.rightPanelContext) { index = i; break; }
        }
        index = index === -1 ? (delta > 0 ? 0 : sections.length - 1)
                             : (index + delta + sections.length) % sections.length;
        PanelState.showRight(sections[index].context);
    }

    function handlePanelKey(event) {
        const key = PanelKeys.eventKey(event);
        if (key === "") return false;

        const widget = root.activeWidget();
        // When defaults panel is in custom-input mode, don't steal keys from the text field.
        // Keep Esc/section switching as panel globals; let Backspace/Enter/type go to the input.
        if (PanelState.rightPanelContext === "defaults" && widget && widget.pickerOpen && widget.customMode) {
            const g = PanelKeys.globalFor(key);
            const allowGlobal = g && (g.action === "close" || g.action === "nextSection" || g.action === "prevSection");
            if (!allowGlobal) return false;
        }

        // Destructive power actions are one keystroke away. Swallow auto-repeat
        // for the power context so holding a key can never arm-and-confirm.
        if (event.isAutoRepeat && PanelState.rightPanelContext === "power") return true;

        // In the power menu, esc cancels an armed action before closing.
        if (PanelState.rightPanelContext === "power" && key === "esc"
                && widget && widget.confirmIndex >= 0) {
            widget.confirmIndex = -1;
            widget.confirmRemaining = 0;
            return true;
        }

        const global = PanelKeys.globalFor(key);
        if (global) {
            switch (global.action) {
                case "close":       PanelState.closeRight(); return true;
                case "back":
                    if (PanelState.rightPanelCanGoBack) PanelState.goBackToMenu();
                    else PanelState.closeRight();
                    return true;
                case "nextSection": root.moveSection(1); return true;
                case "prevSection": root.moveSection(-1); return true;
            }
        }

        if (!widget || typeof widget.handlePanelAction !== "function") return false;
        const binding = PanelKeys.actionFor(PanelState.rightPanelContext, key);
        if (!binding) return false;
        return widget.handlePanelAction(binding.action, binding.arg) !== false;
    }

    FocusScope {
        id: keyHandler
        anchors.fill: parent
        focus: root.isOpen

        Keys.onPressed: event => {
            if (root.handlePanelKey(event)) event.accepted = true;
        }
    }

    Timer {
        id: keyFocusTimer
        interval: 30
        repeat: true
        running: false
        onTriggered: {
            if (!root.isOpen) {
                stop();
                return;
            }
            if (!keyHandler.activeFocus) keyHandler.forceActiveFocus();
            if (++root.keyFocusAttempts >= 20) stop();
        }
    }

    onIsOpenChanged: {
        grabArmTimer.stop();
        grabSettleTimer.stop();
        grabArmed = false;
        if (isOpen) {
            grabArmTimer.restart();
            root.keyFocusAttempts = 0;
            keyFocusTimer.restart();
        } else {
            keyFocusTimer.stop();
            if (grab.active) grab.active = false;
        }
    }

    Timer {
        id: grabArmTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (!root.isOpen) return;
            grab.active = true;
            grabSettleTimer.restart();
        }
    }

    Timer {
        id: grabSettleTimer
        interval: 80
        repeat: false
        onTriggered: if (root.isOpen) root.grabArmed = true;
    }

    HyprlandFocusGrab {
        id: grab
        active: false
        windows: [root]
        onCleared: {
            if (!root.isOpen) return;
            if (PanelState.themeProcessRunning) {
                // Theme/wallpaper operations can churn focus; keep the island up.
                grabArmTimer.restart();
                return;
            }
            if (!root.grabArmed) {
                grabArmTimer.restart();
                return;
            }
            PanelState.closeRight();
        }
    }

    Connections {
        target: PanelState
        function onRightPanelContextChanged() {
            if (!root.isOpen) return;
            root.keyFocusAttempts = 0;
            keyFocusTimer.restart();
            if (contentFlick) contentFlick.contentY = 0;
        }
    }

    // ─── Centered island stage ───────────────────────────────────────
    Item {
        id: stage
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.islandWidth
        height: root.islandHeight

        y: root.isOpen ? 0 : -24
        opacity: root.isOpen ? 1 : 0
        scale: root.isOpen ? 1.0 : 0.96

        Behavior on y {
            NumberAnimation { duration: Theme.animDurationSlow; easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
            NumberAnimation { duration: Theme.animDuration; easing.type: Easing.OutCubic }
        }
        Behavior on scale {
            NumberAnimation { duration: Theme.animDurationSlow; easing.type: Easing.OutCubic }
        }
        Behavior on width {
            NumberAnimation { duration: Theme.animDurationSlow; easing.type: Easing.OutCubic }
        }
        Behavior on height {
            NumberAnimation { duration: Theme.animDurationSlow; easing.type: Easing.OutCubic }
        }

        // Hard shadow: solid offset block (matches shell shadow language).
        Rectangle {
            id: shadowBase
            x: root.shadowOffsetX
            y: root.shadowOffsetY
            width: stage.width
            height: stage.height
            color: root.shadowColor
        }

        // Eat clicks on the island itself so they don't hit the dismiss area.
        MouseArea {
            anchors.fill: parent
            onClicked: {} // swallow
        }

        // ─── Island frame ────────────────────────────────────────────
        Tui.TuiPanel {
            anchors.fill: parent

            ColumnLayout {
                anchors.fill: parent
                spacing: Theme.itemSpacing

                // ─── Header: title + section glyphs + pin/back ────
                RowLayout {
                    id: headerRow
                    Layout.fillWidth: true
                    spacing: Theme.itemSpacing

                    Tui.TuiText {
                        text: "◆ " + root.contextTitle
                        textColor: Theme.titleColor
                        font.bold: true
                        Layout.fillWidth: true
                        Layout.minimumWidth: Tui.TuiMetrics.cellWidth * 8
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignLeft
                    }

                    // Quick section dots/glyphs so the island feels like a switcher.
                    Row {
                        id: sectionRow
                        spacing: 2
                        visible: root.isOpen
                        Repeater {
                            model: PanelKeys.sections
                            Tui.TuiButton {
                                required property var modelData
                                text: modelData.glyph
                                fontSize: Theme.fontSizeSmall
                                width: Tui.TuiMetrics.cellWidth * 2
                                height: Tui.TuiMetrics.lineHeight
                                active: PanelState.rightPanelContext === modelData.context
                                activeColor: Theme.accent
                                onClicked: PanelState.showRight(modelData.context)
                            }
                        }
                    }

                    Tui.TuiButton {
                        text: PanelState.isPinned(PanelState.rightPanelContext) ? "󰐃 pin" : "󰐄 pin"
                        variant: "body"
                        width: Tui.TuiMetrics.cellWidth * 8
                        height: Tui.TuiMetrics.lineHeight + Theme.panelPadding
                        visible: PanelState.rightPanelContext !== ""
                        active: PanelState.isPinned(PanelState.rightPanelContext)
                        activeColor: Theme.accentSecondary
                        onClicked: PanelState.togglePinned(PanelState.rightPanelContext)
                    }

                    Tui.TuiButton {
                        text: "◀ back"
                        variant: "body"
                        width: Tui.TuiMetrics.cellWidth * 8
                        height: Tui.TuiMetrics.lineHeight + Theme.panelPadding
                        visible: PanelState.rightPanelCanGoBack
                        onClicked: PanelState.goBackToMenu()
                    }
                }

                // ─── Context content ─────────────────────────────────
                // Scrollable so panels never clip when content exceeds the island
                // height (also lets content grow naturally up to the max height).
                Flickable {
                    id: contentFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height
                    contentWidth: width
                    contentHeight: contentInner.implicitHeight

                    ScrollBar.vertical: ScrollBar {
                        policy: contentFlick.contentHeight > contentFlick.height
                            ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                    }

                    Item {
                        id: contentInner
                        width: contentFlick.width
                        implicitHeight: {
                            const childH = (contentLoader.item && contentLoader.item.implicitHeight > 0)
                                ? contentLoader.item.implicitHeight : 0;
                            return Math.max(contentFlick.height, childH, preferredMin);
                        }
                        height: implicitHeight

                        // Fallback minimum so content is scrollable on small screens
                        // even when the widget doesn't report implicitHeight.
                        // Theme manages its own fixed-header + scrolling layout.
                        readonly property int preferredMin: PanelState.rightPanelContext === "theme" ? 0 : root.preferredContentHeight()

                        Loader {
                            id: contentLoader
                            width: parent.width
                            height: parent.height
                            active: PanelState.rightPanelContext !== ""
                            sourceComponent: {
                                switch (PanelState.rightPanelContext) {
                                    case "volume":        return volumeComponent;
                                    case "brightness":    return brightnessComponent;
                                    case "wifi":          return wifiComponent;
                                    case "bluetooth":     return bluetoothComponent;
                                    case "power":         return powerComponent;
                                    case "notifications": return notificationComponent;
                                    case "keybinds":      return keybindsComponent;
                                    case "menu":          return menuComponent;
                                    case "theme":         return themeComponent;
                                    case "defaults":      return defaultsComponent;
                                    default:              return null;
                                }
                            }
                        }
                    }
                }

                // ─── Fixed key hints bar (always visible) ────────────
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: Theme.borderFaint
                    opacity: 0.6
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: Tui.TuiMetrics.lineHeight

                    Widgets.FooterHints {
                        id: keyHints
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: Tui.TuiMetrics.lineHeight
                    }
                }
            }
        }
    }

    // ─── Lazily instantiated context widgets ─────────────────────────
    Component { id: volumeComponent;        Widgets.VolumeControl { anchors.fill: parent } }
    Component { id: brightnessComponent;    Widgets.BrightnessControl { anchors.fill: parent } }
    Component { id: wifiComponent;          Widgets.WiFiPanel { anchors.fill: parent } }
    Component { id: bluetoothComponent;     Widgets.BluetoothPanel { anchors.fill: parent } }
    Component { id: powerComponent;         Widgets.PowerMenu { anchors.fill: parent } }
    Component { id: notificationComponent;  Widgets.NotificationList { anchors.fill: parent } }
    Component { id: keybindsComponent;      Widgets.KeybindSheet { anchors.fill: parent } }
    Component { id: menuComponent;          Widgets.ContextMenu { anchors.fill: parent } }
    Component { id: themeComponent;         Widgets.ThemePanel { anchors.fill: parent } }
    Component { id: defaultsComponent;      Widgets.DefaultAppsPanel { anchors.fill: parent } }
}
