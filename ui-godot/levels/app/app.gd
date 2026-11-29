extends BaseLevel

# --- Constants ---

const IMPORT_DIALOG: PackedScene = preload("res://components/ui/import_dialog/ui_import_dialog.tscn")
const CONFIRM_DIALOG: PackedScene = preload("res://components/ui/confirm_dialog/ui_confirm_dialog.tscn")
const MASCOT_CLICK: AudioStream = preload("res://assets/audio/mascot/click_001.ogg")

# --- @onready ---

@onready var ui: AppShell = %UI
@onready var tray: StatusIndicator = %Tray
@onready var tray_menu: PopupMenu = %TrayMenu
@onready var audio: BaseAudioManager = %Audio

# --- State ---

var _quitting: bool = false
var _old_auto_quit: bool = true

# --- Lifecycle ---

func _ready() -> void:
	super._ready()
	ui.import_requested.connect(_on_import_requested)
	ui.connection_requested.connect(_on_connection_requested)
	ui.disconnection_requested.connect(_on_disconnection_requested)
	ui.profile_delete_requested.connect(_on_delete_requested)
	ui.logs_clear_requested.connect(_on_logs_clear_requested)
	ui.mascot_petted.connect(_on_mascot_petted)
	audio.register_sfx(0, MASCOT_CLICK)
	SB.vpn_changed.connect(_on_vpn_changed)
	SB.operation_finished.connect(_on_operation_finished)
	SD.appearance_changed.connect(_on_appearance_changed)
	VPN.stopped.connect(_on_stopped)
	_old_auto_quit = get_tree().auto_accept_quit
	get_tree().auto_accept_quit = false
	get_window().close_requested.connect(_on_close_requested)
	get_window().go_back_requested.connect(_on_close_requested)
	tray_menu.add_item("Открыть TunGo", 0)
	tray_menu.add_item("Подключить", 1)
	tray_menu.add_separator()
	tray_menu.add_item("Выход", 2)
	tray_menu.id_pressed.connect(_on_tray_action)
	tray.visible = OS.has_feature("macos") and not OS.get_cmdline_user_args().has("--test-profile")
	_on_appearance_changed()
	_on_vpn_changed(VPN.view)


func _exit_tree() -> void:
	get_tree().auto_accept_quit = _old_auto_quit


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_application()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN and is_node_ready() and not _quitting:
		get_window().show()

# --- Handlers ---

func _on_import_requested() -> void:
	ui.set_modal_active(true)
	await open_modal(IMPORT_DIALOG)
	ui.set_modal_active(false)


func _on_connection_requested(profile_id: String) -> void:
	ui.show_notice("")
	SB.connection_requested.emit(profile_id)


func _on_disconnection_requested() -> void:
	SB.disconnection_requested.emit()


func _on_delete_requested(profile_id: String) -> void:
	ui.set_modal_active(true)
	var result: Dictionary = await open_modal(CONFIRM_DIALOG)
	ui.set_modal_active(false)
	if result.get("confirmed", false):
		SB.profile_delete_requested.emit(profile_id)


func _on_logs_clear_requested() -> void:
	VPN.clear_logs()


func _on_mascot_petted() -> void:
	if SD.mascot_sound:
		audio.play_sfx(0, 0.03, 0.25)


func _on_vpn_changed(view: VpnView) -> void:
	ui.present(view)
	tray_menu.set_item_text(1, "Отключить" if view.snapshot.is_active() else "Подключить")
	tray_menu.set_item_disabled(1, view.profiles.is_empty() or view.snapshot.state == Constants.ConnectionState.DISCONNECTING)
	tray.tooltip = "TunGo · " + Constants.STATES[view.snapshot.state]


func _on_operation_finished(message: String) -> void:
	ui.show_notice(message)


func _on_appearance_changed() -> void:
	ui.apply_appearance()
	dialog_manager.dialog_root.theme = SD.current_theme()


func _on_close_requested() -> void:
	if tray.visible:
		get_window().hide()
	else:
		quit_application()


func _on_tray_action(id: int) -> void:
	match id:
		0:
			get_window().show()
			get_window().grab_focus()
		1:
			if VPN.view.snapshot.is_active():
				SB.disconnection_requested.emit()
			else:
				SB.connection_requested.emit(SD.selected_profile_id)
		2:
			quit_application()


func _on_stopped() -> void:
	if _quitting:
		get_tree().quit()

# --- Public ---

func quit_application() -> void:
	if _quitting:
		return
	_quitting = true
	ui.show_notice("Завершение VPN и очистка сетевых ресурсов…")
	VPN.shutdown()
