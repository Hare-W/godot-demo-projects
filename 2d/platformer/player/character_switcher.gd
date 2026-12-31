class_name CharacterSwitcher
extends Node
## Single-player character switching after the fusion dialogue.
## Both Player nodes stay alive as siblings. Only one is active; the other is
## parked (no input, no physics, no collisions, hidden) and keeps its own
## health and weapon cooldown until it is activated again.
##
## Fused ability flow:
##   1. Tab (switch_character): pay 20 energy, start the 1s cooldown, and let
##      the current character curl into an invincible, gravity-free ball.
##   2. While aiming, holding directions only updates the preview arrow/angle.
##      Releasing all directions returns the preview to zero.
##   3. A second Tab confirms using the direction held at that moment. If the
##      3s timer expires, it also confirms using the direction held then.
##      No direction held at confirmation means switch with zero launch speed.

signal active_player_changed(previous_player: Player, current_player: Player)
signal fusion_ability_unlocked
signal ball_aim_started(player: Player)
signal ball_aim_finished(previous_player: Player, current_player: Player, launch_direction: Vector2)

@export var blue_player_path: NodePath
@export var pink_player_path: NodePath
@export var start_with_blue: bool = true
@export var switch_cooldown: float = 1.0
@export var switch_cost: int = 20
@export var launch_speed: float = 800.0
@export var aim_timeout: float = 3.0
@export var aim_deadzone: float = 0.25

var active_player: Player
var energy_pool: EnergyPool
var fusion_unlocked: bool = false
var is_aiming_ball: bool = false
## Current preview direction while aiming (zero means no direction is held).
var aim_direction: Vector2 = Vector2.ZERO
var last_launch_direction: Vector2 = Vector2.ZERO
var _players: Array[Player] = []
var _active_index: int = 0
var _cooldown_timer: Timer
var _aim_timer: Timer
var _aim_ball: AimBall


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

	_aim_timer = get_node_or_null(^"AimTimer") as Timer
	if _aim_timer == null:
		_aim_timer = Timer.new()
		_aim_timer.name = &"AimTimer"
		add_child(_aim_timer)
	_aim_timer.one_shot = true
	_aim_timer.wait_time = aim_timeout
	if not _aim_timer.timeout.is_connected(_on_aim_timeout):
		_aim_timer.timeout.connect(_on_aim_timeout)

	_aim_ball = get_node_or_null(^"AimBall") as AimBall

	for index in _players.size():
		if index == _active_index:
			_players[index].activate()
		else:
			_players[index].suspend()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"switch_character"):
		if is_aiming_ball:
			confirm_aim()
		else:
			try_switch()
		get_viewport().set_input_as_handled()


## Opens the fused switching ability. Called by the NPC dialogue on "同意".
func unlock_fusion() -> void:
	if fusion_unlocked:
		return
	fusion_unlocked = true
	# PlayerPink was visible as the NPC. Hide it while it is parked; it will
	# reappear at the active player's position when the first switch completes.
	for index in _players.size():
		if index != _active_index:
			_players[index].visible = false
	if energy_pool != null and not energy_pool.enabled:
		energy_pool.enable_energy()
	fusion_ability_unlocked.emit()


## Tab entry point. Before fusion (or during cooldown / aim / low energy) this
## returns false and changes nothing. On success it starts ball aim and charges
## the cost immediately; the actual node swap is completed by _complete_aim().
func try_switch() -> bool:
	if not fusion_unlocked or is_aiming_ball:
		return false
	if _cooldown_timer == null or not _cooldown_timer.is_stopped():
		return false
	if _players.size() < 2:
		return false
	var previous_player: Player = _players[_active_index]
	if not is_instance_valid(previous_player) or not previous_player.is_character_active():
		return false
	if energy_pool == null or not energy_pool.can_afford(switch_cost):
		return false
	if not previous_player.begin_ball_aim():
		return false

	energy_pool.spend(switch_cost)
	_cooldown_timer.start(switch_cooldown)
	is_aiming_ball = true
	aim_direction = Vector2.ZERO
	last_launch_direction = Vector2.ZERO
	if _aim_ball != null:
		_aim_ball.show_at(previous_player.global_position + Vector2(0.0, -14.0), _ball_color_for(previous_player))
	if _aim_timer != null:
		_aim_timer.start(aim_timeout)
	ball_aim_started.emit(previous_player)
	return true


