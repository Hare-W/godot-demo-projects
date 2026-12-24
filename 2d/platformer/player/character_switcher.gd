class_name CharacterSwitcher
extends Node
## Single-player character switch controller.
## Both Player nodes stay alive as siblings. Only one is active; the other is
## parked (no input, no physics, no collisions, hidden) and keeps its own
## health and weapon cooldown until it is activated again.

signal active_player_changed(previous_player: Player, current_player: Player)

@export var blue_player_path: NodePath
@export var pink_player_path: NodePath
@export var start_with_blue: bool = true
@export var switch_cooldown: float = 1.0
@export var switch_cost: int = 20

var active_player: Player
var energy_pool: EnergyPool
var _players: Array[Player] = []
var _active_index: int = 0
var _cooldown_timer: Timer


func _ready() -> void:
	var blue_player := get_node_or_null(blue_player_path) as Player
	var pink_player := get_node_or_null(pink_player_path) as Player
	if blue_player == null or pink_player == null:
		push_error("CharacterSwitcher needs valid blue/pink Player paths.")
		set_process_unhandled_input(false)
		return
	_players = [blue_player, pink_player]
	_active_index = 0 if start_with_blue else 1
	active_player = _players[_active_index]
	energy_pool = get_node_or_null(^"Energy") as EnergyPool

	_cooldown_timer = get_node_or_null(^"SwitchCooldown") as Timer
	if _cooldown_timer == null:
		_cooldown_timer = Timer.new()
		_cooldown_timer.name = &"SwitchCooldown"
		add_child(_cooldown_timer)
	_cooldown_timer.one_shot = true
	_cooldown_timer.wait_time = switch_cooldown

	for index in _players.size():
		if index == _active_index:
			_players[index].activate()
		else:
			_players[index].suspend()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"switch_character"):
		try_switch()
		get_viewport().set_input_as_handled()

## Replaces the active node now, unless the 1 second switch cooldown is busy.
## Also callable from automated checks.
func try_switch() -> bool:
	if _cooldown_timer == null or not _cooldown_timer.is_stopped():
		return false
	if _players.size() < 2:
		return false
	var previous_player: Player = _players[_active_index]
	var next_index: int = 1 - _active_index
	var next_player: Player = _players[next_index]
	if not is_instance_valid(previous_player) or not is_instance_valid(next_player):
		return false
	if not previous_player.is_character_active():
		return false
	if energy_pool == null or not energy_pool.can_afford(switch_cost):
		return false

	var physics_state: Dictionary = previous_player.capture_physics_state()
	if not energy_pool.spend(switch_cost):
		return false
	next_player.activate_from_state(physics_state)
	previous_player.suspend()
	_active_index = next_index
	active_player = next_player
	_cooldown_timer.start(switch_cooldown)
	active_player_changed.emit(previous_player, next_player)
	return true


func get_cooldown_remaining() -> float:
	return _cooldown_timer.time_left if _cooldown_timer != null else 0.0
