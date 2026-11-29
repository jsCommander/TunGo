extends Node

# --- Constants ---

const APP: PackedScene = preload("res://levels/app/app.tscn")
const CAPTURE_DIRECTORY: String = "res://temp/ui-review/fluid-resize-20261129/"

# --- State ---

var _checks: int = 0
var _failures: int = 0
var _pets: int = 0
var _requests: int = 0
var _shell: AppShell
var _mascot_parent: Node
var _view: VpnView = VpnView.new()

# --- Lifecycle ---

func _ready() -> void:
	if not OS.get_cmdline_user_args().has("--test-profile"):
		push_error("Use -- --test-profile for automated verification.")
		get_tree().quit(1)
		return
	get_window().size = Vector2i(1040, 700)
	var app: BaseLevel = APP.instantiate() as BaseLevel
	add_child(app)
	await _settle()
	_shell = app.get_node("UI") as AppShell
	_mascot_parent = _shell.mascot.get_parent()
	_shell.mascot_petted.connect(_on_pet)
	_shell.connection_requested.connect(_on_connection)
	var profile: ProfileInfo = ProfileInfo.new()
	profile.id = "fixture"
	profile.name = "Тестовый профиль"
	profile.endpoint = "example.invalid:443"
	_view.profiles.append(profile)
	SD.select_profile(profile.id)
	SD.set_theme_mode(Constants.ThemeMode.DARK)
	_shell.present(_view)
	_check(not SD.enabled, "Fixtures never read or write real preferences")
	_check((_shell.sidebar as IndustrialPanel).caption.is_empty(), "Navigation has no redundant section heading")
	var background: StyleBoxFlat = _shell.root.get_theme_stylebox("panel") as StyleBoxFlat
	_check(not _shell.has_node("WindowFrame") and background.border_width_left + background.border_width_top + background.border_width_right + background.border_width_bottom == 0, "There is no whole-window decorative outline")
	_check(_shell.profile_selection.is_ancestor_of(_shell.picker) and not _shell.actuator.is_ancestor_of(_shell.picker), "Profile selection has its own panel outside the frog's area")
	_check(_shell.session_panel.is_ancestor_of(_shell.status_label) and _shell.session_panel.is_ancestor_of(_shell.traffic_metrics), "Connection status and traffic share one session panel")
	for target: Vector2i in [Vector2i(390, 844), Vector2i(600, 480), Vector2i(768, 1024), Vector2i(1280, 800), Vector2i(320, 480)]:
		get_window().size = target
		await _settle()
		var expected: Constants.Layout = Constants.Layout.PHONE if target.x < 600 else (Constants.Layout.TABLET if target.x < 1000 else Constants.Layout.DESKTOP)
		_check(_shell.layout_mode == expected, "Window resize selects the correct layout: %s" % target)
		_check(_shell.menu_toggle.is_visible_in_tree() == (expected == Constants.Layout.PHONE), "Header menu is shown only when the sidebar is collapsed on phones")
		if expected != Constants.Layout.PHONE:
			_check(_shell.nav_home.get_global_rect().position.y - _shell.sidebar.get_global_rect().position.y <= 24.0, "Navigation starts with buttons without a vacant header")
			_check(_shell.sidebar.is_visible_in_tree() and not _shell.drawer_host.visible, "Wide layouts expose navigation directly without a redundant menu button")
		for page: Constants.Page in [Constants.Page.HOME, Constants.Page.PROFILES, Constants.Page.SETTINGS, Constants.Page.LOGS, Constants.Page.ABOUT]:
			_shell.show_page(page)
			await _settle()
			_check_branding()
			_check(_fits(_shell.title_label), "Title stays in viewport: %s/%s" % [target, page])
			_check(_fits(_shell.pages), "Page stays in viewport: %s/%s" % [target, page])
			_check(_shell.mascot.get_parent() == _mascot_parent and _shell.home_scroll.is_ancestor_of(_shell.mascot), "Navigation never relocates the frog to the sidebar")
			_check(_shell.mascot.is_visible_in_tree() == (page == Constants.Page.HOME), "The frog is visible only on Home: %s/%s" % [target, page])
			if page == Constants.Page.HOME:
				_check(_fits(_shell.power) and _fits(_shell.mascot), "Connection and frog fit: %s" % target)
				_check(_fits(_shell.picker) and _shell.picker.get_global_rect().end.y <= _shell.mascot.get_global_rect().position.y, "Profile selection is visible above the frog: %s" % target)
				_check(_shell.profile_selection.get_global_rect().end.y < _shell.actuator.get_global_rect().position.y, "Profile panel is above, not inside or overlapping, the frog's area: %s" % target)
				var pad: Rect2 = _shell.actuator.get_global_rect()
				var session: Rect2 = _shell.session_panel.get_global_rect()
				_check(absf(pad.size.x - _shell.profile_selection.size.x) < 1.0 and absf(session.size.x - pad.size.x) < 1.0 and absf(session.position.x - pad.position.x) < 1.0, "The frog and session each occupy a full row: %s" % target)
				_check(session.position.y > pad.end.y, "The session is below the frog at every screen size: %s" % target)
				_check(_shell.traffic_metrics.columns == (1 if expected == Constants.Layout.PHONE or _shell.session_body.size.x < Constants.METRICS_ROW_WIDTH else 3), "Traffic reflows to fit the panel's available width: %s" % target)
				_check(_shell.session_body.vertical == (_shell.session_body.size.x < Constants.SESSION_ROW_WIDTH), "Session layout uses its available inner width, not just a device breakpoint: %s" % target)
				if not _shell.session_body.vertical:
					_check(_shell.session_status.get_global_rect().end.x <= _shell.traffic_metrics.global_position.x, "Desktop session status is next to its traffic metrics")
				if expected == Constants.Layout.PHONE:
					_check(_shell.rates.get_global_rect().end.y <= _shell.totals.global_position.y and _shell.totals.get_global_rect().end.y <= _shell.session_time.global_position.y, "Phone session metrics are arranged from top to bottom")
				_check(_shell.pages.get_global_rect().grow(1.0).encloses(_shell.power.get_global_rect()), "Connect is not clipped by the Home scroll viewport: %s" % target)
			else:
				_check(not _shell.mascot.tracking_enabled, "Hidden frog does not track pointer or keyboard input")
			if page == Constants.Page.SETTINGS:
				_check(_fits(_shell.theme_picker), "Appearance controls fit: %s" % target)
				_check(_shell.appearance_row.columns == (2 if _shell.appearance_panel.size.x - 32.0 >= Constants.APPEARANCE_ROW_WIDTH else 1), "Settings adapt to their own available panel width")
				_shell.settings_scroll.ensure_control_visible(_shell.mascot_sound)
				await _settle()
				_check(_fits(_shell.mascot_sound), "The scrollable mascot section remains reachable: %s" % target)
				_shell.settings_scroll.scroll_vertical = 0
			if target.x == 1280:
				await _settle()
				await _capture("page-%d" % page)
		if expected == Constants.Layout.PHONE:
			await _click(_shell.menu_toggle)
			_check(_shell.drawer_host.visible and not _shell.mascot.tracking_enabled, "Phone menu opens and suspends mascot tracking")
			_check(_shell.drawer_host.theme == _shell.root.theme, "Drawer retains the selected theme")
			_check(_shell.nav_home.get_global_rect().position.y - _shell.sidebar.get_global_rect().position.y <= 24.0, "Phone navigation has no vacant header")
			_check(_shell.drawer_host.get_global_rect().position.y >= _shell.tape_header.get_global_rect().end.y, "The drawer leaves the header menu accessible")
			await _capture("menu-%d" % target.x)
			await _click(_shell.menu_toggle)
			_check(not _shell.drawer_host.visible, "The same header button closes the phone menu")
			await _click(_shell.menu_toggle)
			await _click(_shell.nav_home)
			_check(not _shell.drawer_host.visible and _shell.pages.current_tab == Constants.Page.HOME, "Phone navigation changes page and closes menu")
		_shell.show_page(Constants.Page.HOME)
		_check(not _shell.menu_toggle.visible or _shell.tape_header.get_global_rect().encloses(_shell.menu_toggle.get_global_rect()), "Phone menu belongs inside the full-width header")
		_check(not _shell.add_button.visible or not _shell.add_button.get_global_rect().intersects(_shell.tape_header.get_global_rect()), "Add action does not overlap the full-width header")
		await _capture("layout-%d" % target.x)
	await _test_fluid_resizing()
	await _test_log_resizing()
	await _test_dropdown_spacing()
	await _test_mascot()
	await _test_session_states()
	await _test_scaling()
	await _test_dialogs(app)
	app.queue_free()
	await _settle()
	_check(get_tree().get_first_node_in_group("level") == null, "Application and components clean up")
	print("PASS responsive_mascot_test: %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)

# --- Handlers ---

func _on_pet() -> void:
	_pets += 1


func _on_connection(_profile_id: String) -> void:
	_requests += 1

# --- Private ---

func _settle() -> void:
	for _frame: int in 8:
		await get_tree().process_frame


func _fits(control: Control) -> bool:
	return get_viewport().get_visible_rect().grow(1.0).encloses(control.get_global_rect())


func _check_branding() -> void:
	var brands: int = 0
	for node: Node in _shell.find_children("*", "Label", true, false):
		var label: Label = node as Label
		if label.text == "TunGo" and label.is_visible_in_tree():
			brands += 1
	_check(brands == 1, "Every page has exactly one app brand")
	_check(absf(_shell.title_label.get_global_rect().get_center().x - get_viewport().get_visible_rect().get_center().x) < 1.0, "The only brand stays exactly centered in the window, independently of navigation")
	_check(not _shell.menu_toggle.visible or not _shell.menu_toggle.get_global_rect().intersects(_shell.tape_header.brand_space.get_global_rect()), "Phone menu never displaces or overlaps the centered brand")
	_check(absf(_shell.tape_header.left_wing.size.x - _shell.tape_header.right_wing.size.x) <= 1.0, "Ventilation wings split the full available width with at most one pixel of container rounding")
	_check(_shell.tape_header.get_class() == "MarginContainer" and _shell.tape_header.brand_space.get_class() == "CenterContainer", "The header and brand have no extra background panels")
	_check(_fits(_shell.tape_header) and _shell.tape_header.size.x >= get_viewport().get_visible_rect().size.x * 0.85, "The cassette-deck header spans the window instead of a small floating plate")
	_check(_fits(_shell.layout), "Application content stays inside the viewport without an outer frame")


func _click(control: Control) -> void:
	var point: Vector2 = control.get_global_rect().get_center()
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = point
	get_viewport().push_input(motion, true)
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		get_viewport().push_input(event, true)
		await get_tree().process_frame


func _capture(label: String) -> void:
	if not OS.get_cmdline_user_args().has("--capture-ui"):
		return
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image()
	var result: Error = DirAccess.make_dir_recursive_absolute(CAPTURE_DIRECTORY)
	_check(result == OK, "Capture directory is available")
	result = image.save_png(CAPTURE_DIRECTORY + label + ".png")
	_check(result == OK, "Capture actual UI: " + label)


func _test_dropdown_spacing() -> void:
	for mode: Constants.ThemeMode in [Constants.ThemeMode.LIGHT, Constants.ThemeMode.DARK]:
		SD.set_theme_mode(mode)
		await _settle()
		for selector: OptionButton in [_shell.picker, _shell.theme_picker, _shell.scale_picker, _shell.log_level]:
			_check(selector.get_theme_constant("arrow_margin") >= 12, "Dropdown arrows keep padding from the right bevel in both themes")
		var surface: IndustrialStyleBox = _shell.actuator.get_theme_stylebox("surface", "Industrial") as IndustrialStyleBox
		_check(surface.borderless, "The frog's pad has no perimeter rim or outline in either theme")
		for node: Node in _shell.find_children("*", "PanelContainer", true, false):
			var panel: PanelContainer = node as PanelContainer
			# FileDialog creates its own engine-owned focus and layout controls.
			if panel.owner == null and panel.get_script() == null:
				continue
			if panel == _shell.root:
				continue
			_check(panel is IndustrialPanel and panel.get_theme_stylebox("surface", "Industrial") == surface and panel.get_theme_stylebox("panel") is StyleBoxEmpty, "All panel backdrops use the same component and shared surface: " + str(panel.name))
		get_window().size = Vector2i(1280, 800)
		_shell.show_page(Constants.Page.HOME)
		await _settle()
		await _capture("home-light" if mode == Constants.ThemeMode.LIGHT else "home-dark")


func _test_fluid_resizing() -> void:
	_shell.show_page(Constants.Page.HOME)
	_shell.home_scroll.scroll_vertical = 0
	var pads: Array[Rect2] = []
	var sessions: Array[Rect2] = []
	var frogs: Array[Vector2] = []
	var buttons: Array[Vector2] = []
	for target: Vector2i in [Vector2i(1280, 680), Vector2i(1280, 920), Vector2i(1040, 920), Vector2i(1040, 640), Vector2i(1280, 680)]:
		get_window().size = target
		await _settle()
		pads.append(_shell.actuator.get_global_rect())
		sessions.append(_shell.session_panel.get_global_rect())
		frogs.append(_shell.mascot.size)
		buttons.append(_shell.power.size)
		_check(absf(_shell.session_panel.get_global_rect().end.y - _shell.home_scroll.get_global_rect().end.y) <= 2.0, "Home distributes the available height instead of leaving unused space after the session: %s" % target)
		_check(_fits(_shell.power) and _fits(_shell.session_panel), "Resize preserves access to the action and session: %s" % target)
		_check(_shell.mascot_stage.get_global_rect().grow(1.0).encloses(_shell.mascot.get_global_rect()), "The frog fits its flexible stage without increasing its minimum size")
		_check(absf(_shell.mascot.get_global_rect().get_center().x - _shell.actuator.get_global_rect().get_center().x) < 1.0, "The frog remains centered as its panel changes size")
		_check_branding()
		await _capture("resize-%dx%d" % [target.x, target.y])
	_check(pads[1].size.y - pads[0].size.y > 200.0 and sessions[1].position.y - sessions[0].position.y > 200.0, "Height-only resize within desktop layout expands the frog's pad and moves the session")
	_check(frogs[1].y > frogs[0].y + 30.0 and frogs[1].y <= Constants.MASCOT_MAX_HEIGHT, "The frog grows with usable height without becoming unbounded")
	_check(pads[1].size.x > pads[2].size.x + 200.0 and buttons[1].x > buttons[2].x + 30.0, "Width-only resize within desktop layout changes panel and primary-action widths")
	_check(frogs[3].y < frogs[2].y - 30.0, "The frog shrinks again when window height decreases")
	_check(pads[4].size.is_equal_approx(pads[0].size) and frogs[4].is_equal_approx(frogs[0]) and sessions[4].position.is_equal_approx(sessions[0].position), "Grow-shrink round trips restore the same geometry without sticky inflated minimum sizes")
	_check(_shell.mascot_stage.custom_minimum_size == Vector2(128, 104), "Responsive growth never raises the stage's authored minimum")


func _test_log_resizing() -> void:
	_shell.show_page(Constants.Page.LOGS)
	get_window().size = Vector2i(1280, 680)
	await _settle()
	var short_height: float = _shell.log_text.size.y
	get_window().size = Vector2i(1280, 920)
	await _settle()
	_check(_shell.log_text.size.y > short_height + 200.0 and _fits(_shell.log_text), "The log editor also consumes added window height instead of staying at a fixed size")
	_shell.show_page(Constants.Page.HOME)


func _test_scaling() -> void:
	get_window().size = Vector2i(1280, 800)
	_shell.show_page(Constants.Page.SETTINGS)
	SD.set_ui_scale(1.25)
	await _settle()
	_check(is_equal_approx(get_window().content_scale_factor, 1.25), "Scale applies to the window")
	_check(get_viewport().get_visible_rect().size.x < 1280, "Scale changes logical size instead of stretching a fixed layout")
	_check(_fits(_shell.theme_picker), "Scaled controls remain accessible")
	_check_branding()
	await _capture("scale-125")
	_shell.show_page(Constants.Page.HOME)
	await _settle()
	_check(_fits(_shell.power) and _shell.mascot_stage.get_global_rect().grow(1.0).encloses(_shell.mascot.get_global_rect()), "Flexible Home layout remains usable at 125 percent")
	_shell.show_page(Constants.Page.SETTINGS)
	SD.set_ui_scale(1.5)
	await _settle()
	_check(is_equal_approx(get_window().content_scale_factor, 1.5) and _fits(_shell.scale_picker), "150 percent scale remains usable")
	_check_branding()
	await _capture("scale-150")
	_shell.show_page(Constants.Page.HOME)
	await _settle()
	_check(_fits(_shell.power) and _shell.mascot_stage.get_global_rect().grow(1.0).encloses(_shell.mascot.get_global_rect()), "Flexible Home layout remains usable at 150 percent")
	_shell.show_page(Constants.Page.SETTINGS)
	SD.set_ui_scale(1.0)
	await _settle()
	_shell.settings_scroll.ensure_control_visible(_shell.mascot_sound)
	await _settle()
	await _click(_shell.mascot_sound)
	_check(SD.mascot_sound and _shell.mascot_sound.button_pressed, "The mechanical switch changes the optional sound preference through real input")
	await _capture("sound-switch-on")
	await _click(_shell.mascot_sound)
	_check(not SD.mascot_sound, "Sound stays optional and can be disabled with the same switch")
	_check(not SD.enabled, "Scale testing keeps preference writes disabled")


func _test_session_states() -> void:
	_shell.show_page(Constants.Page.HOME)
	_view.snapshot.stats.elapsed_seconds = 42.0
	_view.snapshot.stats.rx_bytes = 1048576
	_view.snapshot.stats.tx_bytes = 1024
	for target: Vector2i in [Vector2i(320, 480), Vector2i(1280, 800)]:
		get_window().size = target
		for state: Constants.ConnectionState in [Constants.ConnectionState.CONNECTED, Constants.ConnectionState.ERROR]:
			_view.snapshot.state = state
			_view.snapshot.last_error = VpnError.from_wire({"code": "fixture", "message": "Тестовая ошибка: сервер недоступен. Проверьте подключение к интернету и попробуйте ещё раз."}) if state == Constants.ConnectionState.ERROR else null
			_shell.present(_view)
			await _settle()
			_check(_fits(_shell.pages) and _fits(_shell.title_label), "Status content never pushes a viewport beyond its bounds")
			_check(_shell.session_panel.is_visible_in_tree() and _shell.totals.text.contains("1"), "The unified session panel retains status and measured traffic")
			if target.x == 1280:
				_check(_fits(_shell.session_panel) and (not _shell.detail.visible or _fits(_shell.detail)) and _fits(_shell.session_time), "The full-width desktop session and any visible error detail remain below the frog and inside the viewport")
			await _capture("%s-%s" % ["phone" if target.x == 320 else "desktop", Constants.STATES[state]])
	_view.snapshot.last_error = null
	_view.snapshot.stats = ConnectionStats.new()


func _test_dialogs(app: BaseLevel) -> void:
	get_window().size = Vector2i(320, 568)
	_shell.show_page(Constants.Page.HOME)
	await _settle()
	_shell.home_scroll.ensure_control_visible(_shell.add_button)
	await _settle()
	_check(_fits(_shell.add_button), "The profile import action is reachable by scrolling")
	await _click(_shell.add_button)
	await _settle()
	var manager: DialogManager = app.dialog_manager
	_check(manager.is_open and not _shell.mascot.tracking_enabled, "Real import modal suspends mascot interaction")
	var dialog: BaseDialog = manager.current_dialog
	var panel: PanelContainer = dialog.get_node("Center/Panel") as PanelContainer
	_check(_fits(panel), "Import panel fits a small phone")
	_check(panel is IndustrialPanel and panel.get_theme_stylebox("surface", "Industrial") == _shell.actuator.get_theme_stylebox("surface", "Industrial"), "Dialogs reuse the same backdrop as the Home page")
	var manual: Button = dialog.get_node("%Manual") as Button
	await _click(manual)
	await _settle()
	_check(_fits(panel), "Expanded manual import fits and scrolls")
	var cancel: Button = dialog.get_node("%Cancel") as Button
	var scroll: ScrollContainer = cancel.get_parent().get_parent().get_parent() as ScrollContainer
	scroll.ensure_control_visible(cancel)
	await _settle()
	_check(_fits(cancel), "Import actions stay reachable in the scrollable dialog")
	await _capture("phone-import")
	var escape: InputEventKey = InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	get_viewport().push_input(escape, true)
	await _settle()
	_check(not manager.is_open and _shell.mascot.tracking_enabled, "Escape restores normal interaction")


func _test_mascot() -> void:
	get_window().size = Vector2i(1040, 700)
	_shell.show_page(Constants.Page.HOME)
	await _settle()
	_check(_shell.mascot.expression == &"sleep", "Disconnected frog sleeps")
	await _click(_shell.mascot)
	_check(_pets == 1, "A real click triggers mascot feedback")
	_check(_shell.mascot.connection_state == Constants.ConnectionState.DISCONNECTED, "Petting never changes VPN state")
	_check(_requests == 0, "Petting does not request a connection")
	await _click(_shell.power)
	_check(_requests == 1 and _shell.mascot.connection_state == Constants.ConnectionState.DISCONNECTED, "A connection request alone cannot wake the frog into a connected state")
	_shell.show_notice("")
	for state: Constants.ConnectionState in [Constants.ConnectionState.CONNECTING, Constants.ConnectionState.CONNECTED, Constants.ConnectionState.RECONNECTING, Constants.ConnectionState.ERROR]:
		_view.snapshot.state = state
		_shell.present(_view)
		await _settle()
		_check(_shell.mascot.connection_state == state, "Frog follows confirmed snapshot: %s" % state)
		_check(_shell.mascot.left_eye.visible, "Awake frog has independent eyes")
		await _capture("state-%s" % Constants.STATES[state])
	_check(_shell.mascot.expression == &"error", "Error expression is distinct")
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = Vector2(1000, 100)
	get_viewport().push_input(motion, true)
	await get_tree().create_timer(0.2).timeout
	_check(_shell.mascot.left_eye.gaze.x > 0.0, "Pupils follow the pointer")
	_check(_shell.mascot.left_eye.gaze.length() <= 1.001, "Pupil movement stays bounded")
	_shell.power.grab_focus()
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.position = _shell.power.get_global_rect().get_center()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	get_viewport().push_input(click, true)
	await _settle()
	_check(_shell.mascot.gaze_target.is_equal_approx(click.position), "Last click becomes the gaze target when the pointer stops")


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)
