package matugen

import (
	"encoding/json"
	"fmt"
	"strings"

	"qsh/internal/common"
)

// Client wraps matugen invocations behind the shared command runner.
type Client struct {
	Runner common.Runner
}

// Palette is the subset of matugen's hex output qsh displays.
type Palette map[string]string

type hexDoc struct {
	Colors map[string]struct {
		Default struct {
			Color string `json:"color"`
		} `json:"default"`
	} `json:"colors"`
}

// Run invokes matugen in image or json mode against a (possibly staged) config.
func (c *Client) Run(cfgPath, mode, input, scheme, index string) ([]byte, error) {
	var args []string
	if mode == "image" {
		args = []string{"image", "--type", scheme, "--source-color-index", index, "-c", cfgPath, input}
	} else {
		args = []string{"json", input, "-c", cfgPath}
	}
	return c.Runner.CombinedOutput("matugen", args...)
}

// DryRun derives a palette without applying templates.
func (c *Client) DryRun(file, scheme, index string) (Palette, error) {
	out, err := c.Runner.CombinedOutput("matugen",
		"image", "--type", scheme,
		"--source-color-index", index,
		"--dry-run", "--json", "hex", file)
	if err != nil {
		return nil, fmt.Errorf("matugen dry-run %s: %v\n%s", file, err, strings.TrimSpace(string(out)))
	}
	return parseHex(out)
}

// SourceColors lists the candidate source colours matugen detects in an image.
func (c *Client) SourceColors(file string) ([]string, error) {
	out, err := c.Runner.CombinedOutput("matugen", "image", "--show-source-colors", file)
	if err != nil {
		return nil, fmt.Errorf("matugen source colours %s: %v\n%s", file, err, strings.TrimSpace(string(out)))
	}
	var colors []string
	for _, line := range strings.Split(strings.TrimSpace(string(out)), "\n") {
		if line = strings.TrimSpace(line); line != "" {
			colors = append(colors, line)
		}
	}
	return colors, nil
}

func parseHex(out []byte) (Palette, error) {
	var doc hexDoc
	if err := json.Unmarshal(out, &doc); err != nil {
		return nil, fmt.Errorf("parse matugen palette: %w", err)
	}
	p := Palette{}
	for k, v := range doc.Colors {
		p[k] = v.Default.Color
	}
	return p, nil
}

// Color returns a palette entry, or fallback when it is absent.
func (p Palette) Color(key, fallback string) string {
	if v, ok := p[key]; ok && v != "" {
		return v
	}
	return fallback
}
