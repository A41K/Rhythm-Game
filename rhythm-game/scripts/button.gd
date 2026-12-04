extends Control

func _on_start_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/room.tscn")

func _on_start_2_pressed() -> void:
	ControlsMenu.open(self)


func _on_settings_pressed() -> void:
	SettingsMenu.open(self)
