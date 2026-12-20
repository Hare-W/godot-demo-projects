extends Node

var _failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		_failures += 1
		printerr("FAIL: ", message)


func _wait_physics(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


func _run() -> void:
	# Input map: the new action coexists with the original actions.
	_check(InputMap.has_action(&"switch_character"), "switch_character exists")
	var switch_events: Array[InputEvent] = InputMap.action_get_events(&"switch_character")
	var tab_event_is_mapped: bool = false
	var tab_device: int = 0
	for event in switch_events:
		if event is InputEventKey and (event as InputEventKey).keycode == KEY_TAB:
			tab_event_is_mapped = true
			tab_device = (event as InputEventKey).device
	_check(tab_event_is_mapped, "switch_character is bound to Tab")
	for action in [&"jump", &"move_left", &"move_right", &"shoot", &"jump_p1", &"shoot_p2", &"splitscreen"]:
		_check(InputMap.has_action(action), "existing action kept: " + action)

	var main_scene := load("res://game_singleplayer.tscn") as PackedScene
	var game: Node = main_scene.instantiate()
	add_child(game)
	await get_tree().process_frame
	await _wait_physics(3)

	var level := game.get_node("Level")
	var blue := level.get_node("PlayerBlue") as PlayerBlue
	var pink := level.get_node("PlayerPink") as PlayerPink
	var switcher := level.get_node("CharacterSwitcher") as CharacterSwitcher
	var cooldown_timer := switcher.get_node("SwitchCooldown") as Timer
	_check(switcher.active_player == blue, "single-player starts with blue active")
	_check(blue.is_on_floor(), "blue is standing on the ground before switching")
	_check(blue.is_character_active() and not pink.is_character_active(), "only one character is active")
	_check(not pink.visible and blue.visible, "inactive pink is hidden")
	_check(pink.process_mode == Node.PROCESS_MODE_DISABLED, "inactive pink processing is disabled")
	_check(pink.collision_layer == 0 and pink.collision_mask == 0, "inactive pink collisions are disabled")
	_check((pink.get_node("CollisionShape2D") as CollisionShape2D).disabled, "inactive pink shape is disabled")
	_check(pink.sword.monitoring == false, "inactive pink sword is not monitoring")
	_check(cooldown_timer.wait_time == 1.0, "switch timer wait_time is exactly 1.0 seconds")
	_check(cooldown_timer.one_shot, "switch timer is one-shot")
	_check(get_viewport().get_camera_2d() == blue.camera, "blue camera is current initially")

	# Park / activate behavior keeps independent health.
	blue.take_damage(30)
	_check(blue.health == 70, "blue can hold its own reduced health (70)")
	pink.take_damage(25)
	_check(pink.health == 75, "pink health changes independently while parked (75)")

	# Make a recognizable mid-air physics state, then press Tab through the real input path.
	blue.global_position += Vector2(0.0, -90.0)
	blue.velocity = Vector2(-120.0, -180.0)
	blue.sprite.scale.x = -1.0
	blue._double_jump_charged = false
	blue._inherited_on_floor = false
	var expected_position := blue.global_position
	var expected_velocity := blue.velocity
	var tab_down := InputEventKey.new()
	tab_down.keycode = KEY_TAB
	tab_down.pressed = true
	# InputMap normalizes the keyboard device id when it loads the project.
	tab_down.device = tab_device
	_check(InputMap.event_is_action(tab_down, &"switch_character"), "a Tab key event maps to switch_character")
	get_viewport().push_input(tab_down)
	_check(switcher.active_player == pink, "Tab replaces the active node with pink")
	_check(pink.global_position.is_equal_approx(expected_position), "pink inherits global_position")
	_check(pink.velocity.is_equal_approx(expected_velocity), "pink inherits velocity")
	_check(pink.get_facing_direction() == -1.0, "pink inherits facing left")
	_check(not pink._double_jump_charged, "pink inherits the spent double-jump charge")
	_check(not blue.is_character_active() and blue.process_mode == Node.PROCESS_MODE_DISABLED, "old blue is parked")
	_check(blue.collision_layer == 0 and blue.collision_mask == 0, "old blue keeps no active collision immediately")
	_check(pink.collision_layer == 1 and pink.collision_mask == 30, "new pink restores player layer and mask")
	_check(pink.camera.enabled and get_viewport().get_camera_2d() == pink.camera, "camera follows the new active node")
	_check(not blue.camera.enabled, "old camera is disabled (no double camera)")
	_check(not cooldown_timer.is_stopped(), "successful switch starts the cooldown")
	var switched_again := switcher.try_switch()
	_check(not switched_again and switcher.active_player == pink, "switch input is ignored during cooldown")
	_check(pink.health == 75, "pink keeps its own health after activation")
	_check(blue.health == 70, "blue health is still independent")

	await get_tree().process_frame
	_check((blue.get_node("CollisionShape2D") as CollisionShape2D).disabled, "old blue shape is disabled after deferred update")
	_check(not (pink.get_node("CollisionShape2D") as CollisionShape2D).disabled, "new pink shape is enabled after deferred update")
	_check(not pink.sword.monitoring, "pink does not start with an active sword hitbox")

	await get_tree().create_timer(0.45).timeout
	_check(switcher.try_switch() == false, "switch is still blocked at 0.45s")
	await get_tree().create_timer(0.65).timeout
	_check(cooldown_timer.is_stopped(), "cooldown is finished after 1.1s")
	var pink_position_before_return := pink.global_position
	var pink_velocity_before_return := pink.velocity
	var pink_facing_before_return := pink.get_facing_direction()
	var switched_back := switcher.try_switch()
	_check(switched_back and switcher.active_player == blue, "after 1 second switch activates blue again")
	_check(blue.health == 70 and pink.health == 75, "health survives a complete round trip per character")
	_check(blue.global_position.is_equal_approx(pink_position_before_return), "blue inherits pink's current position")
	_check(blue.velocity.is_equal_approx(pink_velocity_before_return), "blue inherits pink's current velocity")
	_check(blue.get_facing_direction() == pink_facing_before_return, "blue inherits pink's current facing")
	_check(get_viewport().get_camera_2d() == blue.camera, "camera moves back to blue")
	_check(switcher.try_switch() == false, "cooldown blocks an immediate switch back")

	game.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame

	# Fresh instance: gun path, sword path, facing, grounded and airborne swings.
	game = main_scene.instantiate()
	add_child(game)
	await get_tree().process_frame
	await _wait_physics(3)
	level = game.get_node("Level")
	blue = level.get_node("PlayerBlue") as PlayerBlue
	pink = level.get_node("PlayerPink") as PlayerPink
	switcher = level.get_node("CharacterSwitcher") as CharacterSwitcher
	var gun := blue.gun
	var gun_child_count := gun.get_child_count()
	_check(blue._perform_attack(), "blue still attacks with the default gun")
	_check(gun.get_child_count() == gun_child_count + 1, "blue's gun instantiates a bullet")
	_check(not blue._perform_attack(), "blue's existing gun cooldown still blocks a second shot")
	pink.take_damage(25)
	await get_tree().create_timer(0.35).timeout
	_check(switcher.try_switch() and switcher.active_player == pink, "fresh game switches to pink with sword")
	await get_tree().process_frame
	await _wait_physics(4)
	_check(pink.is_on_floor(), "pink settles on the floor after switch")
	_check(pink.health == 75, "pink keeps its earlier health value")
	_check(not pink.sword.visible and not pink.sword.monitoring, "sword starts idle")
	_check(pink.gun.process_mode == Node.PROCESS_MODE_DISABLED, "pink's inherited gun is disabled")

	var enemy_scene := load("res://enemy/enemy.tscn") as PackedScene
	var enemies_parent := level.get_node("Enemies")
	var front_enemy := enemy_scene.instantiate() as Enemy
	enemies_parent.add_child(front_enemy)
	front_enemy.global_position = pink.global_position + Vector2(52.0, -18.0)
	var back_enemy := enemy_scene.instantiate() as Enemy
	enemies_parent.add_child(back_enemy)
	back_enemy.global_position = pink.global_position + Vector2(-52.0, -18.0)
	await _wait_physics(4)
	_check(front_enemy._state == Enemy.State.WALKING and back_enemy._state == Enemy.State.WALKING, "both test enemies start alive")
	pink.sprite.scale.x = 1.0
	var vx_before := pink.velocity.x
	var vy_before := pink.velocity.y
	_check(pink._perform_attack(), "pink can swing the sword on the ground")
	_check(pink.sword.is_swinging() and pink.sword.visible, "sword swing and visual are active")
	_check(pink.velocity.x == vx_before and pink.velocity.y == vy_before, "sword swing does not overwrite velocity")
	var hit_frame := 0
	while front_enemy._state != Enemy.State.DEAD and hit_frame < 40:
		await get_tree().physics_frame
		hit_frame += 1
	_check(front_enemy._state == Enemy.State.DEAD, "facing right sword kills the enemy in front (one hit)")
	_check(back_enemy._state == Enemy.State.WALKING, "enemy behind pink is not hit when facing right")
	await get_tree().create_timer(0.4).timeout
	await get_tree().process_frame
	_check(not pink.sword.is_swinging() and not pink.sword.visible, "sword swing ends")
	_check(not pink.sword.monitoring and (pink.sword.get_node("CollisionShape2D") as CollisionShape2D).disabled, "sword hitbox is disabled after swing")
	_check(pink.sword._cooldown_timer.is_stopped(), "sword cooldown has ended after 0.4s")

	# Flip the facing: the same attack should now hit the left-side enemy only.
	pink.sprite.scale.x = -1.0
	pink.velocity.x = 0.0
	var left_swing := pink._perform_attack()
	_check(left_swing, "pink can swing again after sword cooldown")
	var left_hit_frame := 0
	while back_enemy._state != Enemy.State.DEAD and left_hit_frame < 40:
		await get_tree().physics_frame
		left_hit_frame += 1
	_check(back_enemy._state == Enemy.State.DEAD, "facing left sword kills the enemy on the left")
	await get_tree().create_timer(0.4).timeout

	# Air swing: no floor, attack accepted and velocity is not reset by the sword.
	pink.sprite.scale.x = 1.0
	pink.global_position += Vector2(0.0, -110.0)
	pink.velocity = Vector2(80.0, -120.0)
	await _wait_physics(2)
	_check(not pink.is_on_floor(), "pink is airborne for the air-swing check")
	var air_velocity := pink.velocity
	var air_swing := pink._perform_attack()
	_check(air_swing, "pink can swing the sword while airborne")
	_check(pink.velocity.is_equal_approx(air_velocity), "air swing keeps existing jump/fall velocity")
	_check(pink.sword.is_swinging(), "air swing ran its swing state")
	await get_tree().create_timer(0.4).timeout
	await get_tree().process_frame

	# Original death cleanup still runs through the animation.
	await get_tree().create_timer(1.3).timeout
	_check(not is_instance_valid(front_enemy), "dead enemy is freed by its existing destroy animation")

	game.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame

	# Split-screen still instantiates two independently controlled variants.
	var split_scene := load("res://game_splitscreen.tscn") as PackedScene
	var split: Node = split_scene.instantiate()
	add_child(split)
	await get_tree().process_frame
	await _wait_physics(3)
	var split_root := split.get_node("Black/SplitContainer/ViewportContainer1/Viewport1")
	var p1 := split_root.get_node("Player1") as PlayerBlue
	var p2 := split_root.get_node("Player2") as PlayerPink
	_check(p1 != null and p1.is_character_active(), "split-screen P1 is active PlayerBlue")
	_check(p2 != null and p2.is_character_active(), "split-screen P2 is active PlayerPink")
	_check(p1.action_suffix == "_p1" and p2.action_suffix == "_p2", "split-screen keeps separate input suffixes")
	var viewport2 := split.get_node("Black/SplitContainer/ViewportContainer2/Viewport2") as SubViewport
	_check(p2.camera.custom_viewport == viewport2, "split-screen P2 camera still targets Viewport2")
	_check(p1.camera.custom_viewport == null, "split-screen P1 keeps its own Viewport1 camera")
	await _wait_physics(8)
	_check(p1.is_character_active() and p2.is_character_active(), "split-screen runs without a switcher parking a player")

	print("FEATURE_CHECK_SUMMARY failures=", _failures)
	get_tree().quit(1 if _failures > 0 else 0)
