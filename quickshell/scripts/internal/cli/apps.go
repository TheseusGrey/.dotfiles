package cli

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
)

type appSlot struct {
	Name       string
	Label      string
	SettingKey string
	Default    string   // desktop id or command
	Mimes      []string // xdg-mime defaults to apply
	Browser    bool     // also use xdg-settings default-web-browser
	Terminal   bool     // launch via configured terminal
}

var appSlots = []appSlot{
	{Name: "browser", Label: "Web browser", SettingKey: "apps.browser", Default: "librewolf.desktop", Browser: true, Mimes: []string{"x-scheme-handler/http", "x-scheme-handler/https"}},
	{Name: "terminal", Label: "Terminal", SettingKey: "apps.terminal", Default: "kitty.desktop", Mimes: []string{"x-scheme-handler/terminal"}},
	{Name: "fileManager", Label: "File manager", SettingKey: "apps.fileManager", Default: "yazi.desktop", Terminal: true, Mimes: []string{"inode/directory", "application/x-directory"}},
	{Name: "editor", Label: "Text editor", SettingKey: "apps.editor", Default: "nvim.desktop", Terminal: true, Mimes: []string{"text/plain"}},
	{Name: "pdf", Label: "PDF viewer", SettingKey: "apps.pdf", Default: "", Mimes: []string{"application/pdf"}},
	{Name: "image", Label: "Image viewer", SettingKey: "apps.image", Default: "", Mimes: []string{"image/png", "image/jpeg", "image/gif", "image/webp", "image/svg+xml", "image/avif"}},
	{Name: "video", Label: "Video player", SettingKey: "apps.video", Default: "", Mimes: []string{"video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo"}},
	{Name: "audio", Label: "Audio player", SettingKey: "apps.audio", Default: "", Mimes: []string{"audio/mpeg", "audio/flac", "audio/ogg", "audio/wav", "audio/mp4", "audio/x-opus+ogg"}},
	{Name: "archive", Label: "Archive manager", SettingKey: "apps.archive", Default: "", Mimes: []string{"application/zip", "application/x-tar", "application/x-7z-compressed", "application/vnd.rar", "application/gzip", "application/x-compressed-tar"}},
	{Name: "email", Label: "Email", SettingKey: "apps.email", Default: "", Mimes: []string{"x-scheme-handler/mailto"}},
	{Name: "calendar", Label: "Calendar", SettingKey: "apps.calendar", Default: "", Mimes: []string{"text/calendar", "x-scheme-handler/webcal"}},
}

func findSlot(name string) (appSlot, bool) {
	lower := strings.ToLower(strings.TrimSpace(name))
	for _, s := range appSlots {
		if strings.ToLower(s.Name) == lower {
			return s, true
		}
	}
	switch lower {
	case "file", "files", "file-manager", "filemanager":
		return findSlot("fileManager")
	case "web":
		return findSlot("browser")
	case "term":
		return findSlot("terminal")
	case "edit":
		return findSlot("editor")
	case "mail":
		return findSlot("email")
	case "cal":
		return findSlot("calendar")
	case "images":
		return findSlot("image")
	case "music":
		return findSlot("audio")
	}
	return appSlot{}, false
}

func (a *App) appsCmd(args []string) error {
	if len(args) == 0 {
		return errors.New("usage: qsh apps list | get <slot> | set <slot> <value> | launch <slot> [args...] | apply")
	}
	switch args[0] {
	case "list":
		for _, s := range appSlots {
			fmt.Fprintf(a.Out, "%s\t%s\t%s\n", s.Name, s.Label, a.appValue(s))
		}
		return nil
	case "get":
		if len(args) != 2 {
			return errors.New("usage: qsh apps get <slot>")
		}
		s, ok := findSlot(args[1])
		if !ok {
			return fmt.Errorf("unknown app slot %q", args[1])
		}
		fmt.Fprintln(a.Out, a.appValue(s))
		return nil
	case "set":
		if len(args) != 3 {
			return errors.New("usage: qsh apps set <slot> <value>")
		}
		s, ok := findSlot(args[1])
		if !ok {
			return fmt.Errorf("unknown app slot %q", args[1])
		}
		value := strings.TrimSpace(args[2])
		if value == "" {
			return errors.New("value must not be empty")
		}
		if err := a.saveSetting(s.SettingKey, value); err != nil {
			return err
		}
		a.applySlot(s, value)
		fmt.Fprintf(a.Out, "%s = %s\n", s.Name, value)
		return nil
	case "apply":
		for _, s := range appSlots {
			a.applySlot(s, a.appValue(s))
		}
		return nil
	case "launch":
		if len(args) < 2 {
			return errors.New("usage: qsh apps launch <slot> [args...]")
		}
		s, ok := findSlot(args[1])
		if !ok {
			return fmt.Errorf("unknown app slot %q", args[1])
		}
		return a.launchSlot(s, args[2:])
	default:
		return fmt.Errorf("unknown apps subcommand %q (want list|get|set|launch|apply)", args[0])
	}
}

