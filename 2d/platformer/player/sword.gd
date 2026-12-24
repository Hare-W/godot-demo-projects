class_name Sword
extends Area2D
## Short-range melee for PlayerPink.
## The Area2D only monitors the enemies layer (bit value 2) and is enabled
## only for the active part of a swing. It never changes the player's velocity,
## so attacking in the air keeps the current jump/fall.

@export var cooldown: float = 0.35
@export var swing_duration: float = 0.24
@export var hitbox_active_from: float = 0.03
@export var hitbox_active_to: float = 0.16
@export var hitbox_offset: float = 43.0
## Same damage per hit as Bullet: Enemy.HIT_DAMAGE == 1.
@export var damage: int = Enemy.HIT_DAMAGE

@onready var _pivot: Node2D = $Pivot
@onready var _hit_shape: CollisionShape2D = $CollisionShape2D
@onready var _cooldown_timer: Timer = $Cooldown

var _facing: float = 1.0
var _swinging: bool = false
var _elapsed: float = 0.0
var _hitbox_is_active: bool = false
var _already_hit: Array[Enemy] = []
var _swing_tween: Tween


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	_cooldown_timer.one_shot = true
	_cooldown_timer.wait_time = cooldown
	monitoring = false
	monitorable = false
	_hit_shape.disabled = true
	set_physics_process(false)
	visible = false
	set_facing(1.0)


func set_facing(direction: float) -> void:
	_facing = -1.0 if direction < 0.0 else 1.0
	# Pivot is visual only. The Area2D itself is kept unrotated; its rectangle
	# is moved to the front side so the hitbox always follows the facing sign.
	_pivot.scale.x = _facing
	_hit_shape.position.x = hitbox_offset * _facing


func is_swinging() -> bool:
	return _swinging


func try_attack(direction: float) -> bool:
	if _swinging or not _cooldown_timer.is_stopped():
		return false
	set_facing(direction)
	_swinging = true
	_elapsed = 0.0
	_hitbox_is_active = false
	_already_hit.clear()
	visible = true
	modulate = Color.WHITE
	_pivot.rotation = -1.15

	if _swing_tween != null and _swing_tween.is_valid():
		_swing_tween.kill()
	_swing_tween = create_tween()
	_swing_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_swing_tween.tween_property(_pivot, ^"rotation", 1.15, swing_duration)
	_swing_tween.parallel().tween_property(
			self, ^"modulate:a", 0.0, swing_duration
		).set_ease(Tween.EASE_IN)

	_cooldown_timer.start(cooldown)
	set_physics_process(true)
	return true


## Ends an in-progress swing immediately (used when switching characters or
## pausing a character). It does not reset the independent attack cooldown.
func cancel_attack() -> void:
	if _swing_tween != null and _swing_tween.is_valid():
		_swing_tween.kill()
	_swing_tween = null
	_swinging = false
	_elapsed = 0.0
	_already_hit.clear()
	_set_hitbox_active(false)
	set_physics_process(false)
	visible = false
	modulate = Color.WHITE
	_pivot.rotation = 0.0


func _physics_process(delta: float) -> void:
	if not _swinging:
		return
	_elapsed += delta
	if not _hitbox_is_active \
			and _elapsed >= hitbox_active_from \
			and _elapsed <= hitbox_active_to:
		_set_hitbox_active(true)
	elif _hitbox_is_active and _elapsed >= hitbox_active_to:
		_set_hitbox_active(false)
	if _elapsed >= swing_duration:
		_finish_swing()


func _finish_swing() -> void:
	_swinging = false
	_set_hitbox_active(false)
	set_physics_process(false)
	visible = false
	modulate = Color.WHITE
	_pivot.rotation = 0.0


func _set_hitbox_active(active: bool) -> void:
	_hitbox_is_active = active
	set_deferred("monitoring", active)
	_hit_shape.set_deferred("disabled", not active)


func _on_body_entered(body: Node2D) -> void:
	if not _hitbox_is_active or not (body is Enemy):
		return
	var enemy := body as Enemy
	if not is_instance_valid(enemy) or enemy in _already_hit:
		return
	_already_hit.append(enemy)
	# The enemy owns its hit points; five damage points trigger its existing
	# destroy() death path. _already_hit limits one hit per enemy per swing.
	enemy.take_damage(damage)
