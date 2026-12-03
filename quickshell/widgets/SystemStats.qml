import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.services
import qs.components as Tui

// System stats — CPU and Memory usage as TUI progress bars.
//
// Visual:
//   cpu ▌▌▌▌░░░░░░  42%
//   mem ▌▌▌▌▌▌░░░░  63%
//
ColumnLayout {
    id: root
    spacing: 4

    property real cpuUsage: 0.0  // 0.0 - 1.0
    property real memUsage: 0.0  // 0.0 - 1.0
    property string memText: ""  // e.g. "4.2G/16G"

    // Previous CPU values for delta calculation
    property real prevIdle: 0
    property real prevTotal: 0

    // ─── CPU Row ───
    RowLayout {
        spacing: 6
        Layout.fillWidth: true

        Tui.TuiText {
            text: "cpu"
            textColor: Theme.textMuted
            font.pixelSize: Theme.fontSizeSmall
            Layout.preferredWidth: 28
        }

        Tui.TuiProgress {
            Layout.fillWidth: true
            value: root.cpuUsage
            filledColor: root.cpuUsage > 0.8 ? Theme.error
                       : root.cpuUsage > 0.6 ? Theme.warning
                       : Theme.nord7
        }

        Tui.TuiText {
            text: `${Math.round(root.cpuUsage * 100)}%`
            textColor: Theme.textMuted
            font.pixelSize: Theme.fontSizeSmall
            Layout.preferredWidth: 32
            horizontalAlignment: Text.AlignRight
        }
    }

    // ─── Memory Row ───
    RowLayout {
        spacing: 6
        Layout.fillWidth: true

        Tui.TuiText {
            text: "mem"
            textColor: Theme.textMuted
            font.pixelSize: Theme.fontSizeSmall
            Layout.preferredWidth: 28
        }

        Tui.TuiProgress {
            Layout.fillWidth: true
            value: root.memUsage
            filledColor: root.memUsage > 0.8 ? Theme.error
                       : root.memUsage > 0.6 ? Theme.warning
                       : Theme.nord9
        }

        Tui.TuiText {
            text: root.memText !== "" ? root.memText : `${Math.round(root.memUsage * 100)}%`
            textColor: Theme.textMuted
            font.pixelSize: Theme.fontSizeSmall
            Layout.preferredWidth: 64
            horizontalAlignment: Text.AlignRight
        }
    }

    // ─── Sampling ────────────────────────────────────────────────────
    // /proc is read directly instead of spawning `sh -c head`/`grep` every few
    // seconds, and polling only runs while the left panel is expanded. A
    // collapsed rail has no stats on screen, so it should not keep waking the
    // shell.
    readonly property bool active: PanelState.leftExpanded

    function noteCpu(text) {
        const parts = text.split("\n")[0].trim().split(/\s+/);
        if (parts[0] !== "cpu") return;

        // user, nice, system, idle, iowait, irq, softirq, steal
        let total = 0;
        for (let i = 1; i < parts.length; i++)
            total += parseInt(parts[i]) || 0;
        const idle = (parseInt(parts[4]) || 0) + (parseInt(parts[5]) || 0);

        if (root.prevTotal > 0) {
            const deltaTotal = total - root.prevTotal;
            const deltaIdle = idle - root.prevIdle;
            if (deltaTotal > 0)
                root.cpuUsage = 1.0 - (deltaIdle / deltaTotal);
        }

        root.prevIdle = idle;
        root.prevTotal = total;
    }

    function noteMemory(text) {
        let memTotal = 0;
        let memAvail = 0;
        for (const line of text.split("\n")) {
            const match = line.match(/^(MemTotal|MemAvailable):\s+(\d+)/);
            if (!match) continue;
            const val = parseInt(match[2]); // kB
            if (match[1] === "MemTotal") memTotal = val;
            else memAvail = val;
        }
        if (memTotal <= 0) return;

        const used = memTotal - memAvail;
        root.memUsage = used / memTotal;
        root.memText = `${(used / 1048576).toFixed(1)}/${(memTotal / 1048576).toFixed(1)}G`;
    }

    FileView {
        id: cpuFile
        path: "/proc/stat"
        blockLoading: true
        onTextChanged: root.noteCpu(cpuFile.text())
    }

    FileView {
        id: memFile
        path: "/proc/meminfo"
        blockLoading: true
        onTextChanged: root.noteMemory(memFile.text())
    }

    Timer {
        id: cpuTimer
        interval: 2000
        repeat: true
        running: root.active
        onTriggered: cpuFile.reload()
    }

    Timer {
        id: memTimer
        interval: 5000
        repeat: true
        running: root.active
        onTriggered: memFile.reload()
    }

    // Re-seed the CPU delta as soon as the panel opens, then take a second
    // sample shortly after so the bar updates without waiting a full interval.
    Timer {
        id: warmupTimer
        interval: 400
        repeat: false
        onTriggered: cpuFile.reload()
    }

    onActiveChanged: {
        if (!root.active) return;
        root.prevTotal = 0;
        root.prevIdle = 0;
        cpuFile.reload();
        memFile.reload();
        warmupTimer.restart();
    }
}
