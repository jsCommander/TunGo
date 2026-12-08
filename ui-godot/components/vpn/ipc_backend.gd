class_name IpcBackend extends Node

# --- Constants ---

const MAX_PENDING: int = 32
const REQUEST_TIMEOUT_MS: int = 15000
const HELLO_TIMEOUT_MS: int = 5000

# --- Signals ---

signal view_received(view: VpnView)
signal operation_completed(request_id: int, message: String)
signal link_lost(message: String)
signal synchronizing
signal diagnostic_recorded(level: String, component: String, message: String)
signal closed
signal apps_received(apps: Array[RoutingApp], message: String)
signal routing_saved(message: String)
signal logs_exported(message: String, kind: Constants.AlertKind)

# --- State ---

var _native: RefCounted
var _host: VpnPlatformHost = VpnPlatformHost.new()
var _pending: Dictionary[int, Dictionary] = {}
var _next_id: int = 0
var _retry_at: int = 0
var _hello_deadline: int = 0
var _ready: bool = false
var _stopping: bool = false
var _instance: String = ""
var _revision: int = -1
var _started: bool = false
var _permission_requests: Dictionary[String, int] = {}
var _recovery_deadline: int = 0
var _link_error: String = ""
var _link_warning: bool = false

# --- Lifecycle ---

func _process(_delta: float) -> void:
	if not _started:
		return
	var now: int = Time.get_ticks_msec()
	if _native == null:
		if now >= _retry_at:
			_open_channel()
		_check_recovery(now)
		return
	for _index: int in 64:
		var message: Dictionary = _native.call("poll")
		if message.is_empty():
			break
		_receive(message)
		if _native == null:
			return
	if not _ready and now > _hello_deadline:
		_lost("VPN-служба не ответила на запрос состояния. Проверьте, работает ли сервис.")
		return
	for id: int in _pending.keys():
		if now > int(_pending[id]["deadline"]):
			var checking: bool = int(_pending[id]["opcode"]) in [0, 1]
			_lost("VPN-служба не ответила на запрос состояния. Проверьте, работает ли сервис." if checking else "Ответ не получен: результат команды неизвестен. Запрос не будет повторён.")
			return
	_check_recovery(now)


func _exit_tree() -> void:
	close_transport()

# --- Handlers ---

func _on_permission_result(profile_id: String, granted: bool) -> void:
	if not _permission_requests.has(profile_id):
		return
	var id: int = _permission_requests[profile_id]
	_permission_requests.erase(profile_id)
	if granted:
		_send(id, 4, {"profile_id": profile_id})
	else:
		operation_completed.emit(id, "Разрешение на VPN не предоставлено.")

# --- Public ---

func start(executable: String, fixture_directory: String = "", test_routing: bool = false) -> void:
	assert(not _started, "IpcBackend.start must be called once")
	_host.configure(executable, fixture_directory, test_routing)
	_host.permission_result.connect(_on_permission_result)
	_host.apps_received.connect(func(apps: Array[RoutingApp], message: String) -> void: apps_received.emit(apps, message))
	_host.logs_exported.connect(func(message: String, kind: Constants.AlertKind) -> void: logs_exported.emit(message, kind))
	_started = true
	_begin_recovery()
	_open_channel()


func import_profile(content: String, profile_name: String = "") -> int:
	return _request(2, {"name": profile_name, "content": content})


func import_file(path: String, profile_name: String = "") -> int:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 1024 * 1024:
		var id: int = _new_id()
		operation_completed.emit(id, "Не удалось прочитать конфигурацию (максимум 1 МиБ).")
		return id
	return import_profile(file.get_as_text(), profile_name)


func delete_profile(profile_id: String) -> int:
	return _request(3, {"profile_id": profile_id})


func connect_profile(profile_id: String) -> int:
	var id: int = _new_id()
	if not _ready or _stopping:
		operation_completed.emit(id, "Нет связи с VPN-backend. Дождитесь восстановления связи.")
	elif _host.prepare_connect(profile_id):
		_send(id, 4, {"profile_id": profile_id})
	elif not _permission_requests.has(profile_id):
		_permission_requests[profile_id] = id
	else:
		operation_completed.emit(id, "Запрос системного разрешения уже открыт.")
	return id


func disconnect_profile() -> int:
	return _request(5, {})


func clear_logs() -> int:
	return _request(6, {})


func save_routing(settings: AppRoutingSettings, reset: bool = false) -> void:
	_request(8, {"routing": settings.to_wire(), "reset_routing": reset})


func request_apps() -> void:
	_host.request_apps()


func export_logs(content: String) -> void:
	_host.export_logs(content)


func get_view() -> int:
	return _request(1, {})


func refresh() -> void:
	if _ready:
		for pending: Dictionary in _pending.values():
			if int(pending["opcode"]) == 1:
				return
		get_view()
	else:
		_retry_at = 0
		if not _link_warning:
			# Time spent suspended is not a failed foreground probe.
			_recovery_deadline = Time.get_ticks_msec() + HELLO_TIMEOUT_MS
		_host.ensure_started()


func display_scale() -> float:
	return _host.display_scale()


func shutdown() -> void:
	if _ready and not _stopping:
		_stopping = _send(_new_id(), 7, {})
	else:
		operation_completed.emit(0, "Нельзя подтвердить отключение: нет связи с backend.")


func close_transport() -> void:
	_started = false
	_ready = false
	_recovery_deadline = 0
	if _native != null:
		_native.call("close_transport")
		_native = null
	_host.close()

