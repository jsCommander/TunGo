//go:build !darwin && !linux && !windows

package app

import (
	"context"

	clientconfig "tungo/internal/config/client"
)

// The application API and native bridge are shared. Privilege launchers must be
// implemented and verified separately; never run the UI itself as administrator.
type DesktopSession struct{ WorkerExecutable string }

func (DesktopSession) Run(context.Context, clientconfig.Configuration, func(Snapshot)) error {
	return operationError("unsupported_platform", "Сетевая интеграция этой платформы ещё не реализована.")
}
