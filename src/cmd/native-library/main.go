// The shared library exports a UI-independent C API to the common application
// backend. Godot, JNI or other host integrations live outside this package.
package main

/*
#cgo CFLAGS: -std=c11 -DTUNGO_CORE_BUILD
#include "tungo_abi.h"
*/
import "C"

import (
	"sync"
	"unsafe"

	"tungo/internal/app"
	"tungo/internal/bindings"
)

var registry = struct {
	sync.Mutex
	next     uint64
	backends map[uint64]*bindings.Backend
}{backends: make(map[uint64]*bindings.Backend)}

var lifetimes sync.WaitGroup

func backend(handle C.uint64_t) *bindings.Backend {
	registry.Lock()
	defer registry.Unlock()
	return registry.backends[uint64(handle)]
}

//export TungoOpen
func TungoOpen(worker, fixture C.TungoInput, testProfile C.int) C.uint64_t {
	b := bindings.Open(bindings.Options{FixtureRoot: input(fixture), TestProfile: testProfile != 0}, app.DesktopSession{WorkerExecutable: input(worker)})
	lifetimes.Add(1)
	go func() { defer lifetimes.Done(); b.Wait() }()
	registry.Lock()
	defer registry.Unlock()
	registry.next++
	registry.backends[registry.next] = b
	return C.uint64_t(registry.next)
}

//export TungoFinalize
func TungoFinalize() {
	registry.Lock()
	for handle, b := range registry.backends {
		b.Release()
		delete(registry.backends, handle)
	}
	registry.Unlock()
	lifetimes.Wait()
}

//export TungoRelease
func TungoRelease(handle C.uint64_t) {
	registry.Lock()
	b := registry.backends[uint64(handle)]
	delete(registry.backends, uint64(handle))
	registry.Unlock()
	if b != nil {
		b.Release()
	}
}

//export TungoImport
func TungoImport(handle C.uint64_t, id C.int64_t, name, data C.TungoInput) C.int {
	if b := backend(handle); b != nil && b.Import(int64(id), input(name), input(data)) {
		return 1
	}
	return 0
}

//export TungoImportFile
func TungoImportFile(handle C.uint64_t, id C.int64_t, name, path C.TungoInput) C.int {
	if b := backend(handle); b != nil && b.ImportFile(int64(id), input(name), input(path)) {
		return 1
	}
	return 0
}

//export TungoDelete
func TungoDelete(handle C.uint64_t, id C.int64_t, profile C.TungoInput) C.int {
	if b := backend(handle); b != nil && b.Delete(int64(id), input(profile)) {
		return 1
	}
	return 0
}

//export TungoConnect
func TungoConnect(handle C.uint64_t, id C.int64_t, profile C.TungoInput) C.int {
	if b := backend(handle); b != nil && b.Connect(int64(id), input(profile)) {
		return 1
	}
	return 0
}

//export TungoDisconnect
func TungoDisconnect(handle C.uint64_t, id C.int64_t) C.int {
	if b := backend(handle); b != nil && b.Disconnect(int64(id)) {
		return 1
	}
	return 0
}

//export TungoClearLogs
func TungoClearLogs(handle C.uint64_t, id C.int64_t) C.int {
	if b := backend(handle); b != nil && b.ClearLogs(int64(id)) {
		return 1
	}
	return 0
}

//export TungoShutdown
func TungoShutdown(handle C.uint64_t) {
	if b := backend(handle); b != nil {
		b.Shutdown()
	}
}

//export TungoPoll
func TungoPoll(handle C.uint64_t) *C.TungoEvent {
	b := backend(handle)
	if b == nil {
		return nil
	}
	e, ok := b.Poll()
	if !ok {
		return nil
	}
	out := (*C.TungoEvent)(C.calloc(1, C.size_t(unsafe.Sizeof(C.TungoEvent{}))))
	out.request_id = C.int64_t(e.RequestID)
	if e.Completed {
		out.completed = 1
	}
	if e.Closed {
		out.closed = 1
	}
	out.failure = copyError(e.Error)
	if e.View != nil {
		out.view = copyView(*e.View)
	}
	return out
}

func input(value C.TungoInput) string {
	// Explicit lengths preserve embedded NULs: malformed imports must be
	// rejected by the decoder, not silently truncated into valid profiles.
	return C.GoStringN(value.data, C.int(value.size))
}

func copyError(e *app.VpnError) *C.TungoError {
	if e == nil {
		return nil
	}
	out := (*C.TungoError)(C.calloc(1, C.size_t(unsafe.Sizeof(C.TungoError{}))))
	out.code, out.message = C.CString(e.Code), C.CString(e.Message)
	return out
}

func copyView(v app.View) *C.TungoView {
	out := (*C.TungoView)(C.calloc(1, C.size_t(unsafe.Sizeof(C.TungoView{}))))
	out.version = C.CString(v.Version)
	out.profile_count = C.int64_t(len(v.Profiles))
	if len(v.Profiles) > 0 {
		out.profiles = (*C.TungoProfile)(C.calloc(C.size_t(len(v.Profiles)), C.size_t(unsafe.Sizeof(C.TungoProfile{}))))
		for i, profile := range v.Profiles {
			p := &unsafe.Slice(out.profiles, len(v.Profiles))[i]
			p.id, p.name, p.endpoint, p.transport = C.CString(profile.ID), C.CString(profile.Name), C.CString(profile.Endpoint), C.CString(profile.Transport)
		}
	}
	out.log_count = C.int64_t(len(v.Logs))
	if len(v.Logs) > 0 {
		out.logs = (*C.TungoLog)(C.calloc(C.size_t(len(v.Logs)), C.size_t(unsafe.Sizeof(C.TungoLog{}))))
		for i, entry := range v.Logs {
			p := &unsafe.Slice(out.logs, len(v.Logs))[i]
			p.time, p.level, p.message = C.CString(entry.Time), C.CString(entry.Level), C.CString(entry.Message)
		}
	}
	s := v.Snapshot
	out.snapshot.state, out.snapshot.session_id, out.snapshot.profile_id = C.CString(s.State), C.CString(s.SessionID), C.CString(s.ProfileID)
	out.snapshot.failure = copyError(s.Error)
	out.snapshot.stats = C.TungoStats{rx_bytes: C.uint64_t(s.Stats.RXBytes), tx_bytes: C.uint64_t(s.Stats.TXBytes), rx_rate: C.uint64_t(s.Stats.RXRate), tx_rate: C.uint64_t(s.Stats.TXRate), elapsed: C.double(s.Stats.Elapsed)}
	out.snapshot.address_count = C.int64_t(len(s.Addresses))
	if len(s.Addresses) > 0 {
		out.snapshot.addresses = (**C.char)(C.calloc(C.size_t(len(s.Addresses)), C.size_t(unsafe.Sizeof((*C.char)(nil)))))
		for i, address := range s.Addresses {
			unsafe.Slice(out.snapshot.addresses, len(s.Addresses))[i] = C.CString(address)
		}
	}
	return out
}

func main() {}
