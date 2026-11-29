extends Node

# --- Signals ---

signal stopped

# --- State ---

var view: VpnView = VpnView.new()
var _backend: DesktopBackend
var _stopping: bool = false

# --- Lifecycle ---

func _ready() -> void:
	SB.connection_requested.connect(_on_connection_requested)
	SB.disconnection_requested.connect(_on_disconnection_requested)
	SB.profile_file_requested.connect(_on_profile_file_requested)
	SB.profile_import_requested.connect(_on_profile_import_requested)
	SB.profile_delete_requested.connect(_on_profile_delete_requested)
	if OS.get_cmdline_user_args().has("--test-profile"):
		return
	var executable: String = OS.get_executable_path().get_base_dir().path_join("tungo-helper")
	if OS.has_feature("editor"):
		executable = ProjectSettings.globalize_path("res://temp/bin/tungo-helper")
	if not FileAccess.file_exists(executable):
		_on_operation_completed(0, "В сборке отсутствует tungo-helper. Соберите macOS-приложение.")
		return
	start_backend(executable)

# --- Handlers ---

func _on_connection_requested(profile_id: String) -> void:
	_request("connect", {"profile_id": profile_id})


func _on_disconnection_requested() -> void:
	_request("disconnect")


func _on_profile_file_requested(path: String, profile_name: String) -> void:
	_request("import_file", {"path": path, "name": profile_name})


func _on_profile_import_requested(content: String, profile_name: String) -> void:
	_request("import", {"data": content, "name": profile_name})


func _on_profile_delete_requested(profile_id: String) -> void:
	_request("delete", {"profile_id": profile_id})


func _on_view_received(next: VpnView) -> void:
	view = next
	var selected_exists: bool = false
	for profile: ProfileInfo in view.profiles:
		if profile.id == SD.selected_profile_id:
			selected_exists = true
	if not selected_exists:
		SD.select_profile(view.profiles[0].id if not view.profiles.is_empty() else "")
	SB.vpn_changed.emit(view)


func _on_operation_completed(_request_id: int, message: String) -> void:
	SB.operation_finished.emit(message)


func _on_closed() -> void:
	if not _stopping:
		view.snapshot = ConnectionSnapshot.new()
		view.snapshot.state = Constants.ConnectionState.ERROR
		view.snapshot.last_error = VpnError.from_wire({"code": "backend_lost", "message": "VPN-компонент завершился. Перезапустите приложение; статус подключения больше не подтверждён."})
		SB.vpn_changed.emit(view)
	stopped.emit()

# --- Public ---

func start_backend(executable: String, fixture_directory: String = "") -> void:
	assert(_backend == null, "Only one desktop backend may own the session")
	_backend = DesktopBackend.new()
	_backend.view_received.connect(_on_view_received)
	_backend.operation_completed.connect(_on_operation_completed)
	_backend.closed.connect(_on_closed)
	add_child(_backend)
	_backend.start(executable, fixture_directory)


func shutdown() -> void:
	_stopping = true
	if _backend == null:
		stopped.emit()
	else:
		_backend.shutdown()


func clear_logs() -> void:
	_request("clear_logs")

# --- Private ---

func _request(method: String, parameters: Dictionary = {}) -> void:
	if _backend == null:
		_on_operation_completed(0, "VPN-компонент недоступен.")
	else:
		_backend.request(method, parameters)
