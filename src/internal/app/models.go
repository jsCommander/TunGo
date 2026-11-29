// Package app owns the GUI-facing profile and connection contracts. It has no UI dependencies.
package app

import "time"

const Version = "0.1.0"

type ProfileInfo struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	Endpoint  string `json:"endpoint"`
	Transport string `json:"transport"`
}

type Stats struct {
	RXBytes uint64  `json:"rx_bytes"`
	TXBytes uint64  `json:"tx_bytes"`
	RXRate  uint64  `json:"rx_bytes_per_second"`
	TXRate  uint64  `json:"tx_bytes_per_second"`
	Elapsed float64 `json:"elapsed_seconds"`
}

type VpnError struct {
	Code    string `json:"code"`
	Message string `json:"message"`
}

func (e *VpnError) Error() string { return e.Message }

type Snapshot struct {
	State     string    `json:"state"`
	SessionID string    `json:"session_id"`
	ProfileID string    `json:"active_profile_id"`
	Addresses []string  `json:"tunnel_addresses"`
	Stats     Stats     `json:"stats"`
	Error     *VpnError `json:"last_error"`
}

type LogEntry struct {
	Time    string `json:"time"`
	Level   string `json:"level"`
	Message string `json:"message"`
}

type View struct {
	Version  string        `json:"version"`
	Profiles []ProfileInfo `json:"profiles"`
	Snapshot Snapshot      `json:"snapshot"`
	Logs     []LogEntry    `json:"logs"`
}

func operationError(code, message string) *VpnError { return &VpnError{code, message} }

func logEntry(level, message string) LogEntry {
	return LogEntry{time.Now().Format("15:04:05"), level, message}
}
