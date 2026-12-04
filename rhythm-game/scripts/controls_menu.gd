class_name ControlsMenu
extends CanvasLayer
signal closed

const SCENE_PATH: String = "res://scenes/controls_menu.tscn"
const FADE_TIME: float = 0.15
const UNBOUND_TEXT: String = "—"
const HELP_TEXT: String = "Click a key box, then press the new key.\nRight-click clears a box.  Esc goes back."
const UI_FONT: Font = preload("res://assets/BitcountGridDouble-VariableFont_CRSV,ELSH,ELXP,slnt,wght.ttf")
static var _instance: ControlsMenu = null

var _buttons: Dictionary = {}
var _capture_action: String = ""
var _capture_slot: int = 0
var _pause_tree: bool = false
var _was_paused: bool = false
var _confirm_reset: bool = false
var _pulse: Tween = null
var _old_focus: Control = null

@onready var _root: Control = %Root
@onready var _rows: VBoxContainer = %Rows
@onready var _status: Label = %Status
@onready var _reset: Button = %Reset
@onready var _close_button: Button = %Close
@onready var _header_template: Label = %HeaderTemplate
@onready var _row_template: HBoxContainer = %RowTemplate


static func open(parent: Node, pause_tree: bool = false) -> ControlsMenu:
	if is_instance_valid(_instance):
		return _instance
	var menu: ControlsMenu = (load(SCENE_PATH) as PackedScene).instantiate() as ControlsMenu
	menu._pause_tree = pause_tree
	parent.add_child(menu)
	_instance = menu
	return menu


func _ready() -> void:
	InputConfig.setup()
	_apply_font()
	if _pause_tree:
		_was_paused = get_tree().paused
		get_tree().paused = true
	_old_focus = get_viewport().gui_get_focus_owner()
	_build_rows()
	_reset.pressed.connect(_on_reset)
	_close_button.pressed.connect(_close)
	_status.text = HELP_TEXT
	_refresh()
	if not _buttons.is_empty():
		(_buttons.values()[0] as Button).grab_focus()
	_root.modulate.a = 0.0
	create_tween().tween_property(_root, "modulate:a", 1.0, FADE_TIME)


func _build_rows() -> void:
	var last_group: String = ""
	for entry: Array in InputConfig.ACTIONS:
		if entry[2] != last_group:
			last_group = entry[2]
			var header: Label = _header_template.duplicate() as Label
			header.text = InputConfig.GROUP_TITLES[last_group]
			_rows.add_child(header)
		var row: HBoxContainer = _row_template.duplicate() as HBoxContainer
		(row.get_node("ActionName") as Label).text = entry[1]
		for slot in 2:
			var b: Button = row.get_node("Key%d" % slot) as Button
			b.pressed.connect(_begin_capture.bind(entry[0], slot))
			b.gui_input.connect(_on_key_gui_input.bind(entry[0], slot))
			_buttons["%s:%d" % [entry[0], slot]] = b
		_rows.add_child(row)

func _apply_font() -> void:
	var t: Theme = (_root.theme.duplicate() as Theme) if _root.theme != null else Theme.new()
	t.default_font = UI_FONT
	t.default_font_size = 18
	_root.theme = t

func _refresh() -> void:
	for id: String in _buttons:
		var parts: PackedStringArray = id.split(":")
		var b: Button = _buttons[id]
		var code: int = InputConfig.get_key(parts[0], int(parts[1]))
		var waiting: bool = parts[0] == _capture_action and int(parts[1]) == _capture_slot
		b.self_modulate = Color.WHITE
		if waiting:
			b.text = "Press a key..."
		elif code <= 0:
			b.text = UNBOUND_TEXT
			b.self_modulate = Color(1, 1, 1, 0.55)
		else:
			b.text = InputConfig.key_name(code)


func _begin_capture(action: String, slot: int) -> void:
	_end_capture()
	_cancel_reset()
	_capture_action = action
	_capture_slot = slot
	_status.text = "Press the new key...\nEsc cancels, Backspace clears."
	_refresh()
	var b: Button = _buttons["%s:%d" % [action, slot]]
	b.grab_focus()
	_pulse = create_tween().set_loops()
	_pulse.tween_property(b, "modulate:a", 0.4, 0.35)
	_pulse.tween_property(b, "modulate:a", 1.0, 0.35)


func _end_capture() -> void:
	if _pulse != null:
		_pulse.kill()
		_pulse = null
	if _capture_action != "":
		(_buttons["%s:%d" % [_capture_action, _capture_slot]] as Button).modulate.a = 1.0
	_capture_action = ""


func _on_key_gui_input(event: InputEvent, action: String, slot: int) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_RIGHT:
		return
	_end_capture()
	_cancel_reset()
	InputConfig.clear(action, slot)
	_status.text = "Cleared."
	_refresh()

func _on_reset() -> void:
	_end_capture()
	if not _confirm_reset:
		_confirm_reset = true
		_reset.text = "Click to confirm"
		_status.text = "This replaces all your keys with the defaults."
	else:
		_cancel_reset()
		InputConfig.reset_defaults()
		_status.text = "Back to the default controls."
	_refresh()


func _cancel_reset() -> void:
	_confirm_reset = false
	_reset.text = "Reset to defaults"


func _input(event: InputEvent) -> void:
	var k: InputEventKey = event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	var code: int = k.physical_keycode
	if code == KEY_NONE:
		code = k.keycode
	if _capture_action != "":
		get_viewport().set_input_as_handled()
		if code == KEY_ESCAPE:
			_status.text = "Cancelled."
		elif code == KEY_BACKSPACE or code == KEY_DELETE:
			InputConfig.clear(_capture_action, _capture_slot)
			_status.text = "Cleared."
		else:
			var note: String = InputConfig.rebind(_capture_action, _capture_slot, code)
			_status.text = "Bound to %s.  %s" % [InputConfig.key_name(code), note]
		_end_capture()
		_refresh()
	elif code == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	if _pause_tree:
		get_tree().paused = _was_paused
	if is_instance_valid(_old_focus):
		_old_focus.grab_focus()
	closed.emit()
	_instance = null
	queue_free()
