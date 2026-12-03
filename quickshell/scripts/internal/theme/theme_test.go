package theme

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"qsh/internal/common"
	"qsh/internal/tools/matugen"
)

// fakeRunner satisfies common.Runner and optionally writes staged outputs.
type fakeRunner struct {
	run   func(name string, args ...string) ([]byte, error)
	calls [][]string
}

func (f *fakeRunner) CombinedOutput(name string, args ...string) ([]byte, error) {
	f.calls = append(f.calls, append([]string{name}, args...))
	if f.run != nil {
		return f.run(name, args...)
	}
	return nil, nil
}
func (f *fakeRunner) Output(name string, args ...string) ([]byte, error) {
	return f.CombinedOutput(name, args...)
}
func (f *fakeRunner) Start(name string, args ...string) error { return nil }

const universalOutput = `{"note":"readonly property color bg return colors"}`

func writeOutputsFromConfig(args []string) error {
	var cfg string
	for i, a := range args {
		if a == "-c" && i+1 < len(args) {
			cfg = args[i+1]
		}
	}
	data, err := os.ReadFile(cfg)
	if err != nil {
		return err
	}
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if !strings.HasPrefix(line, "output_path") {
			continue
		}
		eq := strings.Index(line, "=")
		if eq < 0 {
			continue
		}
		p := strings.Trim(strings.TrimSpace(line[eq+1:]), `"'`)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(p, []byte(universalOutput), 0o644); err != nil {
			return err
		}
	}
	return nil
}

func TestStageConfigRewritesOutputs(t *testing.T) {
	home := t.TempDir()
	stage := t.TempDir()
	src := filepath.Join(home, "config.toml")
	content := "other = 1\noutput_path = '~/out/Colors.qml'\noutput_path = \"~/out/colors.lua\"\n"
	if err := os.WriteFile(src, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}

	cfg, targets, err := StageConfig(src, stage, func(p string) string { return common.ExpandHome(home, p) })
	if err != nil {
		t.Fatalf("StageConfig: %v", err)
	}
	if len(targets) != 2 {
		t.Fatalf("targets = %d, want 2", len(targets))
	}
	wantDests := []string{
		filepath.Join(home, "out", "Colors.qml"),
		filepath.Join(home, "out", "colors.lua"),
	}
	for i, want := range wantDests {
		if targets[i].Dest != want {
			t.Errorf("target %d dest = %q, want %q", i, targets[i].Dest, want)
		}
	}

	stageCfg, err := os.ReadFile(cfg)
	if err != nil {
		t.Fatal(err)
	}
	for _, target := range targets {
		if !strings.Contains(string(stageCfg), "'"+target.Staged+"'") {
			t.Errorf("staged config missing %q", target.Staged)
		}
	}
}

func TestValidateStagedUsesDestinationExtension(t *testing.T) {
	dir := t.TempDir()
	write := func(name, content string) string {
		p := filepath.Join(dir, name)
		if err := os.WriteFile(p, []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
		return p
	}

	cases := []struct {
		name    string
		content string
		dest    string
		wantErr bool
	}{
		{"empty", "   \n", "x.qml", true},
		{"qml missing marker", "color: red", "Colors.qml", true},
		{"qml ok", "readonly property color bg: '#000'", "Colors.qml", false},
		{"lua missing table", "colors = {", "colors.lua", true},
		{"lua ok", "return colors", "colors.lua", false},
		{"json bad", "{nope", "theme.json", true},
		{"json ok", `{"a":1}`, "theme.json", false},
		{"css unchecked", "anything", "theme.css", false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			staged := write("out", tc.content)
			err := validateStaged(staged, filepath.Join(dir, tc.dest))
			if (err != nil) != tc.wantErr {
				t.Fatalf("validateStaged error = %v, wantErr %v", err, tc.wantErr)
			}
		})
	}
}

