class_name RhythmBattle
extends Node2D

signal note_judged(judgment: String, lane: int)  # "Perfect", "Good", "Bad", "Miss"
signal chart_finished
signal qte_succeeded(heal_amount: float)

const LANES: int = 4
const LANE_WIDTH: float = 90.0
const NOTE_RADIUS: float = 32.0
const LANE_COLORS: Array[Color] = [
	Color("e05a6a"), Color("6bbf35"), Color("5b9bff"), Color("7b3f9e")
]
const JUDGE_TEXTURES: Dictionary = {
	"Perfect": "res://assets/ui/judge_sick.png",
	"Good": "res://assets/ui/judge_ok.png",
	"Bad": "res://assets/ui/judge_bad.png",
	"Miss": "res://assets/ui/judge_miss.png",
}
const JUDGE_TIME: float = 0.6
const JUDGE_SIZE: float = 200.0
const COUNT_IN_BEATS: int = 4

const HIT_SOUND_PATHS: Array = [
	"res://misc_audio/click.mp3",
]
const QTE_GAP_MIN: float = 8.0  
const QTE_GAP_MAX: float = 14.0
const QTE_WINDOW: float = 1.5 
const QTE_HEAL: float = 10.0

@export var scroll_speed: float = 600.0  # pixels per second
@export var perfect_window: float = 0.045  # seconds, +/-
@export var good_window: float = 0.090
@export var bad_window: float = 0.135
@export var hit_volume_db: float = -12.0

enum State { PENDING, HIT, MISSED }

var notes: Array[Dictionary] = []
var active: bool = false
var finished: bool = false
var score: int = 0
var combo: int = 0
var last_judgment: String = ""
var judgment_timer: float = 0.0
var beat_pulse: float = 0.0
var lane_flash: Array[float] = [0.0, 0.0, 0.0, 0.0]
var note_tex: Array[Texture2D] = []
var receptor_tex: Array[Texture2D] = []
var judge_tex: Dictionary = {}
var hit_player: AudioStreamPlayer = null
var qte_active: bool = false
var qte_left: float = 0.0
var qte_next: float = 6.0
var qte_result: String = ""
var qte_result_ok: bool = false
var qte_result_timer: float = 0.0


func _ready() -> void:
	_setup_input_map()
	hit_player = AudioStreamPlayer.new()
	hit_player.max_polyphony = 4
	hit_player.volume_db = hit_volume_db
	for path: String in HIT_SOUND_PATHS:
		if ResourceLoader.exists(path):
			hit_player.stream = load(path)
			break
	if hit_player.stream == null:
		push_warning("Hit sound Click.mp3 not found, tried: %s" % str(HIT_SOUND_PATHS))
	add_child(hit_player)
	note_tex = _load_lane_textures("note")
	receptor_tex = _load_lane_textures("receptor")
	for key: String in JUDGE_TEXTURES:
		var path: String = JUDGE_TEXTURES[key]
		if ResourceLoader.exists(path):
			judge_tex[key] = load(path)
	Conductor.beat.connect(_on_beat)


func _on_beat(_beat_number: int) -> void:
	beat_pulse = 1.0


func start_chart(chart_path: String, song_path: String = "", reset_stats: bool = true) -> void:
	notes.clear()
	finished = false
	qte_active = false
	if reset_stats:
		score = 0
		combo = 0
		qte_next = randf_range(QTE_GAP_MIN, QTE_GAP_MAX) * 0.6

	var chart: Dictionary = _load_chart(chart_path)
	var bpm: float = float(chart.get("bpm", 120.0))
	var offset: float = float(chart.get("offset", 0.0))
	var spb: float = 60.0 / bpm
	for n in chart.get("notes", []):
		notes.append({
			"time": float(n["beat"]) * spb,
			"lane": int(n["lane"]),
			"state": State.PENDING,
		})
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["time"] < b["time"])

	var stream: AudioStream = null
	var song: String = song_path if song_path != "" else str(chart.get("song", ""))
	if song != "" and ResourceLoader.exists(song):
		stream = load(song)
	Conductor.start(stream, bpm, offset, spb * COUNT_IN_BEATS)
	active = true


func stop() -> void:
	active = false
	qte_active = false
	notes.clear()
	Conductor.stop()
	queue_redraw()


