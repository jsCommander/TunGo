class_name FrogEye extends Control

# --- @onready ---

@onready var white: TextureRect = %White
@onready var pupil: TextureRect = %Pupil

# --- State ---

var gaze: Vector2 = Vector2.ZERO
var _home: Vector2 = Vector2(0.55, 0.52)

# --- Public ---

func configure(image: Texture2D, mask: Texture2D, rect: Rect2, home: Vector2) -> void:
	position = rect.position
	size = rect.size
	white.texture = image
	_home = home
	var shader: ShaderMaterial = pupil.material as ShaderMaterial
	shader.set_shader_parameter("eye_mask", mask)
	set_gaze(Vector2.ZERO)


func set_gaze(direction: Vector2) -> void:
	gaze = direction.limit_length(1.0)
	var shader: ShaderMaterial = pupil.material as ShaderMaterial
	shader.set_shader_parameter("pupil_center", _home + gaze * Vector2(0.18, 0.12))


func set_error(active: bool) -> void:
	var shader: ShaderMaterial = white.material as ShaderMaterial
	shader.set_shader_parameter("error_amount", 1.0 if active else 0.0)
