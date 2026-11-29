package app

import (
	"context"
	"errors"
	"sync"

	clientconfig "tungo/internal/config/client"
)

// Session runs until cancellation and must finish network cleanup before returning.
type Session interface {
	Run(context.Context, clientconfig.Configuration, func(Snapshot)) error
}

type Service struct {
	mu       sync.Mutex
	store    *Store
	session  Session
	snapshot Snapshot
	logs     []LogEntry
	cancel   context.CancelFunc
	done     chan struct{}
	changed  func()
}

func NewService(store *Store, session Session, changed func()) *Service {
	return &Service{store: store, session: session, snapshot: Snapshot{State: "disconnected", Addresses: []string{}}, logs: []LogEntry{logEntry("info", "TunGo готов к работе")}, changed: changed}
}

func (s *Service) View() View {
	s.mu.Lock()
	defer s.mu.Unlock()
	return View{Version, s.store.List(), s.snapshot, append([]LogEntry{}, s.logs...)}
}

func (s *Service) Import(name string, raw []byte) error {
	s.mu.Lock()
	_, err := s.store.Import(name, raw)
	if err == nil {
		s.log("info", "Профиль добавлен")
	}
	s.mu.Unlock()
	s.changed()
	return err
}

func (s *Service) Delete(id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.cancel != nil && s.snapshot.ProfileID == id {
		return operationError("busy", "Сначала отключите этот профиль.")
	}
	if err := s.store.Delete(id); err != nil {
		return err
	}
	s.log("info", "Профиль удалён")
	return nil
}

func (s *Service) Connect(id string) error {
	s.mu.Lock()
	if s.cancel != nil {
		s.mu.Unlock()
		return operationError("busy", "Подключение уже запущено.")
	}
	config, err := s.store.Configuration(id)
	if err != nil {
		s.mu.Unlock()
		return err
	}
	sessionID, err := randomID()
	if err != nil {
		s.mu.Unlock()
		return operationError("internal", "Не удалось начать сессию.")
	}
	ctx, cancel := context.WithCancel(context.Background())
	s.cancel, s.done = cancel, make(chan struct{})
	done := s.done
	s.snapshot = Snapshot{State: "connecting", ProfileID: id, SessionID: sessionID, Addresses: []string{}}
	s.log("info", "Подключение: подтвердите системный запрос macOS")
	s.mu.Unlock()
	s.changed()
	go func() {
		err := s.session.Run(ctx, config, func(snapshot Snapshot) {
			s.mu.Lock()
			if ctx.Err() == nil {
				snapshot.ProfileID, snapshot.SessionID = id, sessionID
				if snapshot.State != s.snapshot.State {
					s.log("info", stateMessage(snapshot.State))
				}
				s.snapshot = snapshot
			}
			s.mu.Unlock()
			s.changed()
		})
		s.mu.Lock()
		s.snapshot.State = "disconnected"
		s.snapshot.ProfileID = ""
		s.snapshot.Addresses = []string{}
		s.snapshot.Stats.RXRate, s.snapshot.Stats.TXRate = 0, 0
		if err != nil {
			var safe *VpnError
			if !errors.As(err, &safe) {
				safe = operationError("connection", "Не удалось запустить VPN. Проверьте подключение и повторите попытку.")
			}
			s.snapshot.State, s.snapshot.Error = "error", safe
			s.log("error", safe.Message)
		} else {
			s.snapshot.Error = nil
			s.log("info", "VPN отключён. Сетевые ресурсы освобождены")
		}
		s.cancel = nil
		close(done)
		s.mu.Unlock()
		s.changed()
	}()
	return nil
}

func (s *Service) Disconnect() {
	s.mu.Lock()
	if s.cancel != nil {
		s.snapshot.State = "disconnecting"
		s.cancel()
	}
	s.mu.Unlock()
	s.changed()
}

func (s *Service) Close() {
	s.Disconnect()
	s.mu.Lock()
	done := s.done
	s.mu.Unlock()
	if done != nil {
		<-done
	}
}

func (s *Service) ClearLogs() {
	s.mu.Lock()
	s.logs = []LogEntry{}
	s.mu.Unlock()
}

func (s *Service) log(level, message string) {
	s.logs = append(s.logs, logEntry(level, message))
	if len(s.logs) > 500 {
		s.logs = s.logs[len(s.logs)-500:]
	}
}

func stateMessage(state string) string {
	switch state {
	case "connected":
		return "VPN подключён"
	case "reconnecting":
		return "Связь потеряна. Восстановление подключения…"
	default:
		return "Подключение…"
	}
}
