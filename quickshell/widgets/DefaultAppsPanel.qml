import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.components as Tui

// Default applications panel — configure the system/shell default apps.
// Source of truth: `qsh apps ...` (persisted in quickshell settings).
// For each slot we can pick an installed desktop app or enter a custom command/URL.
Item {
    id: root
    implicitHeight: mainColumn.implicitHeight

    readonly property string qsh: Quickshell.env("HOME") + "/.local/bin/qsh"

    // Slots (keep in sync with qsh apps slots)
    readonly property var slots: [
        { name: "browser",     label: "Web browser",     icon: "󰖟", hint: "desktop app or https:// URL" },
        { name: "terminal",    label: "Terminal",        icon: "", hint: "desktop app or command" },
        { name: "fileManager", label: "File manager",    icon: "󰉋", hint: "desktop app or command (yazi = floating)" },
        { name: "editor",      label: "Text editor",     icon: "󰈙", hint: "desktop app or command (launched in terminal)" },
        { name: "pdf",         label: "PDF viewer",      icon: "󰈦", hint: "desktop app or command" },
        { name: "image",       label: "Image viewer",    icon: "󰋩", hint: "desktop app or command" },
        { name: "video",       label: "Video player",    icon: "󰕧", hint: "desktop app or command" },
        { name: "audio",       label: "Audio player",    icon: "󰎆", hint: "desktop app or command" },
        { name: "archive",     label: "Archive manager", icon: "󰀼", hint: "desktop app or command" },
        { name: "email",       label: "Email",           icon: "󰇮", hint: "desktop app, mailto app, or https:// URL" },
        { name: "calendar",    label: "Calendar",        icon: "󰃭", hint: "desktop app or https:// URL" }
    ]

    // Per-slot current value
    property var values: ({ browser: "", terminal: "", fileManager: "", editor: "", pdf: "", image: "", video: "", audio: "", archive: "", email: "", calendar: "" })

    // selection / picker state
    property int selectedIndex: 0
    property string activeSlot: ""        // slot being edited
    property bool pickerOpen: false
    property bool customMode: false        // false = pick desktop app, true = custom input
    property string customText: ""
    property var options: []               // [{label, value, detail}]
    property int optionIndex: 0
    property bool loading: false
    property string statusMsg: ""

    function slotAt(i) { return root.slots[i]; }
    function currentValue(name) { return root.values[name] || ""; }

    function refresh() {
        listProc.buf = "";
        listProc.command = [root.qsh, "apps", "list"];
        listProc.running = true;
    }

    Component.onCompleted: refresh()

    // Load all slot values at once (name<TAB>label<TAB>value).
    Process {
        id: listProc
        property string buf: ""
        running: false
        stdout: SplitParser { onRead: data => { listProc.buf += data + "\n"; } }
        onRunningChanged: {
            if (running) { buf = ""; return; }
            const lines = buf.split("\n");
            const nv = Object.assign({}, root.values);
            for (let i = 0; i < lines.length; i++) {
                const line = lines[i].trim();
                if (!line) continue;
                const parts = line.split("\t");
                if (parts.length >= 3) {
                    nv[parts[0].trim()] = parts[2].trim();
                }
            }
            root.values = nv;
        }
    }

    // Options loader (desktop apps)
    Process {
        id: optionsProc
        property string buf: ""
        running: false
        stdout: SplitParser { onRead: data => { optionsProc.buf += data + "\n"; } }
        onRunningChanged: {
            if (running) { buf = ""; root.loading = true; return; }
            root.loading = false;
            const lines = buf.split("\n");
            let arr = [];
            const seen = {};
            for (let i = 0; i < lines.length; i++) {
                const line = lines[i].trim();
                if (!line) continue;
                // format: id\tname\texec
                const parts = line.split("\t");
                const id = (parts[0] || "").trim();
                const name = (parts[1] || "").trim();
                const exec = (parts[2] || "").trim();
                if (!id || !id.endsWith(".desktop")) continue;
                if (seen[id]) continue;
                seen[id] = true;
                arr.push({ label: name || id.replace(/\.desktop$/, ""), value: id, detail: exec || id });
            }
            // sort by label
            arr.sort((a, b) => a.label.toLowerCase().localeCompare(b.label.toLowerCase()));
            // Put current value first marker by moving nothing; UI marks it.
            root.options = arr;
            // position optionIndex on current value
            const cur = root.currentValue(root.activeSlot);
            let idx = 0;
            for (let j = 0; j < arr.length; j++) { if (arr[j].value === cur) { idx = j; break; } }
            root.optionIndex = idx;
        }
    }

    function loadOptions(slotName) {
        const s = slotMeta(slotName);
        // List desktop apps. We use `find`/`grep`-less shell to emit: id\tName\tExec
        // Filter by relevance per slot (loose): browser=http handler, terminal=Terminal=true, fileManager=file manager-ish, editor=text
        const filters = {
            browser: ["WebBrowser"],
            terminal: ["TerminalEmulator"],
            fileManager: ["FileManager"],
            editor: ["TextEditor", "Utility"],
            pdf: ["Office", "Viewer"],
            image: ["Graphics", "Viewer"],
            video: ["Video", "AudioVideo"],
            audio: ["Audio", "AudioVideo"],
            archive: ["Archiving", "Utility", "Compression"],
            email: ["Email", "Network"],
            calendar: ["Calendar", "Office"]
        };
        const want = filters[slotName] || [];
        const wantStr = want.join(",");
        const cmd = "WANT=\"" + wantStr + "\"; for d in \"$HOME/.local/share/applications\" /usr/local/share/applications /usr/share/applications; do " +
            "[ -d \"$d\" ] || continue; for f in \"$d\"/*.desktop; do [ -f \"$f\" ] || continue; " +
            "name=$(grep -m1 '^Name=' \"$f\" | sed 's/^Name=//'); " +
            "exec=$(grep -m1 '^Exec=' \"$f\" | sed 's/^Exec=//' | sed 's/ %[fFuUdDnNickvm]//g'); " +
            "nodisplay=$(grep -m1 '^NoDisplay=' \"$f\" | sed 's/^NoDisplay=//'); " +
            "hidden=$(grep -m1 '^Hidden=' \"$f\" | sed 's/^Hidden=//'); " +
            "mimes=$(grep -m1 '^MimeType=' \"$f\" | sed 's/^MimeType=//'); " +
            "cats=$(grep -m1 '^Categories=' \"$f\" | sed 's/^Categories=//'); " +
            "[ \"$nodisplay\" = \"true\" ] && continue; [ \"$hidden\" = \"true\" ] && continue; " +
            "id=$(basename \"$f\"); " +
            "match=0; if [ -z \"$WANT\" ]; then match=1; else IFS=','; for w in $WANT; do echo \";$cats;\" | grep -qi \";$w;\" && match=1 && break; done; fi; " +
            "[ \"$match\" = \"1\" ] || continue; " +
            "printf '%s\\t%s\\t%s\\t%s\\t%s\\n' \"$id\" \"$name\" \"$exec\" \"$mimes\" \"$cats\"; " +
            "done; done";
        optionsProc.buf = "";
        optionsProc.command = ["bash", "-lc", cmd];
        optionsProc.running = true;
    }

    function slotMeta(name) {
        for (let i = 0; i < root.slots.length; i++) if (root.slots[i].name === name) return root.slots[i];
        return { name: name, label: name, icon: "?", hint: "" };
    }

    function openPicker(slotName) {
        root.activeSlot = slotName;
        root.pickerOpen = true;
        root.customMode = false;
        root.customText = root.currentValue(slotName);
        root.optionIndex = 0;
        root.statusMsg = "";
        loadOptions(slotName);
    }

    function closePicker() {
        root.pickerOpen = false;
        root.activeSlot = "";
        root.customMode = false;
        root.options = [];
        root.statusMsg = "";
    }

    // Apply setter
    Process {
        id: setProc
        property string buf: ""
        property string errBuf: ""
        running: false
        stdout: SplitParser { onRead: data => { setProc.buf += data + "\n"; } }
        stderr: SplitParser { onRead: data => { setProc.errBuf += data + "\n"; } }
        onRunningChanged: {
            if (running) { buf = ""; errBuf = ""; PanelState.themeProcessRunning = true; }
            else { PanelState.themeProcessRunning = false; }
        }
        onExited: (code, status) => {
            if (code === 0) {
                PanelState.showToast("default app set", setProc.buf.trim(), false);
                root.statusMsg = "saved";
                root.refresh();
                root.closePicker();
            } else {
                const msg = setProc.errBuf.trim() || ("failed to set default (exit " + code + ")");
                PanelState.showToast("default app failed", msg, true);
                root.statusMsg = msg;
            }
        }
    }

    Process {
        id: unsetProc
        property string slot: ""
        running: false
        onExited: (code, status) => {
            if (code === 0) {
                PanelState.showToast("default app cleared", unsetProc.slot, false);
                root.statusMsg = "cleared";
                root.refresh();
                root.closePicker();
            } else {
                PanelState.showToast("default app failed", "could not clear " + unsetProc.slot, true);
            }
        }
    }

    function applyValue(slotName, value) {
        if (setProc.running || unsetProc.running) return;
        const v = (value || "").trim();
        if (!v) { root.statusMsg = "value is empty"; return; }
        setProc.command = [root.qsh, "apps", "set", slotName, v];
        setProc.running = true;
    }

    function resetSlot(slotName) {
        // reset by reapplying built-in default via known values
        const defaults = {
            browser: "librewolf.desktop",
            terminal: "kitty.desktop",
            fileManager: "yazi.desktop",
            editor: "nvim.desktop",
            pdf: "",
            image: "",
            video: "",
            audio: "",
            archive: "",
            email: "",
            calendar: ""
        };
        if (!(slotName in defaults)) return;
        const v = defaults[slotName];
        if (!v) {
            // No built-in default: clear the saved setting.
            unsetProc.slot = slotName;
            unsetProc.command = [root.qsh, "settings", "unset", "apps." + slotName];
            unsetProc.running = true;
            return;
        }
        applyValue(slotName, v);
    }

    // ─── Keyboard handling (panel) ───────────────────────────────────
    function moveSelection(delta) {
        if (root.pickerOpen && !root.customMode) {
            const n = root.options.length;
            if (n <= 0) return;
            root.optionIndex = (root.optionIndex + delta + n) % n;
            return;
        }
        const n = root.slots.length;
        root.selectedIndex = (root.selectedIndex + delta + n) % n;
    }

    function activate() {
        if (root.pickerOpen) {
            if (root.customMode) {
                root.applyValue(root.activeSlot, root.customText);
                return;
            }
            if (root.options.length > 0 && root.optionIndex >= 0 && root.optionIndex < root.options.length) {
                root.applyValue(root.activeSlot, root.options[root.optionIndex].value);
            }
            return;
        }
        root.openPicker(root.slots[root.selectedIndex].name);
    }

    function handlePanelAction(action, arg) {
        if (root.pickerOpen && root.customMode) {
            // Let the text input handle typing/enter; only handle explicit reset/mode.
            switch (action) {
                case "mode":
                    root.customMode = false;
                    return true;
                case "reset":
                    if (root.activeSlot) root.resetSlot(root.activeSlot);
                    return true;
            }
            return false;
        }
        switch (action) {
            case "next": root.moveSelection(1); return true;
            case "prev": root.moveSelection(-1); return true;
            case "activate": root.activate(); return true;
            case "mode":
                if (root.pickerOpen) {
                    root.customMode = true;
                    if (!root.customText) root.customText = root.currentValue(root.activeSlot);
                    customInput.text = root.customText;
                    customInput.forceActiveFocus();
                    customInput.selectAll();
                    return true;
                }
                return false;
            case "reset":
                if (root.pickerOpen && root.activeSlot) { root.resetSlot(root.activeSlot); return true; }
                if (!root.pickerOpen) { root.resetSlot(root.slots[root.selectedIndex].name); return true; }
                return false;
        }
        return false;
    }

    // ─── UI ──────────────────────────────────────────────────────────
    ColumnLayout {
        id: mainColumn
        anchors.fill: parent
        spacing: 0

        Tui.TuiText {
            text: "default apps"
            textColor: Theme.textMuted
            font.bold: true
            Layout.bottomMargin: Theme.itemSpacing
        }

        Tui.TuiText {
            visible: !root.pickerOpen
            text: "set the system + shell defaults (XDG)."
            textColor: Theme.textMuted
            font.pixelSize: Theme.fontSizeSmall
            Layout.bottomMargin: Theme.itemSpacing
        }

        // Slot list
        Flickable {
            id: slotFlick
            visible: !root.pickerOpen
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(slotListCol.implicitHeight, 330)
            contentHeight: slotListCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {
                policy: slotFlick.contentHeight > slotFlick.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
            }

            ColumnLayout {
                id: slotListCol
                width: parent.width
                spacing: 0

        Repeater {
            model: root.slots
            Item {
                id: slotItem
                required property var modelData
                required property int index
                Layout.fillWidth: true
                Layout.preferredHeight: row.implicitHeight + 10

                readonly property bool isSelected: root.selectedIndex === index
                readonly property string value: root.currentValue(modelData.name)

                Rectangle {
                    anchors.fill: parent
                    visible: slotItem.isSelected || slotMouse.containsMouse
                    color: slotItem.isSelected ? Theme.bgHover : Theme.bgElevated
                }
                Rectangle {
                    anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                    width: 2; color: slotItem.isSelected ? Theme.accent : "transparent"
                }

                RowLayout {
                    id: row
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 6; anchors.rightMargin: 6
                    spacing: 8

                    Tui.TuiText { text: modelData.icon; textColor: Theme.accent; font.pixelSize: Theme.fontSizeLarge }
                    Tui.TuiText {
                        text: modelData.label
                        textColor: Theme.textPrimary
                        font.bold: slotItem.isSelected
                        Layout.preferredWidth: 120
                    }
                    Tui.TuiText {
                        text: slotItem.value || "(not set)"
                        textColor: slotItem.value ? Theme.textMuted : Theme.warning
                        font.pixelSize: Theme.fontSizeSmall
                        elide: Text.ElideMiddle
                        horizontalAlignment: Text.AlignRight
                        Layout.fillWidth: true
                    }
                }

                MouseArea {
                    id: slotMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { root.selectedIndex = index; root.openPicker(modelData.name); }
                }
            }
        }
            }
        }

        // ─── Picker view ─────────────────────────────────────────────
        ColumnLayout {
            visible: root.pickerOpen
            Layout.fillWidth: true
            spacing: Theme.itemSpacing

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Tui.TuiText {
                    text: {
                        const s = root.slotMeta(root.activeSlot);
                        return s.icon + "  " + s.label;
                    }
                    textColor: Theme.textPrimary
                    font.bold: true
                }
                Item { Layout.fillWidth: true }
                Tui.TuiText {
                    text: root.customMode ? "[custom]" : "[apps]"
                    textColor: Theme.accentSecondary
                    font.pixelSize: Theme.fontSizeSmall
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Tui.TuiText {
                    Layout.fillWidth: true
                    text: {
                        const s = root.slotMeta(root.activeSlot);
                        return root.customMode
                            ? "type a desktop id, command, or URL (" + s.hint + ")"
                            : "pick an installed app, or use a custom command/URL";
                    }
                    textColor: Theme.textMuted
                    font.pixelSize: Theme.fontSizeSmall
                    wrapMode: Text.WordWrap
                }

                Tui.TuiButton {
                    visible: !root.customMode
                    text: "Custom / URL"
                    normalColor: Theme.textPrimary
                    hoverColor: Theme.accent
                    onClicked: {
                        root.customMode = true;
                        if (!root.customText) root.customText = root.currentValue(root.activeSlot);
                        customInput.text = root.customText;
                        customInput.forceActiveFocus();
                        customInput.selectAll();
                    }
                }
            }

            // Custom input mode
            ColumnLayout {
                visible: root.customMode
                Layout.fillWidth: true
                spacing: 6
                onVisibleChanged: if (visible) customInput.forceActiveFocus()

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    color: Theme.bgElevated
                    border.color: Theme.accent
                    border.width: 1
                    radius: 0

                    TextInput {
                        id: customInput
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: Text.AlignVCenter
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize
                        text: root.customText
                        onTextChanged: root.customText = text
                        onAccepted: root.applyValue(root.activeSlot, root.customText)
                        clip: true
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Tui.TuiButton {
                        text: "Apply"
                        normalColor: Theme.textBright
                        hoverColor: Theme.onAccent
                        onClicked: root.applyValue(root.activeSlot, root.customText)
                    }

                    Tui.TuiButton {
                        text: "App list"
                        normalColor: Theme.textMuted
                        hoverColor: Theme.textPrimary
                        onClicked: { root.customMode = false; }
                    }

                    Tui.TuiButton {
                        text: "Reset default"
                        normalColor: Theme.textMuted
                        hoverColor: Theme.warning
                        onClicked: root.resetSlot(root.activeSlot)
                    }

                    Item { Layout.fillWidth: true }

                    Tui.TuiText {
                        text: "enter = apply"
                        textColor: Theme.textMuted
                        font.pixelSize: Theme.fontSizeSmall
                    }
                }
            }

            // App options list
            Item {
                visible: !root.customMode
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(optionsCol.implicitHeight, 260)
                clip: true

                Flickable {
                    id: optionsFlick
                    anchors.fill: parent
                    contentHeight: optionsCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar {
                        policy: optionsFlick.contentHeight > optionsFlick.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                    }

                    ColumnLayout {
                        id: optionsCol
                        width: parent.width
                        spacing: 0

                        Tui.TuiText {
                            visible: root.loading
                            text: "loading apps..."
                            textColor: Theme.textMuted
                            font.pixelSize: Theme.fontSizeSmall
                        }

                        Repeater {
                            model: root.options
                            Item {
                                id: optItem
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.preferredHeight: optRow.implicitHeight + 8

                                readonly property bool isCurrent: modelData.value === root.currentValue(root.activeSlot)
                                readonly property bool isSelected: root.optionIndex === index

                                Rectangle { anchors.fill: parent; visible: optItem.isSelected || optMouse.containsMouse; color: optItem.isSelected ? Theme.bgHover : Theme.bgElevated }
                                Rectangle { anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom; width: 2; color: optItem.isSelected ? Theme.accent : "transparent" }

                                RowLayout {
                                    id: optRow
                                    anchors.left: parent.left; anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 6; anchors.rightMargin: 6
                                    spacing: 8

                                    Tui.TuiText {
                                        text: optItem.isCurrent ? "●" : " "
                                        textColor: Theme.success
                                        font.pixelSize: Theme.fontSizeSmall
                                        Layout.preferredWidth: 12
                                    }
                                    Tui.TuiText {
                                        text: modelData.label
                                        textColor: Theme.textPrimary
                                        font.bold: optItem.isSelected
                                        elide: Text.ElideRight
                                        Layout.preferredWidth: 170
                                    }
                                    Tui.TuiText {
                                        text: modelData.value
                                        textColor: Theme.textMuted
                                        font.pixelSize: Theme.fontSizeSmall
                                        elide: Text.ElideMiddle
                                        Layout.fillWidth: true
                                    }
                                }

                                MouseArea {
                                    id: optMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.optionIndex = index; root.applyValue(root.activeSlot, modelData.value); }
                                }
                            }
                        }

                        Tui.TuiText {
                            visible: !root.loading && root.options.length === 0
                            text: "no desktop apps found"
                            textColor: Theme.textMuted
                            font.pixelSize: Theme.fontSizeSmall
                        }
                    }
                }
            }

            Tui.TuiText {
                visible: root.statusMsg !== ""
                text: root.statusMsg
                textColor: Theme.textMuted
                font.pixelSize: Theme.fontSizeSmall
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }
    }
}
