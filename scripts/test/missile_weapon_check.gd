extends SceneTree

## Headless：巡洋 W 是中型爆炸导弹；中点扇出 6 发；朝向最近敌舰近距爆炸。

const CRUISER_SCENE := preload("res://scene/entity/ship/battlecruiser_ship.tscn")
const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")
const MISSILE_PATH := "res://scripts/entity/ship/missile_weapon.gd"
const PULSE_DAMAGE := 40

var _attacker: Ship
var _victim: Ship
var _behind: Ship
var _failures: PackedStringArray = []


func _initialize() -> void:
	_failures.append_array(_check_blue_fx())
	_failures.append_array(_check_loadout())
	if not _failures.is_empty():
		_finish()
		return
	_attacker = CRUISER_SCENE.instantiate() as Ship
	_attacker.name = "MissileCruiser"
	_attacker.team_id = 0
	_attacker.global_position = Vector2.ZERO
	root.add_child(_attacker)
	_victim = SHIP_SCENE.instantiate() as Ship
	_victim.name = "MissileVictim"
	_victim.team_id = 1
	_victim.global_position = Vector2(220, 0)
	root.add_child(_victim)
	_behind = SHIP_SCENE.instantiate() as Ship
	_behind.name = "MissileBehind"
	_behind.team_id = 1
	_behind.global_position = Vector2(-180, 0)
	root.add_child(_behind)
	physics_frame.connect(_run_combat, CONNECT_ONE_SHOT)


func _check_blue_fx() -> PackedStringArray:
	var failures: PackedStringArray = []
	var warm := Color(0.83, 0.22, 0.22, 1.0)
	var blue := ExplosionFx.blue_from(warm)
	if blue.b <= blue.r or blue.b <= blue.g:
		failures.append("missile explosion remap should be blue-dominant, got %s" % blue)
	return failures


func _check_loadout() -> PackedStringArray:
	var failures: PackedStringArray = []
	var loadout := load("res://resource/ship/battlecruiser_loadout.tres") as ShipLoadout
	if loadout == null or loadout.weapons.size() < 2:
		failures.append("battlecruiser_loadout missing W")
		return failures
	var w: WeaponLoadout = loadout.weapons[1]
	if w.kind != WeaponLoadout.Kind.MISSILE:
		failures.append("W kind %s, expected MISSILE" % w.kind)
	if w.damage_type != CombatDamage.Type.EXPLOSIVE:
		failures.append("W damage_type %s, expected EXPLOSIVE" % w.damage_type)
	if w.size != WeaponLoadout.Size.MEDIUM:
		failures.append("W size %s, expected MEDIUM" % w.size)
	if w.damage != PULSE_DAMAGE:
		failures.append("W damage %s, expected %s" % [w.damage, PULSE_DAMAGE])
	return failures


func _run_combat() -> void:
	if _attacker == null or _attacker.weapon_slots.size() < 2:
		_failures.append("cruiser missing W slot")
		_finish()
		return
	var w_slot: WeaponSlot = _attacker.weapon_slots[1]
	if w_slot.weapon == null or w_slot.weapon.get_script() == null:
		_failures.append("W weapon missing")
		_finish()
		return
	if w_slot.weapon.get_script().resource_path != MISSILE_PATH:
		_failures.append("W script is %s" % w_slot.weapon.get_script().resource_path)
	var facing := Vector2.RIGHT
	var rot := _attacker.get_node_or_null("RotationNode") as Node2D
	if rot:
		rot.rotation = facing.angle()
	var locked := MissileWeapon.find_forward_target(
		_attacker.global_position, facing, _attacker.team_id, _attacker
	)
	if locked != _victim:
		_failures.append("forward lock is %s, expected victim ahead" % locked)
	_victim.shield = 0.0
	_victim._since_last_hit = 0.0
	_behind.shield = 0.0
	_behind._since_last_hit = 0.0
	_attacker.shield = 0.0
	_attacker._since_last_hit = 0.0
	var victim_hp := _victim.hp
	var behind_hp := _behind.hp
	var self_hp := _attacker.hp
	if not w_slot.try_fire(facing, _attacker.team_id):
		_failures.append("missile try_fire failed")
		_finish()
		return
	var missiles := _live_missiles()
	if missiles.size() != MissileWeapon.VOLLEY_COUNT:
		_failures.append("spawned %s missiles, expected %s" % [missiles.size(), MissileWeapon.VOLLEY_COUNT])
	var origin := _attacker.global_position
	var angles: Array[float] = []
	for missile in missiles:
		if missile.global_position.distance_to(origin) > 8.0:
			_failures.append("missile did not start at hull center: %s" % missile.global_position)
			break
		if missile is HomingMissile:
			angles.append((missile as HomingMissile).velocity.angle())
	angles.sort()
	for i in range(1, angles.size()):
		var gap := rad_to_deg(angles[i] - angles[i - 1])
		if gap + 0.01 < MissileWeapon.STEP_DEG:
			_failures.append("adjacent missile gap %.1f deg, expected >= %s" % [gap, MissileWeapon.STEP_DEG])
			break
	_wait_for_impact(victim_hp, behind_hp, self_hp, 90)


func _wait_for_impact(victim_hp: int, behind_hp: int, self_hp: int, frames_left: int) -> void:
	if frames_left <= 0:
		_failures.append("missiles never damaged the forward target")
		_finish()
		return
	if _victim.hp < victim_hp:
		if _behind.hp != behind_hp:
			_failures.append("behind-target took damage from forward volley")
		if _attacker.hp != self_hp:
			_failures.append("self took missile blast")
		if _victim.hp > victim_hp - PULSE_DAMAGE:
			_failures.append("forward hit too small: %s -> %s" % [victim_hp, _victim.hp])
		_finish()
		return
	physics_frame.connect(
		_wait_for_impact.bind(victim_hp, behind_hp, self_hp, frames_left - 1),
		CONNECT_ONE_SHOT
	)


func _live_missiles() -> Array[Node]:
	return root.get_tree().get_nodes_in_group(&"homing_missile")


func _finish() -> void:
	if _failures.is_empty():
		print("missile_weapon_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("missile_weapon_check: " + line)
		quit(1)
