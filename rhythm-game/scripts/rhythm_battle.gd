class_name RhythmBattle
extends Node2D

signal note_judged(judgment: String, lane: int)  # "Perfect", "Good", "Bad", "Miss"
signal chart_finished
signal qte_succeeded(heal_amount: float)
signal death_note_hit(lane: int, damage: float)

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
const KIT_LOOKAHEAD: float = 1.5

const DEATH_NOTE_DAMAGE: float = -1.0  
const DEATH_NOTE_TEXTURE: String = "res://assets/ui/death_note.png"  
const TOP_HIT_Y: float = 110.0  
const SLIDE_TIME: float = 0.2 
const CUE_LEAD: float = 0.35
const CUE_TIME: float = 1.2

const HIT_SOUND_PATHS: Array = [
	"res://misc_audio/click.mp3",
]
const QTE_GAP_MIN: float = 8.0  
const QTE_GAP_MAX: float = 14.0
const QTE_WINDOW: float = 1.5 
const QTE_HEAL: float = 15.0
const COMBO_MILESTONES: Array[int] = [5, 10, 25, 50, 100]
const COMBO_REPEAT: int = 50  
const COMBO_SHOW_FROM: int = 0
const COMBO_LOST_FROM: int = 10  
const MILESTONE_TIME: float = 1.1
const COMBO_LOST_TIME: float = 0.7
const SCORE_ROLL_SPEED: float = 12.0 

@export var scroll_speed: float = 600.0  # pixels per second
@export var perfect_window: float = 0.045  # seconds, +/-
@export var good_window: float = 0.090
@export var bad_window: float = 0.135
@export var death_hit_window: float = 0.075
@export var hit_volume_db: float = 0.0

enum State { PENDING, HIT, MISSED, PASSED }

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
var kit_mode: bool = false
var kit_slots: Array = []  
var kit_next: int = 0
var kit_spb: float = 0.5
var kit_phrase_time: float = 8.0
var hit_player: AudioStreamPlayer = null
var qte_active: bool = false
var qte_left: float = 0.0
var qte_next: float = 6.0
var qte_result: String = ""
var qte_result_ok: bool = false
var qte_result_timer: float = 0.0

var remap_events: Array[Dictionary] = []  
var receptor_kfs: Array[Dictionary] = [] 
var flip_kfs: Array[Dictionary] = []  
var waves: Array[Dictionary] = [] 
var cues: Array[Dictionary] = []
var cue_index: int = 0
var cue_text: String = ""
var cue_color: Color = Color.WHITE
var cue_timer: float = 0.0
var death_flash: float = 0.0
var death_tex: Texture2D = null

var shown_score: float = 0.0
var seen_score: int = 0
var seen_combo: int = 0
var score_pop: float = 0.0
var combo_pop: float = 0.0
var milestone_value: int = 0
var milestone_timer: float = 0.0
var lost_value: int = 0
var lost_timer: float = 0.0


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
	if ResourceLoader.exists(DEATH_NOTE_TEXTURE):
		death_tex = load(DEATH_NOTE_TEXTURE)
	for key: String in JUDGE_TEXTURES:
		var path: String = JUDGE_TEXTURES[key]
		if ResourceLoader.exists(path):
			judge_tex[key] = load(path)
	Conductor.beat.connect(_on_beat)


func _on_beat(_beat_number: int) -> void:
	beat_pulse = 1.0


