package main

import (
	"os"

	"qsh/internal/cli"
)

func main() {
	os.Exit(cli.New().Run(os.Args[1:]))
}
