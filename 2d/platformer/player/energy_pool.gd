class_name EnergyPool
extends Node
## Shared energy for character switching.
## Energy only regenerates while it is exactly 0: after five seconds of waiting
## it gains one recharge_amount and the timer stops again. Any other energy
## gain (for example a kill) cancels a pending recharge.

signal energy_changed(current_energy: int, max_energy: int)
signal enabled_changed(is_enabled: bool)

@export var max_energy: int = 100
@export var starting_energy: int = 100
@export var kill_reward: int = 20
@export var recharge_amount: int = 20
@export var recharge_delay: float = 5.0
@export var starts_enabled: bool = true

var energy: int = 0
var enabled: bool = false
var _recharge_timer: Timer


func _ready() -> void:
	_recharge_timer = get_node_or_null(^"RechargeTimer") as Timer
	if _recharge_timer == null:
		_recharge_timer = Timer.new()
		_recharge_timer.name = &"RechargeTimer"
		add_child(_recharge_timer)
	_recharge_timer.one_shot = true
	_recharge_timer.wait_time = recharge_delay
	if not _recharge_timer.timeout.is_connected(_on_recharge_timeout):
		_recharge_timer.timeout.connect(_on_recharge_timeout)

	if not get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.connect(_on_node_added)

	if starts_enabled:
		enable_energy()
	else:
		energy = 0
		energy_changed.emit(energy, max_energy)


## Called by CharacterSwitcher after the fusion dialogue succeeds.
## Before that the pool is inactive: no rewards, no spending, no recharging.
func enable_energy() -> void:
	if enabled:
		return
	enabled = true
	energy = clampi(starting_energy, 0, max_energy)
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if node is Enemy:
			_connect_enemy(node as Enemy)
	energy_changed.emit(energy, max_energy)
	enabled_changed.emit(true)
	if energy == 0:
		_start_recharge()


func can_afford(cost: int) -> bool:
	return enabled and cost >= 0 and energy >= cost


## Deducts energy as an atomic check. Starts the recharge timer only if the
## resulting value is exactly zero. Returns false without side effects if the
## pool does not have enough energy.
func spend(cost: int) -> bool:
	if not enabled or cost < 0 or energy < cost:
		return false
	if cost == 0:
		return true
	energy -= cost
	energy_changed.emit(energy, max_energy)
	if energy == 0:
		_start_recharge()
	return true


## Adds energy, capped at max_energy. Any gain while the recharge timer is
## pending cancels that recharge because energy is no longer zero.
func add_energy(amount: int) -> void:
	if not enabled or amount <= 0:
		return
	var previous := energy
	energy = clampi(energy + amount, 0, max_energy)
	if energy > 0 and not _recharge_timer.is_stopped():
		_recharge_timer.stop()
	if energy != previous:
		energy_changed.emit(energy, max_energy)


func is_recharging() -> bool:
	return _recharge_timer != null and not _recharge_timer.is_stopped()


func get_recharge_time_left() -> float:
	return _recharge_timer.time_left if _recharge_timer != null else 0.0


func _start_recharge() -> void:
	if recharge_amount <= 0:
		return
	if recharge_delay <= 0.0:
		_on_recharge_timeout()
	else:
		_recharge_timer.start(recharge_delay)


func _on_recharge_timeout() -> void:
	# A defensive guard: only the zero-energy state may receive the automatic
	# recharge. Other gains stop the timer, so this normally stays true.
	if energy != 0:
		return
	energy = mini(max_energy, recharge_amount)
	energy_changed.emit(energy, max_energy)


func _on_node_added(node: Node) -> void:
	if enabled and node is Enemy:
		_connect_enemy(node as Enemy)


func _connect_enemy(enemy: Enemy) -> void:
	if not enemy.died.is_connected(_on_enemy_died):
		enemy.died.connect(_on_enemy_died)


func _on_enemy_died(_enemy: Enemy) -> void:
	if enabled:
		add_energy(kill_reward)