func _physics_process(_delta: float) -> void:
	if not is_aiming_ball:
		return
	# Direction input only changes the preview while aiming. The switch is
	# confirmed by a second Tab or by the 3 second timer below.
	aim_direction = _read_aim_vector()
	if _aim_ball != null:
		_aim_ball.set_aim_direction(aim_direction)


## WASD / arrows combine into eight directions through these actions.
## A controller contributes an arbitrary analog X/Y vector (not just 8 ways).
func _read_aim_vector() -> Vector2:
	var direction := Input.get_vector(
			&"aim_left", &"aim_right", &"aim_up", &"aim_down", aim_deadzone
		)
	if direction.length_squared() > 0.0001:
		return direction.normalized()
	for device in Input.get_connected_joypads():
		var left_stick := Vector2(
				Input.get_joy_axis(device, JOY_AXIS_LEFT_X),
				Input.get_joy_axis(device, JOY_AXIS_LEFT_Y)
			)
		if left_stick.length() > aim_deadzone:
			return left_stick.normalized()
		var right_stick := Vector2(
				Input.get_joy_axis(device, JOY_AXIS_RIGHT_X),
				Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y)
			)
		if right_stick.length() > aim_deadzone:
			return right_stick.normalized()
	return Vector2.ZERO


func _on_aim_timeout() -> void:
	if is_aiming_ball:
		# Timeout also commits the direction currently held, or zero if none.
		_complete_aim(_read_aim_vector())


## Second Tab while aiming: confirm the direction held right now. This does not
## spend energy again; the cost and cooldown were already applied on first Tab.
func confirm_aim() -> bool:
	if not is_aiming_ball:
		return false
	_complete_aim(_read_aim_vector())
	return true


## Finishes the ball phase: switches node instances and optionally launches.
## direction == Vector2.ZERO means confirmation/timeout with no direction held.
func _complete_aim(direction: Vector2) -> void:
	if not is_aiming_ball:
		return
	is_aiming_ball = false
	if _aim_timer != null:
		_aim_timer.stop()
	if _aim_ball != null:
		_aim_ball.hide_ball()
	aim_direction = Vector2.ZERO

	var previous_player: Player = _players[_active_index]
	var next_index: int = 1 - _active_index
	var next_player: Player = _players[next_index]
	if not is_instance_valid(previous_player) or not is_instance_valid(next_player):
		return

	var physics_state: Dictionary = previous_player.capture_physics_state()
	# The ball was frozen. Only the optional launch supplies launch velocity.
	physics_state["velocity"] = Vector2.ZERO
	var launch_direction := Vector2.ZERO
	if direction.length_squared() > 0.0001:
		launch_direction = direction.normalized()
	next_player.activate_from_state(physics_state)
	# Keep the user's flicker fix order: activate the new node before parking
	# the old one. Both are done in the same frame.
	last_launch_direction = launch_direction
	next_player.velocity = launch_direction * launch_speed
	previous_player.suspend()
	_active_index = next_index
	active_player = next_player
	active_player_changed.emit(previous_player, next_player)
	ball_aim_finished.emit(previous_player, next_player, launch_direction)


func _ball_color_for(player: Player) -> Color:
	if player is PlayerPink:
		return Color(1.0, 0.45, 0.76, 1.0)
	return Color(0.24, 0.68, 1.0, 1.0)


func get_cooldown_remaining() -> float:
	return _cooldown_timer.time_left if _cooldown_timer != null else 0.0


## Used by LevelManager to update camera bounds for both persistent players.
func get_players() -> Array[Player]:
	return _players.duplicate()
