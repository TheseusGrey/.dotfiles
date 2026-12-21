package cli

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
)

// desktopSpec is the saved input for a generated desktop entry. Keeping it
// around lets `qsh desktop regen` rewrite the entry after the default terminal
// changes, without asking the user to remember the original flags.
type desktopSpec struct {
	ID         string   `json:"id"`
	Tool       string   `json:"tool"`
	Name       string   `json:"name,omitempty"`
	Comment    string   `json:"comment,omitempty"`
	Icon       string   `json:"icon,omitempty"`
	Categories []string `json:"categories,omitempty"`
	Mimes      []string `json:"mimes,omitempty"`
	Keywords   []string `json:"keywords,omitempty"`
	TryExec    string   `json:"tryExec,omitempty"`
	Class      string   `json:"class,omitempty"`
	Title      string   `json:"title,omitempty"`
	ToolArgs   []string `json:"toolArgs,omitempty"`
	FieldCode  string   `json:"fieldCode,omitempty"`
	Tracked    bool     `json:"tracked,omitempty"`
}

func (a *App) desktopCmd(args []string) error {
	if len(args) == 0 {
		return errors.New("usage: qsh desktop add <id> [tool-args] [flags] | list | show <id> | regen <id> | track <id> | remove <id>")
	}
	switch args[0] {
	case "add":
		return a.desktopAdd(args[1:])
	case "list":
		return a.desktopList()
	case "show":
		if len(args) != 2 {
			return errors.New("usage: qsh desktop show <id>")
		}
		return a.desktopShow(args[1])
	case "regen":
		if len(args) != 2 {
			return errors.New("usage: qsh desktop regen <id>")
		}
		return a.desktopRegen(args[1])
	case "track":
		if len(args) != 2 {
			return errors.New("usage: qsh desktop track <id>")
		}
		return a.desktopTrack(args[1])
	case "remove":
		if len(args) != 2 {
			return errors.New("usage: qsh desktop remove <id>")
		}
		return a.desktopRemove(args[1])
	default:
		return fmt.Errorf("unknown desktop subcommand %q (want add|list|show|regen|track|remove)", args[0])
	}
}

// ─── Helpers ──────────────────────────────────────────────────────────

func (a *App) desktopUserDir() string {
	xdg := os.Getenv("XDG_DATA_HOME")
	if xdg == "" {
		xdg = filepath.Join(a.Paths.Home, ".local", "share")
	}
	return filepath.Join(xdg, "applications")
}

func (a *App) desktopRepoDir() string {
	return filepath.Join(a.Paths.RepoRoot, "applications")
}

func (a *App) desktopSpecPath() string {
	return filepath.Join(a.Paths.ConfigHome, "quickshell", "desktop-entries.json")
}

func (a *App) loadDesktopSpecs() (map[string]desktopSpec, error) {
	out := map[string]desktopSpec{}
	buf, err := os.ReadFile(a.desktopSpecPath())
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return out, nil
		}
		return nil, err
	}
	if len(strings.TrimSpace(string(buf))) == 0 {
		return out, nil
	}
	if err := json.Unmarshal(buf, &out); err != nil {
		return nil, fmt.Errorf("invalid desktop spec file %s: %w", a.desktopSpecPath(), err)
	}
	if out == nil {
		out = map[string]desktopSpec{}
	}
	return out, nil
}

func (a *App) saveDesktopSpecs(specs map[string]desktopSpec) error {
	p := a.desktopSpecPath()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		return err
	}
	buf, err := json.MarshalIndent(specs, "", "  ")
	if err != nil {
		return err
	}
	buf = append(buf, '\n')
	return os.WriteFile(p, buf, 0o644)
}

func (a *App) getDesktopSpec(id string) (desktopSpec, map[string]desktopSpec, error) {
	id = strings.TrimSpace(id)
	if id == "" || strings.ContainsAny(id, "/\\") {
		return desktopSpec{}, nil, fmt.Errorf("invalid desktop entry id %q", id)
	}
	specs, err := a.loadDesktopSpecs()
	if err != nil {
		return desktopSpec{}, nil, err
	}
	s, ok := specs[id]
	if !ok {
		return desktopSpec{}, specs, fmt.Errorf("unknown desktop entry %q (see qsh desktop list)", id)
	}
	return s, specs, nil
}

