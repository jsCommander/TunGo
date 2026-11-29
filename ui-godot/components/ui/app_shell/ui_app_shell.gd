class_name AppShell extends CanvasLayer

# --- Constants ---

const PROFILE_ROW: PackedScene = preload("res://components/ui/profile_row/ui_profile_row.tscn")

# --- Signals ---

signal import_requested
signal connection_requested(profile_id: String)
signal disconnection_requested
signal profile_delete_requested(profile_id: String)
signal logs_clear_requested
signal mascot_petted

# --- @onready ---

@onready var root: PanelContainer = %Root
@onready var tape_header: TapeHeader = %TapeHeader
@onready var title_label: Label = tape_header.title_label
@onready var window_header: MarginContainer = %WindowHeader
@onready var nav_home: Button = %HomeNav
@onready var nav_profiles: Button = %ProfilesNav
@onready var nav_settings: Button = %SettingsNav
@onready var nav_logs: Button = %LogsNav
@onready var nav_about: Button = %AboutNav
@onready var pages: TabContainer = %Pages
@onready var picker: OptionButton = %ProfilePicker
@onready var profile_selection: PanelContainer = %ProfileSelection
@onready var add_button: Button = %AddProfile
@onready var profiles_import: Button = %ProfilesImport
@onready var power: Button = %Power
@onready var status_label: Label = %Status
@onready var detail: Label = %Detail
@onready var rates: Label = %Rates
@onready var totals: Label = %Totals
@onready var session_time: Label = %SessionTime
@onready var traffic_metrics: GridContainer = %TrafficMetrics
@onready var about_version: Label = %AboutVersion
@onready var notice: Label = %Notice
@onready var theme_picker: OptionButton = %ThemePicker
@onready var profile_rows: VBoxContainer = %ProfileRows
@onready var profiles_empty: Label = %ProfilesEmpty
@onready var log_search: LineEdit = %LogSearch
@onready var log_level: OptionButton = %LogLevel
@onready var log_pause: Button = %LogPause
@onready var log_text: TextEdit = %LogText
@onready var log_copy: Button = %LogCopy
@onready var log_export: Button = %LogExport
@onready var log_clear: Button = %LogClear
@onready var export_dialog: FileDialog = %ExportLogsDialog
@onready var layout: HBoxContainer = %Layout
@onready var sidebar: PanelContainer = %Sidebar
@onready var content_margin: MarginContainer = %Content
@onready var menu_toggle: Button = tape_header.menu_button
@onready var drawer_backdrop: ColorRect = %DrawerBackdrop
@onready var drawer_host: MarginContainer = %DrawerHost
@onready var mascot_stage: MascotStage = %MainMascot
@onready var mascot: FrogMascot = mascot_stage.mascot
@onready var home_grid: BoxContainer = %HomeGrid
@onready var actuator: PanelContainer = %Actuator
@onready var actuator_column: VBoxContainer = %ActuatorColumn
@onready var session_panel: IndustrialPanel = %SessionPanel
@onready var session_body: BoxContainer = %SessionBody
@onready var session_status: VBoxContainer = %SessionStatus
@onready var home_scroll: ScrollContainer = %Home
@onready var settings_scroll: ScrollContainer = %Settings
@onready var appearance_panel: IndustrialPanel = %Appearance
@onready var appearance_row: GridContainer = %Row
@onready var scale_picker: OptionButton = %ScalePicker
@onready var mascot_sound: CheckButton = %MascotSound

# --- State ---

var _view: VpnView = VpnView.new()
var _signature: String = "initial"
var _displayed_logs: Array[String] = []
var _navigation: Array[Button] = []
var layout_mode: Constants.Layout = Constants.Layout.DESKTOP
var _modal_active: bool = false

# --- Lifecycle ---

func _ready() -> void:
	_navigation = [nav_home, nav_profiles, nav_settings, nav_logs, nav_about]
	get_window().content_scale_size = Vector2i.ZERO
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	get_viewport().size_changed.connect(_on_viewport_resized)
	actuator.resized.connect(_on_actuator_resized)
	session_body.resized.connect(_on_session_resized)
	appearance_panel.resized.connect(_on_appearance_resized)
	tape_header.menu_requested.connect(_on_menu_toggle)
	drawer_backdrop.gui_input.connect(_on_backdrop_input)
	mascot_stage.petted.connect(_on_mascot_petted)
	for factor: float in Constants.UI_SCALES:
		scale_picker.add_item("%d %%" % roundi(factor * 100.0))
	scale_picker.item_selected.connect(_on_scale_selected)
	mascot_sound.set_pressed_no_signal(SD.mascot_sound)
	mascot_sound.toggled.connect(_on_sound_toggled)
	for index: int in _navigation.size():
		_navigation[index].pressed.connect(_on_page_selected.bind(index))
	for button: Button in [add_button, profiles_import]:
		button.pressed.connect(_on_import_requested)
	power.pressed.connect(_on_power_pressed)
	picker.item_selected.connect(_on_profile_selected)
	theme_picker.add_item("Системная", Constants.ThemeMode.SYSTEM)
	theme_picker.add_item("Светлая", Constants.ThemeMode.LIGHT)
	theme_picker.add_item("Тёмная", Constants.ThemeMode.DARK)
	theme_picker.item_selected.connect(_on_theme_selected)
	log_level.add_item("Все уровни")
	log_level.add_item("INFO")
	log_level.add_item("ERROR")
	log_search.text_changed.connect(_on_log_search)
	log_level.item_selected.connect(_on_log_filter)
	log_pause.toggled.connect(_on_log_pause)
	log_copy.pressed.connect(_on_log_copy)
	log_export.pressed.connect(_on_log_export)
	log_clear.pressed.connect(_on_log_clear)
	export_dialog.file_selected.connect(_on_logs_file_selected)
	about_version.text = "Версия " + Constants.VERSION
	apply_appearance()
	present(_view)
	_on_viewport_resized()


