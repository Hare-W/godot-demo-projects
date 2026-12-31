class_name PlayerPink
extends Player
## Pink character: movement/physics and hurt handling come from Player.
## It only overrides the sword attack and its own AnimatedSprite2D visuals.

@onready var sword: Sword = $Sword
@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D


func _ready() -> void:
	super._ready()
	# The inherited gun stays in the scene so the base script keeps one layout,
	# but this character never fires it.
	gun.process_mode = Node.PROCESS_MODE_DISABLED
	gun.visible = false


## Replaces the original hidden Sprite2D/AnimationPlayer presentation with
## the pink character's AnimatedSprite2D. The shared Player physics loop calls
## this hook, so ball aim and hurt handling behave the same for both forms.
func _update_character_animation(_is_shooting: bool) -> void:
	var wanted: StringName = &"walk" if absf(velocity.x) > 0.01 else &"idle"
	if animated_sprite.animation != wanted or not animated_sprite.is_playing():
		animated_sprite.play(wanted)
	if not is_zero_approx(velocity.x):
		animated_sprite.flip_h = velocity.x > 0.0


func _perform_attack() -> bool:
	return sword.try_attack(get_facing_direction())


func _on_activated() -> void:
	super._on_activated()
	animated_sprite.flip_h = get_facing_direction() > 0.0
	sword.set_facing(get_facing_direction())


func _on_deactivated() -> void:
	super._on_deactivated()
	# A suspended character must not keep an active hitbox around.
	sword.cancel_attack()


func _on_ball_aim_started() -> void:
	super._on_ball_aim_started()
	sword.cancel_attack()
	animated_sprite.pause()


func _on_level_transition() -> void:
	sword.cancel_attack()
