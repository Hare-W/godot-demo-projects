extends Node

const MAIN_SCENE := "res://game_singleplayer.tscn"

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


func _wait_seconds(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _new_game() -> Node:
	var game := (load(MAIN_SCENE) as PackedScene).instantiate()
	add_child(game)
	return game


func _free_game(game: Node) -> void:
	game.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame


func _spawn_frozen_enemy(level: Node, position_to_use: Vector2) -> Enemy:
	var enemy := (load("res://enemy/enemy.tscn") as PackedScene).instantiate() as Enemy
	level.get_node("Enemies").add_child(enemy)
	enemy.global_position = position_to_use
	enemy.set_physics_process(false)
	return enemy


func _make_key_event(action_name: StringName, code: Key, physical: bool) -> InputEventKey:
	var event := InputEventKey.new()
	if physical:
		event.physical_keycode = code
	else:
		event.keycode = code
	event.pressed = true
	for mapped in InputMap.action_get_events(action_name):
		if mapped is InputEventKey:
			var key := mapped as InputEventKey
			if (physical and key.physical_keycode == code) or (not physical and key.keycode == code):
				event.device = key.device
				break
	return event


func _tap_key(action_name: StringName, code: Key, physical: bool) -> void:
	var press := _make_key_event(action_name, code, physical)
	get_viewport().push_input(press)
	var release := press.duplicate() as InputEventKey
	release.pressed = false
	get_viewport().push_input(release)


func _wait_for_level(manager: LevelManager, wanted: StringName, max_frames: int = 120) -> bool:
	var guard := 0
	while manager.current_level_id != wanted and guard < max_frames:
		await get_tree().physics_frame
		guard += 1
	return manager.current_level_id == wanted


func _run() -> void:
	await _test_input_actions()

	var game := _new_game()
	await get_tree().process_frame
	await _wait_physics(30)
	await _test_initial_lock_and_fusion_dialogue(game)
	await _free_game(game)

	game = _new_game()
	await get_tree().process_frame
	await _wait_physics(25)
	await _test_aim_preview_confirm_and_timeout(game)
	await _free_game(game)

	game = _new_game()
	await get_tree().process_frame
	await _wait_physics(30)
	await _test_dynamic_levels(game)
	await _free_game(game)

	await _test_energy_pool_gate()
	await _test_splitscreen_smoke()

	print("FEATURE_CHECK_SUMMARY failures=", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _test_input_actions() -> void:
	_check(InputMap.has_action(&"switch_character"), "switch_character action exists")
	_check(InputMap.event_is_action(_make_key_event(&"switch_character", KEY_TAB, false), &"switch_character"), "Tab maps to switch_character")
	_check(InputMap.has_action(&"interact"), "interact action exists")
	_check(InputMap.event_is_action(_make_key_event(&"interact", KEY_E, true), &"interact"), "E key maps to interact")
	for action in [&"aim_left", &"aim_right", &"aim_up", &"aim_down"]:
		_check(InputMap.has_action(action), "aim action exists: " + action)
		var has_joy_axis := false
		for mapped in InputMap.action_get_events(action):
			if mapped is InputEventJoypadMotion:
				has_joy_axis = true
		_check(has_joy_axis, "gamepad analog axis maps to " + action)
	_check(InputMap.event_is_action(_make_key_event(&"aim_left", KEY_A, true), &"aim_left"), "A maps to aim_left")
	_check(InputMap.event_is_action(_make_key_event(&"aim_right", KEY_D, true), &"aim_right"), "D maps to aim_right")
	_check(InputMap.event_is_action(_make_key_event(&"aim_up", KEY_W, true), &"aim_up"), "W maps to aim_up")
	_check(InputMap.event_is_action(_make_key_event(&"aim_down", KEY_S, true), &"aim_down"), "S maps to aim_down")
	_check(InputMap.event_is_action(_make_key_event(&"aim_left", KEY_LEFT, false), &"aim_left"), "Left arrow maps to aim_left")
	for action in [&"jump", &"move_left", &"move_right", &"shoot", &"jump_p1", &"shoot_p2"]:
		_check(InputMap.has_action(action), "existing action kept: " + action)
	_check(Enemy.MAX_HEALTH == 5 and Enemy.HIT_DAMAGE == 1, "enemy HP and hit damage rules remain intact")


func _test_initial_lock_and_fusion_dialogue(game: Node) -> void:
	var world := game.get_node("World") as Node2D
	var actors := game.get_node("Actors") as Node2D
	var manager := game.get_node("LevelManager") as LevelManager
	var level := manager.current_level
	var blue := actors.get_node("PlayerBlue") as PlayerBlue
	var pink := actors.get_node("PlayerPink") as PlayerPink
	var switcher := actors.get_node("CharacterSwitcher") as CharacterSwitcher
	var npc := actors.get_node("FusionNPC") as FusionNPC
	var dialogue := game.get_node("FusionDialogue") as FusionDialogue
	var hud := game.get_node("InterfaceLayer/EnergyHUD") as EnergyHUD
	var pool: EnergyPool = switcher.energy_pool
	var prompt := npc.get_node("Prompt") as Label

	_check(game.get_node_or_null("Level") == null, "old static Level node is gone from main scene")
	_check(manager.current_level_id == &"level_1" and world.get_child_count() == 1, "LevelManager dynamically loads only level 1 initially")
	_check(level is LevelData and level.level_id == &"level_1" and level.get_parent() == world, "loaded level is a LevelData child of World")
	_check(level.get_node_or_null("PlayerBlue") == null and actors.get_node_or_null("PlayerBlue") == blue, "players live in persistent Actors, not inside the level")
	_check(level.get_node_or_null("ParallaxBackground") != null and level.get_node("Enemies").get_child_count() > 0, "level 1 content is intact")
	_check(blue.is_on_floor(), "blue is standing on the dynamically loaded level 1")
	_check(switcher.get_node_or_null("AimBall/AngleLabel") != null, "angle preview label exists under AimBall")
	_check(not switcher.fusion_unlocked, "fusion is locked at start")
	_check(not pool.enabled and pool.energy == 0, "energy pool is inactive before fusion")
	_check(not hud.visible, "energy HUD is hidden before fusion")
	_check(switcher.active_player == blue and blue.is_character_active(), "blue is the only active player at start")
	_check(pink.visible and not pink.is_character_active(), "PlayerPink is visible as an NPC but not active")
	_check(pink.process_mode == Node.PROCESS_MODE_DISABLED, "NPC pink has gameplay processing fully disabled")
	_check(pink.collision_layer == 0 and pink.collision_mask == 0, "NPC pink has no world collision")
	_check(pink._hurtbox != null and not pink._hurtbox.monitoring, "NPC pink cannot be hurt or trigger hurtboxes")
	_check(is_instance_valid(npc) and npc.global_position.is_equal_approx(pink.global_position), "NPC occupies PlayerPink's position")
	_check(prompt.visible and prompt.text == "按 E 交互", "interaction prompt is shown near spawn")
	_check(switcher.switch_cost == 20 and switcher.switch_cooldown == 1.0, "switch cost/cooldown remain 20 / 1s")
	_check(switcher.launch_speed == 800.0 and switcher.aim_timeout == 3.0, "ball launch defaults remain 800 px/s and 3s")

	_tap_key(&"switch_character", KEY_TAB, false)
	_check(switcher.active_player == blue and not switcher.is_aiming_ball, "Tab does nothing before fusion")
	_check(pool.energy == 0 and not pool.enabled and not blue.is_ball_aiming(), "locked Tab changes nothing")

	var pre_enemy := _spawn_frozen_enemy(level, Vector2(700.0, 120.0))
	for index in 5:
		pre_enemy.take_damage(Enemy.HIT_DAMAGE)
	_check(not pre_enemy.is_alive() and pool.energy == 0 and not pool.enabled, "killing enemies before fusion grants no energy")
	pre_enemy.queue_free()

	# Interaction remains proximity-based.
	blue.global_position = npc.global_position + Vector2(-150.0, 0.0)
	blue.velocity = Vector2.ZERO
	await _wait_physics(3)
	_check(not prompt.visible, "prompt hides outside the 70px interaction range")
	_tap_key(&"interact", KEY_E, true)
	_check(not dialogue.is_open() and not get_tree().paused, "E outside range is ignored")
	blue.global_position = npc.global_position + Vector2(-45.0, 0.0)
	blue.velocity = Vector2.ZERO
	await _wait_physics(3)
	_check(prompt.visible, "prompt returns when close")
	_tap_key(&"interact", KEY_E, true)
	_check(dialogue.is_open() and get_tree().paused, "E opens dialogue and pauses the game")
	_check(dialogue.get_node("Root/Center/Panel/VBox/Message").text == "合体", "NPC says 合体")
	_check(dialogue.get_node("Root/Center/Panel/VBox/Buttons/AgreeButton").text == "同意", "dialogue has 同意")
	_check(dialogue.get_node("Root/Center/Panel/VBox/Buttons/DisagreeButton").text == "不同意", "dialogue has 不同意")
	_check(get_viewport().gui_get_focus_owner() == dialogue.get_node("Root/Center/Panel/VBox/Buttons/DisagreeButton"), "default focus is 不同意")

	(dialogue.get_node("Root/Center/Panel/VBox/Buttons/DisagreeButton") as Button).pressed.emit()
	_check(not dialogue.is_open() and not get_tree().paused, "不同意 closes dialogue and resumes")
	_check(is_instance_valid(npc) and not switcher.fusion_unlocked and not pool.enabled and pool.energy == 0, "declining changes nothing")
	_check(not hud.visible and pink.visible and not pink.is_character_active(), "declining keeps visuals and control unchanged")
	await _wait_physics(3)
	_check(prompt.visible, "NPC can be talked to again after declining")

	_tap_key(&"interact", KEY_E, true)
	_check(dialogue.is_open() and get_tree().paused, "second conversation opens and pauses again")
	(dialogue.get_node("Root/Center/Panel/VBox/Buttons/AgreeButton") as Button).pressed.emit()
	_check(not dialogue.is_open() and not get_tree().paused, "同意 closes dialogue and resumes")
	_check(switcher.fusion_unlocked and pool.enabled and pool.energy == 100, "agreeing unlocks fusion and initializes 100 energy")
	_check(hud.visible and hud.get_node("Panel/HBox/Value").text == "100 / 100", "HUD is shown at 100 / 100")
	_check(switcher.active_player == blue and not pink.is_character_active() and not pink.visible, "agreeing keeps blue active and hides NPC pink")
	_check(is_instance_valid(pink) and pink.get_parent() == actors, "pink remains available as persistent parked actor")
	await get_tree().process_frame
	_check(not is_instance_valid(npc), "FusionNPC is freed after agreeing")

	_check(pool.spend(30) and pool.energy == 70, "test setup: drop unlocked energy to 70")
	var target := _spawn_frozen_enemy(level, Vector2(700.0, 120.0))
	for index in 5:
		target.take_damage(Enemy.HIT_DAMAGE)
	_check(pool.energy == 90, "after fusion a kill grants exactly +20 energy")
	_check(hud.get_node("Panel/HBox/Value").text == "90 / 100", "HUD updates after kill reward")
	target.queue_free()


func _test_aim_preview_confirm_and_timeout(game: Node) -> void:
	var actors := game.get_node("Actors") as Node2D
	var blue := actors.get_node("PlayerBlue") as PlayerBlue
	var pink := actors.get_node("PlayerPink") as PlayerPink
	var switcher := actors.get_node("CharacterSwitcher") as CharacterSwitcher
	var hud := game.get_node("InterfaceLayer/EnergyHUD") as EnergyHUD
	var pool: EnergyPool = switcher.energy_pool
	var cooldown_timer := switcher.get_node("SwitchCooldown") as Timer
	var aim_timer := switcher.get_node("AimTimer") as Timer
	var aim_ball := switcher.get_node("AimBall") as AimBall
	var angle_label := aim_ball.get_node("AngleLabel") as Label

	switcher.unlock_fusion()
	_check(switcher.fusion_unlocked and pool.enabled and pool.energy == 100 and hud.visible, "test setup: direct unlock enables energy and HUD")

	# First Tab: frozen invincible ball, charged immediately, but no launch yet.
	blue.global_position += Vector2(0.0, -100.0)
	blue.velocity = Vector2(140.0, 180.0)
	blue._inherited_on_floor = false
	var aim_position := blue.global_position
	var blue_health := blue.health
	_tap_key(&"switch_character", KEY_TAB, false)
	_check(switcher.is_aiming_ball and switcher.active_player == blue, "first Tab starts ball aim on blue")
	_check(blue.is_ball_aiming() and not blue.visible and blue.velocity == Vector2.ZERO, "ball form hides humanoid and clears velocity")
	_check(aim_ball.visible and aim_ball.global_position.is_equal_approx(aim_position + Vector2(0.0, -14.0)), "ball visual is centered on the character")
	_check(pool.energy == 80, "first Tab still spends 20 energy immediately")
	_check(not cooldown_timer.is_stopped() and not aim_timer.is_stopped(), "first Tab starts both the 1s cooldown and 3s timeout")
	_check(switcher.aim_direction == Vector2.ZERO and not angle_label.visible, "no direction shows no angle/arrow")
	_check(blue.is_invulnerable() and not blue.take_hit(aim_position + Vector2(10.0, 0.0), 99) and blue.health == blue_health, "ball aim is invincible")

	await _wait_physics(24)
	_check(blue.global_position.is_equal_approx(aim_position) and blue.velocity == Vector2.ZERO, "ball aim ignores gravity and stays in place")
	_check(not blue._hurtbox.monitoring and switcher.is_aiming_ball, "ball state keeps hurtbox off and remains in aim")
	_check(switcher.aim_direction == Vector2.ZERO and not angle_label.visible, "no input still shows zero preview")

	# Direction input updates preview only; it must not auto-launch.
	Input.action_press(&"aim_right")
	Input.action_press(&"aim_up")
	await _wait_physics(2)
	var diagonal := Vector2(1.0, -1.0).normalized()
	_check(switcher.is_aiming_ball and switcher.active_player == blue, "holding W+D does not switch immediately anymore")
	_check(switcher.aim_direction.is_equal_approx(diagonal), "W+D previews the up-right diagonal")
	_check(aim_ball.get_aim_direction().is_equal_approx(diagonal), "ball visual receives the preview direction")
	_check(aim_ball.get_aim_angle_degrees() == 45, "up-right preview computes 45 degrees (0=right, +up)")
	_check(angle_label.visible and angle_label.text == "45°", "angle label shows 45°")
	_check(not pink.is_character_active() and pool.energy == 80 and blue.velocity == Vector2.ZERO, "preview alone has no switch/cost/motion side effects")

	# Releasing directions returns to zero and hides arrow/angle.
	Input.action_release(&"aim_right")
	Input.action_release(&"aim_up")
	await _wait_physics(2)
	_check(switcher.is_aiming_ball and switcher.aim_direction == Vector2.ZERO, "releasing keys returns preview direction to zero")
	_check(aim_ball.get_aim_direction() == Vector2.ZERO and not angle_label.visible, "arrow/angle disappear when direction is abandoned")
	_check(aim_ball.visible and pool.energy == 80, "ball remains visible and energy is unchanged")

	# Second Tab with left held confirms left launch; no second energy charge.
	Input.action_press(&"aim_left")
	await _wait_physics(2)
	_check(switcher.aim_direction.is_equal_approx(Vector2.LEFT), "A/left previews left")
	_check(angle_label.visible and angle_label.text == "180°", "left preview shows 180°")
	_tap_key(&"switch_character", KEY_TAB, false)
	Input.action_release(&"aim_left")
	_check(not switcher.is_aiming_ball and switcher.active_player == pink, "second Tab while holding left completes switch to pink")
	_check(pink.visible and pink.is_character_active() and not blue.is_character_active(), "new character is humanoid active pink; old is parked")
	_check(not pink.is_ball_aiming() and pink.global_position.is_equal_approx(aim_position), "pink appears at the ball position")
	_check(switcher.last_launch_direction.is_equal_approx(Vector2.LEFT), "held direction is recorded as launch direction")
	_check(pink.velocity.is_equal_approx(Vector2.LEFT * switcher.launch_speed), "second Tab launches pink left at 800 px/s")
	_check(pool.energy == 80 and not cooldown_timer.is_stopped(), "second Tab does not spend energy again or restart cooldown")
	_check(aim_timer.is_stopped() and not aim_ball.visible and not angle_label.visible, "confirm hides ball and clears preview")
	_check(get_viewport().get_camera_2d() == pink.camera and not blue.camera.enabled, "camera follows new active character")
	_check(not switcher.try_switch() and not switcher.is_aiming_ball, "immediate Tab after confirm is blocked by running cooldown")

	var guard := 0
	while not cooldown_timer.is_stopped() and guard < 180:
		await get_tree().physics_frame
		guard += 1
	_check(cooldown_timer.is_stopped(), "1s switch cooldown expires")

	# Second Tab with no direction held: switch still completes, zero launch.
	_check(switcher.try_switch() and switcher.is_aiming_ball and switcher.active_player == pink, "cooldown ended: pink starts second ball aim")
	_check(pool.energy == 60 and not cooldown_timer.is_stopped(), "second aim spends 20 at first Tab and starts cooldown")
	await _wait_physics(2)
	_check(switcher.aim_direction == Vector2.ZERO, "second aim starts with zero direction preview")
	_tap_key(&"switch_character", KEY_TAB, false)
	_check(not switcher.is_aiming_ball and switcher.active_player == blue, "second Tab with no direction still completes switch pink->blue")
	_check(switcher.last_launch_direction == Vector2.ZERO and blue.velocity.is_zero_approx(), "no direction held at confirm means zero launch velocity")
	_check(pool.energy == 60, "no-direction confirm refunds nothing")

	guard = 0
	while not cooldown_timer.is_stopped() and guard < 180:
		await get_tree().physics_frame
		guard += 1

	# Timeout with a direction held launches along that direction.
	_check(switcher.try_switch() and switcher.is_aiming_ball and switcher.active_player == blue, "blue starts third aim from zero direction")
	_check(pool.energy == 40, "third aim costs 20 (60 -> 40)")
	Input.action_press(&"aim_right")
	Input.action_press(&"aim_up")
	await _wait_physics(2)
	_check(switcher.aim_direction.is_equal_approx(diagonal), "third aim previews W+D diagonal")
	await _wait_seconds(2.45)
	_check(switcher.is_aiming_ball and switcher.active_player == blue and switcher.aim_direction.is_equal_approx(diagonal), "at 2.45s still aiming and direction preview persists")
	guard = 0
	while switcher.is_aiming_ball and guard < 120:
		await get_tree().physics_frame
		guard += 1
	Input.action_release(&"aim_right")
	Input.action_release(&"aim_up")
	_check(not switcher.is_aiming_ball and switcher.active_player == pink, "3s timeout commits the switch to pink")
	_check(switcher.last_launch_direction.is_equal_approx(diagonal), "timeout uses the direction held at timeout")
	_check(pink.velocity.x > 100.0 and pink.velocity.y < -100.0, "timeout launch imparts up-right initial velocity")
	_check(pool.energy == 40, "timeout does not refund energy")
	_check(cooldown_timer.is_stopped(), "1s cooldown elapsed during the 3s wait")

	# Timeout after releasing direction: back to zero, no launch.
	_check(switcher.try_switch() and switcher.is_aiming_ball and switcher.active_player == pink, "pink starts fourth aim")
	_check(pool.energy == 20, "fourth aim costs 20 (40 -> 20)")
	Input.action_press(&"aim_up")
	await _wait_physics(2)
	_check(switcher.aim_direction.is_equal_approx(Vector2.UP) and angle_label.text == "90°", "up direction previews 90°")
	Input.action_release(&"aim_up")
	await _wait_physics(2)
	_check(switcher.is_aiming_ball and switcher.aim_direction == Vector2.ZERO and not angle_label.visible, "released direction returns preview to zero during timeout wait")
	await _wait_seconds(3.2)
	_check(not switcher.is_aiming_ball and switcher.active_player == blue, "timeout with no direction held still switches pink->blue")
	_check(switcher.last_launch_direction == Vector2.ZERO and absf(blue.velocity.x) < 0.01, "timeout after abandoning direction gives no launch velocity")
	_check(pool.energy == 20, "abandoning direction at timeout still keeps spent energy")

	# Analog X/Y preview (not snapped to 8 ways) + second-Tab confirm.
	_check(switcher.try_switch() and switcher.is_aiming_ball and switcher.active_player == blue, "blue starts fifth aim")
	_check(pool.energy == 0 and pool.is_recharging(), "spending last 20 starts zero-energy recharge, but aim still works")
	Input.action_press(&"aim_right", 0.6)
	Input.action_press(&"aim_down", 0.3)
	await _wait_physics(2)
	var analog_direction := Vector2(0.6, 0.3).normalized()
	_check(switcher.aim_direction.is_equal_approx(analog_direction), "analog X/Y previews an arbitrary normalized angle")
	_check(aim_ball.get_aim_angle_degrees() == roundi(-rad_to_deg(analog_direction.angle())), "analog preview shows its numeric angle")
	_tap_key(&"switch_character", KEY_TAB, false)
	Input.action_release(&"aim_right")
	Input.action_release(&"aim_down")
	_check(not switcher.is_aiming_ball and switcher.active_player == pink, "second Tab confirms the analog preview")
	_check(switcher.last_launch_direction.is_equal_approx(analog_direction) and pink.velocity.is_equal_approx(analog_direction * switcher.launch_speed), "analog direction becomes launch velocity without snapping to 8 ways")
	_check(pool.energy == 0, "confirming analog direction adds no extra cost")


func _test_dynamic_levels(game: Node) -> void:
	var world := game.get_node("World") as Node2D
	var actors := game.get_node("Actors") as Node2D
	var manager := game.get_node("LevelManager") as LevelManager
	var blue := actors.get_node("PlayerBlue") as PlayerBlue
	var pink := actors.get_node("PlayerPink") as PlayerPink
	var switcher := actors.get_node("CharacterSwitcher") as CharacterSwitcher
	var npc := actors.get_node("FusionNPC") as FusionNPC
	var hud := game.get_node("InterfaceLayer/EnergyHUD") as EnergyHUD
	var pool: EnergyPool = switcher.energy_pool

	_check(manager.current_level_id == &"level_1" and world.get_child_count() == 1, "starts with only dynamic level 1 loaded")
	var level1 := manager.current_level
	_check(level1.level_id == &"level_1" and level1.get_parent() == world, "level 1 is mounted under World")
	_check(level1.camera_bounds == Rect2(-715.0, -250.0, 2095.0, 940.0), "level 1 camera bounds put its right screen edge at the top-right exit")
	_check(level1.exit_right_rect.has_point(Vector2(1390.0, -16.0)), "level 1 upper-right exit rectangle covers the plateau end")
	_check(not level1.exit_right_rect.has_point(Vector2(1390.0, 500.0)), "level 1 exit is limited to the upper-right region")
	var old_enemy := level1.get_node("Enemies/Enemy3") as Enemy

	# Persistent state that must survive transitions.
	blue.take_damage(12)
	_check(blue.health == 38, "test setup: blue health reduced to 38")
	_check(blue._perform_attack(), "blue fires a bullet before changing level")
	await _wait_physics(2)
	var bullets := get_tree().get_nodes_in_group(&"bullets")
	_check(not bullets.is_empty(), "test bullet exists in bullets group")
	var old_bullet := bullets[0]
	var old_bullet_id := old_bullet.get_instance_id()

	# Walk off the right edge of level 1's top plateau.
	blue.global_position = Vector2(1390.0, -16.0)
	blue.velocity = Vector2.ZERO
	_check(await _wait_for_level(manager, &"level_2"), "entering right exit auto-loads level 2")
	await get_tree().process_frame
	var level2 := manager.current_level
	_check(world.get_child_count() == 1 and level2.level_id == &"level_2" and level2 != level1, "World now holds only the new level 2 instance")
	_check(not is_instance_valid(level1), "old level 1 instance was freed")
	_check(not is_instance_valid(old_enemy), "old enemies were freed with level 1")
	_check(get_tree().get_nodes_in_group(&"bullets").is_empty(), "old bullets were cleared on transition")
	_check(not is_instance_valid(old_bullet) or old_bullet.get_instance_id() != old_bullet_id, "bullet instance from old level is gone")
	_check(switcher.active_player == blue and blue.is_character_active(), "blue actor instance persists across transition")
	_check(blue.health == 38, "blue health persists across transition")
	_check(not switcher.fusion_unlocked and not pool.enabled and not hud.visible and pool.energy == 0, "unfused energy state persists across transition")
	_check(blue.overlapping_enemies.is_empty(), "old enemy overlap references are cleared on transition")
	_check(not pink.visible and not npc._level_active, "unfused NPC pink is hidden while current level is level 2")
	_check(pink.get_parent() == actors and npc.get_parent() == actors, "pink and NPC controller remain persistent actors")
	_check(manager.current_level_id == &"level_2" and blue.camera.limit_left == 0 and blue.camera.limit_right == 1500 and blue.camera.limit_top == -250 and blue.camera.limit_bottom == 690, "level 2 camera bounds applied")
	_check(absf(blue.global_position.x - 110.0) < 2.0, "level 2 entry spawn is near its left side")

	var floor_body := level2.get_node("Floor") as StaticBody2D
	var floor_shape := (floor_body.get_node("CollisionShape2D") as CollisionShape2D).shape as RectangleShape2D
	_check(is_equal_approx(floor_shape.size.x, 1500.0), "level 2 floor collision is exactly 1500px wide")
	_check(is_equal_approx(floor_shape.size.y, 192.0) and floor_body.collision_layer == 16, "floor collision body is on ground layer and matches visual height")
	var floor_sprite := floor_body.get_node("Visual") as Sprite2D
	_check(floor_sprite.texture != null and floor_sprite.texture.get_width() == 1500 and floor_sprite.texture.get_height() == 192, "floor visual is the 1500px strip generated from level-1 tile assets")
	_check(level2.get_node_or_null("ParallaxBackground") == null and level2.get_node_or_null("Enemies") == null and level2.get_node_or_null("Coins") == null, "level 2 is a pure test floor with no background/enemies/coins")
	await _wait_physics(30)
	_check(blue.is_on_floor(), "blue lands on the level 2 floor")

	# Walk off level 2's left edge -> back to level 1 from its right side.
	blue.global_position = Vector2(-20.0, 620.0)
	blue.velocity = Vector2.ZERO
	_check(await _wait_for_level(manager, &"level_1"), "level 2 left exit auto-returns to level 1")
	await get_tree().process_frame
	var level1_returned := manager.current_level
	_check(level1_returned != level1 and level1_returned.level_id == &"level_1" and not is_instance_valid(level2), "level 2 was freed and level 1 was recreated")
	_check(world.get_child_count() == 1 and level1_returned.get_parent() == world, "still only one current level in World")
	_check(switcher.active_player == blue and blue.health == 38, "blue state persists on returning to level 1")
	_check(absf(blue.global_position.x - 1320.0) < 2.0, "returning from level 2 left edge spawns near level 1 right exit")
	_check(blue.camera.limit_left == -715 and blue.camera.limit_top == -250 and blue.camera.limit_right == 1380 and blue.camera.limit_bottom == 690, "level 1 camera bounds restored")
	_check(not pool.enabled and not hud.visible, "unfused state still has no HUD after round trip")
	_check(npc._level_active and pink.visible, "NPC pink becomes visible again after returning unfused")
	_check(level1_returned.get_node("Enemies").get_child_count() > 0, "level 1 enemies were regenerated on reload")

	# Now unlock fusion; state and energy rewards must work on the recreated level.
	switcher.unlock_fusion()
	_check(pool.enabled and pool.energy == 100 and hud.visible, "unlock after reload enables 100 energy and HUD")
	_check(pool.spend(30) and pool.energy == 70, "test setup: energy 70 before killing a regenerated enemy")
	var reward_enemy := _spawn_frozen_enemy(level1_returned, Vector2(700.0, 120.0))
	for index in 5:
		reward_enemy.take_damage(Enemy.HIT_DAMAGE)
	_check(pool.energy == 90, "EnergyPool also listens to enemies regenerated after level reload")
	reward_enemy.queue_free()

	# Switch to pink, then carry active character + health + energy into level 2.
	pink.take_damage(20)
	_check(pink.health == 80, "test setup: pink health reduced to 80 while parked")
	_check(switcher.try_switch() and switcher.is_aiming_ball, "can start ball aim on returned level 1")
	_check(switcher.confirm_aim(), "confirming without a held direction is valid")
	_check(switcher.active_player == pink and not switcher.is_aiming_ball and pool.energy == 70, "switch to pink spends 20 from 90 to 70")
	await get_tree().process_frame
	await _wait_physics(5)
	pink.global_position = Vector2(1390.0, -16.0)
	pink.velocity = Vector2.ZERO
	_check(await _wait_for_level(manager, &"level_2"), "second visit to level 2 works with pink active")
	await get_tree().process_frame
	var level2_second := manager.current_level
	_check(level2_second != level2 and level2_second.level_id == &"level_2" and not is_instance_valid(level1_returned), "level 1 was freed and a new level 2 instance loaded")
	_check(switcher.active_player == pink and pink.is_character_active() and not blue.is_character_active(), "active character (pink), not just unlock flag, persists across level")
	_check(pink.health == 80 and pool.energy == 70 and pool.enabled and hud.visible and switcher.fusion_unlocked, "pink health/energy/fusion unlock persist across level")
	_check(not blue.visible and pink.visible, "persistent actor visibility still shows only active pink")
	_check(level2_second.get_node_or_null("Enemies") == null, "new level 2 is again a pure floor")

	# Right edge of level 2 also returns to level 1 at its left-side start spawn.
	await _wait_physics(26)
	pink.global_position = Vector2(1510.0, 620.0)
	pink.velocity = Vector2.ZERO
	_check(await _wait_for_level(manager, &"level_1"), "walking off level 2 right edge returns to level 1")
	await get_tree().process_frame
	var level1_third := manager.current_level
	_check(level1_third != level1_returned and level1_third.level_id == &"level_1", "a fresh level 1 instance loads from right exit")
	_check(absf(pink.global_position.x - 90.0) < 2.0, "right exit from level 2 enters level 1 at the start/left spawn")
	_check(switcher.active_player == pink and pink.health == 80 and pool.energy == 70 and hud.visible, "pink state persists once more after returning from right exit")
	_check(level1_third.get_node("Enemies").get_child_count() > 0, "fresh level 1 content is present again")


func _test_energy_pool_gate() -> void:
	var pool := EnergyPool.new()
	pool.max_energy = 100
	pool.starting_energy = 100
	pool.recharge_delay = 5.0
	pool.starts_enabled = false
	var timer := Timer.new()
	timer.name = &"RechargeTimer"
	timer.one_shot = true
	timer.wait_time = 5.0
	pool.add_child(timer)
	add_child(pool)
	await get_tree().process_frame
	_check(not pool.enabled and pool.energy == 0, "standalone gate: starts disabled at energy 0")
	_check(not pool.spend(20), "standalone gate: disabled pool cannot spend")
	pool.add_energy(20)
	_check(pool.energy == 0, "standalone gate: disabled pool ignores gains")
	pool.enable_energy()
	_check(pool.enabled and pool.energy == 100, "enable_energy initializes 100")
	_check(pool.spend(20) and pool.energy == 80, "enabled pool spends normally")
	pool.enable_energy()
	_check(pool.energy == 80, "enable_energy is idempotent and does not reset")
	pool.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame


func _test_splitscreen_smoke() -> void:
	var split := (load("res://game_splitscreen.tscn") as PackedScene).instantiate()
	add_child(split)
	await get_tree().process_frame
	await _wait_physics(8)
	var split_root := split.get_node("Black/SplitContainer/ViewportContainer1/Viewport1")
	var p1 := split_root.get_node("Player1") as PlayerBlue
	var p2 := split_root.get_node("Player2") as PlayerPink
	_check(p1 != null and p1.is_character_active(), "split-screen P1 is active PlayerBlue")
	_check(p2 != null and p2.is_character_active(), "split-screen P2 is active PlayerPink")
	_check(p1.action_suffix == "_p1" and p2.action_suffix == "_p2", "split-screen input suffixes are intact")
	var viewport2 := split.get_node("Black/SplitContainer/ViewportContainer2/Viewport2") as SubViewport
	_check(p2.camera.custom_viewport == viewport2, "split-screen P2 camera still targets Viewport2")
	_check(p2.animated_sprite.is_playing(), "refactored pink animation loop still runs in split-screen")
	_check(split.get_node_or_null("LevelManager") == null and split.get_node_or_null("FusionDialogue") == null, "dynamic loader/NPC dialogue stay single-player only")
	_check(split_root.get_node("Level").get_parent() == split_root, "split-screen keeps its original static connected level")
	await _wait_physics(8)
	_check(p1.is_character_active() and p2.is_character_active(), "split-screen remains playable without errors")
	split.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
