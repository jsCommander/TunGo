extends SceneTree
## Render the approved mascot with its real pupil shaders, without animation.
## Run graphically with --path . --script scripts/art/export_frog_icons.gd -- --test-profile.

# --- Constants ---

const MASCOT: PackedScene = preload("res://components/ui/mascot/ui_frog_mascot.tscn")
const OUTPUT: String = "res://temp/ui-review/frog-icons"

# --- Lifecycle ---

func _initialize() -> void:
	_export.call_deferred()

# --- Private ---

func _export() -> void:
	if not OS.get_cmdline_user_args().has("--test-profile"):
		push_error("Icon export requires --test-profile.")
		quit(1)
		return
	var folder: String = ProjectSettings.globalize_path(OUTPUT)
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		push_error("Cannot create icon output directory.")
		quit(1)
		return
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(512, 416)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var mascot: FrogMascot = MASCOT.instantiate() as FrogMascot
	viewport.add_child(mascot)
	mascot.size = Vector2(512, 416)
	mascot.tracking_enabled = false
	mascot.set_process(false)
	mascot.mood_effects.hide()
	var states: Array[Constants.ConnectionState] = [
		Constants.ConnectionState.DISCONNECTED,
		Constants.ConnectionState.CONNECTED,
		Constants.ConnectionState.ERROR,
	]
	var names: Array[String] = ["sleep", "chill", "grumpy"]
	for index: int in states.size():
		mascot.present(states[index])
		await process_frame
		await RenderingServer.frame_post_draw
		var image: Image = viewport.get_texture().get_image()
		if image.save_png(folder.path_join(names[index] + ".png")) != OK:
			push_error("Cannot save mascot icon: " + names[index])
			quit(1)
			return
	viewport.queue_free()
	await process_frame
	quit()
