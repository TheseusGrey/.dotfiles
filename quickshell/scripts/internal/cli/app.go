package cli

import (
	"errors"
	"fmt"
	"io"
	"os"
	"time"

	"qsh/internal/common"
	"qsh/internal/theme"
	"qsh/internal/tools/hyprland"
	"qsh/internal/tools/matugen"
	"qsh/internal/tools/quickshell"
)

// Version is overridable at build time with
// -ldflags "-X qsh/internal/cli.Version=...".
var Version = "0.1.0"

// fallbackPreset is used when "sync colours to wallpaper" is OFF but no manual
// preset has ever been picked (and no blackwhite-accent exists to use).
const fallbackPreset = "blackwhite"

// App holds everything a subcommand needs. Tests construct one with a temp
// Paths value, buffer streams, and a fake Runner.
type App struct {
	Paths      common.Paths
	In         io.Reader
	Out        io.Writer
	Err        io.Writer
	Runner     common.Runner
	SocketPath string
	Sleep      func(time.Duration)
}

// New builds the production application.
func New() *App {
	return &App{
		Paths:      common.DefaultPaths(),
		In:         os.Stdin,
		Out:        os.Stdout,
		Err:        os.Stderr,
		Runner:     common.ExecRunner{},
		SocketPath: common.DefaultSocketPath,
	}
}

// Run dispatches a subcommand and returns the process exit code.
func (a *App) Run(args []string) int {
	if len(args) == 0 {
		a.usage()
		return 2
	}

	cmd, rest := args[0], args[1:]
	var err error

	switch cmd {
	case "finder":
		err = a.finderCmd(rest)
	case "panel":
		err = a.panelCmd(rest)
	case "osd":
		err = a.osdCmd(rest)
	case "notify":
		err = a.notifyCmd(rest)
	case "pick":
		err = a.pickCmd(rest)
	case "wallpaper":
		err = a.wallpaperCmd(rest)
	case "colors":
		err = a.colorsCmd(rest)
	case "wallpapers":
		err = a.listWallpapersCmd()
	case "accent":
		err = a.accentCmd(rest)
	case "theme":
		err = a.themeCmd(rest)
	case "themes":
		err = a.listThemesCmd()
	case "sync":
		err = a.syncCmd(rest)
	case "scheme":
		err = a.schemeCmd(rest)
	case "apps":
		err = a.appsCmd(rest)
	case "desktop":
		err = a.desktopCmd(rest)
	case "bootstrap":
		err = a.bootstrapCmd(rest)
	case "call":
		err = a.callCmd(rest)
	case "settings":
		err = a.settingsCmd(rest)
	case "lock":
		err = a.ipc(quickshell.Target, "lock")
	case "version":
		fmt.Fprintf(a.Out, "qsh %s\n", Version)
		return 0
	case "help":
		a.usage()
		return 0
	default:
		fmt.Fprintf(a.Err, "unknown command: %s\n", cmd)
		a.usage()
		return 2
	}

	return a.report(err)
}

// exitError carries an explicit exit code, optionally with a message.
type exitError struct {
	code int
	msg  string
}

func (e *exitError) Error() string { return e.msg }

func (a *App) report(err error) int {
	if err == nil {
		return 0
	}
	var ee *exitError
	if errors.As(err, &ee) {
		if ee.msg != "" {
			fmt.Fprintf(a.Err, "qsh: %s\n", ee.msg)
		}
		return ee.code
	}
	fmt.Fprintf(a.Err, "qsh: %v\n", err)
	return 1
}

// ─── Shared accessors ────────────────────────────────────────────────

func (a *App) stdin() io.Reader {
	if a.In != nil {
		return a.In
	}
	return os.Stdin
}

func (a *App) settings() map[string]string {
	return common.LoadSettings(a.Paths.SettingsPath)
}

func (a *App) saveSetting(key, value string) error {
	return common.SaveSetting(a.Paths.SettingsPath, key, value)
}

func (a *App) sourceColorIndex() string {
	idx := a.settings()["theme.sourceColorIndex"]
	if idx == "" {
		return "0"
	}
	return idx
}

func (a *App) qs() *quickshell.Client {
	return &quickshell.Client{Runner: a.Runner, Target: quickshell.Target}
}

func (a *App) hypr() *hyprland.Client {
	return &hyprland.Client{Runner: a.Runner, Paths: a.Paths, Sleep: a.Sleep}
}