func _unhandled_key_input(event: InputEvent) -> void:
	if drawer_host.visible and event.is_action_pressed("ui_cancel"):
		set_drawer_open(false)
		tape_header.focus_menu()
		get_viewport().set_input_as_handled()

# --- Handlers ---

func _on_viewport_resized() -> void:
	var width: float = get_viewport().get_visible_rect().size.x
	layout_mode = UiLayout.for_width(width)
	var phone: bool = layout_mode == Constants.Layout.PHONE
	var margin: int = UiLayout.content_margin(layout_mode)
	for edge: String in ["left", "right", "top", "bottom"]:
		content_margin.add_theme_constant_override("margin_" + edge, margin)
	tape_header.set_compact_navigation(phone)
	if phone:
		if sidebar.get_parent() != drawer_host:
			sidebar.reparent(drawer_host, false)
		sidebar.show()
		set_drawer_open(false)
	else:
		if sidebar.get_parent() != layout:
			sidebar.reparent(layout, false)
			layout.move_child(sidebar, 0)
		sidebar.show()
		set_drawer_open(false)
	sidebar.custom_minimum_size.x = UiLayout.sidebar_width(layout_mode)
	_on_actuator_resized()
	_on_session_resized()
	_on_appearance_resized()


func _on_actuator_resized() -> void:
	var available: float = actuator.size.x - actuator.get_theme_stylebox("panel").get_minimum_size().x - 16.0
	power.custom_minimum_size = UiLayout.power_size(available)
	power.add_theme_font_size_override("font_size", UiLayout.power_font_size(available))
	actuator_column.add_theme_constant_override("separation", UiLayout.actuator_gap(available))


func _on_session_resized() -> void:
	var available: float = session_body.size.x
	session_body.vertical = UiLayout.vertical_session(available)
	traffic_metrics.columns = UiLayout.metrics_columns(available, layout_mode)


func _on_appearance_resized() -> void:
	var available: float = appearance_panel.size.x - appearance_panel.get_theme_stylebox("panel").get_minimum_size().x
	appearance_row.columns = UiLayout.appearance_columns(available)


func _on_menu_toggle() -> void:
	set_drawer_open(not drawer_host.visible)
	if drawer_host.visible:
		nav_home.grab_focus()


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		set_drawer_open(false)
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		set_drawer_open(false)


func _on_scale_selected(index: int) -> void:
	SD.set_ui_scale(Constants.UI_SCALES[index])


func _on_sound_toggled(enabled: bool) -> void:
	SD.set_mascot_sound(enabled)


func _on_mascot_petted() -> void:
	mascot_petted.emit()


func _on_page_selected(index: int) -> void:
	show_page(index as Constants.Page)


func _on_import_requested() -> void:
	import_requested.emit()


func _on_power_pressed() -> void:
	power.set_pressed_no_signal(_view.snapshot.state == Constants.ConnectionState.CONNECTED)
	if _view.snapshot.is_active():
		disconnection_requested.emit()
	elif _view.profiles.is_empty():
		import_requested.emit()
	else:
		connection_requested.emit(SD.selected_profile_id)


func _on_profile_selected(index: int) -> void:
	SD.select_profile(_view.profiles[index].id)
	_signature = ""
	present(_view)


func _on_row_selected(profile_id: String) -> void:
	SD.select_profile(profile_id)
	_signature = ""
	present(_view)


func _on_profile_delete_requested(profile_id: String) -> void:
	profile_delete_requested.emit(profile_id)


func _on_theme_selected(index: int) -> void:
	SD.set_theme_mode(index as Constants.ThemeMode)


func _on_log_search(_text: String) -> void:
	_render_logs()


func _on_log_filter(_index: int) -> void:
	_render_logs()


func _on_log_pause(paused: bool) -> void:
	log_pause.text = "Продолжить" if paused else "Пауза"
	if not paused:
		_displayed_logs = _view.logs.duplicate()
		_render_logs()


