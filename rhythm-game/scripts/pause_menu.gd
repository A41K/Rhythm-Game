class_name PauseMenu
extends CanvasLayer
signal quit_requested

const FONT: Font = preload("res://assets/BitcountGridDouble-VariableFont_CRSV,ELSH,ELXP,slnt,wght.ttf")

var _root: Control
var _quit_button: Button
var _confirm_quit: bool = false
var _controls: ControlsMenu = null
var _settings: SettingsMenu = null


static func open(parent: Node) -> PauseMenu:
	var menu: PauseMenu = PauseMenu.new()
	parent.add_child(menu)
	return menu


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	_build()


func _build() -> void:
	var ui_theme: Theme = Theme.new()
	ui_theme.default_font = FONT
	ui_theme.default_font_size = 24

	_root = Control.new()
	_root.theme = ui_theme
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)

	var title: Label = Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 10)
	box.add_child(title)

	var resume_button: Button = _make_button("Resume", _resume_game)
	box.add_child(resume_button)
	box.add_child(_make_button("Controls", _open_controls))
	box.add_child(_make_button("Settings", _open_settings))
	_quit_button = _make_button("Quit to main menu", _on_quit_pressed)
	box.add_child(_quit_button)

	var hint: Label = Label.new()
	hint.text = "Esc to resume"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 14)
	hint.modulate = Color(1, 1, 1, 0.6)
	box.add_child(hint)

	resume_button.grab_focus()


func _make_button(text: String, callback: Callable) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 52)
	b.pressed.connect(callback)
	return b


func _input(event: InputEvent) -> void:
	if is_instance_valid(_controls) or is_instance_valid(_settings):
		return
	var k: InputEventKey = event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_resume_game()


func _resume_game() -> void:
	get_tree().paused = false
	queue_free()


func _open_controls() -> void:
	_cancel_quit_confirm()
	_root.visible = false
	_controls = ControlsMenu.open(self, false)
	_controls.closed.connect(_on_controls_closed)


func _open_settings() -> void:
	_cancel_quit_confirm()
	_root.visible = false
	_settings = SettingsMenu.open(self, false)
	_settings.closed.connect(_on_settings_closed)


func _on_settings_closed() -> void:
	_settings = null
	_root.visible = true
	_quit_button.get_parent().get_child(1).grab_focus()


func _on_controls_closed() -> void:
	_controls = null
	_root.visible = true
	_quit_button.get_parent().get_child(1).grab_focus()


func _on_quit_pressed() -> void:
	if not _confirm_quit:
		_confirm_quit = true
		_quit_button.text = "Click again to confirm"
		return
	get_tree().paused = false
	quit_requested.emit()
	queue_free()


func _cancel_quit_confirm() -> void:
	_confirm_quit = false
	_quit_button.text = "Quit to main menu"
