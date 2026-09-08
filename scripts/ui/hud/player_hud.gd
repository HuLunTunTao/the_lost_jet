class_name ShipAmmoHud
extends CanvasLayer

@export var subject: Node:
	set(value):
		subject = value
		_bind_enemy_indicator()
		set_process(subject != null)
		if is_node_ready():
			refresh()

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
	set_process(subject != null)
	refresh()


func _input(event: InputEvent) -> void:
	InputPrompt.note(event)


func _bind_enemy_indicator() -> void:
	if not is_node_ready():
		return
	if _enemy_indicator:
		_enemy_indicator.bind_unit(subject as Node2D if subject is Node2D else null)


func _process(_delta: float) -> void:
	if subject == null:
		set_process(false)
		return
	refresh()


func refresh() -> void:
	if not is_node_ready():
		return
	var live := _live_subject()
	var show_all_slots := live is Ship
	for i in slot_rows.size():
		var weapon: Weapon = null
		if live != null and "weapon_slots" in live:
			var slots: Array = live.weapon_slots
			if i < slots.size() and is_instance_valid(slots[i]):
				weapon = slots[i].weapon if slots[i].get("weapon") else null
		slot_rows[i].refresh(InputPrompt.slot_label(i), weapon)
		slot_rows[i].visible = weapon != null or show_all_slots
	if vitality:
		vitality.refresh(live)
	if _lock_marker:
		_lock_marker.follow(_locked_combatant())
	_refresh_operator_paint(live if live is Ship else null)
	if fuel_row == null:
		return
	fuel_row.visible = live is Ship
	if live is Ship:
		var live_ship := live as Ship
		fuel_row.refresh(live_ship.fuel_amount, live_ship.fuel_amount_max)
	else:
		fuel_row.refresh(0.0, 1.0)


func _live_subject() -> Node:
	if is_instance_valid(subject):
		return subject
	if subject != null:
		subject = null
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
	var live := _live_subject()
	if not (live is Ship):
		return null
	var live_ship := live as Ship
	for slot in live_ship.weapon_slots:
		if slot == null or not (slot.weapon is MissileWeapon):
			continue
		var missile := slot.weapon as MissileWeapon
		if missile.has_lock():
			return missile.lock_target
	return null
