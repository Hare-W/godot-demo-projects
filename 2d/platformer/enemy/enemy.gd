class_name Enemy
extends CharacterBody2D

signal health_changed(current_health: int, maximum_health: int)
signal died(enemy: Enemy)

enum State {
	WALKING,
	DEAD,
}

const WALK_SPEED := 22.0
const MAX_HEALTH := 5
const HIT_DAMAGE := 1

@export var max_health: int = MAX_HEALTH
## Damage dealt to a player whose hurtbox enters this enemy's Area2D.
@export var contact_damage: int = 1

var _state: int = State.WALKING
var health: int = 0

@onready var platform_detector := $PlatformDetector as RayCast2D
@onready var floor_detector_left := $FloorDetectorLeft as RayCast2D
@onready var floor_detector_right := $FloorDetectorRight as RayCast2D
@onready var sprite := $Sprite2D as Sprite2D
@onready var animation_player := $AnimationPlayer as AnimationPlayer
@onready var _hit_sound := $Hit as AudioStreamPlayer2D
@onready var _damage_area := $Area2D as Area2D
var _hit_tween: Tween


func _ready() -> void:
	health = max_health


func _physics_process(delta: float) -> void:
	if _state == State.WALKING and velocity.is_zero_approx():
		velocity.x = WALK_SPEED
	velocity += get_gravity() * delta
	if not floor_detector_left.is_colliding():
		velocity.x = WALK_SPEED
	elif not floor_detector_right.is_colliding():
		velocity.x = -WALK_SPEED

	if is_on_wall():
		velocity.x = -velocity.x

	move_and_slide()

	if velocity.x > 0.0:
		sprite.scale.x = 0.8
	elif velocity.x < 0.0:
		sprite.scale.x = -0.8

	var animation := get_new_animation()
	if animation != animation_player.current_animation:
		animation_player.play(animation)


## Applies damage to this enemy. Bullets and the sword both pass 1 damage.
## Returns true when the hit was applied (the enemy was still alive).
func take_damage(amount: int = HIT_DAMAGE) -> bool:
	if amount <= 0 or _state != State.WALKING:
		return false
	health = maxi(0, health - amount)
	health_changed.emit(health, max_health)
	if health == 0:
		destroy()
	else:
		_play_hit_feedback()
	return true


func is_alive() -> bool:
	return _state == State.WALKING


## Existing death entry point. It is called by take_damage on the fifth hit,
## and can still be used by debug code to kill an enemy directly.
func destroy() -> void:
	if _state == State.DEAD:
		return
	_state = State.DEAD
	velocity = Vector2.ZERO
	if health != 0:
		health = 0
		health_changed.emit(health, max_health)
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	_hit_tween = null
	sprite.modulate = Color.WHITE
	# Stop being detected as an enemy hurt area immediately; the death
	# animation itself only clears the CharacterBody2D collision layer.
	_damage_area.set_deferred("monitorable", false)
	_damage_area.set_deferred("collision_layer", 0)
	died.emit(self)


func _play_hit_feedback() -> void:
	_hit_sound.play()
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	sprite.modulate = Color(1.7, 1.3, 1.3, 1.0)
	_hit_tween = create_tween()
	_hit_tween.tween_property(sprite, ^"modulate", Color.WHITE, 0.12)


func get_new_animation() -> StringName:
	var animation_new: StringName
	if _state == State.WALKING:
		if velocity.x == 0:
			animation_new = &"idle"
		else:
			animation_new = &"walk"
	else:
		animation_new = &"destroy"
	return animation_new