# --- Private ---

func _open_channel() -> void:
	_retry_at = Time.get_ticks_msec() + 1000
	if not ClassDB.class_exists("TunGoIpc"):
		_started = false
		_report_link_failure("В сборке отсутствует IPC-библиотека TunGo.")
		return
	var endpoint: String = _host.endpoint()
	if endpoint.is_empty():
		_retry_at = Time.get_ticks_msec() + 100
		if not _host.ensure_started():
			_started = false
			_report_link_failure("Не удалось запустить VPN-backend. Проверьте комплектность сборки.")
		return
	_native = ClassDB.instantiate("TunGoIpc") as RefCounted
	_hello_deadline = Time.get_ticks_msec() + HELLO_TIMEOUT_MS
	if not bool(_native.call("open", endpoint)):
		_lost("Не удалось открыть локальный канал VPN-службы.", false)


func _receive(message: Dictionary) -> void:
	var kind: int = int(message["kind"])
	var opcode: int = int(message["opcode"])
	if kind == 0:
		if opcode == 1:
			_send(_new_id(), 0, {"api_version": 1})
		else:
			_lost("Не удалось восстановить связь с VPN-службой. Последнее состояние сохранено.", false)
		return
	var body: Dictionary = message["body"]
	if kind == 3:
		if _ready and opcode == 128:
			_apply_view(body)
		return
	var id: int = int(message["id"])
	if not _pending.has(id) or int(_pending[id]["opcode"]) != opcode:
		_lost("Нарушен протокол ответов VPN-backend.")
		return
	_pending.erase(id)
	if int(message["status"]) == 2:
		if opcode == 7:
			_stopping = false
		if opcode in [0, 1]:
			_lost(String(body["message"]))
		else:
			operation_completed.emit(id, String(body["message"]))
			if opcode == 8:
				routing_saved.emit(String(body["message"]))
		return
	if opcode == 0:
		_ready = true
		diagnostic_recorded.emit("INFO", "TRANSPORT", "Локальный канал открыт. Версия IPC подтверждена")
		_apply_view(body)
	elif opcode == 1:
		_apply_view(body)
	elif opcode == 7:
		close_transport()
		closed.emit()
	elif opcode == 8:
		_apply_view(body)
		routing_saved.emit("")
		operation_completed.emit(id, "")
	else:
		operation_completed.emit(id, "")


func _apply_view(body: Dictionary) -> void:
	_recovery_deadline = 0
	_link_error = ""
	_link_warning = false
	var instance: String = String(body["instance_id"])
	var revision: int = int(body["revision"])
	if instance == _instance and revision <= _revision:
		return
	_instance = instance
	_revision = revision
	view_received.emit(VpnView.from_wire(body["view"]))


func _lost(message: String, confirmed_failure: bool = true) -> void:
	_link_error = message
	_begin_recovery()
	_ready = false
	_stopping = false
	_revision = -1
	if _native != null:
		_native.call("close_transport")
		_native = null
	for id: int in _pending.keys():
		if int(_pending[id]["opcode"]) == 8:
			routing_saved.emit("Результат сохранения неизвестен. Дождитесь сверки со службой.")
		if int(_pending[id]["opcode"]) not in [0, 1]:
			operation_completed.emit(id, "outcome_unknown: " + message)
	_pending.clear()
	for id: int in _permission_requests.values():
		operation_completed.emit(id, "Операция отменена: связь с backend потеряна.")
	_permission_requests.clear()
	_retry_at = Time.get_ticks_msec() + 1000
	if confirmed_failure:
		_report_link_failure(message)
	_host.ensure_started()


func _begin_recovery() -> void:
	if _recovery_deadline == 0:
		_recovery_deadline = Time.get_ticks_msec() + HELLO_TIMEOUT_MS
		if not _link_warning:
			synchronizing.emit()


func _check_recovery(now: int) -> void:
	if not _ready and _recovery_deadline > 0 and now >= _recovery_deadline:
		_report_link_failure(_link_error if not _link_error.is_empty() else "VPN-служба не ответила на запрос состояния. Проверьте, работает ли сервис.")


func _report_link_failure(message: String) -> void:
	if _link_warning:
		return
	_link_warning = true
	diagnostic_recorded.emit("WARN", "TRANSPORT", message)
	link_lost.emit(message)


func _request(opcode: int, body: Dictionary) -> int:
	var id: int = _new_id()
	if not _ready or _stopping:
		operation_completed.emit(id, "Нет связи с VPN-backend. Дождитесь восстановления связи.")
		if opcode == 8:
			routing_saved.emit("Нет связи с VPN-службой.")
	else:
		_send(id, opcode, body)
	return id


func _send(id: int, opcode: int, body: Dictionary) -> bool:
	if _pending.size() >= MAX_PENDING and opcode in [0, 1]:
		return false
	if _native == null or _pending.size() >= MAX_PENDING or not bool(_native.call("send_request", id, opcode, body)):
		if opcode in [0, 1]:
			_lost("Не удалось запросить состояние VPN-службы.", false)
		else:
			operation_completed.emit(id, "IPC-клиент занят или соединение закрыто.")
		if opcode == 8:
			routing_saved.emit("Не удалось отправить настройки маршрутизации.")
		return false
	_pending[id] = {"opcode": opcode, "deadline": Time.get_ticks_msec() + (45000 if opcode in [7, 9] else REQUEST_TIMEOUT_MS)}
	return true


func _new_id() -> int:
	_next_id += 1
	return _next_id
