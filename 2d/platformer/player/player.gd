class_name Player
extends CharacterBody2D

@warning_ignore("unused_signal")
signal coin_collected()
signal health_changed(current_health: int, maximum_health: int)

const WALK_SPEED = 200.0
const ACCELERATION_SPEED = WALK_SPEED * 12
const JUMP_VELOCITY = -725.0
## Maximum speed at which the player can fall.
const TERMINAL_VELOCITY = 700

## The player listens for input actions appended with this suffix.[br]
## Used to separate controls for multiple players in splitscreen.
@export var action_suffix: String = ""

## Optional replacement for robot.webp. It must use the same 8 x 8 frame grid.
## player_pink.tscn uses this with a generated pink placeholder sheet.
@export var character_texture: Texture2D
@export var max_health: int = 100

@export_group("Taking Damage")
@export var hurt_invulnerability: float = 1.0
@export var knockback_horizontal_speed: float = 380.0
@export var knockback_upward_speed: float = 420.0
@export var knockback_control_lock: float = 0.25

@onready var platform_detector := $PlatformDetector as RayCast2D
@onready var animation_player := $AnimationPlayer as AnimationPlayer
@onready var shoot_timer := $ShootAnimation as Timer
@onready var sprite := $Sprite2D as Sprite2D
@onready var jump_sound := $Jump as AudioStreamPlayer2D
@onready var gun: Gun = sprite.get_node(^"Gun")
@onready var camera := $Camera as Camera2D
var _double_jump_charged: bool = false
var health: int = 0
var _is_active: bool = true
var _inherited_on_floor: bool = false
var _default_collision_layer: int = 0
var _default_collision_mask: int = 0
var _body_shapes: Array[CollisionShape2D] = []
var _hurtbox: Area2D
var _hurtbox_shape: CollisionShape2D
var _invulnerability_left: float = 0.0
var _knockback_lock_left: float = 0.0
var _is_knockback := false
var _is_ball_aiming: bool = false
var overlapping_enemies: Array[Enemy] = []


func _ready() -> void:
	health = max_health
	_default_collision_layer = collision_layer
	_default_collision_mask = collision_mask
	for child in get_children():
		if child is CollisionShape2D:
			_body_shapes.append(child as CollisionShape2D)
	_hurtbox = get_node_or_null(^"Area2D") as Area2D
	if _hurtbox != null:
		_hurtbox_shape = _hurtbox.get_node_or_null(^"CollisionShape2D") as CollisionShape2D
	if character_texture != null:
		sprite.texture = character_texture


func _physics_process(delta: float) -> void:
	if _is_ball_aiming:
		# Ball aim is a controlled pause for this player: no gravity, no input,
		# no attacks and no hurt processing until CharacterSwitcher resolves it.
		velocity = Vector2.ZERO
		return
	for enemy in overlapping_enemies:
		if enemy.is_alive():
			if take_hit(enemy.global_position, enemy.contact_damage):
				break
				
	if _invulnerability_left > 0.0:
		_invulnerability_left = maxf(0.0, _invulnerability_left - delta)
	if is_on_floor() or _inherited_on_floor:
		_double_jump_charged = true
	if Input.is_action_just_pressed("jump" + action_suffix):
		try_jump()
	elif Input.is_action_just_released("jump" + action_suffix) and velocity.y < 0.0:
		# The player let go of jump early, reduce vertical momentum.
		velocity.y *= 0.6
	# Fall.
	velocity.y = minf(TERMINAL_VELOCITY, velocity.y + get_gravity().y * delta)

	if _knockback_lock_left > 0.0:
		# Let the initial knockback velocity carry the whole arc. Gravity is
		# still applied every frame, so the path is a parabola.
		_knockback_lock_left = maxf(0.0, _knockback_lock_left - delta)
	else:
		var direction := Input.get_axis("move_left" + action_suffix, "move_right" + action_suffix) * WALK_SPEED
		velocity.x = move_toward(velocity.x, direction, ACCELERATION_SPEED * delta)

	if not _is_knockback and not is_zero_approx(velocity.x):
		if velocity.x > 0.0:
			sprite.scale.x = 1.0
		else:
			sprite.scale.x = -1.0

	floor_stop_on_slope = platform_detector.is_colliding()
	move_and_slide()
	_inherited_on_floor = false
	if is_on_floor() and _is_knockback:
		_is_knockback = false

	var is_shooting: bool = false
	if Input.is_action_just_pressed("shoot" + action_suffix):
		is_shooting = _perform_attack()

	_update_character_animation(is_shooting)