func _on_log_copy() -> void:
	DisplayServer.clipboard_set(log_text.text)


func _on_log_export() -> void:
	export_dialog.popup_centered()


func _on_log_clear() -> void:
	logs_clear_requested.emit()
	_displayed_logs.clear()
	_render_logs()


func _on_logs_file_selected(path: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		show_notice("Не удалось сохранить журнал в выбранный файл.")
		return
	file.store_string(log_text.text)
	file.close()
	show_notice("Журнал сохранён. Ключи и содержимое конфигураций в него не включены.")

# --- Public ---

func apply_appearance() -> void:
	root.theme = SD.current_theme()
	window_header.theme = root.theme
	drawer_host.theme = root.theme
	export_dialog.theme = root.theme
	theme_picker.select(SD.theme_mode)
	scale_picker.select(Constants.UI_SCALES.find(SD.ui_scale))
	get_window().content_scale_factor = SD.ui_scale
	get_window().min_size = Vector2i(Vector2(320, 480) * SD.ui_scale)


func show_page(page: Constants.Page) -> void:
	pages.current_tab = page
	for index: int in _navigation.size():
		_navigation[index].set_pressed_no_signal(index == page)
	picker.visible = page == Constants.Page.HOME and not _view.profiles.is_empty()
	add_button.visible = page == Constants.Page.HOME and not _view.profiles.is_empty()
	set_drawer_open(false)


func set_drawer_open(open: bool) -> void:
	var showing: bool = open and layout_mode == Constants.Layout.PHONE
	drawer_backdrop.visible = showing
	drawer_host.visible = showing
	tape_header.set_menu_expanded(showing)
	content_margin.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if showing else Control.FOCUS_BEHAVIOR_INHERITED
	window_header.focus_behavior_recursive = content_margin.focus_behavior_recursive
	mascot.tracking_enabled = pages.current_tab == Constants.Page.HOME and not showing and not _modal_active


func set_modal_active(active: bool) -> void:
	_modal_active = active
	set_drawer_open(false)


func show_notice(message: String) -> void:
	notice.text = message
	notice.visible = not message.is_empty()


func present(next: VpnView) -> void:
	_view = next
	var snapshot: ConnectionSnapshot = next.snapshot
	var has_profiles: bool = not next.profiles.is_empty()
	var show_picker: bool = pages.current_tab == Constants.Page.HOME and has_profiles
	profile_selection.visible = has_profiles
	_refresh_profiles()
	picker.disabled = snapshot.is_active() or not has_profiles
	power.disabled = snapshot.state == Constants.ConnectionState.DISCONNECTING
	power.set_pressed_no_signal(snapshot.state == Constants.ConnectionState.CONNECTED)
	add_button.visible = show_picker
	mascot.present(snapshot.state)
	picker.visible = show_picker
	status_label.text = VpnPresentation.status(snapshot, has_profiles)
	status_label.visible = true
	power.text = VpnPresentation.action_text(snapshot, has_profiles)
	power.tooltip_text = VpnPresentation.action_tooltip(snapshot)
	detail.text = VpnPresentation.detail(snapshot, has_profiles)
	detail.visible = not detail.text.is_empty()
	rates.text = VpnPresentation.rates(snapshot.stats)
	totals.text = VpnPresentation.totals(snapshot.stats)
	session_time.text = VpnPresentation.duration(snapshot.stats)
	if not log_pause.button_pressed:
		_displayed_logs = next.logs.duplicate()
		_render_logs()

# --- Private ---

func _refresh_profiles() -> void:
	var signature: String = VpnPresentation.profile_signature(_view, SD.selected_profile_id)
	if signature == _signature:
		return
	_signature = signature
	picker.clear()
	for child: Node in profile_rows.get_children():
		profile_rows.remove_child(child)
		child.queue_free()
	profiles_empty.visible = _view.profiles.is_empty()
	if _view.profiles.is_empty():
		picker.add_item("Нет профилей")
	for index: int in _view.profiles.size():
		var profile: ProfileInfo = _view.profiles[index]
		var selected: bool = profile.id == SD.selected_profile_id
		picker.add_item(profile.name)
		if selected:
			picker.select(index)
		var row: ProfileRow = PROFILE_ROW.instantiate() as ProfileRow
		row.selected.connect(_on_row_selected)
		row.delete_requested.connect(_on_profile_delete_requested)
		profile_rows.add_child(row)
		row.configure(profile, selected, profile.id == _view.snapshot.active_profile_id and _view.snapshot.state == Constants.ConnectionState.CONNECTED, _view.snapshot.is_active())


func _render_logs() -> void:
	var level: String = log_level.get_item_text(log_level.selected) if log_level.selected > 0 else ""
	var text: String = LogFilter.render(_displayed_logs, log_search.text, level)
	if log_text.text != text:
		log_text.text = text
