class_name ControlsMenu
extends CanvasLayer

signal closed

static var _instance: ControlsMenu = null

var _buttons: Dictionary = {}
var _capture_action: String = ""
var _capture_slot: int = 0
var _status: Label
var _pause_tree: bool = false
var _was_paused: bool = false


static func open(parent: Node, pause_tree: bool = false) -> ControlsMenu:
	if is_instance_valid(_instance):
		return _instance
	var menu: ControlsMenu = ControlsMenu.new()
	menu._pause_tree = pause_tree
	parent.add_child(menu)
	_instance = menu
	return menu


func _ready() -> void:
	InputConfig.setup()
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _pause_tree:
		_was_paused = get_tree().paused
		get_tree().paused = true
	_build()
	_refresh()


func _build() -> void:
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.90)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	center.add_child(panel)
	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	panel.add_child(margin)
	var box: VBoxContainer = VBoxContainer.new()
	box.custom_minimum_size = Vector2(500, 0)
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)

	var title: Label = Label.new()
	title.text = "Controls"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)

	var last_group: String = ""
	for entry: Array in InputConfig.ACTIONS:
		if entry[2] != last_group:
			last_group = entry[2]
			var header: Label = Label.new()
			header.text = InputConfig.GROUP_TITLES[last_group]
			header.add_theme_color_override("font_color", Color("9aa3c7"))
			box.add_child(header)
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var label: Label = Label.new()
		label.text = entry[1]
		label.custom_minimum_size = Vector2(190, 0)
		row.add_child(label)
		for slot in 2:
			var b: Button = Button.new()
			b.custom_minimum_size = Vector2(130, 32)
			b.focus_mode = Control.FOCUS_NONE
			b.pressed.connect(_begin_capture.bind(entry[0], slot))
			row.add_child(b)
			_buttons["%s:%d" % [entry[0], slot]] = b
		box.add_child(row)

	_status = Label.new()
	_status.text = "Click a key box, then press the new key.  Esc cancels, Backspace clears."
	_status.add_theme_font_size_override("font_size", 13)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)

	var bottom: HBoxContainer = HBoxContainer.new()
	var reset: Button = Button.new()
	reset.text = "Reset to defaults"
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(_on_reset)
	bottom.add_child(reset)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
	var close: Button = Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(100, 0)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(_close)
	bottom.add_child(close)
	box.add_child(bottom)


func _refresh() -> void:
	for id: String in _buttons:
		var parts: PackedStringArray = id.split(":")
		var b: Button = _buttons[id]
		if parts[0] == _capture_action and int(parts[1]) == _capture_slot:
			b.text = "Press a key..."
		else:
			b.text = InputConfig.key_name(InputConfig.get_key(parts[0], int(parts[1])))


func _begin_capture(action: String, slot: int) -> void:
	_capture_action = action
	_capture_slot = slot
	_status.text = "Press the new key..."
	_refresh()


func _on_reset() -> void:
	_capture_action = ""
	InputConfig.reset_defaults()
	_status.text = "Back to the default controls."
	_refresh()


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
		_capture_action = ""
		_refresh()
	elif code == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	if _pause_tree:
		get_tree().paused = _was_paused
	closed.emit()
	_instance = null
	queue_free()
