package common

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func TestSettingsRoundTrip(t *testing.T) {
	path := filepath.Join(t.TempDir(), "quickshell", "settings.json")
	want := map[string]string{"a": "1", "display.brightness": "42"}

	if err := SaveSettings(path, want); err != nil {
		t.Fatalf("SaveSettings: %v", err)
	}
	got := LoadSettings(path)
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("LoadSettings = %#v, want %#v", got, want)
	}

	if err := SaveSetting(path, "theme.scheme", "scheme-smart"); err != nil {
		t.Fatalf("SaveSetting: %v", err)
	}
	if got := LoadSettings(path)["theme.scheme"]; got != "scheme-smart" {
		t.Fatalf("theme.scheme = %q", got)
	}

	if err := UnsetSetting(path, "theme.scheme"); err != nil {
		t.Fatalf("UnsetSetting: %v", err)
	}
	if _, ok := LoadSettings(path)["theme.scheme"]; ok {
		t.Fatal("theme.scheme still present after unset")
	}

	// Unsetting a missing key is a no-op.
	if err := UnsetSetting(path, "missing"); err != nil {
		t.Fatalf("UnsetSetting missing: %v", err)
	}
}

func TestLoadSettingsToleratesMissingAndMalformed(t *testing.T) {
	dir := t.TempDir()

	if got := LoadSettings(filepath.Join(dir, "missing.json")); len(got) != 0 {
		t.Fatalf("missing file = %#v, want empty", got)
	}

	bad := filepath.Join(dir, "bad.json")
	if err := os.WriteFile(bad, []byte("{not json"), 0o644); err != nil {
		t.Fatal(err)
	}
	if got := LoadSettings(bad); len(got) != 0 {
		t.Fatalf("malformed file = %#v, want empty", got)
	}
}
