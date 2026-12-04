extends Node2D

const DEFAULT_COLS: int = 13
const DEFAULT_ROWS: int = 7
const MIN_CELLS: int = 3
const MAX_CELLS: int = 60
const TILE: float = 80.0
const VIEW_SIZE: Vector2 = Vector2(1152, 648)
const CAM_MARGIN: Vector2 = Vector2(56, 44)
const CAM_SMOOTH: float = 14.0
const ENGAGE_RANGE: float = 75.0
const ENGAGE_COOLDOWN: float = 1.2
const SYNC_PHYSICS_TO_REFRESH: bool = true 
const DAMAGE_TO_ENEMY: Dictionary = {"Perfect": 6.0, "Good": 4.0, "Bad": 2.0}
const MISS_DAMAGE_TO_PLAYER: float = 10.0
const PIXEL_ART: bool = true
const DOOR_DEPTH: float = 40.0 
const DOOR_ENTRY_OFFSET: float = 100.0 
const DEFAULT_BG: String = "res://assets/"
const FLOOR_LAYER_DIR: String = "res://music/layers"  
const FLOOR_BARS: int = 16  
const ALERT_SOUND: String = "res://music/alert.ogg"  
const ALERT_DB: float = 0.0
const ALERT_TIME: float = 0.6 
const HUD_FONT: Font = preload("res://assets/BitcountGridDouble-VariableFont_CRSV,ELSH,ELXP,slnt,wght.ttf")
const BANNER_Y: float = 96.0
const BANNER_SIZE: int = 40
const DEFAULT_ROCK: String = "res://assets/sprites/rock.png"
const DEFAULT_DOOR_OPEN: String = "res://assets/sprites/door_open.png"
const DEFAULT_DOOR_CLOSED: String = "res://assets/sprites/door_closed.png"
const DIRS: Dictionary = {
	"top": Vector2i(0, -1), "bottom": Vector2i(0, 1), "left": Vector2i(-1, 0), "right": Vector2i(1, 0),
}
const DEFAULT_ROOM: Dictionary = {
	"name": "Default room",
	"layout": [
		".............",
		".............",
		".............",
		".............",
		".............",
		".............",
		".............",
	],
	"enemies": {"a": {}},
}

@export_file("*.json") var start_room: String = "res://rooms/start.json"
@export_dir var pool_dir: String = "res://rooms/pool"
@export var rooms_per_floor: int = 8
@export_dir var boss_dir: String = "res://rooms/boss"
@export_file("*.ogg", "*.wav", "*.mp3") var room_music: String = "res://music/room_ambient.ogg" 

var path_to: Callable = Callable()
var random_point: Callable = Callable()

static var floor_map: Dictionary = {}  
static var cleared_rooms: Dictionary = {}  
static var visited_rooms: Dictionary = {}  
static var current_cell: Vector2i = Vector2i.ZERO
static var entered_from: String = ""  
static var saved_hp: float = -1.0
static var saved_max_hp: float = -1.0  
static var boss_cell: Vector2i = Vector2i(9999, 9999)
static var last_boss: String = ""
static var floor_number: int = 1
static var perk_damage_mult: float = 1.0  

const Player = preload("res://scripts/player.gd")
var player: Player
var battle: RhythmBattle
var enemies: Array[Enemy] = []
var active_enemy: Enemy = null
var fighting: bool = false
var engage_cooldown: float = 0.0
var room_cleared: bool = false
var is_boss_room: bool = false
var fight_token: int = 0 
var alert_timer: float = 0.0
var alert_enemy: Enemy = null
var last_reward_text: String = ""
var leaving: bool = false
var state_text: String = ""
var banner_text: String = ""
var banner_timer: float = 0.0
var popups: Array[Dictionary] = []

var room_path: String = ""
var room_data: Dictionary = {}
var doors: Dictionary = {}  
var astar: AStarGrid2D = null
var rocks: Array[Vector2i] = []
var spawns: Array[Dictionary] = []  
var player_start: Vector2 = Vector2.ZERO

var cols: int = DEFAULT_COLS
var rows: int = DEFAULT_ROWS
var room_rect: Rect2 = Rect2(56, 44, 1040, 560)
var camera: Camera2D = null
var cam_pos: Vector2 = Vector2.ZERO
var hud: HudCanvas = null
var pause_menu: PauseMenu = null

var bg: Texture2D = null
var floor_tex: Texture2D = null
var rock_tex: Texture2D = null
var door_open_tex: Texture2D = null
var door_closed_tex: Texture2D = null
var floor_color: Color = Color("28282B")
var border_color: Color = Color("212121")
var hp_fill: float = 1.0
var hp_trail: float = 1.0


