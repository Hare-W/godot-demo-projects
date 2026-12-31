class_name LevelData
extends Node2D
## Metadata carried by each dynamically loaded single-player level.
## LevelManager reads these values; the level itself has no loading logic.

@export var level_id: StringName = &"level_1"
## World-space screen bounds (left/top/right/bottom) for both player cameras.
## Right edge is trimmed slightly from the old camera limit so the walkable
## top-right plateau ends at the visible screen edge (the exit line).
@export var camera_bounds: Rect2 = Rect2(-715.0, -250.0, 2095.0, 940.0)
@export var start_spawn: Vector2 = Vector2(90.0, 636.5)
## Entry points used when walking in from a previous/next level.
@export var enter_from_left_spawn: Vector2 = Vector2(90.0, 636.5)
@export var enter_from_right_spawn: Vector2 = Vector2(1320.0, -25.0)

## World-space trigger rectangles for "walk off the screen". An empty target
## or a zero-sized rectangle disables that exit.
@export var exit_left_rect: Rect2 = Rect2()
@export var exit_left_target: StringName = &""
@export var exit_right_rect: Rect2 = Rect2(1378.0, -250.0, 120.0, 380.0)
@export var exit_right_target: StringName = &"level_2"
