package bindings

import (
	"context"
	"encoding/base64"
	"encoding/hex"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"tungo/internal/app"
	clientconfig "tungo/internal/config/client"
)

type forbiddenSession struct{ t *testing.T }

func (s forbiddenSession) Run(context.Context, clientconfig.Configuration, func(app.Snapshot)) error {
	s.t.Error("test-profile attempted to launch a real session")
	return nil
}

func fixture() string {
	// Public RFC 7748 vectors, not a real client or server identity.
	private, _ := hex.DecodeString("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
	public, _ := hex.DecodeString("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
	return `{"ClientID":1,"Protocol":"WSS","ClientPrivateKey":"` + base64.StdEncoding.EncodeToString(private) + `","ClientPublicKey":"` + base64.StdEncoding.EncodeToString(public) + `","X25519PublicKey":"` + base64.StdEncoding.EncodeToString(public) + `","WSSettings":{"TunName":"tun0","Server":{"Domain":"example.invalid"},"Port":443,"IPv4Subnet":"10.42.0.0/24","DialTimeout":"5s"}}`
}

func waitEvent(t *testing.T, b *Backend, accept func(Event) bool) Event {
	t.Helper()
	deadline := time.After(3 * time.Second)
	for {
		if event, ok := b.Poll(); ok && accept(event) {
			return event
		}
		select {
		case <-deadline:
			t.Fatal("native operation timed out")
		case <-time.After(time.Millisecond):
		}
	}
}

func release(t *testing.T, b *Backend) {
	t.Helper()
	b.Release()
	select {
	case <-b.done:
	case <-time.After(3 * time.Second):
		t.Error("release did not finish cleanup")
	}
}

func TestTypedOperationsAndIsolatedPersistence(t *testing.T) {
	dir := t.TempDir()
	b := Open(Options{FixtureRoot: dir, TestProfile: true}, forbiddenSession{t})
	t.Cleanup(func() { release(t, b) })
	initial := waitEvent(t, b, func(e Event) bool { return e.View != nil })
	if len(initial.View.Profiles) != 0 {
		t.Fatal("fixture is not empty")
	}
	if !b.Import(1, "Профиль 🐸", strings.Repeat(" ", 180000)+fixture()) {
		t.Fatal("import rejected")
	}
	imported := waitEvent(t, b, func(e Event) bool { return e.Completed && e.RequestID == 1 })
	if imported.Error != nil || len(imported.View.Profiles) != 1 || imported.View.Profiles[0].Name != "Профиль 🐸" {
		t.Fatal("typed import failed")
	}
	id := imported.View.Profiles[0].ID
	b.Connect(2, id)
	blocked := waitEvent(t, b, func(e Event) bool { return e.Completed && e.RequestID == 2 })
	if blocked.Error == nil || blocked.Error.Code != "test_profile" || blocked.View.Snapshot.State != "disconnected" {
		t.Fatal("test-profile did not reject network access")
	}
	b.Import(3, "", fixture()+"\x00not-json-do-not-echo")
	rejected := waitEvent(t, b, func(e Event) bool { return e.Completed && e.RequestID == 3 })
	if rejected.Error == nil || rejected.Error.Code != "invalid_profile" || strings.Contains(rejected.Error.Message, "do-not-echo") {
		t.Fatal("unsafe or truncated import accepted")
	}
	b.Shutdown()
	closed := waitEvent(t, b, func(e Event) bool { return e.Closed })
	if closed.View == nil || b.Delete(4, id) {
		t.Fatal("closed backend still accepts commands")
	}
	second := Open(Options{FixtureRoot: dir, TestProfile: true}, forbiddenSession{t})
	t.Cleanup(func() { release(t, second) })
	loaded := waitEvent(t, second, func(e Event) bool { return e.View != nil })
	if len(loaded.View.Profiles) != 1 || loaded.View.Profiles[0].ID != id {
		t.Fatal("native-library restart lost saved metadata")
	}
	second.Delete(5, id)
	deleted := waitEvent(t, second, func(e Event) bool { return e.Completed && e.RequestID == 5 })
	if deleted.Error != nil || len(deleted.View.Profiles) != 0 {
		t.Fatal("delete failed")
	}
}

func TestTestProfileRequiresExplicitStorageBeforeFilesystemAccess(t *testing.T) {
	root := filepath.Join(t.TempDir(), "must-not-be-created")
	t.Setenv("HOME", root)
	t.Setenv("XDG_CONFIG_HOME", root)
	t.Setenv("AppData", root)
	for _, options := range []Options{{TestProfile: true}, {FixtureRoot: root}} {
		b := Open(options, forbiddenSession{t})
		e := waitEvent(t, b, func(e Event) bool { return e.Error != nil })
		if e.Error.Code != "test_profile" {
			t.Fatal("wrong boundary rejection")
		}
		release(t, b)
	}
	if _, err := os.Stat(root); !os.IsNotExist(err) {
		t.Fatal("unsafe initialization accessed profile storage")
	}
}

func TestFullQueuesCannotBlockShutdownOrRelease(t *testing.T) {
	for _, shutdown := range []bool{false, true} {
		b := Open(Options{FixtureRoot: t.TempDir(), TestProfile: true}, forbiddenSession{t})
		waitEvent(t, b, func(e Event) bool { return e.View != nil })
		rejected := false
		for id := int64(1); id < 1000; id++ {
			if !b.ClearLogs(id) {
				rejected = true
				break
			}
		}
		if !rejected {
			t.Error("unbounded native command queue")
		}
		if shutdown {
			b.Shutdown()
		} else {
			b.Release()
		}
		select {
		case <-b.done:
		case <-time.After(3 * time.Second):
			t.Fatal("full event queue blocked cleanup")
		}
		waitEvent(t, b, func(e Event) bool { return e.Closed })
	}
}

type delayedSession struct{ started, cleanup chan struct{} }

func (s delayedSession) Run(ctx context.Context, _ clientconfig.Configuration, update func(app.Snapshot)) error {
	update(app.Snapshot{State: "connected", Addresses: []string{"192.0.2.2"}})
	close(s.started)
	<-ctx.Done()
	<-s.cleanup
	return nil
}

func TestShutdownAcknowledgesOnlyAfterNetworkCleanup(t *testing.T) {
	root := t.TempDir()
	t.Setenv("HOME", root)
	t.Setenv("XDG_CONFIG_HOME", root)
	t.Setenv("AppData", root)
	session := delayedSession{make(chan struct{}), make(chan struct{})}
	b := Open(Options{}, session)
	defer release(t, b)
	defer close(session.cleanup)
	waitEvent(t, b, func(e Event) bool { return e.View != nil })
	b.Import(1, "Fixture", fixture())
	e := waitEvent(t, b, func(e Event) bool { return e.Completed && e.RequestID == 1 })
	if e.Error != nil {
		t.Fatal(e.Error)
	}
	b.Connect(2, e.View.Profiles[0].ID)
	select {
	case <-session.started:
	case <-time.After(3 * time.Second):
		t.Fatal("fixture session did not start")
	}
	b.Shutdown()
	select {
	case <-b.done:
		t.Fatal("cleanup was skipped")
	case <-time.After(10 * time.Millisecond):
	}
	// The deferred close unblocks cleanup before the deferred release waits.
}
