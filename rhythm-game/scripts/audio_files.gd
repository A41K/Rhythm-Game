class_name AudioFiles
extends RefCounted

static func find(path: String) -> String:
	if ResourceLoader.exists(path):
		return path
	var parts: PackedStringArray = path.trim_prefix("res://").split("/")
	var current: String = "res://"
	for part: String in parts:
		var hit: String = _match_child(current, part)
		if hit == "":
			return ""
		current = current.path_join(hit)
	return current if ResourceLoader.exists(current) else ""

static func find_dir(path: String) -> String:
	var current: String = "res://"
	for part: String in path.trim_prefix("res://").split("/"):
		if part == "":
			continue
		var hit: String = _match_child(current, part)
		if hit == "":
			return ""
		current = current.path_join(hit)
	return current

static func list_audio(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var dir: String = find_dir(dir_path)
	if dir == "":
		return out
	for f: String in ResourceLoader.list_directory(dir):
		var file_name: String = f.trim_suffix(".import").trim_suffix(".remap")
		if file_name.get_extension().to_lower() not in ["ogg", "mp3"]:
			continue
		var p: String = dir.path_join(file_name)
		if not out.has(p) and ResourceLoader.exists(p):
			out.append(p)
	out.sort()
	return out


static func _match_child(dir: String, wanted: String) -> String:
	var lower: String = wanted.to_lower()
	for f: String in ResourceLoader.list_directory(dir):
		var n: String = f.trim_suffix("/").trim_suffix(".import").trim_suffix(".remap")
		if n.to_lower() == lower:
			return n
	return ""
