extends BaseSignalBus

# --- Signals ---

signal connection_requested(profile_id: String)
signal disconnection_requested
signal profile_file_requested(path: String, profile_name: String)
signal profile_import_requested(content: String, profile_name: String)
signal profile_delete_requested(profile_id: String)
signal vpn_changed(view: VpnView)
signal operation_finished(message: String)

# --- Lifecycle ---

func _ready() -> void:
	# Import requests contain secrets. Never enable reflective payload tracing.
	is_debug_mode = false
	super._ready()
