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
	# create_timer's default process_always=true is useful while testing the
	# paused dialogue.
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
	# InputMap normalizes keyboard device ids on load; copy the matching event's
	# device so synthetic events behave like real keyboard events.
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


func _run() -> void:
	await _test_input_actions()

	var game := _new_game()
	await get_tree().process_frame
	await _wait_physics(8)
	await _test_initial_lock_and_fusion_dialogue(game)
	await _free_game(game)

	game = _new_game()
	await get_tree().process_frame
	await _wait_physics(8)
	await _test_ball_aim_launch_and_timeout(game)
	await _free_game(game)

	await _test_energy_pool_gate()
	await _test_splitscreen_smoke()

	print("FEATURE_CHECK_SUMMARY failures=", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _test_input_actions() -> void:
	_check(InputMap.has_action(&"switch_character"), "switch_character action exists")
	_check(InputMap.event_is_action(_make_key_event(&"switch_character", KEY_TAB, false), &"switch_character"), "Tab maps to switch_character")
	_check(InputMap.has_action(&"interact"), "interact action exists")
	var e_event := _make_key_event(&"interact", KEY_E, true)
	_check(InputMap.event_is_action(e_event, &"interact"), "E key maps to interact")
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
	_check(Enemy.MAX_HEALTH == 5, "enemy HP requirement remains 5 hits")
	_check(Enemy.HIT_DAMAGE == 1, "enemy hit damage remains 1")


func _test_initial_lock_and_fusion_dialogue(game: Node) -> void:
	var level := game.get_node("Level")
	var blue := level.get_node("PlayerBlue") as PlayerBlue
	var pink := level.get_node("PlayerPink") as PlayerPink
	var switcher := level.get_node("CharacterSwitcher") as CharacterSwitcher
	var npc := level.get_node("FusionNPC") as FusionNPC
	var dialogue := game.get_node("FusionDialogue") as FusionDialogue
	var hud := game.get_node("InterfaceLayer/EnergyHUD") as EnergyHUD
	var pool: EnergyPool = switcher.energy_pool
	var cooldown_timer := switcher.get_node("SwitchCooldown") as Timer
	var prompt := npc.get_node("Prompt") as Label

	_check(not switcher.fusion_unlocked, "fusion is locked at start")
	_check(not pool.enabled and pool.energy == 0, "energy pool is inactive before fusion")
	_check(not hud.visible, "energy HUD is hidden before fusion")
	_check(switcher.active_player == blue and blue.is_character_active(), "blue is the only active player at start")
	_check(pink.visible and not pink.is_character_active(), "PlayerPink is visible as an NPC but not an active player")
	_check(pink.process_mode == Node.PROCESS_MODE_DISABLED, "NPC pink has gameplay processing fully disabled")
	_check(pink.collision_layer == 0 and pink.collision_mask == 0, "NPC pink has no collision with the world")
	_check(pink._hurtbox != null and not pink._hurtbox.monitoring, "NPC pink cannot be hurt or trigger hurtboxes")
	_check(is_instance_valid(npc) and npc.global_position.is_equal_approx(pink.global_position), "NPC occupies PlayerPink's position in the level")
	_check(prompt.visible, "interaction prompt is visible at spawn range")
	_check(prompt.text == "按 E 交互", "interaction prompt text is correct")
	_check(switcher.switch_cooldown == 1.0 and cooldown_timer.wait_time == 1.0, "1s switch cooldown is preserved")
	_check(switcher.switch_cost == 20, "switch cost is 20")
	_check(switcher.launch_speed == 800.0 and switcher.aim_timeout == 3.0, "ball launch defaults: 800 px/s, 3.0s wait")

	# Tab must be completely inert before fusion.
	_tap_key(&"switch_character", KEY_TAB, false)
	_check(switcher.active_player == blue and not switcher.is_aiming_ball, "Tab does nothing before fusion")
	_check(pool.energy == 0 and not pool.enabled and not blue.is_ball_aiming(), "locked Tab does not change energy or form")

	# Kills before fusion must not fill the inactive pool.
	var pre_enemy := _spawn_frozen_enemy(level, Vector2(700.0, 120.0))
	for index in 5:
		pre_enemy.take_damage(Enemy.HIT_DAMAGE)
	_check(not pre_enemy.is_alive(), "test enemy dies before fusion (5 hits)")
	_check(pool.energy == 0 and not pool.enabled, "killing enemies before fusion grants no energy")
	pre_enemy.queue_free()

	# Interaction is proximity based.
	blue.global_position = npc.global_position + Vector2(-150.0, 0.0)
	blue.velocity = Vector2.ZERO
	await _wait_physics(3)
	_check(not prompt.visible, "interaction prompt hides when the player leaves the 70px range")
	_tap_key(&"interact", KEY_E, true)
	_check(not dialogue.is_open() and not get_tree().paused, "E outside the interaction range is ignored")
	blue.global_position = npc.global_position + Vector2(-45.0, 0.0)
	blue.velocity = Vector2.ZERO
	await _wait_physics(3)
	_check(prompt.visible, "prompt reappears when close to the NPC")
	_tap_key(&"interact", KEY_E, true)
	_check(dialogue.is_open(), "E near the NPC opens the dialogue")
	_check(get_tree().paused, "opening the dialogue pauses the game")
	_check(dialogue.get_node("Root/Center/Panel/VBox/Speaker").text == "PlayerPink", "dialogue speaker is PlayerPink")
	_check(dialogue.get_node("Root/Center/Panel/VBox/Message").text == "合体", "PlayerPink says: 合体")
	_check(dialogue.get_node("Root/Center/Panel/VBox/Buttons/AgreeButton").text == "同意", "dialogue has 同意 button")
	_check(dialogue.get_node("Root/Center/Panel/VBox/Buttons/DisagreeButton").text == "不同意", "dialogue has 不同意 button")
	_check(get_viewport().gui_get_focus_owner() == dialogue.get_node("Root/Center/Panel/VBox/Buttons/DisagreeButton"), "不同意 has default focus")
	_check(not switcher.fusion_unlocked and pool.energy == 0, "dialogue itself has not unlocked anything yet")

	# Decline: close, unpause, no other changes, still talkable.
	(dialogue.get_node("Root/Center/Panel/VBox/Buttons/DisagreeButton") as Button).pressed.emit()
	_check(not dialogue.is_open() and not get_tree().paused, "不同意 closes the dialogue and resumes play")
	_check(is_instance_valid(npc), "NPC remains after declining")
	_check(not switcher.fusion_unlocked and not pool.enabled and pool.energy == 0, "declining leaves fusion and energy unchanged")
	_check(not hud.visible and pink.visible and not pink.is_character_active(), "declining leaves visuals and control unchanged")
	await _wait_physics(3)
	_check(prompt.visible, "NPC can be talked to again after declining")

	# Accept on the second conversation.
	_tap_key(&"interact", KEY_E, true)
	_check(dialogue.is_open() and get_tree().paused, "NPC can be asked again and pauses again")
	(dialogue.get_node("Root/Center/Panel/VBox/Buttons/AgreeButton") as Button).pressed.emit()
	_check(not dialogue.is_open() and not get_tree().paused, "同意 closes the dialogue and resumes play")
	_check(switcher.fusion_unlocked, "agreeing unlocks fusion")
	_check(pool.enabled and pool.energy == 100 and pool.max_energy == 100, "agreeing initializes energy at 100/100")
	_check(hud.visible and hud.get_node("Panel/HBox/Value").text == "100 / 100", "agreeing shows the HUD at 100 / 100")
	_check(switcher.active_player == blue and blue.is_character_active(), "agreeing keeps blue active")
	_check(not pink.is_character_active() and not pink.visible, "the NPC visual disappears after agreeing")
	_check(is_instance_valid(pink), "PlayerPink remains available as the parked switch-friendly node")
	await get_tree().process_frame
	_check(not is_instance_valid(npc), "FusionNPC node is freed after agreeing")

	# After unlock the pool listens to enemy deaths again.
	_check(pool.spend(30) and pool.energy == 70, "test setup: drop unlocked energy to 70")
	var target := _spawn_frozen_enemy(level, Vector2(700.0, 120.0))
	for index in 5:
		target.take_damage(Enemy.HIT_DAMAGE)
	_check(pool.energy == 90, "after fusion a kill grants exactly +20 energy")
	_check(hud.get_node("Panel/HBox/Value").text == "90 / 100", "HUD follows the post-fusion kill reward")
	target.queue_free()


func _test_ball_aim_launch_and_timeout(game: Node) -> void:
	var level := game.get_node("Level")
	var blue := level.get_node("PlayerBlue") as PlayerBlue
	var pink := level.get_node("PlayerPink") as PlayerPink
	var switcher := level.get_node("CharacterSwitcher") as CharacterSwitcher
	var hud := game.get_node("InterfaceLayer/EnergyHUD") as EnergyHUD
	var pool: EnergyPool = switcher.energy_pool
	var cooldown_timer := switcher.get_node("SwitchCooldown") as Timer
	var aim_timer := switcher.get_node("AimTimer") as Timer
	var aim_ball := switcher.get_node("AimBall") as AimBall

	switcher.unlock_fusion()
	_check(switcher.fusion_unlocked and pool.enabled and pool.energy == 100, "test setup: direct unlock enables 100 energy")
	_check(hud.visible and aim_timer.wait_time == 3.0 and aim_timer.one_shot, "HUD visible and AimTimer is 3s one-shot")

	# Start the first aim from the air to prove gravity is suspended.
	blue.global_position += Vector2(0.0, -100.0)
	blue.velocity = Vector2(140.0, 180.0)
	blue._inherited_on_floor = false
	var aim_position := blue.global_position
	var blue_health := blue.health
	_tap_key(&"switch_character", KEY_TAB, false)
	_check(switcher.is_aiming_ball and switcher.active_player == blue, "after fusion Tab starts ball aim on the current blue node")
	_check(blue.is_ball_aiming() and not blue.visible, "current character curls into ball and its humanoid visual hides")
	_check(blue.velocity == Vector2.ZERO, "ball aim clears velocity immediately")
	_check(aim_ball.visible and aim_ball.global_position.is_equal_approx(aim_position + Vector2(0.0, -14.0)), "the simple ball visual is shown at the character")
	_check(pool.energy == 80, "Tab spends 20 energy immediately (100 -> 80)")
	_check(not cooldown_timer.is_stopped() and not aim_timer.is_stopped(), "Tab starts both the 1s cooldown and the 3s aim timer immediately")
	_check(blue.is_invulnerable() and not blue.take_hit(aim_position + Vector2(10.0, 0.0), 99) and blue.health == blue_health, "ball state is invincible")

	await _wait_physics(24)
	_check(blue.global_position.is_equal_approx(aim_position) and blue.velocity == Vector2.ZERO, "no gravity or movement during ball aim")
	_check(not blue._hurtbox.monitoring, "ball state disables the hurtbox")
	_check(switcher.is_aiming_ball and switcher.active_player == blue, "still aiming when no direction is pressed")
	_check(not switcher.try_switch() and pool.energy == 80, "additional Tab during aim is ignored without extra cost")

	# Keyboard diagonal (W + D): eighth direction, normalized initial velocity.
	Input.action_press(&"aim_right")
	Input.action_press(&"aim_up")
	var guard := 0
	while switcher.is_aiming_ball and guard < 12:
		await get_tree().physics_frame
		guard += 1
	Input.action_release(&"aim_right")
	Input.action_release(&"aim_up")
	var expected_direction := Vector2(1.0, -1.0).normalized()
	_check(not switcher.is_aiming_ball and switcher.active_player == pink, "choosing a direction immediately completes the switch to pink")
	_check(pink.visible and pink.is_character_active() and not blue.is_character_active(), "new character is humanoid and active; old one is parked")
	_check(not pink.is_ball_aiming() and pink.global_position.is_equal_approx(aim_position), "new character appears immediately at the ball position")
	_check(switcher.last_launch_direction.is_equal_approx(expected_direction), "W+D chooses the normalized up-right diagonal")
	_check(pink.velocity.is_equal_approx(expected_direction * switcher.launch_speed), "new character receives the diagonal launch velocity (800 px/s)")
	_check(pool.energy == 80, "completing the direction choice does not charge energy twice")
	_check(not cooldown_timer.is_stopped(), "short aim kept the cooldown running from Tab")
	_check(aim_timer.is_stopped() and not aim_ball.visible, "aim timer and pointer ball are cleaned up")
	_check(get_viewport().get_camera_2d() == pink.camera and not blue.camera.enabled, "camera switches to the new active node")
	_check(not switcher.try_switch() and not switcher.is_aiming_ball and pool.energy == 80, "immediate Tab after completion is blocked by the 1s cooldown")

	# Wait for the cooldown only, then start a second aim and let it time out.
	guard = 0
	while not cooldown_timer.is_stopped() and guard < 180:
		await get_tree().physics_frame
		guard += 1
	_check(cooldown_timer.is_stopped(), "1s cooldown eventually finishes")
	_check(switcher.try_switch() and switcher.is_aiming_ball and switcher.active_player == pink, "Tab starts ball aim on pink after cooldown")
	_check(pool.energy == 60 and not cooldown_timer.is_stopped(), "second aim again spends 20 at Tab (80 -> 60) and starts cooldown")
	var timeout_position := pink.global_position
	_check(aim_ball.visible and pink.velocity == Vector2.ZERO, "second ball is visible and frozen")
	await _wait_seconds(2.45)
	_check(switcher.is_aiming_ball and switcher.active_player == pink, "at 2.45s ball aim is still waiting")
	_check(cooldown_timer.is_stopped(), "the 1s cooldown has elapsed during the 3s wait (no extra block on timeout)")
	await _wait_seconds(0.8)
	_check(not switcher.is_aiming_ball and switcher.active_player == blue, "after 3s with no direction the switch STILL completes (pink -> blue)")
	_check(switcher.last_launch_direction == Vector2.ZERO, "timeout launch direction is zero")
	_check(pool.energy == 60, "timeout does not refund the 20 energy spent at Tab")
	_check(absf(blue.velocity.x) < 0.01, "timeout gives no horizontal launch velocity")
	_check(blue.visible and blue.is_character_active() and not pink.is_character_active(), "timed-out result is the normal humanoid blue at the same spot")
	_check(absf(blue.global_position.x - timeout_position.x) < 0.1, "timed-out switch stays at the ball position on X")
	_check(aim_timer.is_stopped() and not aim_ball.visible, "timeout cleans up aim timer and ball visual")

	# Insufficient energy blocks entering the aim state entirely.
	_check(pool.spend(pool.energy) and pool.energy == 0 and pool.is_recharging(), "test setup: energy 0 starts the existing recharge timer")
	_check(not switcher.try_switch() and not switcher.is_aiming_ball and not blue.is_ball_aiming(), "0 energy blocks Tab from starting ball aim")
	_check(cooldown_timer.is_stopped(), "failed low-energy Tab does not start cooldown")
	_check(not aim_ball.visible and pool.energy == 0, "failed low-energy Tab has no other side effects")

	# Analog controller path: normalized arbitrary X/Y (not limited to 8 ways).
	pool.add_energy(100)
	_check(pool.energy == 100 and not pool.is_recharging(), "refilling to 100 cancels recharge for the next test")
	_check(switcher.try_switch() and switcher.is_aiming_ball, "refilled pool can enter ball aim again")
	Input.action_press(&"aim_right", 0.6)
	Input.action_press(&"aim_down", 0.3)
	guard = 0
	while switcher.is_aiming_ball and guard < 12:
		await get_tree().physics_frame
		guard += 1
	Input.action_release(&"aim_right")
	Input.action_release(&"aim_down")
	var arbitrary_direction := Vector2(0.6, 0.3).normalized()
	_check(switcher.active_player == pink, "arbitrary analog vector completes the switch")
	_check(switcher.last_launch_direction.is_equal_approx(arbitrary_direction), "analog X/Y is normalized without snapping to 8 directions")
	_check(pink.velocity.is_equal_approx(arbitrary_direction * switcher.launch_speed), "arbitrary analog direction becomes the launch velocity")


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
	_check(pool.energy == 0, "standalone gate: disabled pool ignores energy gains")
	pool.enable_energy()
	_check(pool.enabled and pool.energy == 100, "enable_energy initializes 100")
	_check(pool.spend(20) and pool.energy == 80, "enabled pool spends normally")
	pool.enable_energy()
	_check(pool.energy == 80, "enable_energy is idempotent and does not reset energy")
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
	_check(p2.animated_sprite.is_playing(), "refactored pink animation loop runs in split-screen")
	_check(split.get_node_or_null("FusionDialogue") == null and split.get_node_or_null("Level/FusionNPC") == null, "fusion NPC/dialogue are single-player only")
	_check(split.get_node_or_null("InterfaceLayer/EnergyHUD") == null, "energy HUD is single-player only")
	await _wait_physics(8)
	_check(p1.is_character_active() and p2.is_character_active(), "split-screen remains playable without errors")
	split.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
