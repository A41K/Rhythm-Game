class_name InputConfig
extends RefCounted

const SAVE_PATH: String = "user://controls.cfg"

const ACTIONS: Array = [
	["move_up", "Move up", "explore", [KEY_W, KEY_UP]],
	["move_down", "Move down", "explore", [KEY_S, KEY_DOWN]],
	["move_left", "Move left", "explore", [KEY_A, KEY_LEFT]],
	["move_right", "Move right", "explore", [KEY_D, KEY_RIGHT]],
	["lane_0", "Left lane (red)", "fight", [KEY_LEFT, KEY_D]],
	["lane_1", "Down lane (green)", "fight", [KEY_DOWN, KEY_F]],
	["lane_2", "Up lane (blue)", "fight", [KEY_UP, KEY_J]],
	["lane_3", "Right lane (purple)", "fight", [KEY_RIGHT, KEY_K]],
	["heal", "Heal prompt", "fight", [KEY_SPACE, 0]],
]
const GROUP_TITLES: Dictionary = {"explore": "While exploring", "fight": "In a fight"}

static var bindings: Dictionary = {}
static var _ready_done: bool = false


static func setup() -> void:
	if _ready_done:
		return
	_ready_done = true
	_set_defaults()
	_load()
	_apply()


static func get_key(action: String, slot: int) -> int:
	setup()
	return int(bindings[action][slot])

static func rebind(action: String, slot: int, key: int) -> String:
	setup()
	var group: String = _group_of(action)
	var old: int = int(bindings[action][slot])
	var notice: String = ""
	for entry: Array in ACTIONS:
		var other: String = entry[0]
		if entry[2] != group:
			continue
		for s in 2:
			if other == action and s == slot:
				continue
			if int(bindings[other][s]) == key:
				bindings[other][s] = old
				notice = "Swapped with \"%s\"" % entry[1]
	bindings[action][slot] = key
	_apply()
	_save()
	return notice


static func clear(action: String, slot: int) -> void:
	setup()
	bindings[action][slot] = 0
	_apply()
	_save()


static func reset_defaults() -> void:
	setup()
	_set_defaults()
	_apply()
	_save()


static func key_name(code: int) -> String:
	if code <= 0:
		return "-"
	var shown: Key = code as Key
	if DisplayServer.get_name() != "headless" and not OS.has_feature("web"):
		var mapped: Key = DisplayServer.keyboard_get_keycode_from_physical(shown)
		if mapped != KEY_NONE:
			shown = mapped
	return OS.get_keycode_string(shown)

static func _group_of(action: String) -> String:
	for entry: Array in ACTIONS:
		if entry[0] == action:
			return entry[2]
	return ""


static func _set_defaults() -> void:
	bindings = {}
	for entry: Array in ACTIONS:
		bindings[entry[0]] = (entry[3] as Array).duplicate()


static func _apply() -> void:
	for entry: Array in ACTIONS:
		var id: String = entry[0]
		if InputMap.has_action(id):
			InputMap.action_erase_events(id)
		else:
			InputMap.add_action(id)
		for code in bindings[id]:
			if int(code) > 0:
				var ev: InputEventKey = InputEventKey.new()
				ev.physical_keycode = int(code) as Key
				InputMap.action_add_event(id, ev)


static func _save() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	for id: String in bindings:
		cfg.set_value("keys", id, bindings[id])
	cfg.save(SAVE_PATH)


static func _load() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	for id: String in bindings:
		var saved: Variant = cfg.get_value("keys", id, null)
		if saved is Array and (saved as Array).size() == 2:
			bindings[id] = [int(saved[0]), int(saved[1])]
