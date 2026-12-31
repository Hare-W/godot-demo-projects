class_name AimBall
extends Node2D
## Ball visual plus the aiming preview while CharacterSwitcher is in ball aim.
## Direction input only updates this preview; it never launches by itself.

@export var radius: float = 13.0
@export var guide_length: float = 86.0

@onready var _angle_label: Label = get_node_or_null(^"AngleLabel") as Label

var _ball_color: Color = Color(0.3, 0.72, 1.0, 1.0)
var _aim_direction: Vector2 = Vector2.ZERO
var _age: float = 0.0


func _ready() -> void:
	visible = false
	set_process(false)
	_refresh_angle_label()


func show_at(world_position: Vector2, ball_color: Color) -> void:
	global_position = world_position
	_ball_color = ball_color
	_aim_direction = Vector2.ZERO
	_age = 0.0
	visible = true
	set_process(true)
	_refresh_angle_label()
	queue_redraw()


func hide_ball() -> void:
	visible = false
	set_process(false)
	_aim_direction = Vector2.ZERO
	_refresh_angle_label()


func set_aim_direction(direction: Vector2) -> void:
	if direction.length_squared() > 0.0001:
		_aim_direction = direction.normalized()
	else:
		_aim_direction = Vector2.ZERO
	_refresh_angle_label()
	queue_redraw()


func get_aim_direction() -> Vector2:
	return _aim_direction


## Visual angle convention: 0° right, +90° up, 180° left, -90° down.
func get_aim_angle_degrees() -> int:
	if _aim_direction.is_zero_approx():
		return 0
	var degrees := roundi(-rad_to_deg(_aim_direction.angle()))
	if degrees == -180:
		degrees = 180
	return degrees


func _refresh_angle_label() -> void:
	if _angle_label == null:
		return
	if not visible or _aim_direction.is_zero_approx():
		_angle_label.visible = false
		return
	_angle_label.visible = true
	_angle_label.text = "%d°" % get_aim_angle_degrees()
	var tip := _aim_direction * (guide_length + 10.0)
	_angle_label.position = tip + Vector2(-48.0, -30.0)


func _process(delta: float) -> void:
	_age += delta
	queue_redraw()


func _draw() -> void:
	var pulse := 1.5 + sin(_age * 8.0) * 1.0
	draw_circle(Vector2.ZERO, radius + pulse, Color(_ball_color.r, _ball_color.g, _ball_color.b, 0.22))
	draw_circle(Vector2.ZERO, radius, _ball_color)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32, Color(1.0, 1.0, 1.0, 0.9), 2.0, true)
	draw_circle(Vector2(-radius * 0.32, -radius * 0.32), radius * 0.24, Color(1.0, 1.0, 1.0, 0.7))

	if _aim_direction.is_zero_approx():
		return
	var start := _aim_direction * (radius + 4.0)
	var tip := _aim_direction * guide_length
	var normal := _aim_direction.orthogonal()
	var arrow_color := Color(1.0, 1.0, 1.0, 0.92)
	draw_line(start, tip, arrow_color, 3.0, true)
	draw_line(tip, tip - _aim_direction * 15.0 + normal * 8.0, arrow_color, 3.0, true)
	draw_line(tip, tip - _aim_direction * 15.0 - normal * 8.0, arrow_color, 3.0, true)
	draw_circle(tip, 3.5, Color(1.0, 1.0, 1.0, 0.95))
