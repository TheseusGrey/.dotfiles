package theme

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"qsh/internal/tools/matugen"
)

// DefaultScheme is used when no valid scheme has been persisted.
const DefaultScheme = "scheme-expressive"

// SchemeTypes are the matugen material scheme variants qsh accepts.
var SchemeTypes = []string{
	"scheme-content", "scheme-expressive", "scheme-fidelity",
	"scheme-fruit-salad", "scheme-monochrome", "scheme-neutral",
	"scheme-rainbow", "scheme-smart", "scheme-tonal-spot", "scheme-vibrant",
}

// ResolveScheme returns a validated scheme override, else the persisted
// setting, else the default.
func ResolveScheme(override string, settings map[string]string) string {
	if override != "" && contains(SchemeTypes, override) {
		return override
	}
	s := settings["theme.scheme"]
	if s == "" || !contains(SchemeTypes, s) {
		return DefaultScheme
	}
	return s
}

func contains(list []string, s string) bool {
	for _, v := range list {
		if v == s {
			return true
		}
	}
	return false
}

// Target pairs a staged output with its real destination.
type Target struct {
	Dest   string
	Staged string
}

// Staged is a matugen run whose outputs have not been published yet.
type Staged struct {
	Dir     string
	Targets []Target
}

type savedFile struct {
	existed bool
	data    []byte
	mode    os.FileMode
}

// Published remembers the previous contents of every replaced file.
type Published struct {
	saved map[string]savedFile
}

// Generator owns the matugen staging pipeline.
type Generator struct {
	Matugen      *matugen.Client
	Settings     func() map[string]string
	ExpandHome   func(string) string
	ImageConfig  string
	PresetConfig string
	StageRoot    string
}

// Image stages a palette derived from an image.
func (g *Generator) Image(file, schemeOverride, indexOverride string) (*Staged, error) {
	settings := g.Settings()
	scheme := ResolveScheme(schemeOverride, settings)
	index := indexOverride
	if index == "" {
		index = settings["theme.sourceColorIndex"]
	}
	if index == "" {
		index = "0"
	}
	return g.run(g.ImageConfig, "image", file, scheme, index)
}

// Preset stages a fixed preset. An empty cfgOverride uses the presets config.
func (g *Generator) Preset(preset, cfgOverride string) (*Staged, error) {
	cfg := cfgOverride
	if cfg == "" {
		cfg = g.PresetConfig
	}
	return g.run(cfg, "json", preset, "", "")
}

// run rewrites output paths into a temp directory, runs matugen, then validates
// every staged output before anything is published.
func (g *Generator) run(cfgPath, mode, input, scheme, index string) (*Staged, error) {
	stageDir, err := os.MkdirTemp(g.StageRoot, "qsh-theme-")
	if err != nil {
		return nil, fmt.Errorf("create staging dir: %w", err)
	}
	stageCfg, targets, err := StageConfig(cfgPath, stageDir, g.ExpandHome)
	if err != nil {
		os.RemoveAll(stageDir)
		return nil, err
	}

	out, err := g.Matugen.Run(stageCfg, mode, input, scheme, index)
	if err != nil {
		os.RemoveAll(stageDir)
		return nil, fmt.Errorf("matugen %s %s: %v\n%s", mode, input, err, strings.TrimSpace(string(out)))
	}

	for _, t := range targets {
		if err := validateStaged(t.Staged, t.Dest); err != nil {
			os.RemoveAll(stageDir)
			return nil, fmt.Errorf("validate %s: %v", t.Dest, err)
		}
	}
	return &Staged{Dir: stageDir, Targets: targets}, nil
}

