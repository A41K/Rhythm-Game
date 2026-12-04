class_name MusicManager
extends Node

const ALERT_PATHS: Array = ["res://misc_audio/alert.ogg", "res://misc_audio/alert.wav", "res://misc_audio/alert.mp3"]
const QUIET_DB: float = -60.0
const FADE_OUT: float = 0.10
const FADE_IN: float = 0.9  

static var room_volume_db: float = -8.0  
static var alert_volume_db: float = -2.0
static var _instance: MusicManager = null

var _bgm: AudioStreamPlayer
var _stinger: AudioStreamPlayer
var _bgm_path: String = ""
var _tween: Tween = null
var _warned: Dictionary = {}


static func get_instance() -> MusicManager:
	if is_instance_valid(_instance):
		return _instance
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	_instance = MusicManager.new()
	_instance.name = "MusicManager"
	tree.root.add_child.call_deferred(_instance)
	return _instance


static func play_room_music(path: String) -> void:
	get_instance()._play_bgm.call_deferred(path)


static func alert() -> float:
	return get_instance()._alert()


static func resume_room_music() -> void:
	get_instance()._fade_bgm(room_volume_db, FADE_IN)


static func stop_room_music(fade: float = 0.6) -> void:
	get_instance()._fade_bgm(QUIET_DB, fade)


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_bgm = AudioStreamPlayer.new()
	_bgm.volume_db = QUIET_DB
	add_child(_bgm)
	_stinger = AudioStreamPlayer.new()
	_stinger.volume_db = alert_volume_db
	_stinger.stream = _load_alert()
	add_child(_stinger)


func _play_bgm(path: String) -> void:
	if path == "":
		_fade_bgm(QUIET_DB, 0.6)
		return
	if not ResourceLoader.exists(path):
		if not _warned.has(path):
			_warned[path] = true
			push_warning("Room music '%s' not found." % path)
		return
	if path == _bgm_path and _bgm.playing:
		_fade_bgm(room_volume_db, FADE_IN)
		return
	_bgm_path = path
	var stream: AudioStream = (load(path) as AudioStream).duplicate()
	make_loop(stream)
	_bgm.stream = stream
	_bgm.volume_db = QUIET_DB
	_bgm.play()
	_fade_bgm(room_volume_db, FADE_IN)


func _alert() -> float:
	_fade_bgm(QUIET_DB, FADE_OUT)
	_stinger.volume_db = alert_volume_db
	_stinger.play.call_deferred()
	return _stinger.stream.get_length() if _stinger.stream != null else 0.0


func _fade_bgm(target_db: float, time: float) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if not is_inside_tree():
		_bgm.volume_db = target_db
		return
	_tween = create_tween()
	_tween.tween_property(_bgm, "volume_db", target_db, time)

static func make_loop(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamWAV:
		var wav: AudioStreamWAV = stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * wav.mix_rate)


func _load_alert() -> AudioStream:
	for p: String in ALERT_PATHS:
		if ResourceLoader.exists(p):
			return load(p)
	return _make_alert()

func _make_alert() -> AudioStreamWAV:
	var rate: int = 44100
	var dur: float = 0.65
	var n: int = int(rate * dur)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	var phase: float = 0.0
	for i in n:
		var t: float = float(i) / rate
		var freq: float = 2600.0
		if t < 0.16:
			freq = 700.0 + (2600.0 - 700.0) * pow(t / 0.16, 2.0)
		else:
			freq += 40.0 * sin(TAU * 11.0 * t)
		phase += TAU * freq / rate
		var amp: float = minf(1.0, t * 300.0) * exp(-maxf(0.0, t - 0.16) * 5.0)
		var v: float = (sin(phase) + 0.3 * sin(phase * 2.0) + 0.1 * sin(phase * 3.0)) * amp * 0.45
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32767.0))
	var s: AudioStreamWAV = AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = false
	s.data = data
	return s
