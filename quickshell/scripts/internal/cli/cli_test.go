package cli

import (
	"bufio"
	"bytes"
	"encoding/json"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"qsh/internal/common"
	"qsh/internal/theme"
)

type fakeRunner struct {
	calls [][]string
	out   []byte
	err   error
}

func (f *fakeRunner) CombinedOutput(name string, args ...string) ([]byte, error) {
	f.calls = append(f.calls, append([]string{name}, args...))
	return f.out, f.err
}

func (f *fakeRunner) Output(name string, args ...string) ([]byte, error) {
	return f.CombinedOutput(name, args...)
}

func (f *fakeRunner) Start(name string, args ...string) error {
	f.calls = append(f.calls, append([]string{name}, args...))
	return nil
}

func (f *fakeRunner) lastCall() string {
	if len(f.calls) == 0 {
		return ""
	}
	return strings.Join(f.calls[len(f.calls)-1], " ")
}

type testApp struct {
	*App
	runner *fakeRunner
	out    *bytes.Buffer
	err    *bytes.Buffer
	dir    string
}

func newTestApp(t *testing.T) *testApp {
	t.Helper()
	dir := t.TempDir()
	paths := common.Paths{
		Home:           dir,
		ConfigHome:     dir,
		RepoRoot:       dir,
		WallpaperDir:   filepath.Join(dir, "wallpapers"),
		SettingsPath:   filepath.Join(dir, "quickshell", "settings.json"),
		HyprpaperConf:  filepath.Join(dir, "hypr", "hyprpaper.conf"),
		MatugenPresets: filepath.Join(dir, "matugen", "presets"),
	}
	r := &fakeRunner{out: []byte("[]")}
	out := &bytes.Buffer{}
	errBuf := &bytes.Buffer{}
	app := &App{
		Paths:      paths,
		In:         strings.NewReader(""),
		Out:        out,
		Err:        errBuf,
		Runner:     r,
		SocketPath: filepath.Join(dir, "finder.sock"),
		Sleep:      func(time.Duration) {},
	}
	return &testApp{App: app, runner: r, out: out, err: errBuf, dir: dir}
}

func TestRunVersionHelpAndUnknown(t *testing.T) {
	t.Run("version", func(t *testing.T) {
		a := newTestApp(t)
		if code := a.Run([]string{"version"}); code != 0 {
			t.Fatalf("exit = %d", code)
		}
		if got := a.out.String(); got != "qsh "+Version+"\n" {
			t.Fatalf("out = %q", got)
		}
	})

	t.Run("help", func(t *testing.T) {
		a := newTestApp(t)
		if code := a.Run([]string{"help"}); code != 0 {
			t.Fatalf("exit = %d", code)
		}
		if !strings.Contains(a.out.String(), "Usage:") {
			t.Fatalf("out = %q", a.out.String())
		}
	})

	t.Run("no args", func(t *testing.T) {
		a := newTestApp(t)
		if code := a.Run(nil); code != 2 {
			t.Fatalf("exit = %d", code)
		}
		if !strings.Contains(a.out.String(), "Usage:") {
			t.Fatalf("out = %q", a.out.String())
		}
	})

	t.Run("unknown", func(t *testing.T) {
		a := newTestApp(t)
		if code := a.Run([]string{"nope"}); code != 2 {
			t.Fatalf("exit = %d", code)
		}
		if !strings.Contains(a.err.String(), "unknown command: nope") {
			t.Fatalf("err = %q", a.err.String())
		}
	})
}

func TestIPCCommands(t *testing.T) {
	cases := []struct {
		name string
		args []string
		want string
	}{
		{"finder default", []string{"finder"}, "qs ipc call tui.shell openFinder apps"},
		{"finder toggle", []string{"finder", "toggle"}, "qs ipc call tui.shell toggleFinder"},
		{"finder keybinds", []string{"finder", "keybinds"}, "qs ipc call tui.shell openFinder keybinds"},
		{"panel volume", []string{"panel", "open", "volume"}, "qs ipc call tui.shell toggleVolume"},
		{"panel theme", []string{"panel", "open", "theme"}, "qs ipc call tui.shell toggleTheme"},
		{"panel toggle", []string{"panel", "toggle"}, "qs ipc call tui.shell toggleRight"},
		{"panel left", []string{"panel", "left"}, "qs ipc call tui.shell toggleLeft"},
		{"panel close", []string{"panel", "close"}, "qs ipc call tui.shell closeAll"},
		{"osd volume", []string{"osd", "volume", "0.75", "true"}, "qs ipc call tui.shell osdVolume 0.75 true"},
		{"osd brightness", []string{"osd", "brightness", "0.5"}, "qs ipc call tui.shell osdBrightness 0.5"},
		{"notify clear", []string{"notify", "clear"}, "qs ipc call tui.shell dismissNotifications"},
		{"lock", []string{"lock"}, "qs ipc call tui.shell lock"},
		{"call", []string{"call", "foo", "bar", "baz"}, "qs ipc call foo bar baz"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			a := newTestApp(t)
			if code := a.Run(tc.args); code != 0 {
				t.Fatalf("exit = %d, err = %s", code, a.err.String())
			}
			if got := a.runner.lastCall(); got != tc.want {
				t.Fatalf("call = %q, want %q", got, tc.want)
			}
		})
	}
}

func TestIPCReportsTextualFailure(t *testing.T) {
	a := newTestApp(t)
	a.runner.out = []byte("Target not found.\n")
	if code := a.Run([]string{"panel", "toggle"}); code != 1 {
		t.Fatalf("exit = %d", code)
	}
	if !strings.Contains(a.err.String(), "Target not found.") {
		t.Fatalf("err = %q", a.err.String())
	}
}

