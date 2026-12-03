package cli

import (
	"errors"
	"fmt"
	"path/filepath"
	"strconv"

	"qsh/internal/common"
	"qsh/internal/theme"
)

// qsh wallpaper <image> [--index N] [--scheme T] [--no-theme] — regenerate the
// theme from an image and apply it. Generation is staged and validated before
// anything is published or the wallpaper changes.
//
//	--no-theme  only change the wallpaper; keep the current preset colours.
func (a *App) wallpaperCmd(args []string) error {
	name, index, scheme, noTheme, err := parseWallpaperFlags(args)
	if err != nil {
		return err
	}
	file, err := a.resolveExisting(name, a.Paths.WallpaperDir, "wallpaper")
	if err != nil {
		return err
	}

	if noTheme {
		if err := a.hypr().ApplyHyprpaper(file); err != nil {
			return fmt.Errorf("apply wallpaper %s: %v", filepath.Base(file), err)
		}
		if err := a.saveSetting("theme.wallpaper", file); err != nil {
			return err
		}
		if err := a.saveSetting("theme.syncedToWallpaper", "false"); err != nil {
			return err
		}
		fmt.Fprintf(a.Out, "wallpaper: %s (preset colours kept)\n", filepath.Base(file))
		return nil
	}

	staged, err := a.generator().Image(file, scheme, index)
	if err != nil {
		return err
	}
	published, err := staged.Publish()
	staged.Discard()
	if err != nil {
		return fmt.Errorf("publish theme: %v", err)
	}
	a.reloadHyprland()

	if err := a.hypr().ApplyHyprpaper(file); err != nil {
		published.Rollback()
		a.reloadHyprland()
		return fmt.Errorf("apply wallpaper %s: %v", filepath.Base(file), err)
	}

	if index != "" {
		if err := a.saveSetting("theme.sourceColorIndex", index); err != nil {
			return err
		}
	}
	if scheme != "" {
		if err := a.saveSetting("theme.scheme", scheme); err != nil {
			return err
		}
	}
	if err := a.saveSetting("theme.wallpaper", file); err != nil {
		return err
	}
	if err := a.saveSetting("theme.syncedToWallpaper", "true"); err != nil {
		return err
	}
	fmt.Fprintf(a.Out, "theme: %s → %s\n", filepath.Base(file), theme.ResolveScheme(scheme, a.settings()))
	return nil
}

// parseWallpaperFlags accepts the wallpaper command's optional flags.
func parseWallpaperFlags(args []string) (name, index, scheme string, noTheme bool, err error) {
	var pos []string
	for i := 0; i < len(args); i++ {
		switch args[i] {
		case "--index":
			if i+1 >= len(args) {
				return "", "", "", false, errors.New("--index requires a value")
			}
			index = args[i+1]
			i++
		case "--scheme":
			if i+1 >= len(args) {
				return "", "", "", false, errors.New("--scheme requires a value")
			}
			scheme = args[i+1]
			i++
		case "--no-theme":
			noTheme = true
		default:
			pos = append(pos, args[i])
		}
	}
	if len(pos) != 1 {
		return "", "", "", false, errors.New("expected <image|name> [--index N] [--scheme T] [--no-theme]")
	}
	return pos[0], index, scheme, noTheme, nil
}

// qsh wallpapers — list available wallpapers (image files only, one per line).
func (a *App) listWallpapersCmd() error {
	names, err := common.ListImages(a.Paths.WallpaperDir)
	if err != nil {
		return err
	}
	for _, n := range names {
		fmt.Fprintln(a.Out, n)
	}
	return nil
}

// qsh accent <image|name> — print the wallpaper's derived palette
// (bg, primary, secondary, tertiary as #hex on one space-separated line)
// WITHOUT applying the wallpaper or any templates (matugen --dry-run).
func (a *App) accentCmd(args []string) error {
	if len(args) != 1 {
		return errors.New("usage: qsh accent <image|name>")
	}
	file, err := a.resolveExisting(args[0], a.Paths.WallpaperDir, "wallpaper")
	if err != nil {
		return err
	}
	palette, err := a.matugen().DryRun(file, theme.ResolveScheme("", a.settings()), a.sourceColorIndex())
	if err != nil {
		return fmt.Errorf("matugen accent %s: %v", file, err)
	}
	fmt.Fprintf(a.Out, "%s %s %s %s\n",
		palette.Color("background", "#ff00ff"),
		palette.Color("primary", "#ff00ff"),
		palette.Color("secondary", "#ff00ff"),
		palette.Color("tertiary", "#ff00ff"))
	return nil
}

// qsh colors <image> — diagnose how matugen will theme an image. Prints the
// candidate source colours, then the bg/primary/secondary/tertiary that each
// source-colour index (0 = most dominant … 4) would produce, so you can pick
// one. E.g. `qsh wallpaper <name> --index 1` to use index 1. The value in
// settings.json key theme.sourceColorIndex is marked.
func (a *App) colorsCmd(args []string) error {
	if len(args) != 1 {
		return errors.New("usage: qsh colors <image|name>")
	}
	file, err := a.resolveExisting(args[0], a.Paths.WallpaperDir, "wallpaper")
	if err != nil {
		return err
	}
	fmt.Fprintf(a.Out, "image: %s\n", filepath.Base(file))
	fmt.Fprintln(a.Out, "candidate source colours (matugen picks by --source-color-index):")
	candidates, _ := a.matugen().SourceColors(file)
	for i, line := range candidates {
		fmt.Fprintf(a.Out, "  [%d] %s\n", i, line)
	}
	candCount := len(candidates)
	if candCount == 0 {
		candCount = 1
	}
	scheme := theme.ResolveScheme("", a.settings())
	fmt.Fprintf(a.Out, "scheme: %s (change with `qsh wallpaper ... --scheme T`)\n", scheme)
	fmt.Fprintln(a.Out, "derived palette per source-color-index (bg / primary / secondary / tertiary):")
	for i := 0; i < candCount; i++ {
		palette, err := a.matugen().DryRun(file, scheme, strconv.Itoa(i))
		mark := ""
		if a.settings()["theme.sourceColorIndex"] == strconv.Itoa(i) {
			mark = "   <-- active"
		}
		if err != nil {
			fmt.Fprintf(a.Out, "  [%d] error\n", i)
			continue
		}
		fmt.Fprintf(a.Out, "  [%d] %s / %s / %s / %s%s\n", i,
			palette.Color("background", "??????"),
			palette.Color("primary", "??????"),
			palette.Color("secondary", "??????"),
			palette.Color("tertiary", "??????"),
			mark)
	}
	return nil
}
