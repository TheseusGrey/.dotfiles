-- █▄▀ █▀▀ █▄█ █▄▄ █ █▄░█ █▀▄ █ █▄░█ █▀▀ █▀
-- █░█ ██▄ ░█░ █▄█ █ █░▀█ █▄▀ █ █░▀█ █▄█ ▄█

local mainMod = "SUPER"

-- Assign apps (single source of truth: `qsh apps ...` / quickshell settings).
local qsh = os.getenv("HOME") .. "/.local/bin/qsh"
local term = qsh .. " apps launch terminal"
local editor = qsh .. " apps launch editor"
-- Default file manager (floating yazi via qsh when configured to yazi).
local file = qsh .. " apps launch fileManager"
local browser = qsh .. " apps launch browser"

-- Window/Session actions
hl.bind(mainMod .. " + W", hl.dsp.window.close(), { description = "Close Window" })

-- Application shortcuts
hl.bind(mainMod .. " + T", hl.dsp.exec_cmd(term), { description = "Open Termainal" })
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd(browser), { description = "Open Browser" })
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(file), { description = "Open File Explorer" })
hl.bind(mainMod .. " + R", hl.dsp.exec_cmd("~/.dotfiles/setup.sh"), { description = "Re-link dotfiles" })

-- Menus
-- `release = true` fires the launcher after the key is released instead of
-- while SUPER is still held. Launching on press puts a keyboard-grabbing layer
-- surface on screen mid-chord, which is how modifier state / initial focus got
-- lost. Release-time launching keeps the chord atomic.
hl.bind(mainMod .. " + space", hl.dsp.exec_cmd(qsh .. " finder apps"), { release = true, description = "App Launcher" })
hl.bind(
	mainMod .. " + P",
	hl.dsp.exec_cmd(qsh .. " panel toggle"),
	{ release = true, description = "Toggle right panel" }
)
hl.bind(mainMod .. " + C", hl.dsp.exec_cmd(qsh .. " panel open theme"), { description = "Theme switcher" })
hl.bind(
	mainMod .. " + S",
	hl.dsp.exec_cmd(qsh .. " finder screenshot"),
	{ release = true, description = "Screen Capture menu" }
)
hl.bind(
	mainMod .. " + X",
	hl.dsp.exec_cmd(qsh .. " finder screenshot"),
	{ release = true, description = "Screen Capture menu" }
)
hl.bind(
	mainMod .. " + A",
	hl.dsp.exec_cmd("~/.dotfiles/bin/menu_actions.sh"),
	{ release = true, description = "Actions Menu" }
)

-- Audio control
hl.bind("F10", hl.dsp.exec_cmd("~/.dotfiles/bin/volumecontrol.sh -o m"), { locked = true, description = "Mute volume" })
hl.bind(
	"F11",
	hl.dsp.exec_cmd("~/.dotfiles/bin/volumecontrol.sh -o d"),
	{ locked = true, repeating = true, description = "Decrease volume" }
)
hl.bind(
	"F12",
	hl.dsp.exec_cmd("~/.dotfiles/bin/volumecontrol.sh -o i"),
	{ locked = true, repeating = true, description = "Increase volume" }
)
hl.bind(
	"XF86AudioMute",
	hl.dsp.exec_cmd("~/.dotfiles/bin/volumecontrol.sh -o m"),
	{ locked = true, description = "Mute volume" }
)
hl.bind(
	"XF86AudioMicMute",
	hl.dsp.exec_cmd("~/.dotfiles/bin/volumecontrol.sh -i m"),
	{ locked = true, description = "Mute microphone" }
)
hl.bind(
	"XF86AudioLowerVolume",
	hl.dsp.exec_cmd("~/.dotfiles/bin/volumecontrol.sh -o d"),
	{ locked = true, repeating = true, description = "Decrease volume" }
)
hl.bind(
	"XF86AudioRaiseVolume",
	hl.dsp.exec_cmd("~/.dotfiles/bin/volumecontrol.sh -o i"),
	{ locked = true, repeating = true, description = "Increase volume" }
)

-- Media control
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, description = "Play audio" })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, description = "Pause audio" })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true, description = "Next audio" })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true, description = "Prev audio" })

-- Brightness control
hl.bind(
	"XF86MonBrightnessUp",
	hl.dsp.exec_cmd("~/.dotfiles/bin/brightnesscontrol.sh i"),
	{ repeating = true, description = "Brightness up" }
)
hl.bind(
	"XF86MonBrightnessDown",
	hl.dsp.exec_cmd("~/.dotfiles/bin/brightnesscontrol.sh d"),
	{ repeating = true, description = "Brightness down" }
)

-- Move between grouped windows
-- hl.bind(mainMod .. " + Ctrl + H", hl.dsp.changegroupactive("b"))
-- hl.bind(mainMod .. " + Ctrl + L", hl.dsp.changegroupactive("f"))

-- Screenshot/Screencapture
hl.bind("Print", hl.dsp.exec_cmd("~/.dotfiles/bin/capture.sh ScreenShot"), { description = "Print Screen" })

-- Custom scripts
hl.bind(mainMod .. " + ALT + G", hl.dsp.exec_cmd("gamemode.sh"), { description = "Game mode" })
hl.bind(mainMod .. " + K", hl.dsp.exec_cmd("keyboardswitch.sh"), { description = "Switch keyboard layout" })

-- Move/Change window focus
hl.bind(mainMod .. " + H", hl.dsp.focus({ direction = "l" }), { description = "Focus left" })
hl.bind(mainMod .. " + L", hl.dsp.focus({ direction = "r" }), { description = "Focus right" })
hl.bind(mainMod .. " + K", hl.dsp.focus({ direction = "u" }), { description = "Focus up" })
hl.bind(mainMod .. " + J", hl.dsp.focus({ direction = "d" }), { description = "Focus down" })

-- Switch workspaces
for i = 1, 9 do
	hl.bind(mainMod .. " + " .. i, hl.dsp.focus({ workspace = i }), { description = "Switch to workspace " .. i })
end
hl.bind(mainMod .. " + 0", hl.dsp.focus({ workspace = 10 }), { description = "Switch to workspace " .. 10 })

-- Move focused window to a workspace
for i = 1, 9 do
	hl.bind(
		mainMod .. " + SHIFT + " .. i,
		hl.dsp.window.move({ workspace = i }),
		{ description = "Move window to workspace " .. i }
	)
end
hl.bind(
	mainMod .. " + SHIFT + 0",
	hl.dsp.window.move({ workspace = 10 }),
	{ description = "Move window to workspace " .. 10 }
)

-- Move active window around current workspace
hl.bind(mainMod .. " + SHIFT + H", hl.dsp.window.move({ direction = "l" }), { description = "Move window left" })
hl.bind(mainMod .. " + SHIFT + L", hl.dsp.window.move({ direction = "r" }), { description = "Move window right" })
hl.bind(mainMod .. " + SHIFT + K", hl.dsp.window.move({ direction = "u" }), { description = "Move window up" })
hl.bind(mainMod .. " + SHIFT + J", hl.dsp.window.move({ direction = "d" }), { description = "Move window down" })

-- Scroll through existing workspaces
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }), { description = "Goto next workspace" })
hl.bind(mainMod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }), { description = "Goto prev workspace" })

-- Move/Resize focused window
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true, description = "Move focused window" })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "Resize focused window" })

-- Toggle focused window split
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"), { description = "Toggle window split" })
