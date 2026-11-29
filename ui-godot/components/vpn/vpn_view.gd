class_name VpnView extends Resource

# --- Exports ---

@export var profiles: Array[ProfileInfo] = []
@export var snapshot: ConnectionSnapshot = ConnectionSnapshot.new()
@export var logs: Array[String] = []

# --- Public ---

static func from_wire(data: Dictionary) -> VpnView:
	var result: VpnView = VpnView.new()
	for entry: Dictionary in data["profiles"]:
		result.profiles.append(ProfileInfo.from_wire(entry))
	result.snapshot = ConnectionSnapshot.from_wire(data["snapshot"])
	for entry: Dictionary in data["logs"]:
		result.logs.append("%s  %s  %s" % [entry["time"], entry["level"].to_upper(), entry["message"]])
	return result
