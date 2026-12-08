class_name DesktopBackend extends Node

# --- Constants ---

const API_VERSION: int = 1

# --- Signals ---

signal view_received(view: VpnView)
signal operation_completed(request_id: int, message: String)
signal closed

# --- State ---

var _native: RefCounted
var _next_id: int = 0
var _closing: bool = false

# --- Lifecycle ---

func _process(_delta: float) -> void:
	if _native == null:
		return
	for _event: int in 32:
		var event: Dictionary = _native.call("poll")
		if event.is_empty():
			break
		if event.has("view"):
			view_received.emit(VpnView.from_wire(event["view"]))
		if event["completed"]:
			var message: String = event["error"]["message"] if event.has("error") else ""
			operation_completed.emit(event["id"], message)
		if event["closed"]:
			_native = null
			closed.emit()
			break


func _exit_tree() -> void:
	if _native != null:
		_native.call("shutdown")
		_native = null

# --- Public ---

func start(worker_executable: String, fixture_directory: String = "") -> void:
	assert(_native == null, "DesktopBackend.start must be called once per instance")
	if not ClassDB.class_exists("TunGoNative"):
		operation_completed.emit(0, "Отсутствует нативный мост TunGo. Соберите библиотеку GDExtension.")
		closed.emit()
		return
	_native = ClassDB.instantiate("TunGoNative") as RefCounted
	if int(_native.call("api_version")) != API_VERSION:
		_native = null
		operation_completed.emit(0, "Несовместимая версия нативного моста TunGo.")
		closed.emit()
		return
	var test_profile: bool = OS.get_cmdline_user_args().has("--test-profile")
	var opened: bool = _native.call("open", worker_executable, fixture_directory, test_profile)
	assert(opened, "TunGoNative.open rejected a fresh native instance")


func import_profile(content: String, profile_name: String = "") -> int:
	var id: int = _request_id()
	if _available(id):
		_accept(id, _native.call("import_profile", id, profile_name, content))
	return id


func import_file(path: String, profile_name: String = "") -> int:
	var id: int = _request_id()
	if _available(id):
		_accept(id, _native.call("import_file", id, profile_name, path))
	return id


func delete_profile(profile_id: String) -> int:
	var id: int = _request_id()
	if _available(id):
		_accept(id, _native.call("delete_profile", id, profile_id))
	return id


func connect_profile(profile_id: String) -> int:
	var id: int = _request_id()
	if _available(id):
		_accept(id, _native.call("connect_profile", id, profile_id))
	return id


func disconnect_profile() -> int:
	var id: int = _request_id()
	if _available(id):
		_accept(id, _native.call("disconnect", id))
	return id


func clear_logs() -> int:
	var id: int = _request_id()
	if _available(id):
		_accept(id, _native.call("clear_logs", id))
	return id


func shutdown() -> void:
	_closing = true
	if _native == null:
		closed.emit()
	else:
		_native.call("shutdown")

# --- Private ---

func _request_id() -> int:
	_next_id += 1
	return _next_id


func _available(id: int) -> bool:
	if _native == null or _closing:
		operation_completed.emit(id, "VPN-компонент не запущен или завершает работу.")
		return false
	return true


func _accept(id: int, accepted: bool) -> void:
	if not accepted:
		operation_completed.emit(id, "VPN-компонент занят. Повторите действие после завершения текущих операций.")