## Blue keeps the original AnimationPlayer/Sprite2D presentation. Pink
## overrides this hook to drive its own AnimatedSprite2D.
func _update_character_animation(is_shooting: bool) -> void:
	var animation := get_new_animation(is_shooting)
	if animation != animation_player.current_animation and shoot_timer.is_stopped():
		if is_shooting:
			shoot_timer.start()
		animation_player.play(animation)


func get_new_animation(is_shooting: bool = false) -> String:
	var animation_new: String
	if is_on_floor():
		if absf(velocity.x) > 0.1:
			animation_new = "run"
		else:
			animation_new = "idle"
	else:
		if velocity.y > 0.0:
			animation_new = "falling"
		else:
			animation_new = "jumping"
	if is_shooting:
		animation_new += "_weapon"
	return animation_new


func try_jump() -> void:
	if is_on_floor() or _inherited_on_floor:
		jump_sound.pitch_scale = 1.0
	elif _double_jump_charged:
		_double_jump_charged = false
		velocity.x *= 2.5
		jump_sound.pitch_scale = 1.5
	else:
		return
	velocity.y = JUMP_VELOCITY
	jump_sound.play()


## The blue character uses this hook to keep the original gun attack.
## Character variants can override it without duplicating movement code.
func _perform_attack() -> bool:
	return gun.shoot(sprite.scale.x)


func get_facing_direction() -> float:
	return -1.0 if sprite.scale.x < 0.0 else 1.0


func take_damage(amount: int) -> void:
	if amount <= 0:
		return
	health = maxi(0, health - amount)
	health_changed.emit(health, max_health)


func heal(amount: int) -> void:
	if amount <= 0:
		return
	health = mini(max_health, health + amount)
	health_changed.emit(health, max_health)


## Called when this player's hurtbox enters an enemy damage area.
## The horizontal velocity points away from the enemy; the upward velocity
## plus the existing gravity produces the arc. Returns true when damage and
## knockback were actually applied.
func take_hit(source_position: Vector2, amount: int) -> bool:
	if not _is_active or _is_ball_aiming or amount <= 0 or health <= 0:
		return false
	if _invulnerability_left > 0.0:
		return false
	var away_direction := signf(global_position.x - source_position.x)
	if is_zero_approx(away_direction):
		away_direction = -get_facing_direction()
	take_damage(amount)
	velocity.x = away_direction * knockback_horizontal_speed
	velocity.y = -absf(knockback_upward_speed)
	_is_knockback = true
	_knockback_lock_left = knockback_control_lock
	_invulnerability_left = hurt_invulnerability
	_inherited_on_floor = false
	return true


func is_invulnerable() -> bool:
	return _is_ball_aiming or _invulnerability_left > 0.0


## Called by CharacterSwitcher when Tab begins the fused ball-aim ability.
## The player is hidden and frozen in place: no gravity, no attacks, no hurt.
func begin_ball_aim() -> bool:
	if not _is_active or _is_ball_aiming:
		return false
	_is_ball_aiming = true
	velocity = Vector2.ZERO
	_knockback_lock_left = 0.0
	_is_knockback = false
	_inherited_on_floor = false
	visible = false
	_set_hurtbox_enabled(false)
	var touch_ui := get_node_or_null(^"UI") as CanvasLayer
	if touch_ui != null:
		touch_ui.visible = false
	_on_ball_aim_started()
	return true


func is_ball_aiming() -> bool:
	return _is_ball_aiming


func _on_ball_aim_started() -> void:
	pass


## Called by LevelManager right after the active player has been moved into a
## freshly loaded level. Health, energy and weapon cooldown timers are kept;
## only transient per-level physics/reference state is reset.
func prepare_for_level_transition(spawn_position: Vector2) -> void:
	global_position = spawn_position
	velocity = Vector2.ZERO
	_knockback_lock_left = 0.0
	_is_knockback = false
	_inherited_on_floor = false
	_double_jump_charged = false
	_invulnerability_left = 0.0
	overlapping_enemies.clear()
	_on_level_transition()


