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
    readonly property int islandWidth: {
        switch (PanelState.rightPanelContext) {
            case "theme":         return 760;
            case "keybinds":      return 640;
            case "notifications": return 520;
            case "wifi":          return 500;
            case "bluetooth":     return 500;
            default:              return 440;
        }
    }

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
            default:              return 320;
        }
    }

    // Header + paddings + fixed keyhints bar chrome inside the frame.
    readonly property int islandChrome: (Theme.borderWidth + Theme.panelPadding) * 2
        + (Tui.TuiMetrics.lineHeight + Theme.panelPadding) // header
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

    function activeWidget() {
        switch (PanelState.rightPanelContext) {
            case "volume":        return volumeLoader.item;
            case "brightness":    return brightnessLoader.item;
            case "wifi":          return wifiLoader.item;
            case "bluetooth":     return bluetoothLoader.item;
            case "power":         return powerLoader.item;
            case "notifications": return notificationLoader.item;
            case "keybinds":      return keybindsLoader.item;
            case "menu":          return menuLoader.item;
            case "theme":         return themeLoader.item;
            default:              return null;
        }
    }

    function moveSection(delta) {
        const sections = PanelKeys.sections;
        if (sections.length === 0) return;

        let index = -1;
        for (let i = 0; i < sections.length; i++) {
            if (sections[i].context === PanelState.rightPanelContext) {
                index = i;
                break;
            }
        }

        if (index === -1) {
            index = delta > 0 ? 0 : sections.length - 1;
        } else {
            index = (index + delta + sections.length) % sections.length;
        }
        PanelState.showRight(sections[index].context);
    }

    function handlePanelKey(event) {
        const key = PanelKeys.eventKey(event);
        if (key === "") return false;

        // Destructive power actions are one keystroke away. Swallow auto-repeat
        // for the power context so holding a key can never arm-and-confirm.
        if (event.isAutoRepeat && PanelState.rightPanelContext === "power") return true;

        // In the power menu, esc cancels an armed action before closing.
        if (PanelState.rightPanelContext === "power" && key === "esc"
                && powerLoader.item && powerLoader.item.confirmIndex >= 0) {
            powerLoader.item.confirmIndex = -1;
            powerLoader.item.confirmRemaining = 0;
            return true;
        }

        const global = PanelKeys.globalFor(key);
        if (global) {
            switch (global.action) {
                case "close":
                    PanelState.closeRight();
                    return true;
                case "back":
                    if (PanelState.rightPanelCanGoBack) PanelState.goBackToMenu();
                    else PanelState.closeRight();
                    return true;
                case "nextSection":
                    root.moveSection(1);
                    return true;
                case "prevSection":
                    root.moveSection(-1);
                    return true;
            }
        }

        const widget = root.activeWidget();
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
        interval: 120
        repeat: false
        onTriggered: {
            if (!root.isOpen) return;
            grab.active = true;
            grabSettleTimer.restart();
        }
    }

    Timer {
        id: grabSettleTimer
        interval: 180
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

                // ─── Header: title + section glyphs + back button ────
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.itemSpacing

                    Tui.TuiText {
                        text: "◆ " + root.contextTitle
                        textColor: Theme.titleColor
                        font.bold: true
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignLeft
                    }

                    // Quick section dots/glyphs so the island feels like a switcher.
                    Row {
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
                            const childH = (activeLoader && activeLoader.item && activeLoader.item.implicitHeight > 0)
                                ? activeLoader.item.implicitHeight : 0;
                            return Math.max(contentFlick.height, childH, preferredMin);
                        }
                        height: implicitHeight

                        readonly property var activeLoader: {
                            switch (PanelState.rightPanelContext) {
                                case "volume":        return volumeLoader;
                                case "brightness":    return brightnessLoader;
                                case "wifi":          return wifiLoader;
                                case "bluetooth":     return bluetoothLoader;
                                case "power":         return powerLoader;
                                case "notifications": return notificationLoader;
                                case "keybinds":      return keybindsLoader;
                                case "menu":          return menuLoader;
                                case "theme":         return themeLoader;
                                default:              return null;
                            }
                        }

                        // Fallback minimum so content is scrollable on small screens
                        // even when the widget doesn't report implicitHeight.
                        // Theme manages its own fixed-header + scrolling layout.
                        readonly property int preferredMin: PanelState.rightPanelContext === "theme" ? 0 : root.preferredContentHeight()

                        Loader { id: volumeLoader;        active: PanelState.rightPanelContext === "volume";        width: parent.width; height: parent.height; sourceComponent: volumeComponent }
                        Loader { id: brightnessLoader;    active: PanelState.rightPanelContext === "brightness";    width: parent.width; height: parent.height; sourceComponent: brightnessComponent }
                        Loader { id: wifiLoader;          active: PanelState.rightPanelContext === "wifi";          width: parent.width; height: parent.height; sourceComponent: wifiComponent }
                        Loader { id: bluetoothLoader;     active: PanelState.rightPanelContext === "bluetooth";     width: parent.width; height: parent.height; sourceComponent: bluetoothComponent }
                        Loader { id: powerLoader;         active: PanelState.rightPanelContext === "power";         width: parent.width; height: parent.height; sourceComponent: powerComponent }
                        Loader { id: notificationLoader;  active: PanelState.rightPanelContext === "notifications"; width: parent.width; height: parent.height; sourceComponent: notificationComponent }
                        Loader { id: keybindsLoader;      active: PanelState.rightPanelContext === "keybinds";      width: parent.width; height: parent.height; sourceComponent: keybindsComponent }
                        Loader { id: menuLoader;          active: PanelState.rightPanelContext === "menu";          width: parent.width; height: parent.height; sourceComponent: menuComponent }
                        Loader { id: themeLoader;         active: PanelState.rightPanelContext === "theme";         width: parent.width; height: parent.height; sourceComponent: themeComponent }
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
}