func start_chart(chart_path: String, song_path: String = "", reset_stats: bool = true, options: Dictionary = {}) -> void:
	notes.clear()
	_clear_events()
	kit_mode = false
	finished = false
	qte_active = false
	if reset_stats:
		score = 0
		combo = 0
		_reset_stat_fx()
		qte_next = randf_range(QTE_GAP_MIN, QTE_GAP_MAX) * 0.6

	var chart: Dictionary = _load_chart(chart_path)
	var synced: bool = Conductor.floor_running  
	var bpm: float = Conductor.bpm if synced else float(chart.get("bpm", 120.0))
	var offset: float = 0.0 if synced else float(chart.get("offset", 0.0))
	var spb: float = 60.0 / bpm
	for n in chart.get("notes", []):
		var kind: String = str(n.get("type", "normal"))
		var lane: int = clampi(int(n["lane"]), 0, LANES - 1)
		notes.append({
			"time": float(n["time"]) if n.has("time") else float(n["beat"]) * spb,  
			"lane": lane,  
			"base_lane": lane,  
			"type": kind, 
			"damage": float(n.get("damage", DEATH_NOTE_DAMAGE)),
			"shifts": [],
			"state": State.PENDING,
		})
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["time"] < b["time"])
	_inject_death_notes(float(options.get("death_note_chance", 0.0)), spb)

	var events: Array = []
	events.append_array(chart.get("events", []))  
	events.append_array(options.get("events", []))
	_build_events(events, spb)
	_apply_lane_events()

	if synced:
		Conductor.sync_chart(COUNT_IN_BEATS)
	else:
		var stream: AudioStream = null
		var song: String = song_path if song_path != "" else str(chart.get("song", ""))
		if song != "" and ResourceLoader.exists(song):
			stream = load(song)
		Conductor.start(stream, bpm, offset, spb * COUNT_IN_BEATS)
	active = true

func start_kit(kit_path: String, song_override: String = "", reset_stats: bool = true, tags: Array = []) -> void:
	var kit: Dictionary = _read_json(kit_path)
	if not kit.has("phrases"):
		push_warning("Kit '%s' missing or invalid, falling back to a random chart." % kit_path)
		start_chart("", song_override, reset_stats)
		return
	notes.clear()
	_clear_events()
	finished = false
	qte_active = false
	if reset_stats:
		score = 0
		combo = 0
		_reset_stat_fx()
		qte_next = randf_range(QTE_GAP_MIN, QTE_GAP_MAX) * 0.6

	var synced: bool = Conductor.floor_running
	var bpb: int = Conductor.beats_per_measure if synced else int(kit.get("beats_per_bar", 4))
	var loop_bars: int = int(kit.get("loop_bars", 16))
	var phrase_bars: int = maxi(1, int(kit.get("phrase_bars", 4)))
	var slot_count: int = maxi(1, loop_bars / phrase_bars)
	var spb: float = Conductor.seconds_per_beat() if synced else 60.0 / float(kit.get("bpm", 120.0))
	var loop_len: float = spb * bpb * loop_bars

	var stream: AudioStream = null
	var song: String = song_override if song_override != "" else str(kit.get("song", ""))
	if not synced and song != "" and ResourceLoader.exists(song):
		stream = (load(song) as AudioStream).duplicate()
		MusicManager.make_loop(stream)
		var real_len: float = stream.get_length()
		if real_len > 0.0:
			if absf(real_len - loop_len) > 0.05:
				push_warning("Kit '%s': the loop is %.3fs but %d bars at %.2f BPM is %.3fs. Using the real length." % [kit_path, real_len, loop_bars, 60.0 / spb, loop_len])
			loop_len = real_len
			spb = loop_len / float(bpb * loop_bars)

	kit_slots = []
	var every: Array = []
	for i in slot_count:
		kit_slots.append([])
		every.append([])
	for p: Dictionary in kit["phrases"]:
		var slot: int = int(p.get("slot", 0)) % slot_count
		var tag: String = str(p.get("tag", ""))
		every[slot].append(p)
		if tags.is_empty() or tag == "" or tags.has(tag):
			kit_slots[slot].append(p)
	for i in slot_count:
		if (kit_slots[i] as Array).is_empty():
			kit_slots[i] = every[i]

	kit_mode = true
	kit_spb = spb
	kit_phrase_time = spb * bpb * phrase_bars
	kit_next = 0
	if synced:
		Conductor.sync_chart(COUNT_IN_BEATS)
	else:
		Conductor.beats_per_measure = bpb
		Conductor.start(stream, 60.0 / spb, float(kit.get("offset", 0.0)), spb * COUNT_IN_BEATS, loop_len if stream != null else 0.0)
	active = true
	_fill_kit(0.0)


func _fill_kit(t: float) -> void:
	var added: bool = false
	while float(kit_next) * kit_phrase_time < t + kit_phrase_time * KIT_LOOKAHEAD:
		var options: Array = kit_slots[kit_next % kit_slots.size()]
		if not options.is_empty():
			var phrase: Dictionary = options.pick_random()
			var base: float = float(kit_next) * kit_phrase_time
			for n in phrase.get("notes", []):
				var lane: int = clampi(int(n["lane"]), 0, LANES - 1)
				notes.append({
					"time": base + float(n["beat"]) * kit_spb,
					"lane": lane,
					"base_lane": lane,
					"type": "normal",
					"damage": DEATH_NOTE_DAMAGE,
					"shifts": [],
					"state": State.PENDING,
				})
				added = true
		kit_next += 1
	if added:
		notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["time"] < b["time"])