func _process(delta: float) -> void:
	if not active:
		return
	beat_pulse = maxf(0.0, beat_pulse - delta * 4.0)
	judgment_timer = maxf(0.0, judgment_timer - delta)
	for i in LANES:
		lane_flash[i] = maxf(0.0, lane_flash[i] - delta * 6.0)

	qte_result_timer = maxf(0.0, qte_result_timer - delta)
	if Conductor.song_position > 0.0 and not finished:
		_tick_qte(delta)

	if not finished:
		var t: float = Conductor.song_position - Conductor.input_offset
		var pending_left: int = 0
		for i in notes.size():
			if notes[i]["state"] != State.PENDING:
				continue
			if t - float(notes[i]["time"]) > bad_window:
				_register(i, "Miss")
				if not active:
					return
			else:
				pending_left += 1
		if pending_left == 0 and not notes.is_empty():
			finished = true
			chart_finished.emit()
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_BRACKETLEFT:
			Conductor.input_offset -= 0.005
		elif event.keycode == KEY_BRACKETRIGHT:
			Conductor.input_offset += 0.005
	if not active:
		return
	if qte_active and event.is_action_pressed("heal"):
		qte_active = false
		qte_next = randf_range(QTE_GAP_MIN, QTE_GAP_MAX)
		qte_result = "+%d HP" % int(QTE_HEAL)
		qte_result_ok = true
		qte_result_timer = 0.9
		qte_succeeded.emit(QTE_HEAL)
		get_viewport().set_input_as_handled()
		return
	for lane in LANES:
		if event.is_action_pressed("lane_%d" % lane):
			lane_flash[lane] = 1.0
			_try_hit(lane)


func _tick_qte(delta: float) -> void:
	if qte_active:
		qte_left -= delta
		if qte_left <= 0.0:
			qte_active = false
			qte_next = randf_range(QTE_GAP_MIN, QTE_GAP_MAX)
			qte_result = "TOO SLOW"
			qte_result_ok = false
			qte_result_timer = 0.7
	else:
		qte_next -= delta
		if qte_next <= 0.0:
			qte_active = true
			qte_left = QTE_WINDOW


func _try_hit(lane: int) -> void:
	var t: float = Conductor.song_position - Conductor.input_offset
	var best: int = -1
	var best_dt: float = INF
	for i in notes.size():
		var n: Dictionary = notes[i]
		if float(n["time"]) - t > bad_window:
			break  
		if n["state"] != State.PENDING or n["lane"] != lane:
			continue
		var dt: float = absf(float(n["time"]) - t)
		if dt < best_dt:
			best = i
			best_dt = dt
	if best == -1 or best_dt > bad_window:
		return  
	if hit_player.stream != null:
		hit_player.play()
	if best_dt <= perfect_window:
		_register(best, "Perfect")
	elif best_dt <= good_window:
		_register(best, "Good")
	else:
		_register(best, "Bad")


func _register(index: int, judgment: String) -> void:
	var n: Dictionary = notes[index]
	n["state"] = State.MISSED if judgment == "Miss" else State.HIT
	match judgment:
		"Perfect":
			score += 300
			combo += 1
		"Good":
			score += 100
			combo += 1
		"Bad":
			score += 25
			combo = 0
		"Miss":
			combo = 0
	last_judgment = judgment
	judgment_timer = JUDGE_TIME
	note_judged.emit(judgment, int(n["lane"]))