func (a *App) appValue(s appSlot) string {
	v := strings.TrimSpace(a.settings()[s.SettingKey])
	if v == "" {
		return s.Default
	}
	return v
}

func isDesktopID(v string) bool {
	return strings.HasSuffix(v, ".desktop") && !strings.ContainsAny(v, " /")
}

func isURL(v string) bool {
	lower := strings.ToLower(v)
	return strings.HasPrefix(lower, "http://") || strings.HasPrefix(lower, "https://")
}

func (a *App) applySlot(s appSlot, value string) {
	value = strings.TrimSpace(value)
	if value == "" {
		return
	}
	desktop := value
	if !isDesktopID(desktop) {
		// Try to resolve a command name to a desktop id (e.g. "kitty" -> "kitty.desktop")
		if candidate := desktop + ".desktop"; desktopFileExists(candidate) {
			desktop = candidate
		} else {
			// URLs/custom commands can't be registered as XDG desktop defaults.
			return
		}
	}
	if s.Browser {
		_, _ = a.Runner.CombinedOutput("xdg-settings", "set", "default-web-browser", desktop)
	}
	for _, mime := range s.Mimes {
		_, _ = a.Runner.CombinedOutput("xdg-mime", "default", desktop, mime)
	}
}

func desktopFileExists(id string) bool {
	dirs := []string{
		filepath.Join(os.Getenv("HOME"), ".local", "share", "applications"),
		"/usr/local/share/applications",
		"/usr/share/applications",
	}
	if xdg := os.Getenv("XDG_DATA_HOME"); xdg != "" {
		dirs = append([]string{filepath.Join(xdg, "applications")}, dirs...)
	}
	for _, d := range dirs {
		if d == "" {
			continue
		}
		if _, err := os.Stat(filepath.Join(d, id)); err == nil {
			return true
		}
	}
	return false
}

func (a *App) launchSlot(s appSlot, extra []string) error {
	value := a.appValue(s)
	if strings.TrimSpace(value) == "" {
		return fmt.Errorf("no default app configured for %s", s.Name)
	}
	switch s.Name {
	case "browser":
		return a.launchBrowser(value, extra)
	case "terminal":
		return a.launchTerminal(value, extra)
	case "fileManager":
		return a.launchFileManager(value, extra)
	case "editor":
		return a.launchEditor(value, extra)
	default:
		// pdf/image/video/audio/archive/email/calendar (and future slots)
		return a.launchGenericSlot(value, extra)
	}
}

func (a *App) terminalCommand() (string, []string) {
	s, _ := findSlot("terminal")
	v := a.appValue(s)
	return resolveCommand(v)
}

func resolveCommand(value string) (string, []string) {
	value = strings.TrimSpace(value)
	if value == "" {
		return "", nil
	}
	if isDesktopID(value) {
		if execCmd, ok := readDesktopExec(value); ok {
			parts := splitCommand(execCmd)
			if len(parts) > 0 {
				return parts[0], parts[1:]
			}
		}
		name := strings.TrimSuffix(value, ".desktop")
		return name, nil
	}
	parts := splitCommand(value)
	if len(parts) == 0 {
		return "", nil
	}
	return parts[0], parts[1:]
}

func readDesktopExec(id string) (string, bool) {
	dirs := []string{
		filepath.Join(os.Getenv("HOME"), ".local", "share", "applications"),
		"/usr/local/share/applications",
		"/usr/share/applications",
	}
	for _, d := range dirs {
		p := filepath.Join(d, id)
		f, err := os.Open(p)
		if err != nil {
			continue
		}
		scanner := bufio.NewScanner(f)
		inDesktop := false
		for scanner.Scan() {
			line := scanner.Text()
			if strings.HasPrefix(line, "[") {
				inDesktop = line == "[Desktop Entry]"
				continue
			}
			if inDesktop && strings.HasPrefix(line, "Exec=") {
				f.Close()
				execLine := strings.TrimPrefix(line, "Exec=")
				execLine = stripFieldCodes(execLine)
				return strings.TrimSpace(execLine), true
			}
		}
		f.Close()
	}
	return "", false
}

