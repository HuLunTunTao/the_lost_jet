class_name ShipAmmoHud
extends CanvasLayer

@export var ship: Ship:
	set(value):
		ship = value
		_bind_enemy_indicator()

@onready var vitality: VitalityHud = $Root/VBox/Vitality
@onready var slot_rows: Array[WeaponSlotHud] = [
	$Root/VBox/Slot0,
	$Root/VBox/Slot1,
	$Root/VBox/Slot2,
	$Root/VBox/Slot3,
]
@onready var fuel_row: FuelRowHud = $Root/VBox/Fuel
@onready var _enemy_indicator: EnemyIndicator = $EnemyIndicator


func _ready() -> void:
	_bind_enemy_indicator()
	refresh()


func _input(event: InputEvent) -> void:
	InputPrompt.note(event)


func _bind_enemy_indicator() -> void:
	if not is_node_ready():
		return
	if _enemy_indicator:
		_enemy_indicator.bind_ship(ship)


func _process(_delta: float) -> void:
	refresh()


func refresh() -> void:
	if not is_node_ready():
		return
	for i in slot_rows.size():
		var weapon: Weapon = null
		if ship != null and is_instance_valid(ship) and i < ship.weapon_slots.size():
			weapon = ship.weapon_slots[i].weapon
		slot_rows[i].refresh(InputPrompt.slot_label(i), weapon)
	if vitality:
		vitality.refresh(ship)
	if fuel_row == null:
		return
	if ship == null or not is_instance_valid(ship):
		fuel_row.refresh(0.0, 1.0)
		return
	fuel_row.refresh(ship.fuel_amount, ship.fuel_amount_max)