func (a *App) matugen() *matugen.Client {
	return &matugen.Client{Runner: a.Runner}
}

func (a *App) generator() *theme.Generator {
	return &theme.Generator{
		Matugen:      a.matugen(),
		Settings:     a.settings,
		ExpandHome:   a.Paths.Expand,
		ImageConfig:  a.Paths.MatugenConfig,
		PresetConfig: a.Paths.MatugenPresetConfig,
	}
}

func (a *App) ipc(args ...string) error {
	return a.qs().Call(args...)
}

// reloadHyprland applies generated border colours. It is best-effort: a missing
// Hyprland session must not fail a theme apply.
func (a *App) reloadHyprland() {
	if err := a.hypr().Reload(); err != nil {
		fmt.Fprintf(a.Err, "qsh: warning: %v\n", err)
	}
}

func (a *App) resolveExisting(arg, dir, kind string) (string, error) {
	return common.ResolveExisting(arg, dir, kind, a.Paths.Home)
}

func (a *App) usage() {
	fmt.Fprint(a.Out, `qsh — Quickshell TUI shell client

Usage:
  qsh finder [apps|screenshot|keybinds]   open the finder in a mode
  qsh finder toggle                       toggle the finder
  qsh panel open <context>                open right panel (volume|brightness|wifi|
                                          bluetooth|power|notifications|keybinds|menu|theme)
  qsh panel toggle                        toggle the right panel (reopens last context)
  qsh panel left                          expand/collapse the left rail
  qsh panel close                         close all panels
  qsh osd volume <0-1> [muted]            show volume OSD
  qsh osd brightness <0-1>                show brightness OSD
  qsh notify clear                        clear notifications
  qsh lock                                show the lock screen
  qsh pick [--items a,b,c] [--prompt t]   interactive picker (items from stdin
                                          unless --items is given); prints selection
  qsh wallpapers                          list available wallpapers (basenames)
  qsh wallpaper <image|name> [--index N]  apply background + regenerate theme
         [--scheme T] [--no-theme]        --index 0 = most dominant colour;
                                          --scheme e.g. scheme-expressive;
                                          --no-theme changes only the wallpaper
  qsh colors <image|name>                 diagnose: candidate source colours +
                                          resulting palette for each index
                                          (and current scheme)
  qsh sync on|off                         sync colours to wallpaper (or revert preset)
  qsh scheme <type>                       persist matugen scheme type + re-derive
                                          only while sync is on
  qsh themes                              list available theme presets
  qsh theme <preset|json-file>            apply a fixed theme preset
  qsh bootstrap                           generate a default theme (setup only)
  qsh apps list                           list default app slots and current values
  qsh apps get <slot>                     print default app for a slot
  qsh apps set <slot> <value>             set default app (desktop id, command, or URL)
  qsh apps launch <slot> [args...]        launch a default app slot
  qsh apps apply                          re-apply XDG defaults from saved settings
  qsh desktop add <id> [tool-args] [flags] generate a desktop entry for a CLI tool
          [--name s] [--comment s] [--icon s] (always uses the default terminal)
          [--categories a,b] [--mime t] [--keywords a,b] [--try-exec s]
          [--class s|--no-class] [--title s] [--field-code CODE]
  qsh desktop list                        list generated entries
  qsh desktop show <id>                   print the generated desktop file
  qsh desktop regen <id>                  rewrite entry from saved spec (new terminal)
  qsh desktop track <id>                  copy generated entry into repo applications/
  qsh desktop remove <id>                 remove entry + saved spec
  qsh settings get <key>                  print a persisted setting
  qsh settings set <key> <value>          persist a setting (shareable file)
  qsh settings unset <key>                remove a persisted setting
  qsh call <target> <method> [args...]    raw IPC call
  qsh help                                show this help
  qsh version                             show version

Examples:
  qsh panel open volume
  qsh osd volume 0.75 true
  qsh pick --prompt "checkout branch" < <(git branch --format='%(refname:short)')
  qsh call tui.shell toggleWifi
  qsh wallpaper spellforce-mage-art
  qsh theme nordic
  qsh apps set browser librewolf.desktop
  qsh apps launch terminal
  qsh desktop add btop --name btop --comment "Resource monitor" --icon btop
  qsh desktop track btop
`)
}
