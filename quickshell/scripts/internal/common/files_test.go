package common

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func TestExpandHome(t *testing.T) {
	home := "/home/tester"
	cases := map[string]string{
		"~":                  home,
		"~/wallpapers/a.png": filepath.Join(home, "wallpapers/a.png"),
		"/abs/path":          "/abs/path",
		"relative":           "relative",
	}
	for in, want := range cases {
		if got := ExpandHome(home, in); got != want {
			t.Errorf("ExpandHome(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestListImagesFiltersAndSorts(t *testing.T) {
	dir := t.TempDir()
	for _, name := range []string{"b.PNG", "a.jpg", "notes.txt"} {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.Mkdir(filepath.Join(dir, "folder.png"), 0o755); err != nil {
		t.Fatal(err)
	}

	got, err := ListImages(dir)
	if err != nil {
		t.Fatalf("ListImages: %v", err)
	}
	want := []string{"a.jpg", "b.PNG"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("ListImages = %#v, want %#v", got, want)
	}
}

func TestResolveExisting(t *testing.T) {
	dir := t.TempDir()
	name := "spellforce-mage-art.png"
	if err := os.WriteFile(filepath.Join(dir, name), []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	home := t.TempDir()

	if got, err := ResolveExisting(name, dir, "wallpaper", home); err != nil || got != filepath.Join(dir, name) {
		t.Fatalf("exact = %q, %v", got, err)
	}
	if got, err := ResolveExisting("SPELLFORCE-MAGE-ART", dir, "wallpaper", home); err != nil || got != filepath.Join(dir, name) {
		t.Fatalf("stem = %q, %v", got, err)
	}

	_, err := ResolveExisting("nope", dir, "wallpaper", home)
	if err == nil || !strings.Contains(err.Error(), `unknown wallpaper "nope"`) {
		t.Fatalf("unexpected error: %v", err)
	}
	if !strings.Contains(err.Error(), name) {
		t.Fatalf("error does not list choices: %v", err)
	}
}
