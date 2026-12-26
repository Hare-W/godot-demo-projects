class_name AimBall
extends Node2D
## Simple procedural ball shown while CharacterSwitcher waits for a launch
## direction. It is only a visual: the active Player stays the logical body.

@export var radius: float = 13.0

var _ball_color: Color = Color(0.3, 0.72, 1.0, 1.0)
var _age: float = 0.0


func _ready() -> void:
	visible = false
	set_process(false)


func show_at(world_position: Vector2, ball_color: Color) -> void:
	global_position = world_position
	_ball_color = ball_color
	_age = 0.0
	visible = true
	set_process(true)
	queue_redraw()


func hide_ball() -> void:
	visible = false
	set_process(false)


func _process(delta: float) -> void:
	_age += delta
	rotation += delta * 3.0
	queue_redraw()


func _draw() -> void:
	var pulse := 1.5 + sin(_age * 8.0) * 1.0
	draw_circle(Vector2.ZERO, radius + pulse, Color(_ball_color.r, _ball_color.g, _ball_color.b, 0.22))
	draw_circle(Vector2.ZERO, radius, _ball_color)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32, Color(1.0, 1.0, 1.0, 0.9), 2.0, true)
	draw_circle(Vector2(-radius * 0.32, -radius * 0.32), radius * 0.24, Color(1.0, 1.0, 1.0, 0.7))