func TestSettingsCommands(t *testing.T) {
	a := newTestApp(t)

	if code := a.Run([]string{"settings", "set", "display.brightness", "42"}); code != 0 {
		t.Fatalf("set exit = %d, err = %s", code, a.err.String())
	}
	a.out.Reset()
	if code := a.Run([]string{"settings", "get", "display.brightness"}); code != 0 {
		t.Fatalf("get exit = %d", code)
	}
	if got := a.out.String(); got != "42\n" {
		t.Fatalf("get out = %q", got)
	}
	if code := a.Run([]string{"settings", "unset", "display.brightness"}); code != 0 {
		t.Fatalf("unset exit = %d", code)
	}
	a.out.Reset()
	if code := a.Run([]string{"settings", "get", "display.brightness"}); code != 0 {
		t.Fatalf("get after unset exit = %d", code)
	}
	if got := a.out.String(); got != "\n" {
		t.Fatalf("get after unset = %q", got)
	}
}

func TestColorsWithoutArgumentIsUsageError(t *testing.T) {
	a := newTestApp(t)
	if code := a.Run([]string{"colors"}); code != 1 {
		t.Fatalf("exit = %d", code)
	}
	if !strings.Contains(a.err.String(), "usage: qsh colors") {
		t.Fatalf("err = %q", a.err.String())
	}
}

func TestParseWallpaperFlags(t *testing.T) {
	name, index, scheme, noTheme, err := parseWallpaperFlags([]string{"pic.png", "--index", "1", "--scheme", "scheme-smart", "--no-theme"})
	if err != nil {
		t.Fatalf("err = %v", err)
	}
	if name != "pic.png" || index != "1" || scheme != "scheme-smart" || !noTheme {
		t.Fatalf("got %q %q %q %v", name, index, scheme, noTheme)
	}

	if _, _, _, _, err := parseWallpaperFlags([]string{"pic.png", "--index"}); err == nil {
		t.Fatal("expected missing value error")
	}
	if _, _, _, _, err := parseWallpaperFlags(nil); err == nil {
		t.Fatal("expected usage error")
	}
	if _, _, _, _, err := parseWallpaperFlags([]string{"a", "b"}); err == nil {
		t.Fatal("expected too many args error")
	}
}

func TestWallpaperNoTheme(t *testing.T) {
	a := newTestApp(t)
	wallDir := a.Paths.WallpaperDir
	if err := os.MkdirAll(wallDir, 0o755); err != nil {
		t.Fatal(err)
	}
	pic := filepath.Join(wallDir, "pic.png")
	if err := os.WriteFile(pic, []byte("img"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Dir(a.Paths.HyprpaperConf), 0o755); err != nil {
		t.Fatal(err)
	}

	if code := a.Run([]string{"wallpaper", "pic.png", "--no-theme"}); code != 0 {
		t.Fatalf("exit = %d, err = %s", code, a.err.String())
	}
	if !strings.Contains(a.out.String(), "wallpaper: pic.png (preset colours kept)") {
		t.Fatalf("out = %q", a.out.String())
	}

	settings := common.LoadSettings(a.Paths.SettingsPath)
	if settings["theme.wallpaper"] != pic {
		t.Fatalf("theme.wallpaper = %q", settings["theme.wallpaper"])
	}
	if settings["theme.syncedToWallpaper"] != "false" {
		t.Fatalf("theme.syncedToWallpaper = %q", settings["theme.syncedToWallpaper"])
	}

	conf, err := os.ReadFile(a.Paths.HyprpaperConf)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(conf), "preload = "+pic) {
		t.Fatalf("hyprpaper conf = %q", string(conf))
	}
}

func TestPickReadsStdinAndSocket(t *testing.T) {
	a := newTestApp(t)
	ln, err := net.Listen("unix", a.SocketPath)
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	defer ln.Close()

	requests := make(chan map[string]any, 1)
	go func() {
		conn, err := ln.Accept()
		if err != nil {
			return
		}
		defer conn.Close()
		scanner := bufio.NewScanner(conn)
		if scanner.Scan() {
			var req map[string]any
			_ = json.Unmarshal(scanner.Bytes(), &req)
			requests <- req
		}
		_, _ = conn.Write([]byte("{\"selection\":\"two\"}\n"))
	}()

	a.In = strings.NewReader("one\ntwo\n")
	if code := a.Run([]string{"pick", "--prompt", "choose"}); code != 0 {
		t.Fatalf("exit = %d, err = %s", code, a.err.String())
	}
	if got := a.out.String(); got != "two\n" {
		t.Fatalf("out = %q", got)
	}

	req := <-requests
	if req["prompt"] != "choose" {
		t.Fatalf("prompt = %v", req["prompt"])
	}
	items, _ := req["items"].([]any)
	if len(items) != 2 || items[0] != "one" || items[1] != "two" {
		t.Fatalf("items = %#v", req["items"])
	}
}

func TestPickCancelled(t *testing.T) {
	a := newTestApp(t)
	ln, err := net.Listen("unix", a.SocketPath)
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	defer ln.Close()

	go func() {
		conn, err := ln.Accept()
		if err != nil {
			return
		}
		defer conn.Close()
		scanner := bufio.NewScanner(conn)
		scanner.Scan()
		_, _ = conn.Write([]byte("{\"cancelled\":true}\n"))
	}()

	if code := a.Run([]string{"pick", "--items", "a,b"}); code != 1 {
		t.Fatalf("exit = %d", code)
	}
	if got := a.err.String(); got != "cancelled\n" {
		t.Fatalf("err = %q", got)
	}
}

// Compile-time guard that the CLI's scheme list stays the theme package's.
func TestSchemeListShared(t *testing.T) {
	if len(theme.SchemeTypes) == 0 {
		t.Fatal("empty scheme list")
	}
}
