class_name LogFilter extends RefCounted

# --- Public ---

static func render(lines: Array[String], search: String, level: String = "") -> String:
	var query: String = search.to_lower()
	var result: PackedStringArray = []
	for line: String in lines:
		if not query.is_empty() and not line.to_lower().contains(query):
			continue
		if not level.is_empty() and not line.contains("  " + level + "  "):
			continue
		result.append(line)
	return "\n".join(result)
