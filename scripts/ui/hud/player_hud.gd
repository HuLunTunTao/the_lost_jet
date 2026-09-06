class_name ShipAmmoHud
extends CanvasLayer

@export var ship: Ship:
	set(value):
		ship = value
		_bind_enemy_indicator()
		set_process(ship != null)

@onready var vitality: VitalityHud = $Root/VBox/Vitality
@onready var slot_rows: Array[WeaponSlotHud] = [
	$Root/VBox/Slot0,
	$Root/VBox/Slot1,
	$Root/VBox/Slot2,
	$Root/VBox/Slot3,
]
@onready var fuel_row: FuelRowHud = $Root/VBox/Fuel
@onready var _enemy_indicator: EnemyIndicator = $EnemyIndicator
@onready var _lock_marker: MissileLockMarker = $MissileLockMarker
@onready var _paint_line: Line2D = $LockPaint


func _ready() -> void:
	_bind_enemy_indicator()
	set_process(ship != null)
	refresh()


func _input(event: InputEvent) -> void:
	InputPrompt.note(event)


func _bind_enemy_indicator() -> void:
	if not is_node_ready():
		return
	if _enemy_indicator:
		_enemy_indicator.bind_ship(ship)


func _process(_delta: float) -> void:
	if ship == null:
		set_process(false)
		return
	refresh()


func refresh() -> void:
	if not is_node_ready():
		return
	var live := _live_ship()
	for i in slot_rows.size():
		var weapon: Weapon = null
		if live != null and i < live.weapon_slots.size():
			weapon = live.weapon_slots[i].weapon
		slot_rows[i].refresh(InputPrompt.slot_label(i), weapon)
	if vitality:
		vitality.refresh(live)
	if _lock_marker:
		_lock_marker.follow(_locked_combatant())
	_refresh_operator_paint(live)
	if fuel_row == null:
		return
	if live == null:
		fuel_row.refresh(0.0, 1.0)
		return
	fuel_row.refresh(live.fuel_amount, live.fuel_amount_max)


func _live_ship() -> Ship:
	if is_instance_valid(ship):
		return ship
	# 舰已 queue_free 时 typed Ship 引用还在，传给 refresh(ship: Ship) 会在进函数前炸。
	if ship != null:
		ship = null
	return null


func _refresh_operator_paint(live: Ship) -> void:
	if _paint_line == null:
		return
	var missile := _operator_missile(live)
	if missile == null or not missile.is_painting:
		_paint_line.visible = false
		return
	var viewport := get_viewport()
	var canvas := viewport.get_canvas_transform() if viewport else Transform2D.IDENTITY
	_paint_line.visible = true
	_paint_line.points = PackedVector2Array([canvas * missile.paint_from, canvas * missile.paint_to])


func _operator_missile(live: Ship) -> MissileWeapon:
	if live == null:
		return null
	for slot in live.weapon_slots:
		if slot != null and slot.weapon is MissileWeapon:
			return slot.weapon as MissileWeapon
	return null


func _locked_combatant() -> Combatant:
	var live := _live_ship()
	if live == null:
		return null
	for slot in live.weapon_slots:
		if slot == null or not (slot.weapon is MissileWeapon):
			continue
		var missile := slot.weapon as MissileWeapon
		if missile.has_lock():
			return missile.lock_target
	return null
