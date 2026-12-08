//go:build darwin || (linux && !android) || windows

// The worker has no GUI API or profile store. It accepts one configuration over
// the authenticated local channel and owns network cleanup for that session.
package main

import (
	"flag"
	"io"
	"os"

	"tungo/internal/app"
)

func main() {
	app.SilenceCoreLogs()
	flags := flag.NewFlagSet("tungo-worker", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	socket := flags.String("socket", "", "")
	uid := flags.Int("uid", 0, "")
	if flags.Parse(os.Args[1:]) != nil || flags.NArg() != 0 || app.RunWorker(*socket, *uid) != nil {
		os.Exit(1)
	}
}
