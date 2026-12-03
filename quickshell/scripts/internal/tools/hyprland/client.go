package hyprland

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"qsh/internal/common"
)

// Client wraps hyprctl/hyprpaper interactions.
type Client struct {
	Runner common.Runner
	Paths  common.Paths

	// Sleep is injectable so tests do not pay for the hyprpaper restart delay.
	Sleep func(time.Duration)
}

func (c *Client) sleep(d time.Duration) {
	if c.Sleep != nil {
		c.Sleep(d)
		return
	}
	time.Sleep(d)
}

// Reload asks Hyprland to reload its config. Callers treat failures as a
// warning, not a fatal theme error.
func (c *Client) Reload() error {
	out, err := c.Runner.CombinedOutput("hyprctl", "reload")
	if err != nil {
		return fmt.Errorf("hyprctl reload: %v\n%s", err, strings.TrimSpace(string(out)))
	}
	return nil
}

// Monitors returns the names of the active Hyprland monitors.
func (c *Client) Monitors() []string {
	out, err := c.Runner.Output("hyprctl", "monitors", "-j")
	if err != nil {
		return nil
	}
	var list []struct {
		Name string `json:"name"`
	}
	if json.Unmarshal(out, &list) != nil {
		return nil
	}
	names := make([]string, 0, len(list))
	for _, m := range list {
		if m.Name != "" {
			names = append(names, m.Name)
		}
	}
	return names
}

// ActiveWallpaper reads the active wallpaper from hyprpaper.conf.
func (c *Client) ActiveWallpaper() string {
	data, err := os.ReadFile(c.Paths.HyprpaperConf)
	if err != nil {
		return ""
	}
	lines := strings.Split(string(data), "\n")
	for _, line := range lines {
		l := strings.TrimSpace(line)
		if strings.HasPrefix(l, "preload = ") {
			return c.Paths.Expand(strings.TrimSpace(strings.TrimPrefix(l, "preload = ")))
		}
	}
	for _, line := range lines {
		l := strings.TrimSpace(line)
		if strings.HasPrefix(l, "path = ") {
			return c.Paths.Expand(strings.TrimSpace(strings.TrimPrefix(l, "path = ")))
		}
	}
	return ""
}

// ApplyHyprpaper switches the live wallpaper: it rewrites hypr/hyprpaper.conf
// to (pre)load every wallpaper plus mark file active, then applies it via the
// IPC this hyprpaper build supports. Newly added wallpapers need a daemon
// restart; that is done automatically. On failure the previous config is
// restored.
func (c *Client) ApplyHyprpaper(file string) error {
	old, err := os.ReadFile(c.Paths.HyprpaperConf)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return fmt.Errorf("read %s: %w", c.Paths.HyprpaperConf, err)
	}
	restore := func() {
		if old != nil {
			_ = os.WriteFile(c.Paths.HyprpaperConf, old, 0o644)
		} else {
			_ = os.Remove(c.Paths.HyprpaperConf)
		}
	}
	if err := c.WriteHyprpaperConf(file); err != nil {
		return err
	}
	if !c.WasPreloaded(string(old), file) {
		if err := c.RestartHyprpaper(); err != nil {
			restore()
			return err
		}
	}
	// The empty-monitor form (",path") is silently ignored by some hyprpaper
	// builds, so target each active monitor explicitly. Only fall back to the
	// empty-monitor form when no monitors can be enumerated.
	monitors := c.Monitors()
	if len(monitors) == 0 {
		monitors = []string{""}
	}
	for _, m := range monitors {
		out, err := c.Runner.CombinedOutput("hyprctl", "hyprpaper", "wallpaper", m+","+file)
		if err != nil {
			restore()
			return fmt.Errorf("hyprctl hyprpaper wallpaper %s: %v\n%s", m, err, strings.TrimSpace(string(out)))
		}
	}
	return nil
}

// WasPreloaded reports whether hyprpaper's previous config already loaded file.
func (c *Client) WasPreloaded(cfg, file string) bool {
	for _, line := range strings.Split(cfg, "\n") {
		l := strings.TrimSpace(line)
		if !strings.HasPrefix(l, "preload = ") {
			continue
		}
		if strings.Contains(l, file) || strings.Contains(l, shellQuote(file)) {
			return true
		}
	}
	return false
}

// WriteHyprpaperConf generates hypr/hyprpaper.conf with every wallpaper
// preloaded and active marked on every monitor. Paths are written raw
// (hyprpaper's hyprlang parser does NOT strip surrounding quotes).
func (c *Client) WriteHyprpaperConf(active string) error {
	var b strings.Builder
	b.WriteString("preload = " + active + "\n")
	images, err := common.ListImages(c.Paths.WallpaperDir)
	if err != nil {
		return err
	}
	for _, n := range images {
		f := filepath.Join(c.Paths.WallpaperDir, n)
		if f != active {
			b.WriteString("preload = " + f + "\n")
		}
	}
	b.WriteString("\n# Active wallpaper (every monitor + fallback):\n")
	mons := c.Monitors()
	if len(mons) == 0 {
		b.WriteString("wallpaper {\n  monitor =\n  path = " + active + "\n  fit_mode = cover\n}\n")
	}
	for _, m := range mons {
		b.WriteString("wallpaper {\n  monitor = " + m + "\n  path = " + active + "\n  fit_mode = cover\n}\n")
	}
	if len(mons) > 0 {
		b.WriteString("wallpaper {\n  monitor =\n  path = " + active + "\n  fit_mode = cover\n}\n")
	}
	b.WriteString("splash = false\n")
	if err := os.WriteFile(c.Paths.HyprpaperConf, []byte(b.String()), 0o644); err != nil {
		return fmt.Errorf("write %s: %w", c.Paths.HyprpaperConf, err)
	}
	return nil
}

// RestartHyprpaper bounces the daemon so it reloads hypr/hyprpaper.conf. A
// missing process is not an error: pkill exits 1 when there is nothing to
// kill. The relaunch is detached with setsid so it survives qsh exiting.
func (c *Client) RestartHyprpaper() error {
	_, _ = c.Runner.CombinedOutput("pkill", "-x", "hyprpaper")
	if err := c.Runner.Start("setsid", "hyprpaper"); err != nil {
		return fmt.Errorf("start hyprpaper: %w", err)
	}
	// Give it a moment to connect to Hyprland.
	c.sleep(500 * time.Millisecond)
	return nil
}

// shellQuote wraps s in double quotes for hyprpaper config keywords.
func shellQuote(s string) string {
	return `"` + strings.ReplaceAll(s, `"`, `\"`) + `"`
}
