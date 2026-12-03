package hyprland

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"qsh/internal/common"
)

type fakeRunner struct {
	out   []byte
	calls [][]string
}

func (f *fakeRunner) CombinedOutput(name string, args ...string) ([]byte, error) {
	f.calls = append(f.calls, append([]string{name}, args...))
	return f.out, nil
}
func (f *fakeRunner) Output(name string, args ...string) ([]byte, error) {
	return f.CombinedOutput(name, args...)
}
func (f *fakeRunner) Start(name string, args ...string) error {
	f.calls = append(f.calls, append([]string{name}, args...))
	return nil
}

func newClient(t *testing.T) (*Client, *fakeRunner, common.Paths) {
	t.Helper()
	dir := t.TempDir()
	wallDir := filepath.Join(dir, "wallpapers")
	if err := os.MkdirAll(wallDir, 0o755); err != nil {
		t.Fatal(err)
	}
	paths := common.Paths{
		Home:          dir,
		RepoRoot:      dir,
		WallpaperDir:  wallDir,
		HyprpaperConf: filepath.Join(dir, "hypr", "hyprpaper.conf"),
	}
	if err := os.MkdirAll(filepath.Dir(paths.HyprpaperConf), 0o755); err != nil {
		t.Fatal(err)
	}
	f := &fakeRunner{out: []byte(`[{"name":"DP-1"},{"name":""},{"name":"HDMI-A-1"}]`)}
	return &Client{Runner: f, Paths: paths, Sleep: func(_ time.Duration) {}}, f, paths
}

func TestMonitorsFiltersEmptyNames(t *testing.T) {
	c, _, _ := newClient(t)
	got := c.Monitors()
	if len(got) != 2 || got[0] != "DP-1" || got[1] != "HDMI-A-1" {
		t.Fatalf("Monitors = %#v", got)
	}
}

func TestWriteHyprpaperConf(t *testing.T) {
	c, _, paths := newClient(t)
	active := filepath.Join(paths.WallpaperDir, "a.png")
	other := filepath.Join(paths.WallpaperDir, "b.png")
	for _, p := range []string{active, other} {
		if err := os.WriteFile(p, []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
	}

	if err := c.WriteHyprpaperConf(active); err != nil {
		t.Fatalf("WriteHyprpaperConf: %v", err)
	}
	data, err := os.ReadFile(paths.HyprpaperConf)
	if err != nil {
		t.Fatal(err)
	}
	conf := string(data)

	for _, want := range []string{
		"preload = " + active,
		"preload = " + other,
		"monitor = DP-1",
		"monitor = HDMI-A-1",
		"path = " + active,
		"splash = false",
	} {
		if !strings.Contains(conf, want) {
			t.Errorf("conf missing %q\n%s", want, conf)
		}
	}
	if strings.Count(conf, "preload = ") != 2 {
		t.Errorf("expected exactly two preloads\n%s", conf)
	}
}

func TestWriteHyprpaperConfFallsBackWithNoMonitors(t *testing.T) {
	c, f, paths := newClient(t)
	f.out = []byte("[]")
	active := filepath.Join(paths.WallpaperDir, "a.png")
	if err := os.WriteFile(active, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := c.WriteHyprpaperConf(active); err != nil {
		t.Fatal(err)
	}
	data, _ := os.ReadFile(paths.HyprpaperConf)
	conf := string(data)
	if !strings.Contains(conf, "monitor =\n") {
		t.Fatalf("missing fallback block\n%s", conf)
	}
}

func TestActiveWallpaperPrefersPreload(t *testing.T) {
	_, _, paths := newClient(t)
	content := "preload = ~/wallpapers/a.png\nwallpaper {\n path = /other/b.png\n}\n"
	if err := os.WriteFile(paths.HyprpaperConf, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
	c := &Client{Paths: paths}
	if got, want := c.ActiveWallpaper(), filepath.Join(paths.Home, "wallpapers", "a.png"); got != want {
		t.Fatalf("ActiveWallpaper = %q, want %q", got, want)
	}
}

func TestActiveWallpaperFallsBackToPath(t *testing.T) {
	_, _, paths := newClient(t)
	content := "wallpaper {\n path = /other/b.png\n}\n"
	if err := os.WriteFile(paths.HyprpaperConf, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
	c := &Client{Paths: paths}
	if got := c.ActiveWallpaper(); got != "/other/b.png" {
		t.Fatalf("ActiveWallpaper = %q", got)
	}
}

func TestWasPreloaded(t *testing.T) {
	c := &Client{}
	if !c.WasPreloaded("preload = /a/b.png\n", "/a/b.png") {
		t.Fatal("plain path not detected")
	}
	if !c.WasPreloaded("preload = \"/a/b c.png\"\n", "/a/b c.png") {
		t.Fatal("quoted path not detected")
	}
	if c.WasPreloaded("preload = /a/other.png\n", "/a/b.png") {
		t.Fatal("false positive")
	}
}