func stripFieldCodes(s string) string {
	replacer := strings.NewReplacer(
		"%f", "", "%F", "", "%u", "", "%U", "",
		"%d", "", "%D", "", "%n", "", "%N", "",
		"%i", "", "%c", "", "%k", "", "%v", "", "%m", "",
	)
	return strings.TrimSpace(replacer.Replace(s))
}

func splitCommand(s string) []string {
	var out []string
	var cur strings.Builder
	inSingle, inDouble := false, false
	flush := func() {
		if cur.Len() > 0 {
			out = append(out, cur.String())
			cur.Reset()
		}
	}
	for _, r := range s {
		switch {
		case r == '\'' && !inDouble:
			inSingle = !inSingle
		case r == '"' && !inSingle:
			inDouble = !inDouble
		case (r == ' ' || r == '\t') && !inSingle && !inDouble:
			flush()
		default:
			cur.WriteRune(r)
		}
	}
	flush()
	return out
}

func (a *App) execCommand(name string, args ...string) error {
	if name == "" {
		return errors.New("empty command")
	}
	bin, err := exec.LookPath(name)
	if err != nil {
		bin = name
	}
	argv := append([]string{filepath.Base(bin)}, args...)
	return syscall.Exec(bin, argv, os.Environ())
}

func (a *App) launchBrowser(value string, extra []string) error {
	if isURL(value) {
		// Open the URL (web-app/site case) via the system opener (uses default browser).
		return a.execCommand("xdg-open", append([]string{value}, extra...)...)
	}
	cmd, baseArgs := resolveCommand(value)
	if cmd == "" {
		cmd = "xdg-open"
		baseArgs = []string{"about:blank"}
	}
	return a.execCommand(cmd, append(baseArgs, extra...)...)
}

func (a *App) launchGenericSlot(value string, extra []string) error {
	if isURL(value) {
		return a.execCommand("xdg-open", append([]string{value}, extra...)...)
	}
	cmd, baseArgs := resolveCommand(value)
	if cmd == "" {
		return fmt.Errorf("cannot resolve default app %q", value)
	}
	// If it's a .desktop app marked Terminal=true, run it in the configured terminal.
	if isDesktopID(value) && desktopIsTerminal(value) {
		termCmd, termArgs := a.terminalCommand()
		if termCmd == "" {
			termCmd = "kitty"
		}
		args := append([]string{}, termArgs...)
		args = append(args, "-e", cmd)
		args = append(args, baseArgs...)
		args = append(args, extra...)
		return a.execCommand(termCmd, args...)
	}
	return a.execCommand(cmd, append(baseArgs, extra...)...)
}

func (a *App) launchTerminal(value string, extra []string) error {
	cmd, baseArgs := resolveCommand(value)
	if cmd == "" {
		cmd = "kitty"
	}
	return a.execCommand(cmd, append(baseArgs, extra...)...)
}

func (a *App) launchEditor(value string, extra []string) error {
	// TUI editor (nvim) - launch via configured terminal.
	termCmd, termArgs := a.terminalCommand()
	if termCmd == "" {
		termCmd = "kitty"
	}
	editorCmd, editorArgs := resolveCommand(value)
	if editorCmd == "" {
		editorCmd = "nvim"
	}
	args := append([]string{}, termArgs...)
	args = append(args, "-e", editorCmd)
	args = append(args, editorArgs...)
	args = append(args, extra...)
	return a.execCommand(termCmd, args...)
}

