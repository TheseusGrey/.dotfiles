package quickshell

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

func TestCallSucceeds(t *testing.T) {
	f := &fakeRunner{}
	c := &Client{Runner: f, Target: Target}

	if err := c.Call("tui.shell", "lock"); err != nil {
		t.Fatalf("Call: %v", err)
	}
	if got := strings.Join(f.calls[0], " "); got != "qs ipc call tui.shell lock" {
		t.Fatalf("call = %q", got)
	}
}

func TestCallUsesDefaultTarget(t *testing.T) {
	f := &fakeRunner{}
	c := &Client{Runner: f}
	if err := c.Call(Target, "closeAll"); err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(f.calls[0], " "); got != "qs ipc call tui.shell closeAll" {
		t.Fatalf("call = %q", got)
	}
}

func TestCallDetectsTextualFailure(t *testing.T) {
	for _, msg := range []string{"Target not found.", "Function not found", "Target required"} {
		c := &Client{Runner: &fakeRunner{out: []byte(msg + "\n")}}
		err := c.Call("tui.shell", "lock")
		if err == nil || !strings.Contains(err.Error(), msg) {
			t.Fatalf("%q: err = %v", msg, err)
		}
	}
}

func TestCallIgnoresUnrelatedOutput(t *testing.T) {
	c := &Client{Runner: &fakeRunner{out: []byte("ok\n")}}
	if err := c.Call("tui.shell", "lock"); err != nil {
		t.Fatalf("Call: %v", err)
	}
}

func TestCallWrapsExecError(t *testing.T) {
	c := &Client{Runner: &fakeRunner{out: []byte("boom"), err: errString("exit 1")}}
	err := c.Call("tui.shell", "lock")
	if err == nil || !strings.Contains(err.Error(), "qs ipc call tui.shell lock") {
		t.Fatalf("err = %v", err)
	}
}

type errString string

func (e errString) Error() string { return string(e) }
