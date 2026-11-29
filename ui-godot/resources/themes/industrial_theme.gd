@tool
extends Theme

# --- Constants ---

const METAL: Script = preload("res://resources/themes/industrial_stylebox.gd")
const MONO: Font = preload("res://resources/fonts/roboto_mono_regular.tres")
const BOLD: Font = preload("res://resources/fonts/roboto_mono_bold.tres")

# --- Exports ---

@export var light: bool = false:
	set(value):
		light = value
		_configure()

# --- Lifecycle ---

func _init() -> void:
	_configure()

# --- Private ---

func _configure() -> void:
	var text: Color = Color("202932") if light else Color("edf0f3")
	var muted: Color = Color("46525b") if light else Color("a3adb7")
	var steel: Color = Color("6f7e89") if light else Color("73808b")
	var face: Color = Color("c4ccd2") if light else Color("242b31")
	var high: Color = Color("e9edf0") if light else Color("4b555f")
	var shadow: Color = Color("697680") if light else Color("070a0c")
	var background: Color = Color("d8dfe4") if light else Color("20262c")
	default_font = MONO
	default_font_size = 14
	set_color("background", "App", background)
	set_color("text", "App", text)
	set_color("muted", "App", muted)
	set_color("steel", "Industrial", steel)
	set_color("slot", "Industrial", Color("64717b") if light else Color("0d1318"))
	set_color("selection", "Industrial", Color("725514") if light else Color("f1cb50"))
	set_color("font_color", "Label", text)
	set_type_variation("Muted", "Label")
	set_color("font_color", "Muted", muted)
	for heading: String in ["Heading", "SectionHeading", "BrandTitle"]:
		set_type_variation(heading, "Label")
		set_font("font", heading, BOLD)
		set_font_size("font_size", heading, 18 if heading != "BrandTitle" else 26)
	set_color("font_color", "BrandTitle", text)
	var app: StyleBoxFlat = _flat(background, 20, 96, 20, 20)
	set_type_variation("AppPanel", "PanelContainer")
	set_stylebox("panel", "AppPanel", app)
	set_stylebox("panel", "TabContainer", _flat(Color.TRANSPARENT, 0, 0, 0, 0))
	var surface: StyleBox = _metal(face, high if light else high.darkened(0.2), steel, shadow, 12, 0, Vector4(16, 16, 16, 16))
	surface.set("borderless", true)
	set_stylebox("surface", "Industrial", surface)
	set_stylebox("panel", "PanelContainer", surface)
	set_stylebox("header", "Industrial", _metal(face.darkened(0.2), high, steel.darkened(0.2), shadow, 10, 0, Vector4.ZERO))
	var normal: StyleBox = _metal(face, high, steel, shadow, 9, 3, Vector4(16, 12, 16, 12))
	var hover: StyleBox = _metal(face.lightened(0.1), high.lightened(0.15), steel.lightened(0.2), shadow, 9, 3, Vector4(16, 12, 16, 12))
	var pressed: StyleBox = _metal(face.darkened(0.22), face, steel, shadow, 9, 0, Vector4(16, 14, 16, 10))
	var disabled: StyleBox = _metal(face, face, steel.darkened(0.35), shadow, 9, 1, Vector4(16, 12, 16, 12))
	var focus: StyleBoxFlat = _flat(Color.TRANSPARENT, 0, 0, 0, 0)
	focus.set_border_width_all(2)
	focus.border_color = Color("ebcf76") if not light else Color("725514")
	focus.set_corner_radius_all(8)
	focus.corner_detail = 1
	for control: String in ["Button", "OptionButton", "MenuButton", "CheckButton"]:
		set_stylebox("normal", control, normal)
		set_stylebox("hover", control, hover)
		set_stylebox("pressed", control, pressed)
		set_stylebox("hover_pressed", control, pressed)
		set_stylebox("disabled", control, disabled)
		set_stylebox("focus", control, focus)
		set_color("font_color", control, text)
		set_color("font_hover_color", control, text)
		set_color("font_pressed_color", control, text)
		set_color("font_hover_pressed_color", control, text)
		set_color("font_disabled_color", control, muted)
	set_constant("arrow_margin", "OptionButton", 12)
	set_stylebox("separator", "HSeparator", _flat(steel.darkened(0.4), 0, 1, 0, 1))
	set_type_variation("NavButton", "Button")
	var nav: StyleBox = _metal(face, face.lightened(0.06), steel.darkened(0.25), shadow, 7, 2, Vector4(30, 10, 12, 10))
	nav.set("ribs", true)
	var nav_hover: StyleBox = _metal(face.lightened(0.1), high, steel.lightened(0.2), shadow, 7, 2, Vector4(30, 10, 12, 10))
	nav_hover.set("ribs", true)
	var selected: StyleBox = _metal(Color("22251d") if not light else Color("e5dbaf"), face, Color("c9b15c"), shadow, 7, 0, Vector4(30, 10, 12, 10))
	selected.set("ribs", true)
	selected.set("indicator", Color("f1cb50"))
	set_stylebox("normal", "NavButton", nav)
	set_stylebox("hover", "NavButton", nav_hover)
	set_stylebox("pressed", "NavButton", selected)
	set_stylebox("hover_pressed", "NavButton", selected)
	set_color("font_pressed_color", "NavButton", Color("ffe390") if not light else Color("4d3c0a"))
	set_color("font_hover_pressed_color", "NavButton", Color("ffe390") if not light else Color("4d3c0a"))
	set_type_variation("PowerButton", "Button")
	set_font("font", "PowerButton", BOLD)
	set_font_size("font_size", "PowerButton", 20)
	var red: StyleBox = _metal(Color("ed293a"), Color("ff5367"), Color("ff8290"), Color("53141c"), 18, 7, Vector4(22, 20, 22, 20))
	var red_hover: StyleBox = _metal(Color("f33c49"), Color("ff6978"), Color("ffacb4"), Color("53141c"), 18, 7, Vector4(22, 20, 22, 20))
	var green: StyleBox = _metal(Color("28755b"), Color("49a583"), Color("83c6a7"), Color("132e23"), 18, 2, Vector4(22, 22, 22, 18))
	set_stylebox("normal", "PowerButton", red)
	set_stylebox("hover", "PowerButton", red_hover)
	set_stylebox("disabled", "PowerButton", red)
	set_stylebox("pressed", "PowerButton", green)
	set_stylebox("hover_pressed", "PowerButton", green)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color"]:
		set_color(state, "PowerButton", Color.WHITE)
	var well: StyleBox = _metal(face.darkened(0.32), face, steel.darkened(0.2), shadow, 7, 0, Vector4(12, 12, 12, 12))
	well.set("recessed", true)
	for control: String in ["LineEdit", "TextEdit", "PopupMenu"]:
		set_stylebox("normal" if control != "PopupMenu" else "panel", control, well)
		set_stylebox("focus", control, focus)
		set_color("font_color", control, text)
		set_color("font_placeholder_color", control, muted)
	set_color("background_color", "TextEdit", Color.TRANSPARENT)
	set_stylebox("read_only", "TextEdit", well)
	set_color("font_readonly_color", "TextEdit", text)
	set_color("font_color", "LinkButton", text)
	set_color("font_hover_color", "LinkButton", Color("bda357") if light else Color("f1cb50"))
	set_stylebox("hover", "PopupMenu", selected)
	var toggle_space: ImageTexture = ImageTexture.create_from_image(Image.create(64, 30, false, Image.FORMAT_RGBA8))
	for icon: String in ["checked", "unchecked", "checked_disabled", "unchecked_disabled", "checked_mirrored", "unchecked_mirrored"]:
		set_icon(icon, "CheckButton", toggle_space)
	var toggle_empty: StyleBoxEmpty = StyleBoxEmpty.new()
	_margins(toggle_empty, Vector4(0, 4, 0, 4))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		set_stylebox(state, "CheckButton", toggle_empty)
	set_stylebox("switch_track", "Industrial", _metal(face.darkened(0.5), face.darkened(0.5), steel.darkened(0.3), shadow, 8, 0, Vector4.ZERO))
	set_stylebox("switch_off", "Industrial", _metal(face, high, steel, shadow, 5, 1, Vector4.ZERO))
	set_stylebox("switch_on", "Industrial", _metal(Color("958043"), Color("d1b65b"), Color("e3cd80"), shadow, 5, 1, Vector4.ZERO))
	set_stylebox("scroll", "VScrollBar", _flat(face.darkened(0.4), 2, 2, 2, 2))
	set_stylebox("grabber", "VScrollBar", _flat(steel, 3, 12, 3, 12))
	set_stylebox("grabber_highlight", "VScrollBar", _flat(steel.lightened(0.2), 3, 12, 3, 12))
	set_stylebox("grabber_pressed", "VScrollBar", _flat(steel.lightened(0.3), 3, 12, 3, 12))


func _flat(color: Color, left: float, top: float, right: float, bottom: float) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = color
	_margins(style, Vector4(left, top, right, bottom))
	return style


func _metal(face: Color, high: Color, rim: Color, shadow: Color, cut: float, depth: float, margins: Vector4) -> StyleBox:
	var style: StyleBox = METAL.new() as StyleBox
	style.set("face", face)
	style.set("highlight", high)
	style.set("rim", rim)
	style.set("shadow", shadow)
	style.set("cut", cut)
	style.set("depth", depth)
	_margins(style, margins)
	return style


func _margins(style: StyleBox, margins: Vector4) -> void:
	style.content_margin_left = margins.x
	style.content_margin_top = margins.y
	style.content_margin_right = margins.z
	style.content_margin_bottom = margins.w
