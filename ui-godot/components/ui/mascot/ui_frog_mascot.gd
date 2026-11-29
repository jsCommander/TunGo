class_name FrogMascot extends Control

# --- Constants ---

const NEUTRAL: Texture2D = preload("res://assets/application/mascot/neutral.png")
const HAPPY: Texture2D = preload("res://assets/application/mascot/happy.png")
const SLEEP: Texture2D = preload("res://assets/application/mascot/sleep.png")
const NEUTRAL_LEFT: Texture2D = preload("res://assets/application/mascot/neutral_left.png")
const NEUTRAL_RIGHT: Texture2D = preload("res://assets/application/mascot/neutral_right.png")
const NEUTRAL_LEFT_MASK: Texture2D = preload("res://assets/application/mascot/neutral_left_mask.png")
const NEUTRAL_RIGHT_MASK: Texture2D = preload("res://assets/application/mascot/neutral_right_mask.png")
const HAPPY_LEFT: Texture2D = preload("res://assets/application/mascot/happy_left.png")
const HAPPY_RIGHT: Texture2D = preload("res://assets/application/mascot/happy_right.png")
const HAPPY_LEFT_MASK: Texture2D = preload("res://assets/application/mascot/happy_left_mask.png")
const HAPPY_RIGHT_MASK: Texture2D = preload("res://assets/application/mascot/happy_right_mask.png")

# --- Signals ---

signal petted

# --- @onready ---

@onready var rig: Node2D = %Rig
@onready var body: Sprite2D = %Body
@onready var left_eye: FrogEye = %LeftEye
@onready var right_eye: FrogEye = %RightEye

# --- State ---

var connection_state: Constants.ConnectionState = Constants.ConnectionState.DISCONNECTED
var expression: StringName = &"sleep"
var tracking_enabled: bool = true
var gaze_target: Vector2 = Vector2.ZERO
var _has_target: bool = false
var _gaze: Vector2 = Vector2.ZERO
var _time: float = 0.0
var _peek_until: float = 0.0
var _squash: float = 0.0
var _pet_tween: Tween

# --- Lifecycle ---

func _ready() -> void:
	resized.connect(_on_resized)
	gui_input.connect(_on_gui_input)
	get_window().focus_exited.connect(_on_focus_exited)
	_apply_expression()
	_layout_rig()


func _input(event: InputEvent) -> void:
	if not tracking_enabled or not is_visible_in_tree():
		return
	if event is InputEventMouseMotion:
		look_at_point((event as InputEventMouseMotion).position)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		look_at_point((event as InputEventMouseButton).position)
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		look_at_point((event as InputEventScreenTouch).position)
	elif event is InputEventKey and event.is_pressed():
		var focused: Control = get_viewport().gui_get_focus_owner()
		if is_instance_valid(focused):
			look_at_point(focused.get_global_rect().get_center())


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_time += delta
	var sleeping: bool = connection_state == Constants.ConnectionState.DISCONNECTED and _time >= _peek_until
	if sleeping != (expression == &"sleep"):
		_apply_expression()
	var direction: Vector2 = Vector2.ZERO
	if _has_target and tracking_enabled:
		direction = (gaze_target - get_global_rect().get_center()) / 180.0
	_gaze = _gaze.lerp(direction.limit_length(1.0), 1.0 - exp(-delta * 12.0))
	left_eye.set_gaze(_gaze)
	right_eye.set_gaze(_gaze)
	_layout_rig()

# --- Handlers ---

func _on_resized() -> void:
	_layout_rig()


func _on_focus_exited() -> void:
	_has_target = false


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var click: InputEventMouseButton = event as InputEventMouseButton
		if click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			pet()
			accept_event()
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		pet()
		accept_event()
	elif event.is_action_pressed("ui_accept"):
		pet()
		accept_event()

# --- Public ---

func present(state: Constants.ConnectionState) -> void:
	if connection_state == state and is_node_ready():
		return
	connection_state = state
	if is_node_ready():
		_apply_expression()


func look_at_point(point: Vector2) -> void:
	gaze_target = point
	_has_target = true


func pet() -> void:
	_peek_until = _time + 1.4
	_apply_expression()
	if is_instance_valid(_pet_tween):
		_pet_tween.kill()
	_pet_tween = create_tween()
	_pet_tween.tween_property(self, "_squash", 1.0, 0.09).set_trans(Tween.TRANS_QUAD)
	_pet_tween.tween_property(self, "_squash", -0.35, 0.12)
	_pet_tween.tween_property(self, "_squash", 0.0, 0.18)
	petted.emit()

# --- Private ---

func _apply_expression() -> void:
	var sleeping: bool = connection_state == Constants.ConnectionState.DISCONNECTED and _time >= _peek_until
	var happy: bool = connection_state == Constants.ConnectionState.CONNECTED
	expression = &"sleep" if sleeping else (&"happy" if happy else (&"error" if connection_state == Constants.ConnectionState.ERROR else &"checking"))
	body.texture = SLEEP if sleeping else (HAPPY if happy else NEUTRAL)
	left_eye.visible = not sleeping
	right_eye.visible = not sleeping
	if happy:
		left_eye.configure(HAPPY_LEFT, HAPPY_LEFT_MASK, Rect2(120, 130, 153, 103), Vector2(0.5455, 0.519))
		right_eye.configure(HAPPY_RIGHT, HAPPY_RIGHT_MASK, Rect2(297, 92, 144, 99), Vector2(0.557, 0.5066))
	else:
		left_eye.configure(NEUTRAL_LEFT, NEUTRAL_LEFT_MASK, Rect2(125, 130, 154, 104), Vector2(0.5471, 0.5199))
		right_eye.configure(NEUTRAL_RIGHT, NEUTRAL_RIGHT_MASK, Rect2(302, 89, 143, 101), Vector2(0.5618, 0.5161))
	var error: bool = connection_state == Constants.ConnectionState.ERROR
	(body.material as ShaderMaterial).set_shader_parameter("error_amount", 1.0 if error else 0.0)
	left_eye.set_error(error)
	right_eye.set_error(error)
	tooltip_text = "Лягуха · " + Constants.STATES[connection_state]


func _layout_rig() -> void:
	var factor: float = minf(size.x / 512.0, size.y / 416.0)
	var breath: float = sin(_time * (1.4 if expression == &"sleep" else 2.0)) * 0.006
	rig.scale = Vector2(factor * (1.0 + _squash * 0.12), factor * (1.0 - _squash * 0.10 + breath))
	rig.position = Vector2((size.x - 512.0 * rig.scale.x) / 2.0, size.y - 416.0 * rig.scale.y)
