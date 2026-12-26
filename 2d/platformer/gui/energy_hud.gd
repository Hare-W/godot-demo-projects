class_name EnergyHUD
extends Control
## Read-only view of EnergyPool.energy. The pool owns the value; this node
## only listens to energy_changed and updates the bar and numeric label.

@export var energy_pool_path: NodePath

@onready var _bar: ProgressBar = $Panel/HBox/Bar
@onready var _value_label: Label = $Panel/HBox/Value

var _energy_pool: EnergyPool


func _ready() -> void:
	_energy_pool = get_node_or_null(energy_pool_path) as EnergyPool
	if _energy_pool == null:
		push_warning("EnergyHUD: energy_pool_path does not point to an EnergyPool.")
		visible = false
		return
	if not _energy_pool.energy_changed.is_connected(_on_energy_changed):
		_energy_pool.energy_changed.connect(_on_energy_changed)
	if not _energy_pool.enabled_changed.is_connected(_on_enabled_changed):
		_energy_pool.enabled_changed.connect(_on_enabled_changed)
	_on_energy_changed(_energy_pool.energy, _energy_pool.max_energy)
	_on_enabled_changed(_energy_pool.enabled)


func _on_energy_changed(current_energy: int, max_energy: int) -> void:
	_bar.max_value = float(max_energy)
	_bar.value = float(current_energy)
	_value_label.text = "%d / %d" % [current_energy, max_energy]


func _on_enabled_changed(is_enabled: bool) -> void:
	visible = is_enabled