func _draw() -> void:
	if not active:
		return
	var vp: Vector2 = get_viewport_rect().size
	var panel_w: float = LANES * LANE_WIDTH
	var left: float = vp.x - panel_w - 40.0
	var hit_y: float = vp.y - 110.0
	var font: Font = ThemeDB.fallback_font
	var t: float = Conductor.song_position

	draw_rect(Rect2(left - 16.0, 0, panel_w + 32.0, vp.y), Color(0, 0, 0, 0.65))
	draw_rect(Rect2(left - 16.0, 0, (panel_w + 32.0) * beat_pulse, 6), Color(1, 1, 1, 0.8))

	for lane in LANES:
		var x: float = left + lane * LANE_WIDTH
		var cx: float = x + LANE_WIDTH * 0.5
		draw_rect(Rect2(x, 0, LANE_WIDTH, vp.y), Color(1, 1, 1, 0.03 + 0.03 * (lane % 2)))
		var c: Color = LANE_COLORS[lane]
		var rect: Rect2 = Rect2(cx - NOTE_RADIUS, hit_y - NOTE_RADIUS, NOTE_RADIUS * 2.0, NOTE_RADIUS * 2.0)
		if receptor_tex[lane] != null:
			draw_texture_rect(receptor_tex[lane], rect, false)
		elif note_tex[lane] != null:
			draw_texture_rect(note_tex[lane], rect, false, Color(1, 1, 1, 0.3 + 0.7 * lane_flash[lane]))
		else:
			draw_arc(Vector2(cx, hit_y), NOTE_RADIUS, 0, TAU, 32, c, 3.0)
		if lane_flash[lane] > 0.0 and note_tex[lane] == null:
			draw_circle(Vector2(cx, hit_y), NOTE_RADIUS, Color(c, 0.5 * lane_flash[lane]))

	for n in notes:
		if n["state"] != State.PENDING:
			continue
		var y: float = hit_y - (float(n["time"]) - t) * scroll_speed
		if y < -NOTE_RADIUS or y > vp.y + NOTE_RADIUS:
			continue
		var lane: int = n["lane"]
		var cx: float = left + lane * LANE_WIDTH + LANE_WIDTH * 0.5
		if note_tex[lane] != null:
			draw_texture_rect(note_tex[lane], Rect2(cx - NOTE_RADIUS, y - NOTE_RADIUS, NOTE_RADIUS * 2.0, NOTE_RADIUS * 2.0), false)
		else:
			draw_circle(Vector2(cx, y), NOTE_RADIUS - 2.0, LANE_COLORS[lane])

	draw_string(font, Vector2(left, 40), "Score %d" % score, HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
	draw_string(font, Vector2(left, 66), "Combo %d" % combo, HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
	draw_string(font, Vector2(left, vp.y - 24), "offset %+d ms  ( [ ] to adjust )" % roundi(Conductor.input_offset * 1000.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	if judgment_timer > 0.0:
		_draw_judgment(font, left, panel_w, hit_y)
	_draw_qte(font, left)


func _draw_qte(font: Font, left: float) -> void:
	var center: Vector2 = Vector2(left - 16.0 - 100.0, 150.0)
	if qte_active:
		var p: float = clampf(qte_left / QTE_WINDOW, 0.0, 1.0)  
		var pulse: float = 1.0 + 0.06 * sin(Time.get_ticks_msec() * 0.02)
		draw_circle(center, 44.0 * pulse, Color(0.25, 0.8, 0.35, 0.35))
		draw_arc(center, 44.0, 0.0, TAU, 48, Color("6bbf35"), 4.0)
		draw_arc(center, 44.0 + 60.0 * p, 0.0, TAU, 64, Color(1, 1, 1, 0.9), 3.0)
		var heal_key: int = InputConfig.get_key("heal", 0)
		if heal_key <= 0:
			heal_key = InputConfig.get_key("heal", 1)
		draw_string(font, center + Vector2(-60.0, 8.0), InputConfig.key_name(heal_key).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, 120.0, 24)
		draw_string(font, center + Vector2(-60.0, 128.0), "QUICK! HEAL", HORIZONTAL_ALIGNMENT_CENTER, 120.0, 18)
	elif qte_result_timer > 0.0:
		var a: float = clampf(qte_result_timer / 0.4, 0.0, 1.0)
		var col: Color = Color("6bbf35") if qte_result_ok else Color(1, 1, 1, 0.6)
		col.a *= a
		draw_string(font, center + Vector2(-60.0, 8.0 - 20.0 * (1.0 - qte_result_timer)), qte_result, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 24, col)


func _draw_judgment(font: Font, left: float, panel_w: float, hit_y: float) -> void:
	var age: float = JUDGE_TIME - judgment_timer
	var alpha: float = clampf(judgment_timer / 0.2, 0.0, 1.0) 
	var pop: float = 1.0
	if age < 0.07:
		pop = lerpf(0.4, 1.25, age / 0.07)  
	elif age < 0.15:
		pop = lerpf(1.25, 1.0, (age - 0.07) / 0.08) 
	var center: Vector2 = Vector2(left + panel_w * 0.5, hit_y - 150.0 - 12.0 * (1.0 - alpha))
	if judge_tex.has(last_judgment):
		var tex: Texture2D = judge_tex[last_judgment]
		draw_set_transform(center, 0.0, Vector2(pop, pop))
		draw_texture_rect(tex, Rect2(-JUDGE_SIZE * 0.5, -JUDGE_SIZE * 0.5, JUDGE_SIZE, JUDGE_SIZE), false, Color(1, 1, 1, alpha))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		draw_string(font, Vector2(left, center.y), last_judgment, HORIZONTAL_ALIGNMENT_CENTER, panel_w, 28, Color(1, 1, 1, alpha))

func _load_chart(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file != null:
		var data: Variant = JSON.parse_string(file.get_as_text())
		if typeof(data) == TYPE_DICTIONARY:
			return data
	push_warning("Chart '%s' missing or invalid, generating a random test chart." % path)
	var generated: Array = []
	for b in range(4, 68):
		generated.append({"beat": float(b), "lane": randi() % LANES})
		if b % 4 == 3:
			generated.append({"beat": b + 0.5, "lane": randi() % LANES})
	return {"bpm": 120.0, "offset": 0.0, "notes": generated}

func _load_lane_textures(prefix: String) -> Array[Texture2D]:
	var result: Array[Texture2D] = []
	for lane in LANES:
		var path: String = "res://assets/ui/%s_%d.png" % [prefix, lane]
		if not ResourceLoader.exists(path):
			path = "res://assets/ui/%s.png" % prefix
		if ResourceLoader.exists(path):
			result.append(load(path))
		else:
			result.append(null)
	return result


func _setup_input_map() -> void:
	InputConfig.setup()