func TestPublishAndRollback(t *testing.T) {
	dir := t.TempDir()
	stage := t.TempDir()

	existing := filepath.Join(dir, "existing.qml")
	if err := os.WriteFile(existing, []byte("old"), 0o600); err != nil {
		t.Fatal(err)
	}
	fresh := filepath.Join(dir, "fresh.qml")

	stagedExisting := filepath.Join(stage, "out-0")
	stagedFresh := filepath.Join(stage, "out-1")
	if err := os.WriteFile(stagedExisting, []byte("new"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(stagedFresh, []byte("fresh"), 0o644); err != nil {
		t.Fatal(err)
	}

	s := &Staged{Dir: stage, Targets: []Target{
		{Dest: existing, Staged: stagedExisting},
		{Dest: fresh, Staged: stagedFresh},
	}}
	pub, err := s.Publish()
	if err != nil {
		t.Fatalf("Publish: %v", err)
	}
	if got := readFile(t, existing); got != "new" {
		t.Fatalf("existing = %q", got)
	}
	if got := readFile(t, fresh); got != "fresh" {
		t.Fatalf("fresh = %q", got)
	}

	pub.Rollback()
	if got := readFile(t, existing); got != "old" {
		t.Fatalf("existing after rollback = %q", got)
	}
	if _, err := os.Stat(fresh); !os.IsNotExist(err) {
		t.Fatalf("fresh still exists after rollback: %v", err)
	}
}

func TestPublishFailureRestoresEarlierTargets(t *testing.T) {
	dir := t.TempDir()
	stage := t.TempDir()

	existing := filepath.Join(dir, "existing.qml")
	if err := os.WriteFile(existing, []byte("old"), 0o644); err != nil {
		t.Fatal(err)
	}
	blocker := filepath.Join(dir, "blocker")
	if err := os.WriteFile(blocker, []byte("not a directory"), 0o644); err != nil {
		t.Fatal(err)
	}

	staged := filepath.Join(stage, "out-0")
	if err := os.WriteFile(staged, []byte("new"), 0o644); err != nil {
		t.Fatal(err)
	}

	s := &Staged{Targets: []Target{
		{Dest: existing, Staged: staged},
		{Dest: filepath.Join(blocker, "child.qml"), Staged: staged},
	}}
	if _, err := s.Publish(); err == nil {
		t.Fatal("Publish unexpectedly succeeded")
	}
	if got := readFile(t, existing); got != "old" {
		t.Fatalf("existing after failed publish = %q, want old", got)
	}
}

func TestGeneratorImageResolvesSchemeAndIndex(t *testing.T) {
	home := t.TempDir()
	stageRoot := t.TempDir()
	cfg := filepath.Join(home, "config.toml")
	dest := filepath.Join(home, "out", "Colors.qml")
	if err := os.WriteFile(cfg, []byte("output_path = '"+dest+"'\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	runner := &fakeRunner{run: func(_ string, args ...string) ([]byte, error) {
		return nil, writeOutputsFromConfig(args)
	}}
	gen := &Generator{
		Matugen: &matugen.Client{Runner: runner},
		Settings: func() map[string]string {
			return map[string]string{"theme.scheme": "scheme-smart", "theme.sourceColorIndex": "2"}
		},
		ExpandHome:   func(p string) string { return common.ExpandHome(home, p) },
		ImageConfig:  cfg,
		PresetConfig: cfg,
		StageRoot:    stageRoot,
	}

	staged, err := gen.Image("wall.png", "", "")
	if err != nil {
		t.Fatalf("Image: %v", err)
	}
	defer staged.Discard()

	if len(runner.calls) != 1 {
		t.Fatalf("calls = %d, want 1", len(runner.calls))
	}
	got := strings.Join(runner.calls[0], " ")
	for _, want := range []string{"image", "--type scheme-smart", "--source-color-index 2", "wall.png"} {
		if !strings.Contains(got, want) {
			t.Errorf("matugen args %q missing %q", got, want)
		}
	}

	if _, err := staged.Publish(); err != nil {
		t.Fatalf("Publish: %v", err)
	}
	if got := readFile(t, dest); got != universalOutput {
		t.Fatalf("dest = %q", got)
	}
}

func TestResolveScheme(t *testing.T) {
	settings := map[string]string{"theme.scheme": "scheme-neutral"}
	if got := ResolveScheme("", settings); got != "scheme-neutral" {
		t.Fatalf("persisted = %q", got)
	}
	if got := ResolveScheme("scheme-vibrant", settings); got != "scheme-vibrant" {
		t.Fatalf("override = %q", got)
	}
	if got := ResolveScheme("bogus", settings); got != "scheme-neutral" {
		t.Fatalf("invalid override = %q", got)
	}
	if got := ResolveScheme("", map[string]string{"theme.scheme": "bogus"}); got != DefaultScheme {
		t.Fatalf("invalid persisted = %q", got)
	}
	if got := ResolveScheme("", nil); got != DefaultScheme {
		t.Fatalf("empty = %q", got)
	}
}

func TestStageConfigNoOutputs(t *testing.T) {
	home := t.TempDir()
	src := filepath.Join(home, "config.toml")
	if err := os.WriteFile(src, []byte("other = 1\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	_, _, err := StageConfig(src, t.TempDir(), func(p string) string { return p })
	if err == nil || !strings.Contains(err.Error(), "no output_path entries") {
		t.Fatalf("unexpected error: %v", err)
	}
}

func readFile(t *testing.T, path string) string {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// Guard against accidentally dropping the scheme list contents.
func TestSchemeTypesUnique(t *testing.T) {
	seen := map[string]bool{}
	for _, s := range SchemeTypes {
		if seen[s] {
			t.Errorf("duplicate scheme %q", s)
		}
		seen[s] = true
	}
}
