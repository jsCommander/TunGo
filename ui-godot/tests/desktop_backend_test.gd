extends Node

# --- Constants ---

# Public RFC 7748 test vector, never a usable user/server identity.
const PRIVATE_VECTOR: String = "77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a"
const PUBLIC_VECTOR: String = "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"

# --- State ---

var _checks: int = 0
var _failures: int = 0
var _view: VpnView
var _completed_id: int = -1
var _message: String = ""
var _closed: bool = false

# --- Lifecycle ---

func _ready() -> void:
	if not OS.get_cmdline_user_args().has("--test-profile"):
		push_error("Use -- --test-profile for automated verification.")
		get_tree().quit(1)
		return
	var executable: String = ProjectSettings.globalize_path("res://temp/bin/tungo-helper")
	_check(FileAccess.file_exists(executable), "Build the macOS helper before IPC verification")
	if not FileAccess.file_exists(executable):
		_finish()
		return
	var directory: String = ProjectSettings.globalize_path("res://temp/ui-review/profile-fixture-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var backend: DesktopBackend = DesktopBackend.new()
	backend.view_received.connect(_on_view)
	backend.operation_completed.connect(_on_completed)
	backend.closed.connect(_on_closed)
	add_child(backend)
	backend.start(executable, directory)
	await _wait_view()
	_check(_view != null and _view.profiles.is_empty(), "A fresh native fixture has no profiles")
	var raw: String = JSON.stringify({"ClientID": 1, "Protocol": "WSS", "ClientPrivateKey": Marshalls.raw_to_base64(PRIVATE_VECTOR.hex_decode()), "ClientPublicKey": Marshalls.raw_to_base64(PUBLIC_VECTOR.hex_decode()), "X25519PublicKey": Marshalls.raw_to_base64(PUBLIC_VECTOR.hex_decode()), "WSSettings": {"TunName": "tun0", "Server": {"Domain": "example.invalid"}, "Port": 443, "IPv4Subnet": "10.42.0.0/24", "DialTimeout": "5s"}})
	raw = " ".repeat(180000) + raw
	var id: int = backend.request("import", {"name": "Тестовый профиль", "data": raw})
	await _wait_request(id)
	_check(_message.is_empty() and _view.profiles.size() == 1, "Native backend imports a synthetic profile larger than the OS pipe buffer without truncation")
	var profile_id: String = _view.profiles[0].id if not _view.profiles.is_empty() else "missing"
	id = backend.request("connect", {"profile_id": profile_id})
	await _wait_request(id)
	_check(not _message.is_empty() and _view.snapshot.state == Constants.ConnectionState.DISCONNECTED, "Test-profile rejects real VPN and authorization requests")
	id = backend.request("import", {"data": "not-json-do-not-echo"})
	await _wait_request(id)
	_check(not _message.is_empty() and not _message.contains("not-json"), "Invalid imports return safe diagnostics")
	id = backend.request("delete", {"profile_id": profile_id})
	await _wait_request(id)
	_check(_message.is_empty() and _view.profiles.is_empty(), "Native deletion updates confirmed metadata")
	backend.shutdown()
	for _frame: int in 300:
		if _closed:
			break
		await get_tree().create_timer(0.01).timeout
	_check(_closed, "Broker acknowledges shutdown")
	backend.queue_free()
	await get_tree().process_frame
	# Writes are confined to the newly selected fixture. Never touch user://.
	var file_error: Error = DirAccess.remove_absolute(directory.path_join("profiles.json"))
	_check(file_error == OK, "Only this fixture's profile file is removed")
	var directory_error: Error = DirAccess.remove_absolute(directory)
	_check(directory_error == OK, "Only this fixture's directory is removed")
	_finish()

# --- Handlers ---

func _on_view(view: VpnView) -> void:
	_view = view


func _on_completed(id: int, message: String) -> void:
	_completed_id = id
	_message = message


func _on_closed() -> void:
	_closed = true

# --- Private ---

func _wait_view() -> void:
	for _frame: int in 300:
		if _view != null:
			return
		await get_tree().create_timer(0.01).timeout
	_check(false, "Native initial snapshot arrives within three seconds")


func _wait_request(id: int) -> void:
	for _frame: int in 300:
		if _completed_id == id:
			return
		await get_tree().create_timer(0.01).timeout
	_check(false, "Native operation completes within three seconds")


func _finish() -> void:
	print("PASS desktop_backend_test: %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)
