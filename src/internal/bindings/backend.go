// Package bindings exposes asynchronous typed operations to native UI bridges.
// It has no Godot dependency, JSON command dispatcher or child broker process.
package bindings

import (
	"errors"
	"os"
	"path/filepath"
	"sync"
	"sync/atomic"

	"tungo/internal/app"
)

const QueueCapacity = 32

type Options struct {
	FixtureRoot string
	TestProfile bool
}

type Event struct {
	RequestID int64
	View      *app.View
	Error     *app.VpnError
	Completed bool
	Closed    bool
}

type operation uint8

const (
	importProfile operation = iota
	importFile
	deleteProfile
	connectProfile
	disconnect
	clearLogs
)

type command struct {
	op         operation
	id         int64
	name, data string
}

type Backend struct {
	commands  chan command
	events    chan Event
	terminal  chan Event
	abandoned chan struct{}
	done      chan struct{}
	once      sync.Once
	accepting atomic.Bool
}

// Open never performs disk access or waits for authorization on the UI thread.
func Open(options Options, session app.Session) *Backend {
	b := &Backend{
		commands: make(chan command, QueueCapacity), events: make(chan Event, QueueCapacity),
		terminal: make(chan Event, 1), abandoned: make(chan struct{}), done: make(chan struct{}),
	}
	b.accepting.Store(true)
	go b.run(options, session)
	return b
}

func (b *Backend) Import(id int64, name, data string) bool {
	return b.submit(command{importProfile, id, name, data})
}

func (b *Backend) ImportFile(id int64, name, path string) bool {
	return b.submit(command{importFile, id, name, path})
}

func (b *Backend) Delete(id int64, profileID string) bool {
	return b.submit(command{deleteProfile, id, "", profileID})
}

func (b *Backend) Connect(id int64, profileID string) bool {
	return b.submit(command{connectProfile, id, "", profileID})
}

func (b *Backend) Disconnect(id int64) bool { return b.submit(command{op: disconnect, id: id}) }
func (b *Backend) ClearLogs(id int64) bool  { return b.submit(command{op: clearLogs, id: id}) }

// Shutdown is delivered independently of queue capacity and acknowledges only
// after Service.Close has awaited the network worker's cleanup.
func (b *Backend) Shutdown() {
	if b.accepting.Swap(false) {
		b.once.Do(func() { close(b.abandoned) })
	}
}

// Poll is nonblocking. The host converts returned values on its own UI thread.
func (b *Backend) Poll() (Event, bool) {
	select {
	case event := <-b.events:
		return event, true
	default:
		select {
		case event := <-b.terminal:
			return event, true
		default:
			return Event{}, false
		}
	}
}

// Release abandons event delivery, but still requests orderly network cleanup.
// Native object destruction must never block the host's UI thread.
func (b *Backend) Release() {
	b.accepting.Store(false)
	b.once.Do(func() { close(b.abandoned) })
}

// Wait is used only by native-library teardown, never by a normal UI command.
func (b *Backend) Wait() { <-b.done }

func (b *Backend) submit(c command) bool {
	if !b.accepting.Load() {
		return false
	}
	select {
	case b.commands <- c:
		return true
	default:
		return false
	}
}

func (b *Backend) emit(e Event) bool {
	select {
	case b.events <- e:
		return true
	case <-b.abandoned:
		return false
	}
}

func (b *Backend) run(options Options, session app.Session) {
	defer close(b.done)
	defer b.accepting.Store(false)
	store, err := openStore(options)
	if err != nil {
		b.emit(Event{Completed: true, Error: safeError(err)})
		b.emit(Event{Closed: true})
		return
	}
	changed := make(chan struct{}, 1)
	service := app.NewService(store, session, func() {
		select {
		case changed <- struct{}{}:
		default: // State updates coalesce; operation results are never discarded.
		}
	})
	defer service.Close()
	view := service.View()
	b.emit(Event{View: &view})
	for {
		// Do not execute queued imports/connects after shutdown was requested.
		if !b.accepting.Load() {
			service.Close()
			final := service.View()
			b.terminal <- Event{View: &final, Closed: true}
			return
		}
		select {
		case <-b.abandoned:
			service.Close()
			final := service.View()
			b.terminal <- Event{View: &final, Closed: true}
			return
		case <-changed:
			view := service.View()
			b.emit(Event{View: &view})
		case c := <-b.commands:
			if !b.accepting.Load() {
				continue
			}
			var err error
			switch c.op {
			case importProfile:
				err = service.Import(c.name, []byte(c.data))
			case importFile:
				var raw []byte
				raw, err = app.ReadImport(c.data)
				if err == nil {
					err = service.Import(c.name, raw)
				}
			case deleteProfile:
				err = service.Delete(c.data)
			case connectProfile:
				if options.TestProfile {
					err = &app.VpnError{Code: "test_profile", Message: "Реальный VPN отключён в тестовом профиле."}
				} else {
					err = service.Connect(c.data)
				}
			case disconnect:
				service.Disconnect()
			case clearLogs:
				service.ClearLogs()
			}
			view := service.View()
			b.emit(Event{RequestID: c.id, View: &view, Error: safeError(err), Completed: true})
		}
	}
}

func openStore(options Options) (*app.Store, error) {
	if options.TestProfile != (options.FixtureRoot != "") {
		return nil, &app.VpnError{Code: "test_profile", Message: "Тестовый режим требует отдельного каталога профилей."}
	}
	directory := options.FixtureRoot
	if directory == "" {
		root, err := os.UserConfigDir()
		if err != nil {
			return nil, &app.VpnError{Code: "storage", Message: "Не удалось определить каталог профилей."}
		}
		directory = filepath.Join(root, "TunGo", "profiles")
	}
	return app.OpenStore(directory)
}

func safeError(err error) *app.VpnError {
	if err == nil {
		return nil
	}
	var safe *app.VpnError
	if errors.As(err, &safe) {
		return safe
	}
	return &app.VpnError{Code: "internal", Message: "Операция не выполнена. Повторите попытку."}
}
