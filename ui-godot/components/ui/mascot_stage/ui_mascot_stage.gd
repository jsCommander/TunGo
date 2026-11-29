class_name MascotStage extends Control

# --- Signals ---

signal petted

# --- @onready ---

@onready var mascot: FrogMascot = %Mascot

# --- Lifecycle ---

func _ready() -> void:
	resized.connect(_on_resized)
	mascot.petted.connect(_on_mascot_petted)
	_on_resized()

# --- Handlers ---

func _on_resized() -> void:
	var aspect: float = 512.0 / 416.0
	var height: float = clampf(minf(size.y, size.x * 0.62 / aspect), custom_minimum_size.y, Constants.MASCOT_MAX_HEIGHT)
	mascot.size = Vector2(height * aspect, height)
	mascot.position = (size - mascot.size) / 2.0


func _on_mascot_petted() -> void:
	petted.emit()