func _read_json(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file != null:
		var data: Variant = JSON.parse_string(file.get_as_text())
		if typeof(data) == TYPE_DICTIONARY:
			return data
	return {}


func stop() -> void:
	active = false
	kit_mode = false
	qte_active = false
	notes.clear()
	_clear_events()
	if not Conductor.floor_running:
		Conductor.stop()
	queue_redraw()

func _process(delta: float) -> void:
	if not active:
		return
	beat_pulse = maxf(0.0, beat_pulse - delta * 4.0)
	judgment_timer = maxf(0.0, judgment_timer - delta)
	for i in LANES:
		lane_flash[i] = maxf(0.0, lane_flash[i] - delta * 6.0)
	death_flash = maxf(0.0, death_flash - delta * 2.5)
	cue_timer = maxf(0.0, cue_timer - delta)
	while cue_index < cues.size() and Conductor.song_position >= float(cues[cue_index]["time"]):
		cue_text = str(cues[cue_index]["text"])
		cue_color = cues[cue_index]["color"]
		cue_timer = CUE_TIME
		cue_index += 1

	qte_result_timer = maxf(0.0, qte_result_timer - delta)
	if Conductor.song_position > 0.0 and not finished:
		_tick_qte(delta)

	if kit_mode:
		var tk: float = Conductor.song_position - Conductor.input_offset
		_fill_kit(tk)
		while not notes.is_empty() and notes[0]["state"] != State.PENDING and float(notes[0]["time"]) < tk - 3.0:
			notes.pop_front()

	if not finished:
		var t: float = Conductor.song_position - Conductor.input_offset
		var pending_left: int = 0
		for i in notes.size():
			if notes[i]["state"] != State.PENDING:
				continue
			if notes[i]["type"] == "death":
				if t - float(notes[i]["time"]) > death_hit_window:
					notes[i]["state"] = State.PASSED
				continue
			if t - float(notes[i]["time"]) > bad_window:
				_register(i, "Miss")
				if not active:
					return
			else:
				pending_left += 1
		if pending_left == 0 and not notes.is_empty() and not kit_mode:
			finished = true
			chart_finished.emit()
	_tick_stats(delta)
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
	if notes[best]["type"] == "death":
		if best_dt > death_hit_window:
			return
		notes[best]["state"] = State.HIT
		death_flash = 1.0
		combo = 0
		death_note_hit.emit(lane, float(notes[best]["damage"]))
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
	var font: Font = ThemeDB.fallback_font
	var t: float = Conductor.song_position
	var flip: float = _track_value(flip_kfs, t, 0.0)
	var dir: float = lerpf(1.0, -1.0, flip) 
	var hit_y: float = clampf(lerpf(vp.y - 110.0, TOP_HIT_Y, flip) + _receptor_offset(t), 70.0, vp.y - 70.0)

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
		var y: float = hit_y - dir * (float(n["time"]) - t) * scroll_speed
		if y < -NOTE_RADIUS or y > vp.y + NOTE_RADIUS:
			continue
		var cx: float = left + (_note_lane_pos(n, t) + 0.5) * LANE_WIDTH
		if n["type"] == "death":
			_draw_death_note(Vector2(cx, y))
			continue
		var look: int = n["base_lane"]
		if note_tex[look] != null:
			draw_texture_rect(note_tex[look], Rect2(cx - NOTE_RADIUS, y - NOTE_RADIUS, NOTE_RADIUS * 2.0, NOTE_RADIUS * 2.0), false)
		else:
			draw_circle(Vector2(cx, y), NOTE_RADIUS - 2.0, LANE_COLORS[look])

	_draw_stats(font, left, panel_w)
	_draw_milestone(font, left, vp.y * 0.55)
	draw_string(font, Vector2(left, vp.y - 24), "offset %+d ms  ( [ ] to adjust )" % roundi(Conductor.input_offset * 1000.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	if judgment_timer > 0.0:
		_draw_judgment(font, left, panel_w, hit_y - 150.0 * dir)
	if cue_timer > 0.0:
		var col: Color = cue_color
		col.a = clampf(cue_timer / 0.3, 0.0, 1.0)
		draw_string(font, Vector2(left, vp.y * 0.42), cue_text, HORIZONTAL_ALIGNMENT_CENTER, panel_w, 28, col)
	if death_flash > 0.0:
		draw_rect(Rect2(0, 0, vp.x, vp.y), Color(0.8, 0.0, 0.05, 0.4 * death_flash))
	_draw_qte(font, left)

func _draw_death_note(c: Vector2) -> void:
	var r: float = NOTE_RADIUS
	if death_tex != null:
		draw_texture_rect(death_tex, Rect2(c.x - r, c.y - r, r * 2.0, r * 2.0), false)
		return
	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
	draw_circle(c, r + 5.0 * pulse, Color(0.9, 0.05, 0.1, 0.25 + 0.2 * pulse))
	draw_circle(c, r - 2.0, Color(0.07, 0.0, 0.09))
	draw_arc(c, r - 2.0, 0.0, TAU, 32, Color(0.95, 0.1, 0.15), 3.0)
	draw_circle(c + Vector2(0.0, -4.0), r * 0.5, Color(0.95, 0.95, 0.9))
	draw_rect(Rect2(c.x - r * 0.27, c.y + r * 0.1, r * 0.54, r * 0.32), Color(0.95, 0.95, 0.9))
	draw_circle(c + Vector2(-r * 0.2, -r * 0.1), r * 0.14, Color(0.07, 0.0, 0.09))
	draw_circle(c + Vector2(r * 0.2, -r * 0.1), r * 0.14, Color(0.07, 0.0, 0.09))
	for i in 3:
		draw_line(Vector2(c.x - r * 0.14 + i * r * 0.14, c.y + r * 0.2), Vector2(c.x - r * 0.14 + i * r * 0.14, c.y + r * 0.42), Color(0.07, 0.0, 0.09), 1.5)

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
	var center: Vector2 = Vector2(left + panel_w * 0.5, hit_y - 12.0 * (1.0 - alpha))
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

func _clear_events() -> void:
	remap_events.clear()
	receptor_kfs.clear()
	flip_kfs.clear()
	waves.clear()
	cues.clear()
	cue_index = 0
	cue_timer = 0.0
	death_flash = 0.0

func _build_events(events: Array, spb: float) -> void:
	var list: Array = events.filter(func(e: Variant) -> bool: return typeof(e) == TYPE_DICTIONARY)
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("beat", 0.0)) < float(b.get("beat", 0.0)))
	var cur_map: Array[int] = [0, 1, 2, 3]
	for ev: Dictionary in list:
		var time: float = float(ev.get("beat", 0.0)) * spb
		var dur: float = maxf(float(ev.get("duration", 1.0)), 0.0) * spb
		var kind: String = str(ev.get("type", ""))
		var text: String = ""
		var col: Color = Color("ffd54f")
		match kind:
			"lane_swap":
				var a: int = int(ev.get("a", 0))
				var b: int = int(ev.get("b", 1))
				if not _lane_ok(a) or not _lane_ok(b):
					push_warning("lane_swap needs a and b between 0 and %d" % (LANES - 1))
					continue
				for i in LANES:
					var l: int = cur_map[i]
					cur_map[i] = b if l == a else (a if l == b else l)
				remap_events.append({"time": time, "map": cur_map.duplicate()})
				text = "LANES SWAPPED!"
			"lane_shift":
				var by: int = int(ev.get("by", 1))
				for i in LANES:
					cur_map[i] = posmod(cur_map[i] + by, LANES)
				remap_events.append({"time": time, "map": cur_map.duplicate()})
				text = "LANES SHIFTED!"
			"lane_map":
				var m: Array = ev.get("map", [])
				var valid: bool = m.size() == LANES
				for v: Variant in m:
					valid = valid and _lane_ok(int(v))
				if not valid or _has_duplicates(m):
					push_warning("lane_map needs a map like [1,0,3,2] using every lane once")
					continue
				for i in LANES:
					cur_map[i] = int(m[i])
				remap_events.append({"time": time, "map": cur_map.duplicate()})
				text = "LANES CHANGED!"
			"lane_reset":
				cur_map = [0, 1, 2, 3]
				remap_events.append({"time": time, "map": cur_map.duplicate()})
				text = "LANES RESET"
				col = Color("8be9a0")
			"receptor_y":
				receptor_kfs.append({"time": time, "dur": dur, "to": float(ev.get("y", 0.0))})
				text = "WATCH THE RECEPTORS!"
			"receptor_wave":
				var period: float = maxf(float(ev.get("period", 2.0)), 0.1) * spb
				waves.append({
					"start": time,
					"end": time + float(ev.get("length", 8.0)) * spb,
					"amp": float(ev.get("amplitude", 120.0)),
					"period": period,
				})
				text = "HOLD ON!"
			"scroll_flip":
				flip_kfs.append({"time": time, "dur": dur, "to": 1.0 if bool(ev.get("flip", true)) else 0.0})
				text = "FLIPPED!"
			_:
				push_warning("Unknown note event type '%s'" % kind)
				continue
		if ev.has("text"):
			text = str(ev["text"])
		if ev.get("cue", true) and text != "":
			cues.append({"time": time - CUE_LEAD, "text": text, "color": col})
	cues.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["time"] < b["time"])

