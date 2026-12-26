class_name FusionDialogue
extends CanvasLayer
## Modal "合体" question shown by FusionNPC. It pauses the SceneTree while it
## is open, so it itself runs with process_mode = ALWAYS (set in the scene).

signal accepted
signal declined

@onready var _agree_button: Button = $Root/Center/Panel/VBox/Buttons/AgreeButton
@onready var _disagree_button: Button = $Root/Center/Panel/VBox/Buttons/DisagreeButton


func _ready() -> void:
	hide()
	set_process_input(false)


func is_open() -> bool:
	return visible


func open() -> bool:
	if visible:
		return false
	show()
	set_process_input(true)
	get_tree().paused = true
	# "不同意" is the default focus so a stray Enter cannot fuse accidentally.
	_disagree_button.grab_focus()
	return true


func _input(event: InputEvent) -> void:
	if not visible:
		return
	# Esc / controller B / Pause: treat as "不同意" and do not let Game toggle
	# the pause menu underneath this modal dialogue.
	if event.is_action_pressed(&"toggle_pause") or event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_disagree_pressed()


func _close() -> void:
	hide()
	set_process_input(false)
	get_tree().paused = false


func _on_agree_pressed() -> void:
	if not visible:
		return
	_close()
	accepted.emit()


func _on_disagree_pressed() -> void:
	if not visible:
		return
	_close()
	declined.emit()
