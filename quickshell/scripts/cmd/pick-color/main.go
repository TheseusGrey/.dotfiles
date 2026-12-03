// pick-color is a small demo client for a running Quickshell shell's finder
// socket. Kept as a standalone command; qsh pick is the real interface.
package main

import (
	"fmt"
	"os"

	"qsh/internal/common"
	"qsh/internal/tools/finder"
)

func main() {
	selection, err := finder.Pick(common.DefaultSocketPath,
		[]string{"red", "orange", "yellow", "green", "blue", "indigo", "violet"},
		"pick a color")
	if err != nil {
		if err == finder.ErrCancelled {
			fmt.Println("Cancelled")
		} else {
			fmt.Fprintf(os.Stderr, "%v\n", err)
		}
		os.Exit(1)
	}
	fmt.Printf("Selected: %s\n", selection)
}
