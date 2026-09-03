class_name ShipAmmoHud
extends CanvasLayer

@export var ship: Ship:
	set(value):
		ship = value
		_bind_enemy_indicator()

@onready var _slot_labels: Array[Label] = [$Root/VBox/Slot0, $Root/VBox/Slot1, $Root/VBox/Slot2, $Root/VBox/Slot3]
@onready var _fuel_label: Label = $Root/VBox/Fuel
@onready var _enemy_indicator: EnemyIndicator = $EnemyIndicator

const SLOT_KEYS: PackedStringArray = ["Q", "W", "E", "R"]


func _ready() -> void:
	_bind_enemy_indicator()


func _bind_enemy_indicator() -> void:
	if not is_node_ready():
		return
	if _enemy_indicator:
		_enemy_indicator.bind_ship(ship)


func _process(_delta: float) -> void:
	if ship == null or not is_instance_valid(ship):
		return
	for i in 4:
		var pct := 0
		if i < ship.weapon_slots.size():
			var slot := ship.weapon_slots[i]
			var w := slot.weapon
			if w and w.max_ammo > 0:
				pct = int(100.0 * float(w.ammo) / float(w.max_ammo))
		_slot_labels[i].text = SLOT_KEYS[i] + " " + "%3d" % pct + "%"
	var fuel_pct := 0
	if ship.fuel_amount_max > 0.0:
		fuel_pct = int(100.0 * ship.fuel_amount / ship.fuel_amount_max)
	_fuel_label.text = "剩余燃料: " + "%3d" % fuel_pct + "%"
