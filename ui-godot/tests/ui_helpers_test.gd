extends Node

# --- State ---

var _checks: int = 0
var _failures: int = 0

# --- Lifecycle ---

func _ready() -> void:
	if not OS.get_cmdline_user_args().has("--test-profile"):
		push_error("Use -- --test-profile for automated verification.")
		get_tree().quit(1)
		return
	_test_resource_snapshots()
	_test_layout()
	_test_presentation()
	_test_log_filter()
	_check(not SD.enabled, "Utility and Resource checks keep real preferences disabled")
	print("PASS ui_helpers_test: %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)

# --- Private ---

func _test_resource_snapshots() -> void:
	var wire: Dictionary = {
		"profiles": [{"id": "fixture", "name": "Fixture", "endpoint": "example.invalid:443"}],
		"snapshot": {
			"state": "error", "session_id": "fixture-session", "active_profile_id": "fixture",
			"tunnel_addresses": ["192.0.2.2"],
			"stats": {"rx_bytes": 1024, "tx_bytes": 512, "rx_bytes_per_second": 256, "tx_bytes_per_second": 128, "elapsed_seconds": 42.0},
			"last_error": {"code": "fixture", "message": "Synthetic error"},
		},
		"logs": [{"time": "00:00:42", "level": "info", "message": "Synthetic event"}],
	}
	var first: VpnView = VpnView.from_wire(wire)
	var second: VpnView = VpnView.from_wire(wire)
	for value: Resource in [first, first.snapshot, first.snapshot.stats, first.snapshot.last_error, first.profiles[0]]:
		_check(value.is_class("Resource") and value.resource_path.is_empty(), "VPN models are fresh runtime Resources, not cached project assets")
	_check(first != second and first.snapshot != second.snapshot and first.snapshot.stats != second.snapshot.stats, "Every backend message creates independent snapshots and statistics")
	_check(first.profiles[0] != second.profiles[0] and first.snapshot.last_error != second.snapshot.last_error, "Profile metadata and errors are not shared between backend messages")
	first.snapshot.stats.rx_bytes = 9999
	first.snapshot.tunnel_addresses.append("192.0.2.3")
	first.profiles[0].name = "Changed fixture"
	first.snapshot.last_error.message = "Changed synthetic error"
	_check(second.snapshot.stats.rx_bytes == 1024 and second.snapshot.tunnel_addresses.size() == 1, "Changing one fixture cannot modify a different snapshot's nested data")
	_check(second.profiles[0].name == "Fixture" and second.snapshot.last_error.message == "Synthetic error", "Nested profile and error Resources are isolated")
	var copy: VpnView = second.duplicate(true) as VpnView
	copy.snapshot.stats.rx_bytes = 12345
	copy.profiles[0].name = "Copied fixture"
	copy.snapshot.last_error.code = "copied"
	_check(second.snapshot.stats.rx_bytes == 1024 and second.profiles[0].name == "Fixture" and second.snapshot.last_error.code == "fixture", "Resource duplicate(true) creates an independent editable fixture")
	_check(second.snapshot.state == Constants.ConnectionState.ERROR and second.logs[0] == "00:00:42  INFO  Synthetic event", "Resource decoding preserves authoritative state and safe log formatting")
	var empty: VpnView = VpnView.new()
	_check(empty.snapshot != second.snapshot and empty.snapshot.stats != second.snapshot.stats and empty.snapshot.state == Constants.ConnectionState.DISCONNECTED, "Default runtime Resources do not share a mutable snapshot")


func _test_layout() -> void:
	_check(UiLayout.for_width(599.0) == Constants.Layout.PHONE and UiLayout.for_width(600.0) == Constants.Layout.TABLET, "Phone navigation breakpoint has exact logical-width boundaries")
	_check(UiLayout.for_width(999.0) == Constants.Layout.TABLET and UiLayout.for_width(1000.0) == Constants.Layout.DESKTOP, "Desktop navigation breakpoint has exact logical-width boundaries")
	_check(UiLayout.vertical_session(639.0) and not UiLayout.vertical_session(640.0), "Session reflow uses available inner width")
	_check(UiLayout.metrics_columns(359.0, Constants.Layout.TABLET) == 1 and UiLayout.metrics_columns(360.0, Constants.Layout.TABLET) == 3, "A narrow tablet panel stacks metrics without changing device layout")
	_check(UiLayout.metrics_columns(500.0, Constants.Layout.PHONE) == 1, "Phone metrics retain the requested column layout")
	_check(UiLayout.appearance_columns(479.0) == 1 and UiLayout.appearance_columns(480.0) == 2, "Settings reflow independently of the viewport breakpoint")
	_check(UiLayout.power_size(0.0) == Vector2(180, 64) and UiLayout.power_size(3000.0) == Vector2(300, 88), "Primary action sizing stays bounded in tiny and very wide containers")
	_check(UiLayout.power_size(800.0).x > UiLayout.power_size(600.0).x and UiLayout.power_size(800.0).y > UiLayout.power_size(600.0).y, "Primary action sizing varies within one desktop layout")
	_check(UiLayout.power_font_size(0.0) == 16 and UiLayout.power_font_size(3000.0) == 22 and UiLayout.actuator_gap(0.0) == 12 and UiLayout.actuator_gap(3000.0) == 24, "Responsive typography and spacing remain bounded")


func _test_presentation() -> void:
	var snapshot: ConnectionSnapshot = ConnectionSnapshot.new()
	var actions: Array[String] = ["Подключить", "Отменить", "Отключить", "Отменить", "Отменить", "Подключить"]
	for state: Constants.ConnectionState in [Constants.ConnectionState.DISCONNECTED, Constants.ConnectionState.CONNECTING, Constants.ConnectionState.CONNECTED, Constants.ConnectionState.RECONNECTING, Constants.ConnectionState.DISCONNECTING, Constants.ConnectionState.ERROR]:
		snapshot.state = state
		_check(VpnPresentation.action_text(snapshot, true) == actions[state], "Action caption follows the confirmed connection state: %s" % state)
		_check(not VpnPresentation.status(snapshot, true).is_empty() and snapshot.state == state, "Presentation reads snapshots without changing connection state")
	_check(VpnPresentation.status(snapshot, false) == "Добавьте профиль" and VpnPresentation.action_text(snapshot, false) == "Добавить профиль", "An empty profile list consistently offers import")
	_check(VpnPresentation.rates(snapshot.stats) == "↓ —\n↑ —" and VpnPresentation.totals(snapshot.stats) == "Всего\n—", "Unavailable measurements remain dashes")
	snapshot.stats.elapsed_seconds = 42.0
	snapshot.stats.rx_bytes = 1024
	_check(VpnPresentation.totals(snapshot.stats) == "Всего\n1.0 КиБ" and VpnPresentation.duration(snapshot.stats) == "Время\n00:00:42", "Measured traffic and duration are formatted by pure helpers")
	snapshot.last_error = VpnError.from_wire({"code": "fixture", "message": "Synthetic error"})
	_check(VpnPresentation.detail(snapshot, true) == "Synthetic error", "Safe backend errors are preserved verbatim in the detail caption")
	var view: VpnView = VpnView.new()
	view.profiles.append(ProfileInfo.from_wire({"id": "fixture", "name": "Fixture", "endpoint": "example.invalid:443"}))
	var signature: String = VpnPresentation.profile_signature(view, "fixture")
	view.profiles[0].endpoint = "changed.invalid:443"
	_check(signature != VpnPresentation.profile_signature(view, "fixture"), "Changing visible profile metadata invalidates its presentation signature")


func _test_log_filter() -> void:
	var lines: Array[String] = ["00:00  INFO  Connected", "00:01  ERROR  Server unavailable", "00:02  INFO  Retry queued"]
	_check(LogFilter.render(lines, "") == "\n".join(lines), "An empty filter preserves log order and content")
	_check(LogFilter.render(lines, "SERVER", "ERROR") == lines[1], "Search is case-insensitive and combines with level filtering")
	_check(LogFilter.render(lines, "retry", "ERROR").is_empty(), "A nonmatching combined filter produces no fabricated entries")
	_check(lines.size() == 3 and lines[0] == "00:00  INFO  Connected", "Filtering never mutates backend log data")


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)