class HudCanvas extends Node2D:
	var draw_fn: Callable = Callable()

	func _draw() -> void:
		if draw_fn.is_valid():
			draw_fn.call(self)


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("212121"))
	if SYNC_PHYSICS_TO_REFRESH:
		var hz: float = DisplayServer.screen_get_refresh_rate()
		if hz > 0.0:
			Engine.physics_ticks_per_second = clampi(roundi(hz), 60, 240)
	if PIXEL_ART:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	if floor_map.is_empty():
		_generate_floor()
	room_path = floor_map[current_cell]
	is_boss_room = current_cell == boss_cell
	visited_rooms[current_cell] = true
	room_data = _load_room(room_path)
	_resolve_size()
	doors.clear()
	for side: String in DIRS:
		if floor_map.has(current_cell + (DIRS[side] as Vector2i)):
			doors[side] = true
	_parse_layout()
	_build_nav()
	_load_textures()
	_start_floor_music()
	Conductor.layer_out()  
	room_cleared = cleared_rooms.has(current_cell)

	_build_walls()
	_build_rocks()
	_spawn_player()
	_spawn_enemies()
	if is_boss_room and not room_cleared:
		for e in enemies:
			if e is Boss:
				banner_text = (e as Boss).intro_text()
				banner_timer = 3.0
				engage_cooldown = 2.5  

	_setup_camera()
	_setup_hud()

	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	battle = RhythmBattle.new()
	layer.add_child(battle)
	if PIXEL_ART:
		battle.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	battle.note_judged.connect(_on_note_judged)
	battle.qte_succeeded.connect(_on_qte_succeeded)
	battle.death_note_hit.connect(_on_death_note_hit)
	battle.chart_finished.connect(_on_chart_finished)
	player.died.connect(_on_player_died)

func _scan_pool() -> Array:
	var out: Array = []
	var dir: DirAccess = DirAccess.open(pool_dir)
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".json"):
				out.append(pool_dir.path_join(f))
	out.sort()
	if out.is_empty():
		push_warning("No room templates found in '%s', using the default room." % pool_dir)
		out.append("")
	return out


func _scan_json(dir_path: String) -> Array:
	var out: Array = []
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".json"):
				out.append(dir_path.path_join(f))
	out.sort()
	return out

func _add_boss_room() -> void:
	boss_cell = Vector2i(9999, 9999)
	var templates: Array = _scan_json(boss_dir)
	if templates.is_empty():
		push_warning("No boss rooms found in '%s', this floor has no boss." % boss_dir)
		return
	var dist: Dictionary = _distances()
	var cands: Array = []
	var max_d: int = 0
	for cell: Vector2i in floor_map:
		for side: String in DIRS:
			var n: Vector2i = cell + (DIRS[side] as Vector2i)
			if floor_map.has(n) or _neighbor_count(n) != 1:
				continue 
			var d: int = dist[cell]
			cands.append([n, d])
			max_d = maxi(max_d, d)
	if cands.is_empty():
		return
	var far: Array = cands.filter(func(c: Array) -> bool: return int(c[1]) >= max_d - 1)
	boss_cell = (far.pick_random() as Array)[0]
	var choices: Array = templates.duplicate()
	if choices.size() > 1:
		choices.erase(last_boss)
	last_boss = str(choices.pick_random())
	floor_map[boss_cell] = last_boss


func _distances() -> Dictionary:
	var dist: Dictionary = {Vector2i.ZERO: 0}
	var queue: Array = [Vector2i.ZERO]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		for side: String in DIRS:
			var n: Vector2i = c + (DIRS[side] as Vector2i)
			if floor_map.has(n) and not dist.has(n):
				dist[n] = int(dist[c]) + 1
				queue.append(n)
	return dist


func _generate_floor() -> void:
	floor_map = {}
	cleared_rooms = {}
	visited_rooms = {}
	current_cell = Vector2i.ZERO
	entered_from = ""
	floor_map[Vector2i.ZERO] = start_room
	var pool: Array = _scan_pool()
	var bag: Array = []
	var tries: int = 0
	var target_rooms: int = mini(rooms_per_floor + floor_number - 1, 16)
	while floor_map.size() < target_rooms and tries < 1000:
		tries += 1
		var from: Vector2i = floor_map.keys().pick_random()
		var cell: Vector2i = from + (DIRS.values().pick_random() as Vector2i)
		if floor_map.has(cell) or _neighbor_count(cell) > 1:
			continue 
		if bag.is_empty():
			bag = pool.duplicate()  
			bag.shuffle()
		floor_map[cell] = bag.pop_back()
	_add_boss_room()


func _neighbor_count(cell: Vector2i) -> int:
	var n: int = 0
	for side: String in DIRS:
		if floor_map.has(cell + (DIRS[side] as Vector2i)):
			n += 1
	return n

func _build_nav() -> void:
	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, cols, rows)
	astar.cell_size = Vector2(TILE, TILE)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	for cell in rocks:
		astar.set_point_solid(cell, true)


func _world_to_cell(p: Vector2) -> Vector2i:
	var c: Vector2i = Vector2i(((p - room_rect.position) / TILE).floor())
	return Vector2i(clampi(c.x, 0, cols - 1), clampi(c.y, 0, rows - 1))


func _nav_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	var a: Vector2i = _world_to_cell(from)
	var b: Vector2i = _world_to_cell(to)
	if astar.is_point_solid(a) or astar.is_point_solid(b):
		out.append(to)
		return out
	var ids: Array = astar.get_id_path(a, b)
	for i in range(1, ids.size()):
		out.append(_cell_center(ids[i]))
	if out.is_empty():
		out.append(to)
	else:
		out[out.size() - 1] = to
	return out


func _nav_random_point(near: Vector2, radius: float) -> Vector2:
	for i in 12:
		var p: Vector2 = near + Vector2.from_angle(randf() * TAU) * randf_range(radius * 0.4, radius)
		p.x = clampf(p.x, room_rect.position.x + 40.0, room_rect.end.x - 40.0)
		p.y = clampf(p.y, room_rect.position.y + 40.0, room_rect.end.y - 40.0)
		if not astar.is_point_solid(_world_to_cell(p)):
			return p
	return near


