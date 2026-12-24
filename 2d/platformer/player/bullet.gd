class_name Bullet
extends RigidBody2D

## Both weapons use the same base damage (Enemy.HIT_DAMAGE == 1).
@export var damage: int = Enemy.HIT_DAMAGE

@onready var animation_player := $AnimationPlayer as AnimationPlayer


func destroy() -> void:
	animation_player.play(&"destroy")


func _on_body_entered(body: Node) -> void:
	if body is Enemy:
		(body as Enemy).take_damage(damage)
