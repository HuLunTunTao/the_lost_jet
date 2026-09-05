class_name StationTurret
extends Node2D

## 固定炮台：底座不动，炮塔 360° 转向，自动打附近非同队舰。
## 两槽装默认战机 Q（动能弹）和 W（能量激光），不另起一套武器系统。

const SLOT_SCRIPT: GDScript = preload("res://scripts/entity/ship/weapon_slot.gd")
const SHIP_GROUP := &"plane"

@export var team_id: int = 0
@export var engage_radius: float = 800.0
@export var turn_speed: float = 5.0
@export var rest_angle: float = 0.0
@export var align_deg: float = 10.0

@onready var rotation_node: Node2D = $RotationNode

## 不写成 Array[WeaponSlot]：headless / 循环依赖时 `is WeaponSlot` 会假阴性。
var weapon_slots: Array = []


func _ready() -> void:
	add_to_group("station_turret")
	if rotation_node == null:
		rotation_node = get_node_or_null("RotationNode") as Node2D
	var station := get_parent()
	if station is SpaceStation:
		team_id = (station as SpaceStation).team_id
	if rotation_node:
		rotation_node.rotation = rest_angle
	_setup_slots()


func host_body() -> CollisionObject2D:
	var node: Node = get_parent()
	while node:
		if node is CollisionObject2D:
			return node as CollisionObject2D
		node = node.get_parent()
	return null


func facing_direction() -> Vector2:
	if rotation_node == null:
		return Vector2.RIGHT
	return Vector2.from_angle(rotation_node.rotation)


func _setup_slots() -> void:
	weapon_slots.clear()
	if rotation_node == null:
		rotation_node = get_node_or_null("RotationNode") as Node2D
	if rotation_node == null:
		rotation_node = Node2D.new()
		rotation_node.name = "RotationNode"
		add_child(rotation_node)
	var bullet: PackedScene = load("res://scene/entity/plane/component/bullet.tscn") as PackedScene
	## 用工厂而不是 .tres：避免和 laser_weapon 场景在 _ready 里互相 load。
	var loadout := ShipLoadout.make_default()
	var defs: Array = loadout.weapons if loadout else []
	for i in 2:
		var slot_name := "WeaponSlot%d" % i
		var slot: Node = rotation_node.get_node_or_null(slot_name)
		if slot == null:
			slot = SLOT_SCRIPT.new()
			slot.name = slot_name
			rotation_node.add_child(slot)
		elif slot.get_script() != SLOT_SCRIPT:
			slot.set_script(SLOT_SCRIPT)
		if slot.get("bullet_scene") == null and bullet:
			slot.set("bullet_scene", bullet)
		weapon_slots.append(slot)
		if i < defs.size() and slot.has_method("apply_definition"):
			slot.apply_definition(defs[i])


func _physics_process(delta: float) -> void:
	if rotation_node == null:
		return
	var target := _nearest_enemy()
	var want := rest_angle
	if target:
		want = (target.global_position - global_position).angle()
	var delta_a := wrapf(want - rotation_node.rotation, -PI, PI)
	rotation_node.rotation += clampf(delta_a, -turn_speed * delta, turn_speed * delta)
	if target == null:
		return
	var off := absf(rad_to_deg(wrapf(want - rotation_node.rotation, -PI, PI)))
	if off > align_deg:
		return
	var dir := facing_direction()
	for slot in weapon_slots:
		slot.try_fire(dir, team_id)


func _nearest_enemy() -> Ship:
	if not is_inside_tree():
		return null
	var best: Ship = null
	var best_d := engage_radius
	for node in get_tree().get_nodes_in_group(SHIP_GROUP):
		if not (node is Ship):
			continue
		var ship := node as Ship
		if ship.is_dead or ship.team_id == team_id:
			continue
		var d := global_position.distance_to(ship.global_position)
		if d < best_d:
			best_d = d
			best = ship
	return best
