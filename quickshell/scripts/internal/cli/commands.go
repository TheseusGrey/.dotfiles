package cli

import (
	"errors"
	"fmt"
	"strconv"

	"qsh/internal/common"
	"qsh/internal/tools/quickshell"
)

// ─── Finder / panels / OSD / notifications ───────────────────────────

// qsh finder [apps|screenshot|keybinds]  — open the finder in a mode
// qsh finder toggle                       — toggle the finder
func (a *App) finderCmd(args []string) error {
	switch len(args) {
	case 0:
		return a.ipc(quickshell.Target, "openFinder", "apps")
	case 1:
		switch args[0] {
		case "toggle":
			return a.ipc(quickshell.Target, "toggleFinder")
		case "apps", "screenshot", "keybinds":
			return a.ipc(quickshell.Target, "openFinder", args[0])
		default:
			return fmt.Errorf("unknown finder mode %q (want apps|screenshot|keybinds|toggle)", args[0])
		}
	default:
		return errors.New("usage: qsh finder [apps|screenshot|keybinds|toggle]")
	}
}

// qsh panel open <context>  — open a right-panel context
// qsh panel toggle          — toggle the right panel (reopens last context)
// qsh panel close           — close all panels
// qsh panel left            — expand/collapse the left rail
func (a *App) panelCmd(args []string) error {
	valid := []string{
		"volume", "brightness", "wifi", "bluetooth",
		"power", "notifications", "keybinds", "menu", "theme", "defaults",
	}
	dispatch := map[string]string{
		"volume":        "toggleVolume",
		"brightness":    "toggleBrightness",
		"wifi":          "toggleWifi",
		"bluetooth":     "toggleBluetooth",
		"power":         "togglePower",
		"notifications": "toggleNotifications",
		"keybinds":      "toggleKeybinds",
		"menu":          "toggleMenu",
		"theme":         "toggleTheme",
		"defaults":      "toggleDefaults",
	}

	if len(args) == 0 {
		return errors.New("usage: qsh panel open <context> | toggle | close | left")
	}

	switch args[0] {
	case "open":
		if len(args) != 2 {
			return errors.New("usage: qsh panel open <context>")
		}
		if !common.Contains(valid, args[1]) {
			return fmt.Errorf("unknown context %q (want volume|brightness|wifi|bluetooth|power|notifications|keybinds|menu|theme)", args[1])
		}
		return a.ipc(quickshell.Target, dispatch[args[1]])
	case "toggle":
		return a.ipc(quickshell.Target, "toggleRight")
	case "close":
		return a.ipc(quickshell.Target, "closeAll")
	case "left":
		return a.ipc(quickshell.Target, "toggleLeft")
	default:
		return fmt.Errorf("unknown panel subcommand %q (want open|toggle|close|left)", args[0])
	}
}

// qsh osd volume <level> [muted]      — show volume OSD
// qsh osd brightness <level>          — show brightness OSD
func (a *App) osdCmd(args []string) error {
	if len(args) < 2 {
		return errors.New("usage: qsh osd volume <0-1> [muted] | qsh osd brightness <0-1>")
	}

	level, err := strconv.ParseFloat(args[1], 64)
	if err != nil || level < 0 || level > 1 {
		return errors.New("level must be a number between 0 and 1")
	}

	switch args[0] {
	case "volume":
		muted := "false"
		if len(args) >= 3 {
			b, err := strconv.ParseBool(args[2])
			if err != nil {
				return errors.New("muted must be true or false")
			}
			muted = strconv.FormatBool(b)
		}
		return a.ipc(quickshell.Target, "osdVolume", strconv.FormatFloat(level, 'f', -1, 64), muted)
	case "brightness":
		return a.ipc(quickshell.Target, "osdBrightness", strconv.FormatFloat(level, 'f', -1, 64))
	default:
		return fmt.Errorf("unknown osd type %q (want volume|brightness)", args[0])
	}
}

// qsh notify clear — clear all notifications
func (a *App) notifyCmd(args []string) error {
	if len(args) == 1 && args[0] == "clear" {
		return a.ipc(quickshell.Target, "dismissNotifications")
	}
	return errors.New("usage: qsh notify clear")
}

// qsh call <target> <method> [args...]
func (a *App) callCmd(args []string) error {
	if len(args) < 2 {
		return errors.New("usage: qsh call <target> <method> [args...]")
	}
	return a.ipc(args...)
}
