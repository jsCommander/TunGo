extends Node

# --- Constants ---

const APP: PackedScene = preload("res://levels/app/app.tscn")
const DIALOG: PackedScene = preload("res://tests/fixtures/ui_fixture_dialog.tscn")

# --- State ---

var _checks: int = 0
var _failures: int = 0
var _dialog_finished: bool = false

# --- Lifecycle ---

func _ready() -> void:
	if not OS.get_cmdline_user_args().has("--test-profile"):
		push_error("Use -- --test-profile for automated verification.")
		get_tree().quit(1)
		return
	_check(ProjectSettings.get_setting("application/config/name") == "TunGo",
		"The application identifies itself as TunGo")
	_check(ProjectSettings.get_setting("application/run/main_scene") == APP.resource_path,
		"The main entry point is the application scene")
	var app: BaseLevel = APP.instantiate() as BaseLevel
	add_child(app)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(get_tree().get_first_node_in_group("level") == app,
		"The application is available through the shared level group")
	_check(get_node("/root/SB") is BaseSignalBus, "The application reuses the kit signal bus")
	var title: Label = app.get_node("UI/Root/Center/Title") as Label
	_check(title.text == "TunGo" and title.is_visible_in_tree(),
		"The shell displays the application title")
	_check(get_viewport().get_visible_rect().encloses(title.get_global_rect()),
		"The title fits inside the application viewport: title=%s viewport=%s" % [
			title.get_global_rect(), get_viewport().get_visible_rect()])
	if OS.get_cmdline_user_args().has("--capture-ui"):
		await _capture_ui()
	var manager: DialogManager = app.dialog_manager
	_check(is_instance_valid(manager) and not manager.is_open,
		"The application owns an idle kit DialogManager")
	var completion: Signal = manager.open_dialog(DIALOG, {})
	completion.connect(_on_dialog_finished)
	var dialog: BaseDialog = manager.current_dialog
	manager.open_dialog(DIALOG, {})
	_check(manager.current_dialog == dialog, "Opening an active modal does not create a duplicate")
	_check(manager.is_open and not get_tree().paused, "Opening a modal does not pause the application")
	await get_tree().process_frame
	var escape: InputEventKey = InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	get_viewport().push_input(escape, true)
	for _frame: int in 30:
		if _dialog_finished:
			break
		await get_tree().process_frame
	escape.pressed = false
	get_viewport().push_input(escape, true)
	_check(_dialog_finished, "Escape closes the modal through its real input handler")
	_check(not manager.is_open and manager.current_dialog == null,
		"Closing the modal releases manager state")
	await get_tree().process_frame
	_check(not is_instance_valid(dialog), "The completed dialog is freed")
	app.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(get_tree().get_first_node_in_group("level") == null,
		"Removing the application cleans up its group membership")
	_check(not is_instance_valid(manager), "Removing the application frees its DialogManager")
	print("PASS app_startup_test: %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


# --- Handlers ---

func _on_dialog_finished(_data: Dictionary) -> void:
	_dialog_finished = true


# --- Private ---

func _capture_ui() -> void:
	_check(DisplayServer.get_name() != "headless", "UI capture uses a graphical renderer")
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var directory_error: Error = DirAccess.make_dir_recursive_absolute("res://temp/ui-review")
	_check(directory_error == OK, "The ignored UI review directory is available")
	var marker: FileAccess = FileAccess.open("res://temp/.gdignore", FileAccess.WRITE)
	_check(marker != null, "Godot ignores UI review output")
	if marker != null:
		marker.close()
	var image: Image = get_viewport().get_texture().get_image()
	var saved: Error = image.save_png("res://temp/ui-review/app-shell.png")
	_check(saved == OK, "The graphical application shell is captured")


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)
