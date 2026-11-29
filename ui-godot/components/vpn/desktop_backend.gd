class_name DesktopBackend extends Node

# --- Signals ---

signal view_received(view: VpnView)
signal operation_completed(request_id: int, message: String)
signal closed

# --- State ---

var _pipe: FileAccess
var _stderr: FileAccess
var _pid: int = -1
var _next_id: int = 0
var _buffer: PackedByteArray = PackedByteArray()
var _outgoing: Array[PackedByteArray] = []
var _closing: bool = false

# --- Lifecycle ---

func _process(_delta: float) -> void:
	if _pipe == null:
		return
	# Writes at most PIPE_BUF bytes are atomic even for nonblocking Unix pipes.
	# Larger JSON imports are queued, never silently truncated or sent on the UI thread.
	for _chunk: int in 32:
		if _outgoing.is_empty() or not _pipe.store_buffer(_outgoing[0]):
			break
		_outgoing.pop_front()
	var chunk: PackedByteArray = _pipe.get_buffer(65536)
	_buffer.append_array(chunk)
	var newline: int = _buffer.find(10)
	while newline >= 0:
		var line: String = _buffer.slice(0, newline).get_string_from_utf8()
		_buffer = _buffer.slice(newline + 1)
		_receive(line)
		if _pipe == null:
			return
		newline = _buffer.find(10)
	if _stderr != null:
		# The broker's typed channel is the only UI diagnostic source.
		_stderr.get_buffer(65536)
	if _pid > 0 and not OS.is_process_running(_pid):
		_release()
		if not _closing:
			operation_completed.emit(0, "Сетевой процесс недоступен. Перезапустите приложение.")
		closed.emit()


func _exit_tree() -> void:
	# EOF makes the broker cancel the worker and wait for network cleanup.
	_release()

# --- Public ---

func start(executable: String, fixture_directory: String = "") -> void:
	var arguments: PackedStringArray = []
	if not fixture_directory.is_empty():
		arguments = ["--test-profile", "--fixture-root", fixture_directory]
	var process: Dictionary = OS.execute_with_pipe(executable, arguments, false)
	if process.is_empty():
		operation_completed.emit(0, "Не удалось запустить встроенный VPN-компонент.")
		return
	_pipe = process["stdio"]
	_stderr = process["stderr"]
	_pid = process["pid"]


func request(method: String, parameters: Dictionary = {}) -> int:
	_next_id += 1
	if _pipe == null:
		operation_completed.emit(_next_id, "VPN-компонент не запущен.")
		return _next_id
	var message: Dictionary = parameters.duplicate()
	message["id"] = _next_id
	message["method"] = method
	var wire: PackedByteArray = (JSON.stringify(message) + "\n").to_utf8_buffer()
	if wire.size() >= 2 * 1024 * 1024:
		operation_completed.emit(_next_id, "Слишком большой запрос импорта. Максимальный размер профиля — 1 МиБ.")
		return _next_id
	for offset: int in range(0, wire.size(), 512):
		_outgoing.append(wire.slice(offset, mini(offset + 512, wire.size())))
	return _next_id


func shutdown() -> void:
	_closing = true
	if _pipe == null:
		closed.emit()
	else:
		request("shutdown")

# --- Private ---

func _receive(line: String) -> void:
	var parsed: Variant = JSON.parse_string(line)
	if not parsed is Dictionary:
		operation_completed.emit(0, "Повреждено сообщение VPN-компонента.")
		return
	var message: Dictionary = parsed
	if message.has("view"):
		var view: Dictionary = message["view"]
		if not view.has_all(["profiles", "snapshot", "logs"]) or not view["snapshot"].has("state") or not Constants.STATES.has(view["snapshot"]["state"]):
			operation_completed.emit(0, "Несовместимая версия VPN-компонента.")
			return
		view_received.emit(VpnView.from_wire(view))
	var error: String = ""
	if message.has("error"):
		error = message["error"]["message"]
	if message.has("id") or not error.is_empty():
		operation_completed.emit(int(message.get("id", 0)), error)
	if message.get("event", "") == "closed":
		_release()
		closed.emit()


func _release() -> void:
	if _pipe != null:
		_pipe.close()
		_pipe = null
	if _stderr != null:
		_stderr.close()
		_stderr = null
	_pid = -1
	_outgoing.clear()
