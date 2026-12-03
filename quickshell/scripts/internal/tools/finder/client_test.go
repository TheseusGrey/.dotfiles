package finder

import (
	"bufio"
	"net"
	"path/filepath"
	"testing"
)

func serveOnce(t *testing.T, response string, gotRequest chan<- string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "finder.sock")
	ln, err := net.Listen("unix", path)
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	t.Cleanup(func() { _ = ln.Close() })

	go func() {
		conn, err := ln.Accept()
		if err != nil {
			return
		}
		defer conn.Close()
		scanner := bufio.NewScanner(conn)
		if scanner.Scan() {
			gotRequest <- scanner.Text()
		}
		_, _ = conn.Write([]byte(response + "\n"))
	}()
	return path
}

func TestPickReturnsSelection(t *testing.T) {
	requests := make(chan string, 1)
	path := serveOnce(t, `{"selection":"green"}`, requests)

	got, err := Pick(path, []string{"red", "green"}, "pick a color")
	if err != nil {
		t.Fatalf("Pick: %v", err)
	}
	if got != "green" {
		t.Fatalf("selection = %q", got)
	}
	if req := <-requests; req == "" {
		t.Fatal("empty request")
	}
}

func TestPickCancelled(t *testing.T) {
	path := serveOnce(t, `{"cancelled":true}`, make(chan string, 1))
	if _, err := Pick(path, []string{"a"}, "prompt"); err != ErrCancelled {
		t.Fatalf("err = %v, want ErrCancelled", err)
	}
}

func TestPickServerError(t *testing.T) {
	path := serveOnce(t, `{"error":"no such item"}`, make(chan string, 1))
	if _, err := Pick(path, []string{"a"}, "prompt"); err == nil || err.Error() != "no such item" {
		t.Fatalf("err = %v", err)
	}
}

func TestPickNoResponse(t *testing.T) {
	path := serveOnce(t, "", make(chan string, 1))
	if _, err := Pick(path, []string{"a"}, "prompt"); err == nil {
		t.Fatal("expected error")
	}
}
