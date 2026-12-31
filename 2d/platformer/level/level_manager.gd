class_name LevelManager
extends Node
## Owns the single-player current level. Only one level scene is in the tree
## at a time. Actors (players, switcher, energy, NPC) live outside World, so
## their state survives while the level node is replaced.

signal level_changed(previous_level_id: StringName, current_level_id: StringName)

const LEVEL_SCENES: Dictionary = {
	&"level_1": "res://level/level.tscn",
	&"level_2": "res://level/level_2.tscn",
	&"level_3": "res://level/level_3.tscn",
}
const SPAWN_START: StringName = &"start"
const ENTER_FROM_LEFT: StringName = &"from_left"
const ENTER_FROM_RIGHT: StringName = &"from_right"

@export var start_level_id: StringName = &"level_1"
@export var world_path: NodePath = ^"../World"
@export var switcher_path: NodePath = ^"../Actors/CharacterSwitcher"
@export var npc_path: NodePath = ^"../Actors/FusionNPC"

var current_level: LevelData
var current_level_id: StringName = &""
var _world: Node2D
var _switcher: CharacterSwitcher
var _transition_lock: float = 0.0


func _ready() -> void:
	_world = get_node_or_null(world_path) as Node2D
	_switcher = get_node_or_null(switcher_path) as CharacterSwitcher
	if _world == null or _switcher == null:
		push_error("LevelManager needs World and CharacterSwitcher paths.")
		set_physics_process(false)
		return
	_load_level(start_level_id, SPAWN_START)


func _physics_process(delta: float) -> void:
	if _transition_lock > 0.0:
		_transition_lock = maxf(0.0, _transition_lock - delta)
		return
	if current_level == null or _switcher == null or _switcher.is_aiming_ball:
		return
	var active_player: Player = _switcher.active_player
	if not is_instance_valid(active_player) or not active_player.is_character_active():
		return
	var player_position := active_player.global_position
	if current_level.exit_left_target != &"" \
			and _rect_is_enabled(current_level.exit_left_rect) \
			and current_level.exit_left_rect.has_point(player_position):
		_load_level(current_level.exit_left_target, ENTER_FROM_RIGHT)
	elif current_level.exit_right_target != &"" \
			and _rect_is_enabled(current_level.exit_right_rect) \
			and current_level.exit_right_rect.has_point(player_position):
		_load_level(current_level.exit_right_target, ENTER_FROM_LEFT)


func _rect_is_enabled(rect: Rect2) -> bool:
	return rect.size.x > 0.0 and rect.size.y > 0.0


## Replaces the World child. Old enemies, coins, platforms and effects are
## removed with the old level. Actors remain untouched apart from spawning the
## active player at the new level's entry point.
func _load_level(level_id: StringName, entry: StringName) -> void:
	if not LEVEL_SCENES.has(level_id):
		push_error("Unknown level id: " + str(level_id))
		return
	var level_scene := load(LEVEL_SCENES[level_id]) as PackedScene
	if level_scene == null:
		push_error("Can't load level scene: " + str(LEVEL_SCENES[level_id]))
		return
	var previous_id := current_level_id
	if is_instance_valid(current_level):
		_world.remove_child(current_level)
		current_level.queue_free()
		current_level = null
	# Bullets are children of the active player's Gun, not of the old level.
	# They are still transient level content and must not leak into the next one.
	_clear_projectiles()

	var new_level := level_scene.instantiate() as LevelData
	if new_level == null:
		push_error("Level scene root must use level.gd (LevelData).")
		return
	_world.add_child(new_level)
	current_level = new_level
	current_level_id = level_id
	_spawn_active_player(new_level, entry)
	_apply_camera_bounds(new_level.camera_bounds)
	_sync_npc_for_level(new_level)
	_transition_lock = 0.2
	level_changed.emit(previous_id, level_id)


func _clear_projectiles() -> void:
	get_tree().call_group(&"bullets", &"queue_free")


func _spawn_active_player(level: LevelData, entry: StringName) -> void:
	var spawn := level.start_spawn
	if entry == ENTER_FROM_LEFT:
		spawn = level.enter_from_left_spawn
	elif entry == ENTER_FROM_RIGHT:
		spawn = level.enter_from_right_spawn
	var active_player := _switcher.active_player
	if is_instance_valid(active_player):
		active_player.prepare_for_level_transition(spawn)


func _apply_camera_bounds(bounds: Rect2) -> void:
	var left := roundi(bounds.position.x)
	var top := roundi(bounds.position.y)
	var right := roundi(bounds.end.x)
	var bottom := roundi(bounds.end.y)
	for player in _switcher.get_players():
		player.camera.limit_left = left
		player.camera.limit_top = top
		player.camera.limit_right = right
		player.camera.limit_bottom = bottom
	if is_instance_valid(_switcher.active_player):
		_switcher.active_player.camera.force_update_scroll()


func _sync_npc_for_level(level: LevelData) -> void:
	var npc := get_node_or_null(npc_path) as FusionNPC
	if npc != null:
		npc.set_level_active(level.level_id == &"level_1")
