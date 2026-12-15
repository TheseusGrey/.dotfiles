package common

import (
	"os"
	"path/filepath"
)

// DefaultSocketPath is the Unix socket Quickshell's FinderServer listens on.
// Kept under /tmp for compatibility with the running shell; moving it to
// $XDG_RUNTIME_DIR is a separate, coordinated QML + CLI change.
const DefaultSocketPath = "/tmp/qs-finder.sock"

// Paths centralises every filesystem location qsh needs. Building it from the
// environment keeps the dotfiles portable outside /home/ashe: DOTFILES
// overrides the repository location and XDG_CONFIG_HOME overrides ~/.config.
type Paths struct {
	Home         string
	ConfigHome   string
	RepoRoot     string
	WallpaperDir string

	SettingsPath  string
	HyprpaperConf string

	MatugenConfig       string
	MatugenPresets      string
	MatugenPresetConfig string

	ColorsQML       string
	KittyMatugen    string
	ChromeMatugen   string
	ChromeContent   string
	HyprColors      string
	FzfColors       string
	BootstrapConfig string
}

// UserHome resolves the user's home directory, falling back to $HOME.
func UserHome() string {
	if h, err := os.UserHomeDir(); err == nil && h != "" {
		return h
	}
	return os.Getenv("HOME")
}

// ConfigHome resolves the XDG config directory.
func ConfigHome() string {
	if x := os.Getenv("XDG_CONFIG_HOME"); x != "" {
		return x
	}
	return filepath.Join(UserHome(), ".config")
}

// RepoRoot resolves the dotfiles checkout location.
func RepoRoot() string {
	if d := os.Getenv("DOTFILES"); d != "" {
		return d
	}
	return filepath.Join(UserHome(), ".dotfiles")
}

// DefaultPaths derives every path from the current environment.
func DefaultPaths() Paths {
	home := UserHome()
	repo := RepoRoot()
	cfg := ConfigHome()

	return Paths{
		Home:         home,
		ConfigHome:   cfg,
		RepoRoot:     repo,
		WallpaperDir: filepath.Join(repo, "wallpapers"),

		SettingsPath:  filepath.Join(cfg, "quickshell", "settings.json"),
		HyprpaperConf: filepath.Join(repo, "hypr", "hyprpaper.conf"),

		MatugenConfig:       filepath.Join(cfg, "matugen", "config.toml"),
		MatugenPresets:      filepath.Join(cfg, "matugen", "presets"),
		MatugenPresetConfig: filepath.Join(cfg, "matugen", "presets", "config.toml"),

		ColorsQML:       filepath.Join(repo, "quickshell", "services", "Colors.qml"),
		KittyMatugen:    filepath.Join(repo, "kitty", "matugen.conf"),
		ChromeMatugen:   filepath.Join(repo, "chrome", "matugen-chrome.css"),
		ChromeContent:   filepath.Join(repo, "chrome", "matugen-content.css"),
		HyprColors:      filepath.Join(repo, "hypr", "themes", "matugen_colors.lua"),
		FzfColors:       filepath.Join(repo, "zsh", "matugen-fzf.sh"),
		BootstrapConfig: filepath.Join(repo, "matugen", "bootstrap.toml"),
	}
}

// Expand expands a leading ~ using this checkout's home directory.
func (p Paths) Expand(path string) string {
	return ExpandHome(p.Home, path)
}
