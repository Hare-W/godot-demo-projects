class_name Game
extends Node


@onready var _pause_menu := $InterfaceLayer/PauseMenu as PauseMenu
@onready var _fusion_dialogue := get_node_or_null(^"FusionDialogue") as FusionDialogue

@onready var enemy: Enemy = get_node_or_null(^"Level/Enemies/Enemy8") as Enemy

func _unhandled_input(input_event: InputEvent) -> void:
	if _fusion_dialogue != null and _fusion_dialogue.is_open():
		return
	if input_event.is_action_pressed(&"toggle_fullscreen"):
		var mode := DisplayServer.window_get_mode()
		if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or \
				mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		get_tree().root.set_input_as_handled()

	elif input_event.is_action_pressed(&"toggle_pause"):
		var tree := get_tree()
		tree.paused = not tree.paused
		if tree.paused:
			_pause_menu.open()
		else:
			_pause_menu.close()
		get_tree().root.set_input_as_handled()


func _on_ready() -> void:
	if enemy != null and not enemy.died.is_connected(_on_enemy_health_changed):
		enemy.died.connect(_on_enemy_health_changed)

func _on_enemy_health_changed(enemy: Enemy):
	print("enemy health changed")
