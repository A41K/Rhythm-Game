class_name SettingsMenu
extends CanvasLayer
signal closed

const SCENE_PATH: String = "res://scenes/settings_menu.tscn"
const SAVE_PATH: String = "user://settings.cfg"
const MUSIC_BUS: String = "Music"
const FADE_TIME: float = 0.15

static var music_volume: float = 1.0
static var _instance: SettingsMenu = null

var _pause_tree: bool = false
var _was_paused: bool = false
var _old_focus: Control = null

@onready var _root: Control = %Root
@onready var _slider: HSlider = %MusicSlider
@onready var _value_label: Label = %MusicValue
@onready var _close_button: Button = %Close

static func setup_audio() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		music_volume = clampf(float(cfg.get_value("audio", "music_volume", 1.0)), 0.0, 1.0)
	if AudioServer.get_bus_index(MUSIC_BUS) == -1:
		AudioServer.add_bus()
		var i: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, MUSIC_BUS)
		AudioServer.set_bus_send(i, "Master")
	_apply_music_volume()


static func set_music_volume(value: float) -> void:
	music_volume = clampf(value, 0.0, 1.0)
	_apply_music_volume()


static func save() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load(SAVE_PATH)  
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.save(SAVE_PATH)


static func _apply_music_volume() -> void:
	var i: int = AudioServer.get_bus_index(MUSIC_BUS)
	if i == -1:
		return
	AudioServer.set_bus_mute(i, music_volume <= 0.001)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(music_volume, 0.001)))


static func open(parent: Node, pause_tree: bool = false) -> SettingsMenu:
	if is_instance_valid(_instance):
		return _instance
	var menu: SettingsMenu = (load(SCENE_PATH) as PackedScene).instantiate() as SettingsMenu
	menu._pause_tree = pause_tree
	parent.add_child(menu)
	_instance = menu
	return menu


func _ready() -> void:
	if _pause_tree:
		_was_paused = get_tree().paused
		get_tree().paused = true
	_old_focus = get_viewport().gui_get_focus_owner()
	_slider.value = roundf(music_volume * 100.0)
	_update_label()
	_slider.value_changed.connect(_on_slider_changed)
	_slider.drag_ended.connect(func(_changed: bool) -> void: save())
	_close_button.pressed.connect(_close)
	_slider.grab_focus()
	_root.modulate.a = 0.0
	create_tween().tween_property(_root, "modulate:a", 1.0, FADE_TIME)


func _on_slider_changed(value: float) -> void:
	set_music_volume(value / 100.0)
	_update_label()


func _update_label() -> void:
	_value_label.text = "%d%%" % roundi(music_volume * 100.0)


func _input(event: InputEvent) -> void:
	var k: InputEventKey = event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	save()
	if _pause_tree:
		get_tree().paused = _was_paused
	if is_instance_valid(_old_focus):
		_old_focus.grab_focus()
	closed.emit()
	_instance = null
	queue_free()