// StageConfig copies a matugen config and rewrites each output_path to a file
// inside stageDir. The returned targets preserve the real destinations.
func StageConfig(src, stageDir string, expandHome func(string) string) (string, []Target, error) {
	data, err := os.ReadFile(expandHome(src))
	if err != nil {
		return "", nil, fmt.Errorf("read matugen config %s: %w", src, err)
	}
	lines := strings.Split(string(data), "\n")
	var targets []Target
	for i, line := range lines {
		trimmed := strings.TrimSpace(line)
		if !strings.HasPrefix(trimmed, "output_path") {
			continue
		}
		eq := strings.Index(line, "=")
		if eq < 0 {
			continue
		}
		raw := strings.TrimSpace(line[eq+1:])
		raw = strings.Trim(raw, `"'`)
		if raw == "" {
			continue
		}
		staged := filepath.Join(stageDir, fmt.Sprintf("out-%d", len(targets)))
		targets = append(targets, Target{Dest: expandHome(raw), Staged: staged})
		lines[i] = line[:eq+1] + " '" + staged + "'"
	}
	if len(targets) == 0 {
		return "", nil, fmt.Errorf("no output_path entries in %s", src)
	}
	stageCfg := filepath.Join(stageDir, "config.toml")
	if err := os.WriteFile(stageCfg, []byte(strings.Join(lines, "\n")), 0o600); err != nil {
		return "", nil, fmt.Errorf("write staging config: %w", err)
	}
	return stageCfg, targets, nil
}

// validateStaged rejects empty or structurally invalid output. The extension is
// taken from the real destination because staged files are extensionless.
func validateStaged(stagedPath, destPath string) error {
	data, err := os.ReadFile(stagedPath)
	if err != nil {
		return err
	}
	text := strings.TrimSpace(string(data))
	if text == "" {
		return errors.New("empty output")
	}
	switch strings.ToLower(filepath.Ext(destPath)) {
	case ".qml":
		if !strings.Contains(text, "readonly property color bg") {
			return errors.New("missing shell palette properties")
		}
	case ".lua":
		if !strings.Contains(text, "return colors") {
			return errors.New("missing Lua colour table")
		}
	case ".json":
		if !json.Valid(data) {
			return errors.New("invalid JSON")
		}
	}
	return nil
}

// Publish atomically replaces each destination and remembers the previous
// contents. If any target fails, targets already written are restored so a
// failed apply never leaves a half-themed system.
func (s *Staged) Publish() (*Published, error) {
	pub := &Published{saved: map[string]savedFile{}}
	fail := func(err error) (*Published, error) {
		pub.Rollback()
		return nil, err
	}
	for _, t := range s.Targets {
		saved, err := snapshotFile(t.Dest)
		if err != nil {
			return fail(fmt.Errorf("snapshot %s: %w", t.Dest, err))
		}
		pub.saved[t.Dest] = saved
		if err := os.MkdirAll(filepath.Dir(t.Dest), 0o755); err != nil {
			return fail(fmt.Errorf("create %s: %w", filepath.Dir(t.Dest), err))
		}
		tmp := t.Dest + ".qsh-tmp"
		if err := copyFile(t.Staged, tmp, 0o644); err != nil {
			return fail(fmt.Errorf("write %s: %w", t.Dest, err))
		}
		if err := os.Rename(tmp, t.Dest); err != nil {
			os.Remove(tmp)
			return fail(fmt.Errorf("publish %s: %w", t.Dest, err))
		}
	}
	return pub, nil
}

// Discard removes the staging directory.
func (s *Staged) Discard() {
	if s != nil && s.Dir != "" {
		_ = os.RemoveAll(s.Dir)
	}
}

// Rollback restores every published file to its previous contents.
func (p *Published) Rollback() {
	if p == nil {
		return
	}
	for dest, saved := range p.saved {
		if saved.existed {
			_ = os.WriteFile(dest, saved.data, saved.mode)
		} else {
			_ = os.Remove(dest)
		}
	}
}

func snapshotFile(path string) (savedFile, error) {
	info, err := os.Stat(path)
	if errors.Is(err, os.ErrNotExist) {
		return savedFile{}, nil
	}
	if err != nil {
		return savedFile{}, err
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return savedFile{}, err
	}
	return savedFile{existed: true, data: data, mode: info.Mode()}, nil
}

func copyFile(src, dst string, mode os.FileMode) error {
	data, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	return os.WriteFile(dst, data, mode)
}
