package finder

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"net"
)

// ErrCancelled is returned when the user dismisses the picker.
var ErrCancelled = errors.New("cancelled")

// Pick sends a newline-delimited JSON request to Quickshell's FinderServer and
// returns the selected item.
func Pick(socketPath string, items []string, prompt string) (string, error) {
	conn, err := net.Dial("unix", socketPath)
	if err != nil {
		return "", fmt.Errorf("connect to finder socket: %w", err)
	}
	defer conn.Close()

	request, err := json.Marshal(map[string]interface{}{
		"items":  items,
		"prompt": prompt,
	})
	if err != nil {
		return "", err
	}
	if _, err := conn.Write(append(request, '\n')); err != nil {
		return "", err
	}

	scanner := bufio.NewScanner(conn)
	if !scanner.Scan() {
		return "", errors.New("finder did not respond")
	}

	var response struct {
		Selection string `json:"selection"`
		Cancelled bool   `json:"cancelled"`
		Error     string `json:"error"`
	}
	if err := json.Unmarshal(scanner.Bytes(), &response); err != nil {
		return "", fmt.Errorf("parse response: %w", err)
	}
	if response.Error != "" {
		return "", errors.New(response.Error)
	}
	if response.Cancelled {
		return "", ErrCancelled
	}
	return response.Selection, nil
}