func _on_level_transition() -> void:
	pass


## Everything needed to continue the current jump/fall on another Player node.
## Health and weapon cooldowns are intentionally not included: they stay with
## each suspended instance.
func capture_physics_state() -> Dictionary:
	return {
		"global_position": global_position,
		"velocity": velocity,
		"facing": get_facing_direction(),
		"double_jump_charged": _double_jump_charged,
		"was_on_floor": is_on_floor() or _inherited_on_floor,
		"camera_viewport": camera.custom_viewport,
		"invulnerability_left": _invulnerability_left,
		"knockback_lock_left": _knockback_lock_left,
	}


func activate_from_state(state: Dictionary) -> void:
	var saved_position: Vector2 = state.get("global_position", global_position)
	var saved_velocity: Vector2 = state.get("velocity", velocity)
	global_position = saved_position
	velocity = saved_velocity
	sprite.scale.x = float(state.get("facing", 1.0))
	_double_jump_charged = bool(state.get("double_jump_charged", false))
	_inherited_on_floor = bool(state.get("was_on_floor", false))
	_invulnerability_left = float(state.get("invulnerability_left", 0.0))
	_knockback_lock_left = float(state.get("knockback_lock_left", 0.0))
	var saved_viewport: Viewport = state.get("camera_viewport") as Viewport
	_activate(saved_viewport)


## Used for the initially active character. It does not reset health or timers.
func activate() -> void:
	_activate(camera.custom_viewport)


## Hide and fully park this character. It keeps its own health, attack cooldown
## and other local state for the next time it is activated.
func suspend() -> void:
	if not _is_active:
		return
	_is_ball_aiming = false
	_is_knockback = false
	overlapping_enemies.clear()
	_on_deactivated()
	_is_active = false
	camera.enabled = false
	process_mode = Node.PROCESS_MODE_DISABLED
	visible = false
	set_physics_process(false)
	collision_layer = 0
	collision_mask = 0
	for shape in _body_shapes:
		if is_instance_valid(shape):
			shape.set_deferred("disabled", true)
	_set_hurtbox_enabled(false)
	var touch_ui := get_node_or_null(^"UI") as CanvasLayer
	if touch_ui != null:
		touch_ui.visible = false


func is_character_active() -> bool:
	return _is_active


func _activate(saved_viewport: Viewport) -> void:
	_is_active = true
	_is_ball_aiming = false
	process_mode = Node.PROCESS_MODE_INHERIT
	visible = true
	set_physics_process(true)
	collision_layer = _default_collision_layer
	collision_mask = _default_collision_mask
	for shape in _body_shapes:
		if is_instance_valid(shape):
			shape.set_deferred("disabled", false)
	_set_hurtbox_enabled(true)
	var touch_ui := get_node_or_null(^"UI") as CanvasLayer
	if touch_ui != null:
		touch_ui.visible = true
	if saved_viewport != null:
		# Camera2D.custom_viewport rejects null; an unset custom viewport
		# already means "use this node's own Viewport".
		camera.custom_viewport = saved_viewport
	camera.enabled = true
	camera.make_current()
	_on_activated()


func _on_activated() -> void:
	pass


func _on_deactivated() -> void:
	pass


func _set_hurtbox_enabled(enabled: bool) -> void:
	if _hurtbox == null:
		return
	_hurtbox.set_deferred("monitoring", enabled)
	if _hurtbox_shape != null:
		_hurtbox_shape.set_deferred("disabled", not enabled)


func _on_area_2d_area_entered(area: Area2D) -> void:
	var enemy := area.get_parent() as Enemy
	if enemy == null or not enemy.is_alive():
		return

	if not overlapping_enemies.has(enemy):
		overlapping_enemies.append(enemy)

func _on_area_2d_area_exited(area: Area2D) -> void:
	var enemy := area.get_parent() as Enemy
	if enemy != null:
		overlapping_enemies.erase(enemy)