// desktopExec renders the final Exec value for a spec. The default terminal
// comes from the same settings used by `qsh apps launch`, so changing it via
// the defaults panel is enough to update future regens.
func (a *App) desktopExec(s desktopSpec) string {
	termCmd, termArgs := a.terminalCommand()
	if termCmd == "" {
		termCmd = "kitty"
	}
	baseName := strings.ToLower(filepath.Base(termCmd))
	parts := append([]string{}, termArgs...)
	if baseName == "kitty" {
		if s.Class != "" {
			parts = append(parts, "--class", quoteDesktopArg(s.Class))
		}
		title := s.Title
		if title == "" {
			title = s.Class
		}
		if title != "" {
			parts = append(parts, "--title", quoteDesktopArg(title))
		}
	}
	parts = append(parts, "-e", quoteDesktopArg(s.Tool))
	for _, arg := range s.ToolArgs {
		parts = append(parts, quoteDesktopArg(arg))
	}
	if s.FieldCode != "" {
		parts = append(parts, s.FieldCode)
	}
	return strings.TrimSpace(termCmd + " " + strings.Join(parts, " "))
}

func quoteDesktopArg(s string) string {
	if s == "" {
		return "\"\""
	}
	if !strings.ContainsAny(s, " \t\"\\") {
		return s
	}
	s = strings.ReplaceAll(s, "\\", "\\\\")
	s = strings.ReplaceAll(s, "\"", "\\\"")
	return "\"" + s + "\""
}

func (a *App) desktopContent(s desktopSpec) string {
	var b strings.Builder
	b.WriteString("[Desktop Entry]\n")
	b.WriteString("# Generated by `qsh desktop` — edit via qsh desktop regen/add flags.\n")
	b.WriteString("Type=Application\n")
	b.WriteString("Name=" + firstNonEmpty(s.Name, s.ID) + "\n")
	if s.Comment != "" {
		b.WriteString("Comment=" + s.Comment + "\n")
	}
	if s.Icon != "" {
		b.WriteString("Icon=" + s.Icon + "\n")
	}
	if tryExec := firstNonEmpty(s.TryExec, s.Tool); tryExec != "" {
		b.WriteString("TryExec=" + tryExec + "\n")
	}
	b.WriteString("Exec=" + a.desktopExec(s) + "\n")
	b.WriteString("Terminal=false\n")
	if len(s.Categories) > 0 {
		b.WriteString("Categories=" + strings.Join(s.Categories, ";") + ";\n")
	}
	if len(s.Mimes) > 0 {
		b.WriteString("MimeType=" + strings.Join(s.Mimes, ";") + ";\n")
	}
	if len(s.Keywords) > 0 {
		b.WriteString("Keywords=" + strings.Join(s.Keywords, ";") + ";\n")
	}
	return b.String()
}

func firstNonEmpty(vals ...string) string {
	for _, v := range vals {
		if strings.TrimSpace(v) != "" {
			return strings.TrimSpace(v)
		}
	}
	return ""
}

