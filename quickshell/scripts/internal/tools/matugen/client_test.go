package matugen

import (
	"strings"
	"testing"
)

type fakeRunner struct {
	out   []byte
	err   error
	calls [][]string
}

func (f *fakeRunner) CombinedOutput(name string, args ...string) ([]byte, error) {
	f.calls = append(f.calls, append([]string{name}, args...))
	return f.out, f.err
}
func (f *fakeRunner) Output(name string, args ...string) ([]byte, error) {
	return f.CombinedOutput(name, args...)
}
func (f *fakeRunner) Start(name string, args ...string) error { return nil }

const hexJSON = `{"colors":{
 "background":{"default":{"color":"#101010"}},
 "primary":{"default":{"color":"#202020"}},
 "secondary":{"default":{"color":"#303030"}},
 "tertiary":{"default":{"color":"#404040"}}}}`

func TestDryRunParsesPalette(t *testing.T) {
	f := &fakeRunner{out: []byte(hexJSON)}
	c := &Client{Runner: f}

	p, err := c.DryRun("wall.png", "scheme-smart", "2")
	if err != nil {
		t.Fatalf("DryRun: %v", err)
	}
	if p.Color("background", "") != "#101010" || p.Color("tertiary", "") != "#404040" {
		t.Fatalf("palette = %#v", p)
	}
	if got := p.Color("missing", "fallback"); got != "fallback" {
		t.Fatalf("missing = %q", got)
	}

	call := strings.Join(f.calls[0], " ")
	for _, want := range []string{"matugen image", "--type scheme-smart", "--source-color-index 2", "--dry-run", "wall.png"} {
		if !strings.Contains(call, want) {
			t.Errorf("call %q missing %q", call, want)
		}
	}
}

func TestDryRunRejectsInvalidJSON(t *testing.T) {
	c := &Client{Runner: &fakeRunner{out: []byte("{nope")}}
	if _, err := c.DryRun("wall.png", "scheme-smart", "0"); err == nil {
		t.Fatal("expected parse error")
	}
}

func TestSourceColorsTrimsBlankLines(t *testing.T) {
	c := &Client{Runner: &fakeRunner{out: []byte("  #111111\n\n#222222  \n")}}
	colors, err := c.SourceColors("wall.png")
	if err != nil {
		t.Fatalf("SourceColors: %v", err)
	}
	want := []string{"#111111", "#222222"}
	if len(colors) != len(want) {
		t.Fatalf("colors = %#v", colors)
	}
	for i := range want {
		if colors[i] != want[i] {
			t.Fatalf("colors = %#v", colors)
		}
	}
}

func TestRunBuildsModeArguments(t *testing.T) {
	f := &fakeRunner{}
	c := &Client{Runner: f}

	if _, err := c.Run("cfg.toml", "image", "wall.png", "scheme-neutral", "1"); err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(f.calls[0], " "); got != "matugen image --type scheme-neutral --source-color-index 1 -c cfg.toml wall.png" {
		t.Fatalf("image call = %q", got)
	}

	if _, err := c.Run("cfg.toml", "json", "preset.json", "", ""); err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(f.calls[1], " "); got != "matugen json preset.json -c cfg.toml" {
		t.Fatalf("json call = %q", got)
	}
}