func _lane_ok(lane: int) -> bool:
	return lane >= 0 and lane < LANES

func _has_duplicates(arr: Array) -> bool:
	var seen: Dictionary = {}
	for v: Variant in arr:
		if seen.has(int(v)):
			return true
		seen[int(v)] = true
	return false

func _apply_lane_events() -> void:
	for n: Dictionary in notes:
		var cur: int = n["base_lane"]
		var shifts: Array = []
		for ev: Dictionary in remap_events:
			if float(ev["time"]) > float(n["time"]) + 0.0005:
				break
			var to: int = int(ev["map"][n["base_lane"]])
			if to != cur:
				shifts.append({"time": ev["time"], "from": cur, "to": to})
				cur = to
		n["lane"] = cur
		n["shifts"] = shifts

func _inject_death_notes(chance: float, spb: float) -> void:
	if chance <= 0.0 or notes.is_empty():
		return
	var last: float = float(notes[notes.size() - 1]["time"])
	var tt: float = float(notes[0]["time"]) + spb
	while tt < last:
		if randf() < chance:
			var free: Array[int] = []
			for lane in LANES:
				var clear: bool = true
				for n: Dictionary in notes:
					if n["base_lane"] == lane and absf(float(n["time"]) - tt) < spb * 0.75:
						clear = false
						break
				if clear:
					free.append(lane)
			if not free.is_empty():
				var lane: int = free.pick_random()
				notes.append({
					"time": tt, "lane": lane, "base_lane": lane, "type": "death",
					"damage": DEATH_NOTE_DAMAGE, "shifts": [], "state": State.PENDING,
				})
		tt += spb
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["time"] < b["time"])

