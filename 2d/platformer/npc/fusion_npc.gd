class_name FusionNPC
extends Node2D
## Single-player fusion NPC. It borrows the parked PlayerPink node as its
## visual (same art as the playable pink form), but keeps that node parked:
## process disabled, collisions off, no input and no camera.
##
## Pressing the interact key nearby opens FusionDialogue while the SceneTree
## is paused. "不同意" leaves everything unchanged and can be asked again.
## "同意" unlocks CharacterSwitcher and removes this NPC.

@export var switcher_path: NodePath
@export var pink_player_path: NodePath
@export var dialogue_path: NodePath
@export var interaction_radius: float = 70.0

@onready var _prompt: Label = $Prompt

var _switcher: CharacterSwitcher
var _pink_player: PlayerPink
var _dialogue: FusionDialogue
var _player_in_range: bool = false
var _level_active: bool = true


func _ready() -> void:
	_switcher = get_node_or_null(switcher_path) as CharacterSwitcher
	_pink_player = get_node_or_null(pink_player_path) as PlayerPink
	_dialogue = get_node_or_null(dialogue_path) as FusionDialogue
	if _switcher == null or _pink_player == null or _dialogue == null:
		push_error("FusionNPC has missing switcher, PlayerPink or dialogue reference.")
		set_physics_process(false)
		return
	_prompt.visible = false
	_dialogue.accepted.connect(_on_dialogue_accepted)
	_dialogue.declined.connect(_on_dialogue_declined)
	_show_npc_visual()


## LevelManager calls this when the current level changes. The NPC belongs to
## level 1 only; hiding the NPC also hides the parked PlayerPink visual.
func set_level_active(active: bool) -> void:
	_level_active = active
	_player_in_range = false
	_prompt.visible = false
	set_physics_process(active)
	set_process_unhandled_input(active)
	if _switcher == null or _pink_player == null or _switcher.fusion_unlocked:
		return
	if active:
		_show_npc_visual()
	else:
		_pink_player.visible = false


func _show_npc_visual() -> void:
	# CharacterSwitcher._ready() parked pink (hidden, process_mode disabled,
	# collision layer/mask zero, hurtbox/shape disabled). Only make the node
	# visible again and pose its sprite; do not re-enable any gameplay part.
	_pink_player.visible = true
	var animated := _pink_player.get_node_or_null(^"AnimatedSprite2D") as AnimatedSprite2D
	if animated != null:
		animated.play(&"idle")
		animated.pause()
		animated.frame = 0
		animated.flip_h = false


func _physics_process(_delta: float) -> void:
	if not _level_active or _switcher == null or _switcher.fusion_unlocked:
		_player_in_range = false
		_prompt.visible = false
		return
	var active := _switcher.active_player
	_player_in_range = (
			is_instance_valid(active)
			and active.is_character_active()
			and active.global_position.distance_to(global_position) <= interaction_radius
		)
	_prompt.visible = _player_in_range and not _dialogue.is_open()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"interact"):
		return
	if not _level_active or _switcher == null or _switcher.fusion_unlocked or not _player_in_range or _dialogue.is_open():
		return
	if _dialogue.open():
		_prompt.visible = false
		get_viewport().set_input_as_handled()


func _on_dialogue_declined() -> void:
	# Nothing changed: NPC stays, energy stays disabled, can interact again.
	_prompt.visible = _player_in_range


func _on_dialogue_accepted() -> void:
	if _switcher == null or _switcher.fusion_unlocked:
		return
	_switcher.unlock_fusion()
	_prompt.visible = false
	set_physics_process(false)
	set_process_unhandled_input(false)
	queue_free()
