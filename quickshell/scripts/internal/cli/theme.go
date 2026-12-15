package cli

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"qsh/internal/common"
	"qsh/internal/theme"
)

// qsh themes — list available theme presets (names, one per line).
func (a *App) listThemesCmd() error {
	names, err := common.ListDir(a.Paths.MatugenPresets)
	if err != nil {
		return err
	}
	for _, n := range names {
		if strings.HasSuffix(n, ".json") {
			fmt.Fprintln(a.Out, strings.TrimSuffix(n, ".json"))
		}
	}
	return nil
}

// qsh theme <preset> — apply a fixed theme preset (not tied to the wallpaper).
// Presets: default | catppuccin (or path to a matugen colors .json).
// Renders through the raw (unclamped) templates in matugen/presets/config.toml.
func (a *App) themeCmd(args []string) error {
	if len(args) != 1 {
		return errors.New("usage: qsh theme <preset|json-file> (presets: default, catppuccin)")
	}
	preset, err := a.resolvePreset(args[0])
	if err != nil {
		return err
	}
	staged, err := a.generator().Preset(preset, "")
	if err != nil {
		return err
	}
	if _, err := staged.Publish(); err != nil {
		staged.Discard()
		return fmt.Errorf("publish theme: %v", err)
	}
	staged.Discard()
	a.reloadHyprland()
	// Store the resolved path so custom presets outside the presets directory
	// can be restored later.
	if err := a.saveSetting("theme.preset", preset); err != nil {
		return err
	}
	if err := a.saveSetting("theme.syncedToWallpaper", "false"); err != nil {
		return err
	}
	fmt.Fprintf(a.Out, "theme: %s (preset; wallpaper unchanged)\n", filepath.Base(preset))
	return nil
}

// resolvePreset returns the full path to a theme preset: either a direct file
// path or a preset name resolved from the matugen presets directory.
func (a *App) resolvePreset(name string) (string, error) {
	name = a.Paths.Expand(name)
	if _, err := os.Stat(name); err == nil {
		return name, nil
	}
	candidate := filepath.Join(a.Paths.MatugenPresets, name+".json")
	if _, err := os.Stat(candidate); err == nil {
		return candidate, nil
	}
	return a.resolveExisting(name, a.Paths.MatugenPresets, "theme")
}

// qsh sync on|off — toggle whether colours track the wallpaper.
//
//	on:  re-derive colours from the current (or last recorded) wallpaper.
//	off: apply the last manually picked preset (falls back to black-white).
func (a *App) syncCmd(args []string) error {
	if len(args) != 1 {
		return errors.New("usage: qsh sync on|off")
	}
	p := a.settings()
	switch args[0] {
	case "on":
		w := p["theme.wallpaper"]
		if w == "" {
			w = a.hypr().ActiveWallpaper()
		}
		if w == "" {
			return errors.New("no wallpaper recorded; run `qsh wallpaper <name>` first")
		}
		staged, err := a.generator().Image(w, p["theme.scheme"], p["theme.sourceColorIndex"])
		if err != nil {
			return err
		}
		if _, err := staged.Publish(); err != nil {
			staged.Discard()
			return fmt.Errorf("publish theme: %v", err)
		}
		staged.Discard()
		a.reloadHyprland()
		if err := a.saveSetting("theme.wallpaper", w); err != nil {
			return err
		}
		if err := a.saveSetting("theme.syncedToWallpaper", "true"); err != nil {
			return err
		}
		fmt.Fprintf(a.Out, "sync: on (%s)\n", filepath.Base(w))
	case "off":
		preset := p["theme.preset"]
		if preset == "" || !common.FileExists(a.Paths.Home, preset) {
			preset = fallbackPreset
		}
		path, err := a.resolvePreset(preset)
		if err != nil {
			return err
		}
		staged, err := a.generator().Preset(path, "")
		if err != nil {
			return err
		}
		if _, err := staged.Publish(); err != nil {
			staged.Discard()
			return fmt.Errorf("publish theme: %v", err)
		}
		staged.Discard()
		a.reloadHyprland()
		if err := a.saveSetting("theme.preset", path); err != nil {
			return err
		}
		if err := a.saveSetting("theme.syncedToWallpaper", "false"); err != nil {
			return err
		}
		fmt.Fprintf(a.Out, "sync: off (%s)\n", filepath.Base(path))
	default:
		return fmt.Errorf("usage: qsh sync on|off (got %q)", args[0])
	}
	return nil
}

// qsh scheme <type> — persist the matugen material scheme type. Regenerates
// immediately only while colours are synced to the wallpaper.
func (a *App) schemeCmd(args []string) error {
	if len(args) != 1 {
		return errors.New("usage: qsh scheme <scheme-type>")
	}
	scheme := args[0]
	if !common.Contains(theme.SchemeTypes, scheme) {
		return fmt.Errorf("unknown scheme %q; expected one of: %s", scheme, strings.Join(theme.SchemeTypes, ", "))
	}
	p := a.settings()
	synced := p["theme.syncedToWallpaper"] != "false"
	w := p["theme.wallpaper"]
	if !synced || w == "" {
		if err := a.saveSetting("theme.scheme", scheme); err != nil {
			return err
		}
		fmt.Fprintf(a.Out, "scheme: %s stored (applies when sync is on)\n", scheme)
		return nil
	}
	staged, err := a.generator().Image(w, scheme, p["theme.sourceColorIndex"])
	if err != nil {
		return err
	}
	if _, err := staged.Publish(); err != nil {
		staged.Discard()
		return fmt.Errorf("publish theme: %v", err)
	}
	staged.Discard()
	a.reloadHyprland()
	if err := a.saveSetting("theme.scheme", scheme); err != nil {
		return err
	}
	fmt.Fprintf(a.Out, "scheme: %s\n", scheme)
	return nil
}

// qsh bootstrap — create a working default theme and hyprpaper config on a
// fresh checkout without requiring external apps or a live Hyprland session.
func (a *App) bootstrapCmd(args []string) error {
	if len(args) != 0 {
		return errors.New("usage: qsh bootstrap")
	}

	needsTheme := !common.HasGeneratedMarker(a.Paths.ColorsQML) ||
		common.IsEmptyFile(a.Paths.KittyMatugen) || common.IsEmptyFile(a.Paths.ChromeMatugen) ||
		common.IsEmptyFile(a.Paths.ChromeContent) || common.IsEmptyFile(a.Paths.HyprColors) ||
		common.IsEmptyFile(a.Paths.FzfColors)

	if needsTheme {
		preset := filepath.Join(a.Paths.MatugenPresets, "default.json")
		staged, err := a.generator().Preset(preset, a.Paths.BootstrapConfig)
		if err != nil {
			return fmt.Errorf("bootstrap theme: %v", err)
		}
		if _, err := staged.Publish(); err != nil {
			staged.Discard()
			return fmt.Errorf("bootstrap theme: %v", err)
		}
		staged.Discard()
		a.reloadHyprland()
	}

	if common.IsEmptyFile(a.Paths.HyprpaperConf) {
		names, err := common.ListImages(a.Paths.WallpaperDir)
		if err != nil {
			return fmt.Errorf("bootstrap wallpaper: %v", err)
		}
		if len(names) > 0 {
			if err := a.hypr().WriteHyprpaperConf(filepath.Join(a.Paths.WallpaperDir, names[0])); err != nil {
				return fmt.Errorf("bootstrap wallpaper: %v", err)
			}
		}
	}

	fmt.Fprintln(a.Out, "bootstrap: ok")
	return nil
}
