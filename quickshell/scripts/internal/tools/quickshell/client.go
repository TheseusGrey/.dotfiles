package quickshell

import (
	"errors"
	"fmt"
	"strings"

	"qsh/internal/common"
)

// Target is the Quickshell IpcHandler target the TUI shell registers.
const Target = "tui.shell"

// Client wraps `qs ipc call`.
type Client struct {
	Runner common.Runner
	Target string
}

// Call runs `qs ipc call <args...>`. Quickshell exits 0 even for textual
// failures ("Target not found." and friends), so stdout is inspected too.
func (c *Client) Call(args ...string) error {
	target := c.Target
	if target == "" {
		target = Target
	}
	call := append([]string{"ipc", "call"}, args...)
	out, err := c.Runner.CombinedOutput("qs", call...)
	msg := strings.TrimSpace(string(out))
	if err != nil {
		return fmt.Errorf("qs ipc call %s: %v\n%s", strings.Join(args, " "), err, msg)
	}
	if msg != "" && isFailure(msg) {
		return errors.New(msg)
	}
	return nil
}

func isFailure(msg string) bool {
	return strings.Contains(msg, "Function not found") ||
		strings.Contains(msg, "Target not found") ||
		strings.Contains(msg, "Target required")
}