func (a *App) writeDesktopFile(s desktopSpec, target string) (string, error) {
	dir := a.desktopUserDir()
	if target == "repo" {
		dir = a.desktopRepoDir()
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	p := filepath.Join(dir, s.ID+".desktop")
	if err := os.WriteFile(p, []byte(a.desktopContent(s)), 0o644); err != nil {
		return "", err
	}
	// Only the user applications dir is an XDG data dir; the repo copy is a
	// stow source, so refreshing its cache would leave generated files there.
	a.refreshDesktopDB(a.desktopUserDir())
	return p, nil
}

func (a *App) refreshDesktopDB(dir string) {
	if _, err := os.Stat(dir); err != nil {
		return
	}
	_, _ = a.Runner.CombinedOutput("update-desktop-database", dir)
}

// ─── Subcommands ──────────────────────────────────────────────────────

func (a *App) desktopAdd(raw []string) error {
	if len(raw) == 0 || strings.HasPrefix(raw[0], "--") {
		return errors.New("usage: qsh desktop add <id> [tool-args] [--name s] [--comment s] [--icon s] [--categories a,b] [--mime t] [--keywords a,b] [--try-exec s] [--class s|--no-class] [--title s] [--field-code CODE]")
	}
	s := desktopSpec{
		ID:         strings.TrimSpace(raw[0]),
		Categories: []string{"System", "Utility"},
	}
	if s.ID == "" || strings.ContainsAny(s.ID, "/\\") {
		return fmt.Errorf("invalid desktop entry id %q", s.ID)
	}
	s.Tool = s.ID
	s.Name = s.ID
	s.Icon = filepath.Base(s.Tool)
	s.Class = s.ID + "-float"

	args := raw[1:]
	separator := false
	for i := 0; i < len(args); i++ {
		arg := args[i]
		if separator {
			s.ToolArgs = append(s.ToolArgs, arg)
			continue
		}
		if arg == "--" {
			separator = true
			continue
		}
		if strings.HasPrefix(arg, "--") {
			key := strings.TrimPrefix(arg, "--")
			val := ""
			eq := strings.IndexByte(key, '=')
			if eq >= 0 {
				val = key[eq+1:]
				key = key[:eq]
			}
			// --no-class is a boolean; never consume the following token.
			if key != "no-class" && eq < 0 && i+1 < len(args) && !strings.HasPrefix(args[i+1], "--") {
				i++
				val = args[i]
			}
			switch key {
			case "name":
				s.Name = val
			case "comment":
				s.Comment = val
			case "icon":
				s.Icon = val
			case "categories":
				s.Categories = splitCSV(val)
			case "mime":
				s.Mimes = append(s.Mimes, val)
			case "keywords":
				s.Keywords = splitCSV(val)
			case "try-exec":
				s.TryExec = val
			case "class":
				s.Class = val
			case "no-class":
				s.Class = ""
			case "title":
				s.Title = val
			case "field-code":
				s.FieldCode = val
			default:
				return fmt.Errorf("unknown desktop flag --%s", key)
			}
			continue
		}
		s.ToolArgs = append(s.ToolArgs, arg)
	}

	if s.Tool == "" {
		return errors.New("tool must not be empty")
	}
	if _, err := exec.LookPath(s.Tool); err != nil {
		fmt.Fprintf(a.Err, "qsh: warning: tool %q not found on PATH (it may be installed later)\n", s.Tool)
	}

	specs, err := a.loadDesktopSpecs()
	if err != nil {
		return err
	}
	specs[s.ID] = s
	if err := a.saveDesktopSpecs(specs); err != nil {
		return err
	}
	p, err := a.writeDesktopFile(s, "user")
	if err != nil {
		return err
	}
	fmt.Fprintf(a.Out, "generated %s\n  %s\n", s.ID, p)
	return nil
}

func (a *App) desktopList() error {
	specs, err := a.loadDesktopSpecs()
	if err != nil {
		return err
	}
	ids := make([]string, 0, len(specs))
	for id := range specs {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	for _, id := range ids {
		s := specs[id]
		target := "user"
		if s.Tracked {
			target = "repo"
		}
		fmt.Fprintf(a.Out, "%s\t%s\t%s\t%s\n", s.ID, s.Tool, target, a.desktopExec(s))
	}
	return nil
}

func (a *App) desktopShow(id string) error {
	s, _, err := a.getDesktopSpec(id)
	if err != nil {
		return err
	}
	fmt.Fprint(a.Out, a.desktopContent(s))
	return nil
}

func (a *App) desktopRegen(id string) error {
	s, _, err := a.getDesktopSpec(id)
	if err != nil {
		return err
	}
	target := "user"
	if s.Tracked {
		target = "repo"
	}
	p, err := a.writeDesktopFile(s, target)
	if err != nil {
		return err
	}
	if s.Tracked {
		// Keep the live user entry in sync too; stow will replace it with a
		// symlink to the tracked copy on the next stow run.
		_, _ = a.writeDesktopFile(s, "user")
	}
	fmt.Fprintf(a.Out, "regenerated %s\n  %s\n", s.ID, p)
	return nil
}

func (a *App) desktopTrack(id string) error {
	s, specs, err := a.getDesktopSpec(id)
	if err != nil {
		return err
	}
	if s.Tracked {
		return fmt.Errorf("%s is already tracked in %s", id, a.desktopRepoDir())
	}
	src := filepath.Join(a.desktopUserDir(), s.ID+".desktop")
	buf, err := os.ReadFile(src)
	if err != nil {
		return fmt.Errorf("cannot read generated entry %s: %w", src, err)
	}
	dstDir := a.desktopRepoDir()
	if err := os.MkdirAll(dstDir, 0o755); err != nil {
		return err
	}
	dst := filepath.Join(dstDir, s.ID+".desktop")
	if err := os.WriteFile(dst, buf, 0o644); err != nil {
		return err
	}
	s.Tracked = true
	specs[s.ID] = s
	if err := a.saveDesktopSpecs(specs); err != nil {
		return err
	}
	fmt.Fprintf(a.Out, "tracking %s in %s (run stow to link it back into ~/.local/share/applications)\n", s.ID, dst)
	return nil
}

func (a *App) desktopRemove(id string) error {
	s, specs, err := a.getDesktopSpec(id)
	if err != nil {
		return err
	}
	for _, dir := range []string{a.desktopUserDir(), a.desktopRepoDir()} {
		p := filepath.Join(dir, s.ID+".desktop")
		if err := os.Remove(p); err != nil && !errors.Is(err, os.ErrNotExist) {
			return err
		}
	}
	a.refreshDesktopDB(a.desktopUserDir())
	delete(specs, s.ID)
	if err := a.saveDesktopSpecs(specs); err != nil {
		return err
	}
	fmt.Fprintf(a.Out, "removed %s\n", s.ID)
	return nil
}

func splitCSV(s string) []string {
	s = strings.TrimSpace(s)
	if s == "" {
		return nil
	}
	parts := strings.Split(s, ",")
	out := make([]string, 0, len(parts))
	for _, p := range parts {
		p = strings.TrimSpace(p)
		if p != "" {
			out = append(out, p)
		}
	}
	return out
}
