//go:build darwin

package main

import (
	"bufio"
	"encoding/json"
	"flag"
	"io"
	"os"
	"os/signal"
	"path/filepath"
	"sync"
	"syscall"

	"tungo/internal/app"
)

type request struct {
	ID        int    `json:"id"`
	Method    string `json:"method"`
	ProfileID string `json:"profile_id"`
	Name      string `json:"name"`
	Path      string `json:"path"`
	Data      string `json:"data"`
}

type response struct {
	ID    int           `json:"id,omitempty"`
	Event string        `json:"event,omitempty"`
	View  *app.View     `json:"view,omitempty"`
	Error *app.VpnError `json:"error,omitempty"`
}

func main() {
	app.SilenceCoreLogs()
	if len(os.Args) > 1 && os.Args[1] == "worker" {
		flags := flag.NewFlagSet("worker", flag.ContinueOnError)
		flags.SetOutput(io.Discard)
		socket := flags.String("socket", "", "")
		uid := flags.Int("uid", 0, "")
		if flags.Parse(os.Args[2:]) != nil || app.RunWorker(*socket, *uid) != nil {
			os.Exit(1)
		}
		return
	}
	flags := flag.NewFlagSet("broker", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	fixture := flags.String("fixture-root", "", "")
	testProfile := flags.Bool("test-profile", false, "")
	if flags.Parse(os.Args[1:]) != nil {
		os.Exit(1)
	}
	if *testProfile != (*fixture != "") {
		os.Exit(1)
	}
	var outputMu sync.Mutex
	encoder := json.NewEncoder(os.Stdout)
	send := func(r response) { outputMu.Lock(); defer outputMu.Unlock(); _ = encoder.Encode(r) }
	directory := *fixture
	if directory == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			os.Exit(1)
		}
		directory = filepath.Join(home, "Library", "Application Support", "TunGo", "profiles")
	}
	store, err := app.OpenStore(directory)
	if err != nil {
		send(response{Event: "fatal", Error: safeError(err)})
		return
	}
	executable, err := os.Executable()
	if err != nil {
		os.Exit(1)
	}
	var service *app.Service
	service = app.NewService(store, app.DesktopSession{Executable: executable}, func() { v := service.View(); send(response{Event: "update", View: &v}) })
	defer service.Close()
	initial := service.View()
	send(response{Event: "update", View: &initial})
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, syscall.SIGTERM, syscall.SIGINT)
	defer signal.Stop(signals)
	go func() { <-signals; _ = os.Stdin.Close() }()
	scanner := bufio.NewScanner(os.Stdin)
	scanner.Buffer(make([]byte, 4096), 2*app.MaxImportBytes)
	for scanner.Scan() {
		var req request
		if json.Unmarshal(scanner.Bytes(), &req) != nil {
			send(response{Error: &app.VpnError{Code: "request", Message: "Некорректная команда приложения."}})
			continue
		}
		var err error
		switch req.Method {
		case "snapshot":
		case "import_file":
			var data []byte
			data, err = app.ReadImport(req.Path)
			if err == nil {
				err = service.Import(req.Name, data)
			}
		case "import":
			err = service.Import(req.Name, []byte(req.Data))
		case "delete":
			err = service.Delete(req.ProfileID)
		case "connect":
			if *testProfile {
				err = &app.VpnError{Code: "test_profile", Message: "Реальный VPN отключён в тестовом профиле."}
			} else {
				err = service.Connect(req.ProfileID)
			}
		case "disconnect":
			service.Disconnect()
		case "clear_logs":
			service.ClearLogs()
		case "shutdown":
			service.Close()
			send(response{ID: req.ID, Event: "closed"})
			return
		default:
			err = &app.VpnError{Code: "request", Message: "Неизвестная команда приложения."}
		}
		view := service.View()
		send(response{ID: req.ID, View: &view, Error: safeError(err)})
	}
}

func safeError(err error) *app.VpnError {
	if err == nil {
		return nil
	}
	if safe, ok := err.(*app.VpnError); ok {
		return safe
	}
	return &app.VpnError{Code: "internal", Message: "Операция не выполнена. Повторите попытку."}
}
