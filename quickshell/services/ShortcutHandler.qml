pragma Singleton

import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // IPC handler: receives commands from hyprland keybinds via:
    //   qs ipc call tui.shell <function>
    // e.g. bind = SUPER, SPACE, exec, qs ipc call tui.shell toggleFinder
    IpcHandler {
        target: "tui.shell"

        function toggleLeft(): void {
            PanelState.toggleLeft();
        }

        function toggleVolume(): void {
            PanelState.openRight("volume");
        }

        function toggleBrightness(): void {
            PanelState.openRight("brightness");
        }

        function toggleWifi(): void {
            PanelState.openRight("wifi");
        }

        function toggleBluetooth(): void {
            PanelState.openRight("bluetooth");
        }

        function togglePower(): void {
            PanelState.openRight("power");
        }

        function toggleNotifications(): void {
            PanelState.openRight("notifications");
        }

        function toggleFinder(): void {
            PanelState.toggleFinder();
        }

        // Open finder in a specific mode: "apps", "screenshot", "keybinds"
        // Usage: qs ipc call tui.shell openFinder apps
        function openFinder(mode: string): void {
            PanelState.openFinder(mode);
        }

        function toggleKeybinds(): void {
            PanelState.openRight("keybinds");
        }

        function toggleMenu(): void {
            PanelState.openRight("menu");
        }

        // Toggle the expanded right panel: close it if open, otherwise reopen
        // the last context (menu on first use).
        function toggleRight(): void {
            PanelState.toggleRight();
        }

        function toggleTheme(): void {
            PanelState.openRight("theme");
        }

        function toggleDefaults(): void {
            PanelState.openRight("defaults");
        }

        function closeAll(): void {
            PanelState.closeAll();
        }

        function dismissNotifications(): void {
            NotificationManager.clearAll();
        }

        // OSD triggers — called from keybind scripts after adjusting volume/brightness
        // Usage: qs ipc call tui.shell osdVolume 0.75 false
        //        qs ipc call tui.shell osdBrightness 0.50
        function osdVolume(level: real, muted: bool): void {
            PanelState.showOsd("volume", level, muted || false);
        }

        function osdBrightness(level: real): void {
            PanelState.showOsd("brightness", level, false);
        }

        function lock(): void {
            PanelState.requestLock();
        }
    }
}
