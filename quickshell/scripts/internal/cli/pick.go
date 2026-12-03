package cli

import (
	"bufio"
	"errors"
	"flag"
	"fmt"
	"strings"

	"qsh/internal/tools/finder"
)

// qsh pick [--items a,b,c] [--prompt text]
// Reads items from stdin (one per line) unless --items is given.
func (a *App) pickCmd(args []string) error {
	fs := flag.NewFlagSet("pick", flag.ContinueOnError)
	fs.SetOutput(a.Err)
	itemsStr := fs.String("items", "", "comma-separated items (default: read stdin, one per line)")
	prompt := fs.String("prompt", "pick one", "prompt text")
	if err := fs.Parse(args); err != nil {
		return &exitError{code: 2}
	}

	var items []string
	if *itemsStr != "" {
		for _, item := range strings.Split(*itemsStr, ",") {
			item = strings.TrimSpace(item)
			if item != "" {
				items = append(items, item)
			}
		}
	} else {
		scanner := bufio.NewScanner(a.stdin())
		for scanner.Scan() {
			line := strings.TrimSpace(scanner.Text())
			if line != "" {
				items = append(items, line)
			}
		}
		if err := scanner.Err(); err != nil {
			return fmt.Errorf("read stdin: %w", err)
		}
	}

	if len(items) == 0 {
		return errors.New("no items to pick from")
	}

	selection, err := finder.Pick(a.SocketPath, items, *prompt)
	if err != nil {
		if errors.Is(err, finder.ErrCancelled) {
			fmt.Fprintln(a.Err, "cancelled")
			return &exitError{code: 1}
		}
		return err
	}
	fmt.Fprintln(a.Out, selection)
	return nil
}