func _load_room(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("Room '%s' not found, using the default room." % path)
		return DEFAULT_ROOM.duplicate(true)
	var data: Variant = JSON.parse_string(file.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("Room '%s' is not valid JSON, using the default room." % path)
		return DEFAULT_ROOM.duplicate(true)
	return data


func _resolve_size() -> void:
	var layout: Array = room_data.get("layout", [])
	var widest: int = 0
	for line in layout:
		widest = maxi(widest, str(line).length())
	if layout.is_empty() or widest == 0:
		cols = DEFAULT_COLS
		rows = DEFAULT_ROWS
	else:
		cols = clampi(widest, MIN_CELLS, MAX_CELLS)
		rows = clampi(layout.size(), MIN_CELLS, MAX_CELLS)
	var size: Vector2 = Vector2(cols, rows) * TILE
	var pos: Vector2 = CAM_MARGIN
	if size.x + CAM_MARGIN.x * 2.0 <= VIEW_SIZE.x:
		pos.x = (VIEW_SIZE.x - size.x) * 0.5
	if size.y + CAM_MARGIN.y * 2.0 <= VIEW_SIZE.y:
		pos.y = (VIEW_SIZE.y - size.y) * 0.5
	room_rect = Rect2(pos, size)


func _camera_target() -> Vector2:
	var half: Vector2 = VIEW_SIZE * 0.5
	var lo: Vector2 = room_rect.position - CAM_MARGIN + half
	var hi: Vector2 = room_rect.end + CAM_MARGIN - half
	var out: Vector2 = room_rect.get_center()
	if player == null:
		return out
	for axis in 2:
		if lo[axis] < hi[axis]:
			out[axis] = clampf(player.position[axis], lo[axis], hi[axis])
	return out


func _setup_camera() -> void:
	camera = Camera2D.new()
	add_child(camera)
	cam_pos = _camera_target()
	camera.position = cam_pos.round()
	camera.make_current()


func _update_camera(delta: float) -> void:
	if camera == null:
		return
	cam_pos = cam_pos.lerp(_camera_target(), 1.0 - exp(-CAM_SMOOTH * delta))
	camera.position = cam_pos.round()


func _setup_hud() -> void:
	var hud_layer: CanvasLayer = CanvasLayer.new()
	hud_layer.layer = 1
	add_child(hud_layer)
	hud = HudCanvas.new()
	hud.draw_fn = _draw_hud
	hud_layer.add_child(hud)
	if player != null:
		hp_fill = clampf(player.hp / player.max_hp, 0.0, 1.0)
		hp_trail = hp_fill


func _parse_layout() -> void:
	rocks.clear()
	spawns.clear()
	player_start = _cell_center(Vector2i(1, rows / 2))
	var lines: Array = room_data.get("layout", [])
	for r in mini(lines.size(), rows):
		var line: String = str(lines[r])
		if line.length() != cols:
			push_warning("Room '%s': row %d has %d characters, the widest row has %d. Missing cells are empty floor." % [room_path, r, line.length(), cols])
		for c in mini(line.length(), cols):
			var ch: String = line[c]
			var cell: Vector2i = Vector2i(c, r)
			if ch == "#":
				if _is_door_approach(cell):
					push_warning("Room '%s': rock at %s blocks a door entrance, ignored." % [room_path, cell])
				else:
					rocks.append(cell)
			elif ch == "P":
				player_start = _cell_center(cell)
			elif ch >= "a" and ch <= "z":
				spawns.append({"cell": cell, "type": ch})


func _is_door_approach(cell: Vector2i) -> bool:
	var mid_x: bool = absf(float(cell.x) + 0.5 - float(cols) * 0.5) < 1.0
	var mid_y: bool = absf(float(cell.y) + 0.5 - float(rows) * 0.5) < 1.0
	if is_boss_room and mid_x and mid_y:
		return true
	if mid_x and (cell.y <= 1 or cell.y >= rows - 2):
		return true
	return mid_y and (cell.x <= 1 or cell.x >= cols - 2)


func _load_textures() -> void:
	bg = _tex("background", DEFAULT_BG)
	floor_tex = _tex("floor_tile", "")
	rock_tex = _tex("rock", DEFAULT_ROCK)
	door_open_tex = _tex("door_open", DEFAULT_DOOR_OPEN)
	door_closed_tex = _tex("door_closed", DEFAULT_DOOR_CLOSED)
	floor_color = Color(str(room_data.get("floor_color", "2b2d3a")))
	border_color = Color(str(room_data.get("border_color", "5b5f7a")))


func _tex(key: String, default_path: String) -> Texture2D:
	var path: String = str(room_data.get(key, default_path))
	if path != "" and ResourceLoader.exists(path):
		return load(path)
	return null


func _cell_center(cell: Vector2i) -> Vector2:
	return room_rect.position + (Vector2(cell) + Vector2(0.5, 0.5)) * TILE


func _spawn_player() -> void:
	player = Player.new()
	player.position = player_start

	if entered_from != "" and doors.has(entered_from):
		player.position = _door_entry_point(entered_from)

	add_child(player)
	
	player.visible = true
	player.modulate = Color.WHITE
	player.z_index = 100
	player.queue_redraw()

	if saved_max_hp > 0.0:
		player.max_hp = saved_max_hp
		player.hp = player.max_hp
	if saved_hp > 0.0:
		player.hp = minf(saved_hp, player.max_hp)


func _spawn_enemies() -> void:
	if room_cleared:
		return
	for s in spawns:
		_spawn_enemy(s["type"], _cell_center(s["cell"]))
	if enemies.is_empty():
		room_cleared = true
		cleared_rooms[current_cell] = true


func _spawn_enemy(type_key: String, pos: Vector2) -> Enemy:
	var defs: Dictionary = room_data.get("enemies", {})
	var enemy: Enemy = _make_enemy(defs.get(type_key, {}), type_key)
	enemy.position = pos
	enemy.target = player
	enemy.path_to = _nav_path
	enemy.random_point = _nav_random_point
	add_child(enemy)
	enemy.died.connect(_on_enemy_died.bind(enemy))
	if enemy is Boss:
		(enemy as Boss).phase_changed.connect(_on_boss_phase.bind(enemy))
	enemies.append(enemy)
	return enemy


func _make_enemy(def_in: Variant, type_key: String) -> Enemy:
	var def: Dictionary = {}
	if def_in is String:
		def = {"scene": def_in}
	elif def_in is Dictionary:
		def = def_in
	else:
		push_warning("Room '%s': enemy type '%s' is not defined, using a plain Enemy." % [room_path, type_key])

	var enemy: Enemy = null
	var scene_path: String = str(def.get("scene", ""))
	if scene_path != "":
		if ResourceLoader.exists(scene_path):
			var packed: PackedScene = load(scene_path)
			enemy = packed.instantiate() as Enemy
		if enemy == null:
			push_warning("Room '%s': enemy scene '%s' missing or not an Enemy, using a plain Enemy." % [room_path, scene_path])
	if enemy == null:
		enemy = Boss.new() if def.has("boss") else Enemy.new()

	if def.has("sprite"):  
		var sprite_file: String = str(def["sprite"])
		if ResourceLoader.exists(sprite_file):
			enemy.sprite_path = sprite_file
		else:
			push_warning("Room '%s': enemy sprite '%s' not found, keeping the default." % [room_path, sprite_file])
	if def.has("color"): 
		enemy.color = Color(str(def["color"]))
	if def.has("chart"):  
		enemy.chart_path = str(def["chart"])
		enemy.random_chart = false
	if def.has("charts"):  
		enemy.chart_pool.assign(def["charts"])
	if def.has("chart_dir"):
		enemy.chart_dir = str(def["chart_dir"])
	if def.has("song"):
		enemy.song_path = str(def["song"])
	if def.has("kit"):
		enemy.kit_path = str(def["kit"])
	if def.has("kit_tags"):
		enemy.kit_tags = def["kit_tags"]
	if def.has("events"):
		enemy.chart_events = def["events"]
	if def.has("death_note_chance"):
		enemy.death_note_chance = float(def["death_note_chance"])
	if def.has("boss"):
		var boss: Boss = enemy as Boss
		if boss == null:
			push_warning("Room '%s': enemy type '%s' has a boss block but is not a Boss." % [room_path, type_key])
		else:
			var boss_def: Dictionary = def["boss"]
			for key: String in boss_def:
				var prop: String = "boss_name" if key == "name" else key
				if prop in boss:
					boss.set(prop, boss_def[key])
				else:
					push_warning("Room '%s': boss has no setting '%s'." % [room_path, key])
	var props: Dictionary = def.get("props", {})
	for prop: String in props:
		if prop in enemy:
			enemy.set(prop, props[prop])
		else:
			push_warning("Room '%s': enemy type '%s' has no property '%s'." % [room_path, type_key, prop])
	return enemy

func _door_rect(side: String) -> Rect2:
	var r: Rect2 = room_rect
	var c: Vector2 = r.get_center()
	match side:
		"top":
			return Rect2(c.x - TILE * 0.5, r.position.y, TILE, DOOR_DEPTH)
		"bottom":
			return Rect2(c.x - TILE * 0.5, r.end.y - DOOR_DEPTH, TILE, DOOR_DEPTH)
		"left":
			return Rect2(r.position.x, c.y - TILE * 0.5, DOOR_DEPTH, TILE)
		_:
			return Rect2(r.end.x - DOOR_DEPTH, c.y - TILE * 0.5, DOOR_DEPTH, TILE)


func _door_entry_point(side: String) -> Vector2:
	var r: Rect2 = room_rect
	var c: Vector2 = r.get_center()
	match side:
		"top":
			return Vector2(c.x, r.position.y + DOOR_ENTRY_OFFSET)
		"bottom":
			return Vector2(c.x, r.end.y - DOOR_ENTRY_OFFSET)
		"left":
			return Vector2(r.position.x + DOOR_ENTRY_OFFSET, c.y)
		_:
			return Vector2(r.end.x - DOOR_ENTRY_OFFSET, c.y)


func _outward(side: String) -> Vector2:
	match side:
		"top":
			return Vector2.UP
		"bottom":
			return Vector2.DOWN
		"left":
			return Vector2.LEFT
		_:
			return Vector2.RIGHT


func _opposite(side: String) -> String:
	match side:
		"top":
			return "bottom"
		"bottom":
			return "top"
		"left":
			return "right"
		_:
			return "left"


func _use_door(side: String) -> void:
	leaving = true
	saved_hp = player.hp
	current_cell += DIRS[side] as Vector2i
	entered_from = _opposite(side)
	get_tree().reload_current_scene.call_deferred()

func _physics_process(delta: float) -> void:
	engage_cooldown = maxf(0.0, engage_cooldown - delta)
	if fighting or leaving or state_text != "":
		return
	if not room_cleared:
		if engage_cooldown > 0.0:
			return
		var nearest: Enemy = null
		var best: float = ENGAGE_RANGE
		for e in enemies:
			var d: float = player.global_position.distance_to(e.global_position)
			if d < best:
				best = d
				nearest = e
		if nearest != null:
			_start_fight(nearest)
			return
	else:
		if is_boss_room and player.position.distance_to(room_rect.get_center()) < 34.0:
			_next_floor()
			return
		for side: String in doors:
			if _door_rect(side).has_point(player.position):
				_use_door(side)
				return

func _process(delta: float) -> void:
	for p in popups:
		p["pos"] = (p["pos"] as Vector2) + Vector2(0, -45.0 * delta)
		p["life"] = float(p["life"]) - delta
	popups = popups.filter(func(p: Dictionary) -> bool: return float(p["life"]) > 0.0)
	banner_timer = maxf(0.0, banner_timer - delta)
	alert_timer = maxf(0.0, alert_timer - delta)
	_update_camera(delta)
	if player != null:
		var hp_target: float = clampf(player.hp / player.max_hp, 0.0, 1.0)
		hp_fill = lerpf(hp_fill, hp_target, 1.0 - exp(-18.0 * delta))
		if hp_target < hp_trail:
			hp_trail = move_toward(hp_trail, hp_target, 0.3 * delta)
		else:
			hp_trail = hp_fill
	queue_redraw()
	if hud != null:
		hud.queue_redraw()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if state_text != "" or leaving or get_tree().paused:
			return
		get_viewport().set_input_as_handled()
		pause_menu = PauseMenu.open(self)
		pause_menu.quit_requested.connect(_on_pause_quit_requested)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		_restart_run()


func _on_pause_quit_requested() -> void:
	Conductor.stop()
	get_tree().change_scene_to_file("res://scenes/mainscene.tscn")

func _start_floor_music() -> void:
	if Conductor.floor_running:
		return
	if not ResourceLoader.exists(room_music):
		return
	Conductor.start_floor(load(room_music), _load_layers(), FLOOR_BARS)

func _load_layers() -> Array:
	var out: Array = []
	var seen: Array[String] = []
	var files: PackedStringArray = DirAccess.get_files_at(FLOOR_LAYER_DIR)
	files.sort()
	for f: String in files:
		var file_name: String = f.trim_suffix(".import").trim_suffix(".remap")
		if file_name.get_extension() not in ["ogg", "mp3"] or seen.has(file_name):
			continue
		seen.append(file_name)
		var path: String = FLOOR_LAYER_DIR.path_join(file_name)
		if ResourceLoader.exists(path):
			out.append(load(path))
	return out


func _play_alert() -> void:
	if not ResourceLoader.exists(ALERT_SOUND):
		return
	var p: AudioStreamPlayer = AudioStreamPlayer.new()
	p.stream = load(ALERT_SOUND)
	p.volume_db = ALERT_DB
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func _start_fight(e: Enemy) -> void:
	fighting = true
	active_enemy = e
	player.can_move = false
	player.face(e.global_position)
	e.engaged = true
	for other in enemies:
		if other != e:
			other.hold = true 
	fight_token += 1
	alert_enemy = e
	alert_timer = ALERT_TIME
	_play_alert()
	Conductor.layer_in()
	get_tree().create_timer(ALERT_TIME).timeout.connect(_begin_chart.bind(e, fight_token))


func _begin_chart(e: Enemy, token: int) -> void:
	if token != fight_token or not fighting or active_enemy != e or not is_instance_valid(e):
		return  
	if e.kit_path != "":
		battle.start_kit(e.kit_path, e.song_path, true, e.kit_tags)
	else:
		battle.start_chart(e.pick_chart(), e.song_path, true, e.battle_options())


func _on_note_judged(judgment: String, _lane: int) -> void:
	if not fighting or active_enemy == null:
		return
	var boss: Boss = active_enemy as Boss
	if judgment == "Miss":
		var ppos: Vector2 = player.global_position
		var miss_dmg: float = MISS_DAMAGE_TO_PLAYER
		if boss != null:
			miss_dmg = boss.damage_to_player(miss_dmg)
			var healed: float = boss.on_player_miss()
			if healed > 0.0:
				_popup("+%d" % int(healed), boss.global_position + Vector2(-10, -70), Color("b8458e"))
		_popup("-%d" % int(miss_dmg), ppos + Vector2(0, -30), Color("f9393f"))
		active_enemy.attack_toward(ppos)
		player.take_hit(miss_dmg)
	else:
		var dmg: float = DAMAGE_TO_ENEMY[judgment] * perk_damage_mult
		if boss != null:
			dmg = boss.damage_taken(dmg, judgment)
		var epos: Vector2 = active_enemy.global_position
		var col: Color = Color("fff176") if judgment == "Perfect" else Color.WHITE
		if dmg <= 0.0:
			_popup("BLOCKED", epos + Vector2(-30, -50), Color(1, 1, 1, 0.6))
		else:
			_popup("%s %d" % [judgment, int(dmg)], epos + Vector2(-24, -50), col)
		player.attack_toward(epos)
		if dmg > 0.0:
			active_enemy.take_hit(dmg)


func _on_death_note_hit(_lane: int, damage: float) -> void:
	if not fighting or active_enemy == null:
		return
	var ppos: Vector2 = player.global_position
	var dmg: float = damage if damage >= 0.0 else player.max_hp
	_popup("DEATH NOTE", ppos + Vector2(-40, -30), Color("ff2a3a"))
	active_enemy.attack_toward(ppos)
	player.take_hit(dmg)


func _on_qte_succeeded(amount: float) -> void:
	if state_text != "":
		return
	player.heal(amount)
	_popup("+%d HP" % int(amount), player.global_position + Vector2(-20, -50), Color("6bbf35"))


func _on_chart_finished() -> void:
	if fighting and active_enemy != null:
		battle.start_chart(active_enemy.pick_chart(), active_enemy.song_path, false, active_enemy.battle_options())


func _on_enemy_died(e: Enemy) -> void:
	enemies.erase(e)
	if e == active_enemy:
		fighting = false
		active_enemy = null
		battle.stop()
		player.can_move = true
		fight_token += 1
		alert_timer = 0.0
		Conductor.layer_out()
		engage_cooldown = ENGAGE_COOLDOWN
		for other in enemies:
			other.hold = false
	var boss: Boss = e as Boss
	if boss != null:
		_grant_reward(boss)
	e.queue_free()
	if enemies.is_empty():
		room_cleared = true
		cleared_rooms[current_cell] = true
		banner_text = "ROOM CLEARED"
		if is_boss_room:
			banner_text = "FLOOR CLEARED"
			if last_reward_text != "":
				banner_text += "  -  " + last_reward_text
		banner_timer = 2.5


func _grant_reward(boss: Boss) -> void:
	var r: Dictionary = boss.reward
	var amount: float = float(r.get("amount", 0.0))
	var text: String = ""
	match str(r.get("type", "")):
		"max_hp":
			player.max_hp += amount
			player.hp += amount
			saved_max_hp = player.max_hp
			text = "+%d MAX HP" % int(amount)
		"damage":
			perk_damage_mult += amount
			text = "+%d%% DAMAGE" % int(round(amount * 100.0))
		"heal":
			player.heal(player.max_hp)
			text = "FULL HEAL"
	last_reward_text = text
	banner_text = "%s DEFEATED" % boss.boss_name.to_upper()
	if text != "":
		banner_text += "  -  " + text
		_popup(text, player.global_position + Vector2(-30, -60), Color("6bbf35"))
	banner_timer = 2.5


func _on_boss_phase(_phase: int, boss: Boss) -> void:
	banner_text = boss.phase_message()
	banner_timer = 2.0
	_spawn_minions(boss)
	if fighting and active_enemy == boss and boss.restart_chart_on_phase and boss.kit_path == "":
		battle.start_chart.call_deferred(boss.pick_chart(), boss.song_path, false, boss.battle_options())


func _spawn_minions(boss: Boss) -> void:
	if boss.minion_type == "":
		return
	for i in boss.minions_per_phase:
		var pos: Vector2 = boss.global_position
		for attempt in 12:
			var p: Vector2 = _nav_random_point(boss.global_position, 260.0)
			if p.distance_to(player.global_position) > 160.0:
				pos = p
				break
		var minion: Enemy = _spawn_enemy(boss.minion_type, pos)
		minion.hold = fighting


func _next_floor() -> void:
	leaving = true
	saved_hp = player.hp
	floor_number += 1
	floor_map = {}
	get_tree().reload_current_scene.call_deferred()


func _restart_run() -> void:
	floor_map = {}
	floor_number = 1
	perk_damage_mult = 1.0
	saved_hp = -1.0
	saved_max_hp = -1.0
	last_boss = ""
	get_tree().reload_current_scene()


func _show_death_screen() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(root)

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)

	var title: Label = Label.new()
	title.text = "YOU DIED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 72)
	title.add_theme_color_override("font_color", Color("e05a6a"))
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 10)
	box.add_child(title)

	var sub: Label = Label.new()
	sub.text = "Floor %d  -  Rooms cleared: %d" % [floor_number, cleared_rooms.size()]
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 24)
	box.add_child(sub)

	var button: Button = Button.new()
	button.text = "Restart"
	button.custom_minimum_size = Vector2(200, 48)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 22)
	button.disabled = true
	button.pressed.connect(_restart_run)
	box.add_child(button)

	var hint: Label = Label.new()
	hint.text = "or press R"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 14)
	hint.modulate = Color(1, 1, 1, 0.6)
	box.add_child(hint)

	root.modulate.a = 0.0
	var tween: Tween = create_tween()
	tween.tween_property(root, "modulate:a", 1.0, 0.6)
	tween.tween_interval(0.5)
	tween.tween_callback(func() -> void:
		button.disabled = false
		button.grab_focus())


