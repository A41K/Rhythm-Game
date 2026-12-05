extends Node


signal beat(beat_number: int)
signal measure(measure_number: int)
signal count_in_beat(beats_left: int)

@export_file("*.ogg", "*.wav", "*.mp3") var metronome_path: String = "res://misc_audio/metronome.mp3"
@export var metronome_volume_db: float = 0.0
@export var metronome_in_song: bool = false

var bpm: float = 120.0
var beats_per_measure: int = 4

var chart_offset: float = 0.0
var input_offset: float = 0.0

var song_position: float = 0.0
var song_beat: float = 0.0
var running: bool = false

var _player: AudioStreamPlayer
var _click_player: AudioStreamPlayer
var _count_in_beats: int = 0
var _start_usec: int = 0
var _lead_in: float = 0.0
var _audio_started: bool = false
var _last_beat: int = -1
var loop_length: float = 0.0
var _loops: int = 0
var _last_audio_pos: float = 0.0
var _is_web: bool = OS.has_feature("web")
var _web_time: float = 0.0

const LAYER_FADE_IN: float = 1.0
const LAYER_FADE_OUT: float = 2.5
const LAYER_GAIN_DB: float = 2.0
var floor_running: bool = false
var _layers: Array[AudioStreamPlayer] = []
var _layer_levels: Array[float] = []
var _layer_active: int = -1
var _last_layer: int = -1


func _ready() -> void:
	SettingsMenu.setup_audio()
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_click_player = AudioStreamPlayer.new()
	_click_player.stream = _load_click()
	_click_player.volume_db = metronome_volume_db
	add_child(_click_player)


func start(stream: AudioStream, new_bpm: float, offset: float = 0.0, lead_in: float = 2.0, new_loop_length: float = 0.0) -> void:
	stop()
	loop_length = new_loop_length
	_loops = 0
	_last_audio_pos = 0.0
	bpm = new_bpm
	chart_offset = offset
	_lead_in = lead_in
	_player.stream = stream
	_audio_started = false
	_web_time = 0.0
	_start_usec = Time.get_ticks_usec()
	running = true
	_update_position()
	_count_in_beats = ceili(lead_in / seconds_per_beat() - 0.01)
	_last_beat = floori(song_beat) - 1


func start_floor(stream: AudioStream, layer_streams: Array, bars: int) -> void:
	var loop_len: float = stream.get_length()
	var new_bpm: float = 60.0 * float(bars * beats_per_measure) / loop_len
	for p: AudioStreamPlayer in _layers:
		p.queue_free()
	_layers.clear()
	_layer_levels.clear()
	_layer_active = -1
	for s: AudioStream in layer_streams:
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.stream = _looped(s)
		p.volume_db = -80.0
		add_child(p)
		_layers.append(p)
		_layer_levels.append(0.0)
	start(_looped(stream), new_bpm, 0.0, 0.0, loop_len)
	floor_running = true


func layer_in() -> void:
	if _layers.is_empty():
		return
	var i: int = randi() % _layers.size()
	if _layers.size() > 1 and i == _last_layer:
		i = (i + 1 + randi() % (_layers.size() - 1)) % _layers.size()
	_layer_active = i
	_last_layer = i


func layer_out() -> void:
	_layer_active = -1


func sync_chart(lead_beats: int = 4) -> void:
	_update_position()
	var spb: float = seconds_per_beat()
	var bar: float = spb * beats_per_measure
	var clock: float = song_position + chart_offset
	chart_offset = ceilf((clock + spb * lead_beats) / bar) * bar
	_count_in_beats = lead_beats
	_update_position()
	_last_beat = floori(song_beat) - 1


func stop() -> void:
	running = false
	floor_running = false
	_player.stop()
	for p: AudioStreamPlayer in _layers:
		p.stop()
	if _click_player != null:
		_click_player.stop()


func seconds_per_beat() -> float:
	return 60.0 / bpm


func _process(delta: float) -> void:
	for i in _layers.size():
		var target: float = 1.0 if i == _layer_active else 0.0
		var fade: float = LAYER_FADE_IN if target > _layer_levels[i] else LAYER_FADE_OUT
		_layer_levels[i] = move_toward(_layer_levels[i], target, delta / fade)
		if _layer_levels[i] > 0.001:
			_layers[i].volume_db = linear_to_db(_layer_levels[i]) + LAYER_GAIN_DB + SettingsMenu.music_db()
		else:
			_layers[i].volume_db = -80.0
	_player.volume_db = SettingsMenu.music_db()
	if not running:
		return
	if _is_web and _audio_started:
		_web_time += delta
	_update_position()
	var current_beat: int = floori(song_beat)
	while _last_beat < current_beat:
		_last_beat += 1
		if _last_beat < 0:
			if _last_beat >= -_count_in_beats:
				_click()
				count_in_beat.emit(-_last_beat)
		else:
			if metronome_in_song:
				_click()
			beat.emit(_last_beat)
			if _last_beat % beats_per_measure == 0:
				measure.emit(_last_beat / beats_per_measure)


func _update_position() -> void:
	var clock: float = float(Time.get_ticks_usec() - _start_usec) / 1000000.0 - _lead_in
	if _player.stream != null:
		if not _audio_started and clock >= 0.0:
			_player.play()
			for p: AudioStreamPlayer in _layers:
				p.play()
			_audio_started = true
			_web_time = maxf(clock, 0.0)
		if _audio_started and _is_web:
			clock = _web_time
		elif _audio_started and _player.playing:
			var pos: float = _player.get_playback_position()
			if loop_length > 0.0 and pos < _last_audio_pos - loop_length * 0.5:
				_loops += 1
			_last_audio_pos = pos
			clock = float(_loops) * loop_length + pos \
				+ AudioServer.get_time_since_last_mix() \
				- AudioServer.get_output_latency()
	song_position = clock - chart_offset
	song_beat = song_position / seconds_per_beat()


func _looped(stream: AudioStream) -> AudioStream:
	if stream == null:
		return null
	var s: AudioStream = stream.duplicate() as AudioStream
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	elif s is AudioStreamMP3:
		(s as AudioStreamMP3).loop = true
	return s


func _click() -> void:
	_click_player.volume_db = metronome_volume_db
	_click_player.play()


func _load_click() -> AudioStream:
	var base: String = metronome_path.get_basename()
	for ext: String in [metronome_path.get_extension(), "ogg", "wav", "mp3"]:
		var p: String = AudioFiles.find(base + "." + ext)
		if p != "":
			return load(p)
	return _make_click()


func _make_click() -> AudioStreamWAV:
	var rate: int = 44100
	var n: int = int(rate * 0.04)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t: float = float(i) / rate
		data.encode_s16(i * 2, int(sin(TAU * 1400.0 * t) * exp(-t * 90.0) * 0.6 * 32767.0))
	var s: AudioStreamWAV = AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = false
	s.data = data
	return s
