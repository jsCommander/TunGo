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
	var previous: bool = Log.is_debug_enabled()
	_check(ProjectSettings.has_setting(Log.DEBUG_SETTING) and not previous,
		"Debug logging defaults to the explicit project.godot setting, not a startup override")
	Log.set_debug_enabled(true)
	_check(Log.is_debug_enabled(), "Debug logging can be enabled without static script state")
	Log.log_debug("LoggerTest", "debug-enabled-marker")
	Log.set_debug_enabled(false)
	_check(not Log.is_debug_enabled(), "Debug logging can be disabled again")
	Log.log_debug("LoggerTest", "debug-disabled-marker")
	_check(Log.get_log_message("INFO", "fixture", "message").ends_with("[INFO] (fixture) message"),
		"The public logging format stays unchanged")
	_check(not Log.get_timestamp().is_empty(), "The public timestamp API remains available")
	Log.set_debug_enabled(previous)
	_check(Log.is_debug_enabled() == previous, "The fixture restores the runtime configuration")
	print("Logger: %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)

# --- Private ---

func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)