func _on_player_died() -> void:
	Conductor.layer_out()
	fight_token += 1
	alert_timer = 0.0
	fighting = false
	battle.stop()
	for e in enemies:
		e.engaged = false
		e.target = null
	active_enemy = null
	state_text = "dead"
	_show_death_screen()

func _draw() -> void:
	var font: Font = HUD_FONT
	if bg != null:
		draw_texture_rect(bg, room_rect, false)
	else:
		draw_rect(room_rect, floor_color)
		for r in rows:
			for c in cols:
				var cell_rect: Rect2 = Rect2(room_rect.position + Vector2(c, r) * TILE, Vector2(TILE, TILE))
				if floor_tex != null:
					draw_texture_rect(floor_tex, cell_rect, false)
				else:
					draw_rect(cell_rect, Color(1, 1, 1, 0.04), false, 1.0)
	draw_rect(room_rect, border_color, false, 4.0)

	for side: String in doors:
		_draw_door(side)

	for cell in rocks:
		var rect: Rect2 = Rect2(room_rect.position + Vector2(cell) * TILE, Vector2(TILE, TILE))
		if rock_tex != null:
			draw_texture_rect(rock_tex, rect, false)
		else:
			draw_rect(rect.grow(-4.0), Color("4a4d63"))
			draw_rect(rect.grow(-4.0), Color("1d1e29"), false, 3.0)
	_draw_portal(font)

	if alert_timer > 0.0 and is_instance_valid(alert_enemy):
		var hop: float = absf(sin(Time.get_ticks_msec() * 0.018)) * 8.0
		var spot: Vector2 = alert_enemy.position + Vector2(-9.0, -alert_enemy.collision_radius - 46.0 - hop)
		draw_string_outline(font, spot, "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 52, 8, Color.BLACK)
		draw_string(font, spot, "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 52, Color("ffd94a"))

	for p in popups:
		var a: float = clampf(float(p["life"]) / 0.8, 0.0, 1.0)
		draw_string(font, p["pos"], p["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(p["color"], a))

func _hud_box(c: CanvasItem, rect: Rect2, fill: Color, border: Color, radius: int) -> void:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(2 if border.a > 0.0 else 0)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	c.draw_style_box(sb, rect)


func _draw_hud(c: CanvasItem) -> void:
	if player == null:
		return
	var font: Font = HUD_FONT
	var ratio: float = clampf(player.hp / player.max_hp, 0.0, 1.0)

	var info: String = "FLOOR %d" % floor_number
	var room_name: String = str(room_data.get("name", ""))
	if room_name != "":
		info += "  ┃  " + room_name
	var left_txt: String = "CLEARED" if room_cleared else "%d LEFT" % enemies.size()
	var info_w: float = font.get_string_size(info, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var left_w: float = font.get_string_size(left_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x

	var bar_w: float = 220.0
	var panel_w: float = 14.0 + bar_w + 18.0 + info_w + 22.0 + left_w + 14.0
	var panel_x: float = (VIEW_SIZE.x - panel_w) * 0.5
	var bar: Rect2 = Rect2(panel_x + 14.0, 22, bar_w, 20)

	_hud_box(c, bar, Color(0, 0, 0, 0.55), Color(0, 0, 0, 0), 6)
	if hp_trail > hp_fill + 0.002:
		_hud_box(c, Rect2(bar.position, Vector2(bar.size.x * hp_trail, bar.size.y)), Color(1, 1, 1, 0.55), Color(0, 0, 0, 0), 6)
	var fill_col: Color = Color("e05a6a").lerp(Color("66FF00"), clampf((ratio - 0.25) / 0.5, 0.0, 1.0))
	var fill_w: float = bar.size.x * hp_fill
	if fill_w >= 4.0:
		_hud_box(c, Rect2(bar.position, Vector2(fill_w, bar.size.y)), fill_col, Color(0, 0, 0, 0), 6)
		c.draw_rect(Rect2(bar.position + Vector2(4, 3), Vector2(maxf(fill_w - 8.0, 0.0), 4)), Color(1, 1, 1, 0.22))
	_hud_box(c, bar, Color(0, 0, 0, 0), Color(1, 1, 1, 0.25), 6)

	var hp_txt: String = "%d / %d" % [int(ceil(player.hp)), int(player.max_hp)]
	var hp_pos: Vector2 = Vector2(bar.position.x, bar.position.y + 15.0)
	c.draw_string_outline(font, hp_pos, hp_txt, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, 13, 4, Color(0, 0, 0, 0.9))
	c.draw_string(font, hp_pos, hp_txt, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, 13, Color.WHITE)

	var x: float = bar.end.x + 18.0
	c.draw_string(font, Vector2(x, 37), info, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.85, 0.88, 1.0))
	x += info_w + 11.0
	c.draw_line(Vector2(x, 20), Vector2(x, 44), Color(1, 1, 1, 0.15), 1.0)
	x += 11.0
	var left_col: Color = Color("6bbf35") if room_cleared else Color("ffb74d")
	c.draw_string(font, Vector2(x, 37), left_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, left_col)

	_draw_minimap(c)
	_draw_boss_bar(c, font)

	if state_text == "" and banner_timer > 0.0:
		var fade: float = clampf(banner_timer, 0.0, 1.0)
		var banner_pos: Vector2 = Vector2(CAM_MARGIN.x, BANNER_Y)
		var banner_w: float = VIEW_SIZE.x - CAM_MARGIN.x * 2.0
		c.draw_string_outline(font, banner_pos, banner_text, HORIZONTAL_ALIGNMENT_CENTER, banner_w, BANNER_SIZE, 8, Color(0, 0, 0, fade))
		c.draw_string(font, banner_pos, banner_text, HORIZONTAL_ALIGNMENT_CENTER, banner_w, BANNER_SIZE, Color(1, 1, 1, fade))


func _draw_minimap(c: CanvasItem) -> void:
	var cell_size: Vector2 = Vector2(24, 17)
	var gap: float = 4.0
	var origin: Vector2 = Vector2(1060, 70)
	for cell: Vector2i in floor_map:
		var seen: bool = visited_rooms.has(cell)
		if not seen:
			var near: bool = false
			for side: String in DIRS:
				if visited_rooms.has(cell + (DIRS[side] as Vector2i)):
					near = true
			if not near:
				continue
		var rect: Rect2 = Rect2(origin + Vector2(cell) * (cell_size + Vector2(gap, gap)) - cell_size * 0.5, cell_size)
		var col: Color = Color(1, 1, 1, 0.18)
		if seen:
			col = Color("8a3b3b") if not cleared_rooms.has(cell) else Color("9aa3c7")
		if cell == boss_cell:
			col = Color("b8458e") if seen else Color(0.72, 0.27, 0.56, 0.5)
		c.draw_rect(rect, col)
		if cell == current_cell:
			c.draw_rect(rect.grow(2.0), Color.WHITE, false, 2.0)


func _draw_door(side: String) -> void:
	var rect: Rect2 = _door_rect(side)
	var tex: Texture2D = door_open_tex if room_cleared else door_closed_tex
	var angle: float = 0.0
	match side:
		"right":
			angle = PI * 0.5
		"bottom":
			angle = PI
		"left":
			angle = -PI * 0.5
	var to_boss: bool = (current_cell + (DIRS[side] as Vector2i)) == boss_cell
	var size: Vector2 = Vector2(TILE, 48.0)
	var local: Rect2 = Rect2(-size * 0.5, size)
	draw_set_transform(rect.get_center() + _outward(side) * 12.0, angle, Vector2.ONE)
	if tex != null:
		draw_texture_rect(tex, local, false, Color(1.0, 0.55, 0.7) if to_boss else Color.WHITE)
	else:
		draw_rect(local, Color("b8458e") if to_boss else (Color("3fae5a") if room_cleared else Color("8a3b3b")))
		draw_rect(local, Color("1d1e29"), false, 3.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_boss_bar(c: CanvasItem, font: Font) -> void:
	for e in enemies:
		var boss: Boss = e as Boss
		if boss == null:
			continue
		var bar: Rect2 = Rect2(VIEW_SIZE.x * 0.5 - 200.0, 622.0, 400.0, 12.0)
		c.draw_string(font, Vector2(bar.position.x, 616.0), boss.boss_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
		c.draw_rect(bar, Color(0, 0, 0, 0.6))
		c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(boss.hp / boss.max_hp, 0.0, 1.0), bar.size.y)), Color("e05a6a"))
		for t in boss.phase_thresholds:
			var x: float = bar.position.x + bar.size.x * float(t)
			c.draw_line(Vector2(x, bar.position.y - 2.0), Vector2(x, bar.end.y + 2.0), Color(1, 1, 1, 0.8), 2.0)
		c.draw_rect(bar, Color(1, 1, 1, 0.5), false, 1.0)
		return


func _draw_portal(font: Font) -> void:
	if not (is_boss_room and room_cleared):
		return
	var c: Vector2 = room_rect.get_center()
	var t: float = Time.get_ticks_msec() * 0.003
	draw_circle(c, 30.0, Color(0.12, 0.04, 0.25))
	for i in 3:
		draw_arc(c, 32.0 - i * 9.0 + sin(t + i) * 3.0, 0.0, TAU, 40, Color(0.65, 0.45, 1.0, 0.95 - i * 0.25), 4.0)
	draw_string(font, c + Vector2(-60.0, 58.0), "NEXT FLOOR", HORIZONTAL_ALIGNMENT_CENTER, 120.0, 16)


func _popup(text: String, pos: Vector2, color: Color) -> void:
	popups.append({"text": text, "pos": pos, "life": 0.8, "color": color})


func _build_walls() -> void:
	var body: StaticBody2D = StaticBody2D.new()
	add_child(body)
	var t: float = 40.0
	var r: Rect2 = room_rect
	var rects: Array[Rect2] = [
		Rect2(r.position.x - t, r.position.y - t, r.size.x + 2.0 * t, t),  # top
		Rect2(r.position.x - t, r.end.y, r.size.x + 2.0 * t, t),  # bottom
		Rect2(r.position.x - t, r.position.y, t, r.size.y),  # left
		Rect2(r.end.x, r.position.y, t, r.size.y),  # right
	]
	for rect in rects:
		_add_box(body, rect)


func _build_rocks() -> void:
	var body: StaticBody2D = StaticBody2D.new()
	add_child(body)
	var solid: Dictionary = {}
	for cell in rocks:
		solid[cell] = true
	var taken: Dictionary = {}
	for row in rows:
		for col in cols:
			var start: Vector2i = Vector2i(col, row)
			if not solid.has(start) or taken.has(start):
				continue
			var w: int = 1
			while solid.has(Vector2i(col + w, row)) and not taken.has(Vector2i(col + w, row)):
				w += 1
			var h: int = 1
			var can_grow: bool = true
			while can_grow:
				for x in w:
					var k: Vector2i = Vector2i(col + x, row + h)
					if not solid.has(k) or taken.has(k):
						can_grow = false
						break
				if can_grow:
					h += 1
			for yy in h:
				for xx in w:
					taken[Vector2i(col + xx, row + yy)] = true
			_add_box(body, Rect2(room_rect.position + Vector2(start) * TILE, Vector2(w, h) * TILE))


func _add_box(body: StaticBody2D, rect: Rect2) -> void:
	var cs: CollisionShape2D = CollisionShape2D.new()
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = rect.size
	cs.shape = shape
	cs.position = rect.get_center()
	body.add_child(cs)