func _note_lane_pos(n: Dictionary, t: float) -> float:
	var pos: float = float(n["base_lane"])
	for s: Dictionary in n["shifts"]:
		if t < float(s["time"]):
			break
		var u: float = clampf((t - float(s["time"])) / SLIDE_TIME, 0.0, 1.0)
		u = u * u * (3.0 - 2.0 * u)
		pos = lerpf(float(s["from"]), float(s["to"]), u)
	return pos

func _track_value(kfs: Array[Dictionary], t: float, start: float) -> float:
	var v: float = start
	for kf: Dictionary in kfs:
		if t < float(kf["time"]):
			break
		var dur: float = float(kf["dur"])
		if dur <= 0.0 or t >= float(kf["time"]) + dur:
			v = float(kf["to"])
		else:
			var u: float = (t - float(kf["time"])) / dur
			u = u * u * (3.0 - 2.0 * u)
			v = lerpf(v, float(kf["to"]), u)
			break
	return v

func _receptor_offset(t: float) -> float:
	var off: float = _track_value(receptor_kfs, t, 0.0)
	for w: Dictionary in waves:
		if t < float(w["start"]) or t > float(w["end"]):
			continue
		var env: float = minf(minf((t - float(w["start"])) / 0.4, (float(w["end"]) - t) / 0.4), 1.0)
		off += float(w["amp"]) * env * sin(TAU * (t - float(w["start"])) / float(w["period"]))
	return off