func (a *App) launchFileManager(value string, extra []string) error {
	cmd, cmdArgs := resolveCommand(value)
	name := strings.ToLower(filepath.Base(cmd))
	if name == "yazi" {
		return a.launchYaziFloat(cmd, cmdArgs, extra)
	}
	// If it's a desktop app, respect Terminal=true/false.
	if isDesktopID(value) {
		terminal := desktopIsTerminal(value)
		if !terminal {
			args := append([]string{}, cmdArgs...)
			args = append(args, extra...)
			return a.execCommand(cmd, args...)
		}
		// TUI desktop app: launch via configured terminal.
		termCmd, termArgs := a.terminalCommand()
		if termCmd == "" {
			termCmd = "kitty"
		}
		args := append([]string{}, termArgs...)
		args = append(args, "-e", cmd)
		args = append(args, cmdArgs...)
		args = append(args, extra...)
		return a.execCommand(termCmd, args...)
	}
	// Custom command: if it looks like a known GUI file manager, launch directly; else via terminal.
	guiNames := map[string]bool{"dolphin": true, "nautilus": true, "thunar": true, "pcmanfm": true, "nemo": true, "caja": true, "spacefm": true}
	if guiNames[name] {
		args := append([]string{}, cmdArgs...)
		args = append(args, extra...)
		return a.execCommand(cmd, args...)
	}
	termCmd, termArgs := a.terminalCommand()
	if termCmd == "" {
		termCmd = "kitty"
	}
	args := append([]string{}, termArgs...)
	args = append(args, "-e", cmd)
	args = append(args, cmdArgs...)
	args = append(args, extra...)
	return a.execCommand(termCmd, args...)
}

func desktopIsTerminal(id string) bool {
	dirs := []string{
		filepath.Join(os.Getenv("HOME"), ".local", "share", "applications"),
		"/usr/local/share/applications",
		"/usr/share/applications",
	}
	for _, d := range dirs {
		p := filepath.Join(d, id)
		f, err := os.Open(p)
		if err != nil {
			continue
		}
		scanner := bufio.NewScanner(f)
		inDesktop := false
		for scanner.Scan() {
			line := scanner.Text()
			if strings.HasPrefix(line, "[") {
				inDesktop = line == "[Desktop Entry]"
				continue
			}
			if inDesktop && strings.HasPrefix(line, "Terminal=") {
				f.Close()
				return strings.TrimSpace(strings.TrimPrefix(line, "Terminal=")) == "true"
			}
		}
		f.Close()
	}
	return false
}

func (a *App) launchYaziFloat(yaziCmd string, yaziArgs []string, extra []string) error {
	termCmd, _ := a.terminalCommand()
	termBase := strings.ToLower(filepath.Base(termCmd))
	if yaziCmd == "" {
		yaziCmd = "yazi"
	}
	// Only kitty supports the -o/--class options we rely on; degrade gracefully.
	if termBase != "kitty" {
		args := []string{"-e", yaziCmd}
		args = append(args, yaziArgs...)
		args = append(args, extra...)
		return a.execCommand(termCmd, args...)
	}
	w, h := 3440, 1440
	if out, err := a.Runner.Output("hyprctl", "monitors", "-j"); err == nil {
		if ww, hh, ok := parseFocusedMonitorSize(out); ok {
			w, h = ww, hh
		}
	}
	ww := w * 40 / 100
	hh := h * 40 / 100
	if ww < 900 {
		ww = 900
	}
	if hh < 600 {
		hh = 600
	}
	args := []string{
		"--class", "yazi-float", "--title", "yazi-float",
		"-o", "remember_window_size=no",
		"-o", fmt.Sprintf("initial_window_width=%d", ww),
		"-o", fmt.Sprintf("initial_window_height=%d", hh),
		"-o", "confirm_os_window_close=0",
		"-e", yaziCmd,
	}
	args = append(args, yaziArgs...)
	args = append(args, extra...)
	return a.execCommand(termCmd, args...)
}

func parseFocusedMonitorSize(buf []byte) (int, int, bool) {
	type mon struct {
		Focused bool    `json:"focused"`
		Width   int     `json:"width"`
		Height  int     `json:"height"`
		Scale   float64 `json:"scale"`
	}
	var mons []mon
	if err := json.Unmarshal(buf, &mons); err != nil || len(mons) == 0 {
		return 0, 0, false
	}
	pick := mons[0]
	for _, m := range mons {
		if m.Focused {
			pick = m
			break
		}
	}
	scale := pick.Scale
	if scale <= 0 {
		scale = 1
	}
	return int(float64(pick.Width) / scale), int(float64(pick.Height) / scale), true
}

func (a *App) launchGeneric(value string, extra []string, inTerminal bool) error {
	cmd, baseArgs := resolveCommand(value)
	if cmd == "" {
		return fmt.Errorf("cannot resolve command for %q", value)
	}
	if inTerminal {
		termCmd, termArgs := a.terminalCommand()
		if termCmd == "" {
			termCmd = "kitty"
		}
		args := append([]string{}, termArgs...)
		args = append(args, "-e", cmd)
		args = append(args, baseArgs...)
		args = append(args, extra...)
		return a.execCommand(termCmd, args...)
	}
	return a.execCommand(cmd, append(baseArgs, extra...)...)
}
