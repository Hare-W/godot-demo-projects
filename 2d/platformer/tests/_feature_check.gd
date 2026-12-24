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


func _spawn_enemy(level: Node, position_to_use: Vector2, frozen: bool = true) -> Enemy:
	var enemy := (load("res://enemy/enemy.tscn") as PackedScene).instantiate() as Enemy
	level.get_node("Enemies").add_child(enemy)
	enemy.global_position = position_to_use
	if frozen:
		# Keep test targets at a known distance; weapon and Area2D code still run.
		enemy.set_physics_process(false)
	return enemy


func _make_tab_event() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_TAB
	event.pressed = true
	for mapped in InputMap.action_get_events(&"switch_character"):
		if mapped is InputEventKey and (mapped as InputEventKey).keycode == KEY_TAB:
			event.device = (mapped as InputEventKey).device
			break
	return event


func _wait_for_sword_ready(pink: PlayerPink) -> void:
	var guard := 0
	while guard < 240:
		if not pink.sword.is_swinging() and pink.sword._cooldown_timer.is_stopped():
			return
		await get_tree().physics_frame
		guard += 1
	_check(false, "sword never became ready again")


func _run() -> void:
	await _test_input_and_defaults()

	var game := _new_game()
	await get_tree().process_frame
	await _wait_physics(18)
	await _test_switching_energy_and_hud(game)
	await _free_game(game)

	await _test_energy_pool_timing()

	game = _new_game()
	await get_tree().process_frame
	await _wait_physics(12)
	await _test_enemy_health_bullet_sword_and_rewards(game)
	await _free_game(game)

	game = _new_game()
	await get_tree().process_frame
	await _wait_physics(8)
	await _test_player_hurt_and_knockback(game)
	await _free_game(game)

	await _test_splitscreen_smoke()

	print("FEATURE_CHECK_SUMMARY failures=", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _test_input_and_defaults() -> void:
	_check(InputMap.has_action(&"switch_character"), "switch_character exists")
	var has_tab := false
	for event in InputMap.action_get_events(&"switch_character"):
		if event is InputEventKey and (event as InputEventKey).keycode == KEY_TAB:
			has_tab = true
	_check(has_tab, "switch_character is bound to Tab")
	for action in [&"jump", &"move_left", &"move_right", &"shoot", &"jump_p1", &"shoot_p2", &"splitscreen"]:
		_check(InputMap.has_action(action), "existing action kept: " + action)

	_check(Enemy.MAX_HEALTH == 5, "Enemy.MAX_HEALTH is 5")
	_check(Enemy.HIT_DAMAGE == 1, "Enemy.HIT_DAMAGE is 1")
	var bullet := Bullet.new()
	_check(bullet.damage == Enemy.HIT_DAMAGE, "bullet default damage equals enemy hit damage")
	bullet.free()
	var pool := EnergyPool.new()
	_check(pool.max_energy == 100 and pool.starting_energy == 100, "energy defaults: 100 max and 100 start")
	_check(pool.kill_reward == 20 and pool.recharge_amount == 20, "energy defaults: reward 20, recharge 20")
	_check(is_equal_approx(pool.recharge_delay, 5.0), "energy default recharge delay is 5 seconds")
	pool.free()


func _test_switching_energy_and_hud(game: Node) -> void:
	var level := game.get_node("Level")
	var blue := level.get_node("PlayerBlue") as PlayerBlue
	var pink := level.get_node("PlayerPink") as PlayerPink
	var switcher := level.get_node("CharacterSwitcher") as CharacterSwitcher
	var cooldown_timer := switcher.get_node("SwitchCooldown") as Timer
	var pool: EnergyPool = switcher.energy_pool
	var hud := game.get_node("InterfaceLayer/EnergyHUD") as EnergyHUD
	var hud_value := hud.get_node("Panel/HBox/Value") as Label
	var hud_bar := hud.get_node("Panel/HBox/Bar") as ProgressBar
	var hud_panel := hud.get_node("Panel") as Control

	_check(switcher.switch_cost == 20, "switcher costs 20 energy")
	_check(switcher.switch_cooldown == 1.0, "switcher cooldown is still 1 second")
	_check(cooldown_timer.wait_time == 1.0 and cooldown_timer.one_shot, "cooldown Timer is 1s one-shot")
	_check(pool != null and pool.energy == 100 and pool.max_energy == 100, "single-player starts at 100/100 energy")
	_check(not pool.is_recharging(), "energy 100 does not start recharge timer")
	_check(pool.recharge_delay == 5.0, "EnergyPool has a 5 second recharge delay")
	_check(hud_value.text == "100 / 100" and int(hud_bar.value) == 100, "HUD shows 100 / 100 at startup")
	_check(hud_panel.get_global_rect().position.x < 100.0 and hud_panel.get_global_rect().position.y < 100.0, "HUD sits in the top-left")
	_check(blue.max_health == 50 and pink.max_health == 100, "user's blue 50 / pink 100 max health values are kept")
	_check(get_viewport().get_camera_2d() == blue.camera, "blue camera is current initially")

	# The restored body capsule must let the original patrol sensors reach the floor.
	var patrol_enemy := level.get_node("Enemies/Enemy3") as Enemy
	_check(patrol_enemy.is_on_floor(), "patrol enemy is resting on the floor")
	_check(
			patrol_enemy.floor_detector_left.is_colliding()
			or patrol_enemy.floor_detector_right.is_colliding(),
			"patrol enemy ground rays reach the floor after body collision fix"
		)
	_check(patrol_enemy.died.is_connected(pool._on_enemy_died), "existing enemies are connected to the energy pool")
	_check(not pink.visible and not pink.is_character_active(), "pink starts parked")
	_check(not pink._hurtbox.monitoring and pink._hurtbox_shape.disabled, "parked pink hurtbox is disabled")
	_check(blue._hurtbox.monitoring and not blue._hurtbox_shape.disabled, "active blue hurtbox is enabled")

	blue.take_damage(30)
	pink.take_damage(25)
	_check(blue.health == 20 and pink.health == 75, "health is stored independently per character")

	# Jump/fall state that must survive the Tab switch.
	blue.global_position += Vector2(0.0, -90.0)
	blue.velocity = Vector2(-120.0, -180.0)
	blue.sprite.scale.x = -1.0
	blue._double_jump_charged = false
	blue._inherited_on_floor = false
	var expected_position := blue.global_position
	var expected_velocity := blue.velocity
	var tab_event := _make_tab_event()
	_check(InputMap.event_is_action(tab_event, &"switch_character"), "Tab key event maps to switch_character")
	get_viewport().push_input(tab_event)

	_check(switcher.active_player == pink, "Tab activates the pink node")
	_check(pink.global_position.is_equal_approx(expected_position), "pink inherits global_position")
	_check(pink.velocity.is_equal_approx(expected_velocity), "pink inherits velocity")
	_check(pink.get_facing_direction() == -1.0, "pink inherits facing")
	_check(not pink._double_jump_charged, "pink inherits spent double-jump charge")
	_check(pool.energy == 80, "successful switch spends exactly 20 energy")
	_check(hud_value.text == "80 / 100" and int(hud_bar.value) == 80, "HUD follows the energy change to 80")
	_check(not pool.is_recharging(), "recharge timer stays off while energy is above zero")
	_check(not blue.is_character_active() and blue.process_mode == Node.PROCESS_MODE_DISABLED, "old blue is parked")
	_check(pink.camera.enabled and get_viewport().get_camera_2d() == pink.camera, "camera follows new active node")
	_check(not blue.camera.enabled, "old camera is disabled, no double camera")
	_check(not cooldown_timer.is_stopped(), "cooldown starts on successful switch")
	_check(not switcher.try_switch() and switcher.active_player == pink and pool.energy == 80, "cooldown blocks switch without spending energy")
	_check(pink.health == 75 and blue.health == 20, "health is not overwritten by the switch")

	await get_tree().process_frame
	_check(pink._hurtbox.monitoring and not pink._hurtbox_shape.disabled, "new active pink hurtbox is enabled")
	_check(not blue._hurtbox.monitoring and blue._hurtbox_shape.disabled, "parked blue hurtbox is fully disabled")
	_check(not pink.sword.monitoring, "pink does not start with an active sword hitbox")

	await _wait_seconds(0.45)
	_check(not switcher.try_switch() and pool.energy == 80, "still on cooldown at 0.45s, energy unchanged")
	await _wait_seconds(0.65)
	_check(cooldown_timer.is_stopped() and pool.energy == 80, "cooldown finishes but energy is still 80")
	var pink_position_before_return := pink.global_position
	var pink_velocity_before_return := pink.velocity
	var pink_facing_before_return := pink.get_facing_direction()
	_check(switcher.try_switch() and switcher.active_player == blue, "after one second Tab switches back to blue")
	_check(pool.energy == 60, "second successful switch spends another 20 (now 60)")
	_check(hud_value.text == "60 / 100" and int(hud_bar.value) == 60, "HUD updates to 60")
	_check(blue.health == 20 and pink.health == 75, "health survives a full round trip")
	_check(blue.global_position.is_equal_approx(pink_position_before_return), "blue inherits pink's current position")
	_check(blue.velocity.is_equal_approx(pink_velocity_before_return), "blue inherits pink's current velocity")
	_check(blue.get_facing_direction() == pink_facing_before_return, "blue inherits pink's current facing")
	_check(get_viewport().get_camera_2d() == blue.camera, "camera returns to blue")

	# Isolate the energy rule from the 1s switch cooldown.
	cooldown_timer.stop()
	_check(pool.spend(40) and pool.energy == 20, "test setup: drop energy to 20")
	_check(switcher.try_switch() and switcher.active_player == pink, "switch is allowed with exactly 20 energy")
	_check(pool.energy == 0 and pool.is_recharging(), "spending the last 20 starts the zero-energy recharge timer")
	_check(pool.get_recharge_time_left() > 4.5, "recharge timer starts near 5 seconds")
	_check(hud_value.text == "0 / 100" and int(hud_bar.value) == 0, "HUD updates to 0")
	cooldown_timer.stop()
	_check(not switcher.try_switch(), "zero energy blocks switching even when cooldown is over")
	_check(switcher.active_player == pink and pool.energy == 0, "blocked switch changes nothing")
	_check(cooldown_timer.is_stopped(), "failed switch due to energy does not start cooldown")
	_check(pool.is_recharging(), "failed switch leaves recharge timer untouched")


func _test_energy_pool_timing() -> void:
	var pool := EnergyPool.new()
	pool.max_energy = 100
	pool.starting_energy = 100
	pool.kill_reward = 20
	pool.recharge_amount = 20
	pool.recharge_delay = 5.0
	var timer := Timer.new()
	timer.name = &"RechargeTimer"
	timer.one_shot = true
	timer.wait_time = 5.0
	pool.add_child(timer)
	add_child(pool)
	await get_tree().process_frame

	_check(pool.energy == 100 and not pool.is_recharging(), "standalone pool starts at 100 with timer stopped")
	pool.add_energy(50)
	_check(pool.energy == 100, "energy is capped at 100")
	_check(pool.spend(20) and pool.energy == 80, "spending 20 from 100 gives 80")
	pool.add_energy(15)
	_check(pool.energy == 95, "adding energy uses the same pool")
	pool.add_energy(100)
	_check(pool.energy == 100, "adding beyond capacity is clamped to 100")
	_check(not pool.spend(101) and pool.energy == 100, "cannot overspend")
	_check(pool.spend(60) and pool.energy == 40 and not pool.is_recharging(), "energy 40 does not recharge")
	_check(pool.spend(40) and pool.energy == 0 and pool.is_recharging(), "reaching zero starts recharge")
	_check(absf(pool.get_recharge_time_left() - 5.0) < 0.25, "recharge starts with ~5 seconds on the timer")

	await _wait_seconds(0.2)
	pool.add_energy(20)
	_check(pool.energy == 20 and not pool.is_recharging(), "gaining energy from zero cancels pending auto-recharge")
	await _wait_seconds(0.3)
	_check(pool.energy == 20, "no automatic gain while energy is not zero")
	_check(pool.spend(20) and pool.energy == 0 and pool.is_recharging(), "zero again restarts the 5s wait")

	await _wait_seconds(4.3)
	_check(pool.energy == 0 and pool.is_recharging(), "still 0 after 4.3s (must wait full 5s)")
	await _wait_seconds(0.9)
	_check(pool.energy == 20 and not pool.is_recharging(), "after 5s at zero, gains exactly 20 once")
	await _wait_seconds(0.5)
	_check(pool.energy == 20 and not pool.is_recharging(), "no repeated +20 while energy stays at 20")
	_check(pool.spend(20) and pool.energy == 0 and pool.is_recharging(), "dropping to zero again restarts recharge")

	pool.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame


func _test_enemy_health_bullet_sword_and_rewards(game: Node) -> void:
	var level := game.get_node("Level")
	var blue := level.get_node("PlayerBlue") as PlayerBlue
	var pink := level.get_node("PlayerPink") as PlayerPink
	var switcher := level.get_node("CharacterSwitcher") as CharacterSwitcher
	var pool: EnergyPool = switcher.energy_pool
	var hud_value := game.get_node("InterfaceLayer/EnergyHUD/Panel/HBox/Value") as Label

	var bullet := Bullet.new()
	_check(bullet.damage == 1, "bullet damage is 1")
	bullet.free()
	_check(pink.sword.damage == 1 and pink.sword.damage == Enemy.HIT_DAMAGE, "sword damage is 1 and equals bullet/enemy hit damage")
	_check(pool.energy == 100 and not pool.is_recharging(), "combat test starts with 100 energy")

	# Real bullet: one actual hit removes exactly one HP and does not kill.
	var target := _spawn_enemy(level, blue.global_position + Vector2(92.0, -16.0))
	_check(target.max_health == 5 and target.health == 5, "new enemy starts with 5/5 HP")
	await _wait_physics(3)
	_check(blue._perform_attack(), "blue fires the original gun")
	var guard := 0
	while target.health == 5 and guard < 120:
		await get_tree().physics_frame
		guard += 1
	_check(target.health == 4, "one real bullet hit reduces enemy HP from 5 to 4")
	_check(target.is_alive(), "enemy survives the first bullet hit")
	_check(pool.energy == 100 and not pool.is_recharging(), "non-lethal hit awards no energy")
	await _wait_physics(20)
	_check(target.health == 4, "a single bullet contact does not deal repeated damage")

	# Kill that target: 1 bullet hit + 4 normal damage points.
	_check(pool.spend(30) and pool.energy == 70, "test setup: spend 30 energy to observe the reward")
	for index in 3:
		_check(target.take_damage(Enemy.HIT_DAMAGE), "damage point %d is applied" % (index + 1))
		_check(target.health == 3 - index and target.is_alive(), "HP drops one at a time without early death")
		_check(pool.energy == 70, "no reward before the fifth hit")
	_check(target.health == 1 and target.is_alive(), "enemy is still alive at 1 HP after four hits")
	_check(target.take_damage(Enemy.HIT_DAMAGE), "fifth damage point is applied")
	_check(target.health == 0 and not target.is_alive() and target._state == Enemy.State.DEAD, "enemy dies on the fifth point of damage")
	_check(pool.energy == 90, "killing one enemy awards exactly +20 energy")
	_check(hud_value.text == "90 / 100", "HUD updates to 90 after the kill reward")
	_check(not target.take_damage(Enemy.HIT_DAMAGE) and pool.energy == 90, "a dead enemy cannot be hit or rewarded twice")

	# At zero: a kill takes energy to 20 and cancels the pending auto recharge.
	_check(pool.spend(pool.energy) and pool.energy == 0 and pool.is_recharging(), "spend down to zero to test reward/recharge interaction")
	var zero_target := _spawn_enemy(level, blue.global_position + Vector2(250.0, -16.0))
	for index in 4:
		zero_target.take_damage(Enemy.HIT_DAMAGE)
		_check(pool.energy == 0 and pool.is_recharging(), "partial damage at zero does not cancel recharge")
	zero_target.take_damage(Enemy.HIT_DAMAGE)
	_check(not zero_target.is_alive(), "second test enemy dies on its fifth hit")
	_check(pool.energy == 20 and not pool.is_recharging(), "kill reward at zero gives +20 and cancels auto-recharge")
	_check(hud_value.text == "20 / 100", "HUD updates to 20 after zero-state kill reward")

	# Switch to pink for actual sword hits (distance 80 is outside the damage area).
	_check(switcher.try_switch() and switcher.active_player == pink, "switch to pink for the sword damage test")
	await get_tree().process_frame
	await _wait_physics(5)
	pool.add_energy(100)
	_check(pool.energy == 100 and not pool.is_recharging(), "test setup: refill energy to 100")
	pool.spend(30)
	_check(pool.energy == 70, "test setup: energy 70 before sword kills")
	pink.sprite.scale.x = 1.0
	pink.velocity = Vector2.ZERO
	var sword_target := _spawn_enemy(level, pink.global_position + Vector2(80.0, -16.0))
	await _wait_physics(4)
	_check(sword_target.health == 5 and sword_target.is_alive(), "sword target starts at 5 HP and is alive")
	_check(pink.health == pink.max_health, "sword target at distance 80 is outside the damage area initially")

	for hit_index in 5:
		await _wait_for_sword_ready(pink)
		pink.sprite.scale.x = 1.0
		pink.velocity.x = 0.0
		var expected_health := 4 - hit_index
		_check(pink._perform_attack(), "sword swing %d is accepted" % (hit_index + 1))
		guard = 0
		while sword_target.health > expected_health and guard < 60:
			await get_tree().physics_frame
			guard += 1
		_check(sword_target.health == expected_health, "sword hit %d removes exactly 1 HP" % (hit_index + 1))
		if hit_index < 4:
			_check(sword_target.is_alive() and pool.energy == 70, "sword target survives and no reward before fifth hit")
		else:
			_check(not sword_target.is_alive() and sword_target._state == Enemy.State.DEAD, "sword kills target on fifth hit")
			_check(pool.energy == 90, "sword kill awards the same +20 energy")
			_check(hud_value.text == "90 / 100", "HUD updates after sword kill")
	_check(pink.health == pink.max_health, "pink did not take damage while hitting from distance 80")


func _test_player_hurt_and_knockback(game: Node) -> void:
	var level := game.get_node("Level")
	var blue := level.get_node("PlayerBlue") as PlayerBlue
	_check(blue.health == 50 and blue.max_health == 50, "fresh blue has 50/50 health")
	var enemy := _spawn_enemy(level, blue.global_position + Vector2(45.0, -16.0))
	_check(enemy.contact_damage == 10, "enemy default contact damage is 10")
	var guard := 0
	while blue.health == 50 and guard < 30:
		await get_tree().physics_frame
		guard += 1
	_check(blue.health == 40, "entering the enemy damage area deals contact damage (50 -> 40)")
	_check(blue.velocity.x < -100.0, "knockback pushes left when the enemy is on the right")
	_check(blue.velocity.y < -100.0, "knockback gives an upward initial velocity")
	_check(blue.is_invulnerable() and blue._knockback_lock_left > 0.0, "hit grants invulnerability and knockback control lock")
	_check(pink_is_not_hit(level), "parked pink does not take damage from the same area")
	var hit_x := blue.global_position.x
	var hit_y := blue.global_position.y
	blue._on_area_2d_area_entered(enemy.get_node("Area2D"))
	_check(blue.health == 40, "invulnerability blocks an immediate second hit")

	var minimum_y := hit_y
	var minimum_x := hit_x
	for index in 66:
		await get_tree().physics_frame
		minimum_y = minf(minimum_y, blue.global_position.y)
		minimum_x = minf(minimum_x, blue.global_position.x)
	_check(minimum_y < hit_y - 20.0, "upward knockback lifts the player during the arc")
	_check(minimum_x < hit_x - 20.0, "player travels away horizontally during the arc")
	_check(blue.global_position.y > minimum_y + 10.0, "gravity brings the player back down (parabolic knockback)")
	_check(blue.health == 40, "no extra damage during invulnerability or flight")

	guard = 0
	while blue.is_invulnerable() and guard < 180:
		await get_tree().physics_frame
		guard += 1
	_check(not blue.is_invulnerable(), "hurt invulnerability expires after about one second")
	_check(blue.health == 40, "health unchanged after invulnerability expires far from the enemy")

	var left_enemy := _spawn_enemy(level, blue.global_position + Vector2(-45.0, -16.0))
	guard = 0
	while blue.health == 40 and guard < 30:
		await get_tree().physics_frame
		guard += 1
	_check(blue.health == 30, "a later entry into another damage area hurts again (40 -> 30)")
	_check(blue.velocity.x > 100.0, "enemy on the left knocks the player to the right")
	_check(blue.velocity.y < -100.0, "second hit is also launched upward")
	_check(left_enemy.is_alive() and enemy.is_alive(), "players taking contact damage do not damage enemies")


func pink_is_not_hit(level: Node) -> bool:
	var pink := level.get_node("PlayerPink") as PlayerPink
	return pink.health == 100 and not pink.is_character_active()


func _test_splitscreen_smoke() -> void:
	var split := (load("res://game_splitscreen.tscn") as PackedScene).instantiate()
	add_child(split)
	await get_tree().process_frame
	await _wait_physics(5)
	var split_root := split.get_node("Black/SplitContainer/ViewportContainer1/Viewport1")
	var p1 := split_root.get_node("Player1") as PlayerBlue
	var p2 := split_root.get_node("Player2") as PlayerPink
	_check(p1 != null and p1.is_character_active(), "split-screen P1 is active PlayerBlue")
	_check(p2 != null and p2.is_character_active(), "split-screen P2 is active PlayerPink")
	_check(p1.action_suffix == "_p1" and p2.action_suffix == "_p2", "split-screen input suffixes are intact")
	var viewport2 := split.get_node("Black/SplitContainer/ViewportContainer2/Viewport2") as SubViewport
	_check(p2.camera.custom_viewport == viewport2, "split-screen P2 camera still targets Viewport2")
	_check(p1._hurtbox.monitoring and p2._hurtbox.monitoring, "both active split-screen players keep their hurtbox enabled")
	_check(split.get_node_or_null("InterfaceLayer/EnergyHUD") == null, "single-player energy HUD is not added to split-screen")
	await _wait_physics(8)
	_check(p1.is_character_active() and p2.is_character_active(), "split-screen remains playable without errors")
	split.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