func _reset_stat_fx() -> void:
	shown_score = 0.0
	seen_score = 0
	seen_combo = 0
	score_pop = 0.0
	combo_pop = 0.0
	milestone_timer = 0.0
	lost_timer = 0.0

func _tick_stats(delta: float) -> void:
	score_pop = maxf(0.0, score_pop - delta * 6.0)
	combo_pop = maxf(0.0, combo_pop - delta * 6.0)
	milestone_timer = maxf(0.0, milestone_timer - delta)
	lost_timer = maxf(0.0, lost_timer - delta)

	if score != seen_score:
		score_pop = 1.0
		seen_score = score
	shown_score = lerpf(shown_score, float(score), 1.0 - exp(-SCORE_ROLL_SPEED * delta))
	if absf(float(score) - shown_score) < 1.0:
		shown_score = float(score)

	if combo > seen_combo:
		combo_pop = 1.0
		for value in range(seen_combo + 1, combo + 1):
			if _is_milestone(value):
				milestone_value = value
				milestone_timer = MILESTONE_TIME
	elif combo < seen_combo:
		if seen_combo >= COMBO_LOST_FROM:
			lost_value = seen_combo
			lost_timer = COMBO_LOST_TIME
		milestone_timer = 0.0
	seen_combo = combo

func _is_milestone(value: int) -> bool:
	if COMBO_MILESTONES.has(value):
		return true
	return value > 0 and value % COMBO_REPEAT == 0

func _combo_color(value: int) -> Color:
	if value >= 50:
		return Color("ff7ad9")
	if value >= 25:
		return Color("ffb74d")
	if value >= 10:
		return Color("fff176")
	return Color.WHITE

func _draw_pop_text(font: Font, center: Vector2, text: String, font_size: int, col: Color, zoom: float = 1.0) -> void:
	var width: float = 320.0
	var pos: Vector2 = Vector2(-width * 0.5, font_size * 0.35)
	draw_set_transform(center, 0.0, Vector2(zoom, zoom))
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, 6, Color(0, 0, 0, 0.85 * col.a))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_stats(font: Font, left: float, panel_w: float) -> void:
	var score_at: Vector2 = Vector2(left + panel_w * 0.25, 44.0)
	var combo_at: Vector2 = Vector2(left + panel_w * 0.75, 40.0)
	var dim: Color = Color(1, 1, 1, 0.6)

	_draw_pop_text(font, score_at + Vector2(0, -24), "SCORE", 12, dim)
	_draw_pop_text(font, score_at, str(roundi(shown_score)), 26, Color.WHITE, 1.0 + 0.15 * score_pop)

	if combo >= COMBO_SHOW_FROM:
		_draw_pop_text(font, combo_at, str(combo), 32, _combo_color(combo), 1.0 + 0.35 * combo_pop * combo_pop)
		_draw_pop_text(font, combo_at + Vector2(0, 26), "COMBO", 12, dim)
	elif lost_timer > 0.0:
		var u: float = 1.0 - lost_timer / COMBO_LOST_TIME
		var shake: float = sin(u * 40.0) * 6.0 * (1.0 - u)
		_draw_pop_text(font, combo_at + Vector2(shake, 22.0 * u * u), str(lost_value), 32, Color(0.98, 0.25, 0.28, 1.0 - u))

func _draw_milestone(font: Font, left: float, y: float) -> void:
	if milestone_timer <= 0.0:
		return
	var age: float = MILESTONE_TIME - milestone_timer
	var alpha: float = clampf(milestone_timer / 0.3, 0.0, 1.0)
	var zoom: float = 1.0
	if age < 0.12:
		zoom = lerpf(0.3, 1.25, age / 0.12)
	elif age < 0.24:
		zoom = lerpf(1.25, 1.0, (age - 0.12) / 0.12)
	var center: Vector2 = Vector2(left - 136.0, y - 18.0 * (1.0 - alpha))
	var col: Color = _combo_color(milestone_value)

	var ring: float = clampf(age / 0.45, 0.0, 1.0)
	if ring < 1.0:
		draw_arc(center, 30.0 + 90.0 * ring, 0.0, TAU, 48, Color(col, 1.0 - ring), 5.0)

	col.a = alpha
	_draw_pop_text(font, center, str(milestone_value), 72, col, zoom)
	_draw_pop_text(font, center + Vector2(0, 52), "COMBO!", 28, Color(1, 1, 1, alpha), zoom)
