class_name PlayerPink
extends Player
## Pink character: same movement code, but its attack is a short-range sword.

@onready var sword: Sword = $Sword


func _ready() -> void:
	super._ready()
	# The inherited gun stays in the scene so the base script keeps one layout,
	# but this character never fires it.
	gun.process_mode = Node.PROCESS_MODE_DISABLED
	gun.visible = false


func _perform_attack() -> bool:
	return sword.try_attack(get_facing_direction())


func _on_activated() -> void:
	super._on_activated()
	sword.set_facing(get_facing_direction())


func _on_deactivated() -> void:
	super._on_deactivated()
	# A suspended character must not keep an active hitbox around.
	sword.cancel_attack()
