extends SceneTree

## Headless：近战圈随船体尺寸；峰值用调好的材质强度；贴身相交才受伤。

const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")
const CRUISER_SCENE := preload("res://scene/entity/ship/battlecruiser_ship.tscn")
const PULSE_SCENE := preload("res://scene/vfx/melee_pulse.tscn")
const _WeaponPolicy := preload("res://scripts/entity/ship/npc/npc_weapon_policy.gd")
const _Profile := preload("res://scripts/entity/ship/npc/npc_profile.gd")

const PULSE_DAMAGE := 90
const MELEE_PATH := "res://scripts/entity/ship/melee_weapon.gd"
const SHADER_PATH := "res://resource/shader/fx/melee_pulse_ring.gdshader"
const HIT_SHADER_PATH := "res://resource/shader/fx/hit_flash_ring.gdshader"
const PULSE_DURATION := 0.16

var _attacker: Ship
var _victim: Ship
var _ally: Ship
var _failures: PackedStringArray = []


func _initialize() -> void:
	_failures.append_array(_check_assets())
	_failures.append_array(_check_loadout())
	if not _failures.is_empty():
		_finish()
		return
	_attacker = SHIP_SCENE.instantiate() as Ship
	_attacker.name = "MeleeAttacker"
	_attacker.team_id = 0
	root.add_child(_attacker)
	_victim = SHIP_SCENE.instantiate() as Ship
	_victim.name = "MeleeVictim"
	_victim.team_id = 1
	_victim.global_position = Vector2(40, 0)
	root.add_child(_victim)
	_ally = SHIP_SCENE.instantiate() as Ship
	_ally.name = "MeleeAlly"
	_ally.team_id = 0
	_ally.global_position = Vector2(0, 20)
	root.add_child(_ally)
	physics_frame.connect(_run_combat, CONNECT_ONE_SHOT)


func _check_assets() -> PackedStringArray:
	var failures: PackedStringArray = []
	if not ResourceLoader.exists(MELEE_PATH):
		failures.append("missing %s" % MELEE_PATH)
	if not ResourceLoader.exists(SHADER_PATH):
		failures.append("missing copied melee shader %s" % SHADER_PATH)
	if ResourceLoader.exists(SHADER_PATH) and ResourceLoader.exists(HIT_SHADER_PATH):
		var melee_src := FileAccess.get_file_as_string(SHADER_PATH)
		var hit_src := FileAccess.get_file_as_string(HIT_SHADER_PATH)
		if melee_src == hit_src:
			failures.append("melee shader is identical to hit_flash_ring")
	var mat := load("res://resource/shader/fx/melee_pulse_ring_material.tres") as ShaderMaterial
	if mat == null:
		failures.append("missing melee pulse material")
	else:
		var intensity := float(mat.get_shader_parameter("intensity"))
		if intensity <= 0.001:
			failures.append("peak intensity is 0; melee pulse would be invisible")
	var pulse := PULSE_SCENE.instantiate() as Node2D
	if pulse.get("duration") == null or not is_equal_approx(float(pulse.get("duration")), PULSE_DURATION):
		failures.append("pulse duration %s, expected %s" % [pulse.get("duration"), PULSE_DURATION])
	pulse.free()
	return failures


func _check_loadout() -> PackedStringArray:
	var failures: PackedStringArray = []
	var loadout := load("res://resource/ship/default_ship_loadout.tres") as ShipLoadout
	if loadout == null or loadout.weapons.size() < 4:
		failures.append("default_ship_loadout missing 4 weapons")
		return failures
	var r_def: WeaponLoadout = loadout.weapons[3]
	if r_def.kind != WeaponLoadout.Kind.MELEE:
		failures.append("R kind is %s, expected MELEE" % r_def.kind)
	if r_def.damage_type != CombatDamage.Type.ENERGY:
		failures.append("R damage_type is %s, expected ENERGY" % r_def.damage_type)
	if r_def.size != WeaponLoadout.Size.MEDIUM:
		failures.append("R size is %s, expected MEDIUM" % r_def.size)
	if r_def.damage != PULSE_DAMAGE:
		failures.append("R damage %s expected %s" % [r_def.damage, PULSE_DAMAGE])
	if r_def.color.g < 0.7 or r_def.color.r > 0.45:
		failures.append("R color should be green, got %s" % r_def.color)
	return failures


func _run_combat() -> void:
	if _attacker == null or _attacker.weapon_slots.size() < 4:
		_failures.append("attacker missing weapon slots")
		_finish()
		return
	_failures.append_array(_check_hull_scale())
	var r_slot: WeaponSlot = _attacker.weapon_slots[3]
	if r_slot.weapon == null or r_slot.weapon.get_script() == null:
		_failures.append("R weapon missing")
		_finish()
		return
	if r_slot.weapon.get_script().resource_path != MELEE_PATH:
		_failures.append("R weapon script is %s, expected %s" % [r_slot.weapon.get_script().resource_path, MELEE_PATH])
	var reach := MeleeWeapon.pulse_radius_for_ship(_attacker) + _victim.hull_radius()
	if _attacker.global_position.distance_to(_victim.global_position) > reach:
		_failures.append("test victim should start inside melee reach %s" % reach)
	_victim.shield = 0.0
	_victim._since_last_hit = 0.0
	var victim_hp := _victim.hp
	var ally_hp := _ally.hp
	var self_hp := _attacker.hp
	if not r_slot.try_fire(Vector2.RIGHT, _attacker.team_id):
		_failures.append("melee try_fire failed in range")
	if _victim.hp != victim_hp - PULSE_DAMAGE:
		_failures.append("overlapping enemy hp %s, expected %s" % [_victim.hp, victim_hp - PULSE_DAMAGE])
	if _ally.hp != ally_hp:
		_failures.append("same-team ally took damage: %s -> %s" % [ally_hp, _ally.hp])
	if _attacker.hp != self_hp:
		_failures.append("self took melee damage")
	if r_slot.weapon.can_fire:
		_failures.append("melee can_fire still true during cooldown")
	_failures.append_array(_check_out_of_range(reach))
	_failures.append_array(_check_npc_policy())
	_finish()


func _check_hull_scale() -> PackedStringArray:
	var failures: PackedStringArray = []
	if not is_equal_approx(_attacker.hull_max_length(), 46.0):
		failures.append("default hull_max_length %s, expected 46" % _attacker.hull_max_length())
	var expected_pulse := 46.0 * 0.5 * MeleeWeapon.HULL_RANGE_SCALE
	if not is_equal_approx(MeleeWeapon.pulse_radius_for_ship(_attacker), expected_pulse):
		failures.append(
			"default pulse radius %s, expected %s"
			% [MeleeWeapon.pulse_radius_for_ship(_attacker), expected_pulse]
		)
	var cruiser := CRUISER_SCENE.instantiate() as Ship
	root.add_child(cruiser)
	if not is_equal_approx(cruiser.hull_max_length(), 96.0):
		failures.append("battlecruiser hull_max_length %s, expected 96" % cruiser.hull_max_length())
	var cruiser_pulse := 96.0 * 0.5 * MeleeWeapon.HULL_RANGE_SCALE
	if not is_equal_approx(MeleeWeapon.pulse_radius_for_ship(cruiser), cruiser_pulse):
		failures.append(
			"battlecruiser pulse radius %s, expected %s"
			% [MeleeWeapon.pulse_radius_for_ship(cruiser), cruiser_pulse]
		)
	cruiser.free()
	return failures


func _check_out_of_range(reach: float) -> PackedStringArray:
	var failures: PackedStringArray = []
	var far := SHIP_SCENE.instantiate() as Ship
	far.name = "MeleeFar"
	far.team_id = 1
	far.global_position = Vector2(reach + 40.0, 0)
	root.add_child(far)
	var hp := far.hp
	var weapon: Weapon = _attacker.weapon_slots[3].weapon
	weapon.can_fire = true
	weapon.cooldown_left = 0.0
	if not _attacker.weapon_slots[3].try_fire(Vector2.RIGHT, _attacker.team_id):
		failures.append("melee try_fire failed when checking out-of-range")
	elif far.hp != hp:
		failures.append("out-of-range enemy took damage at dist %s reach %s" % [reach + 40.0, reach])
	far.free()
	return failures


func _check_npc_policy() -> PackedStringArray:
	var failures: PackedStringArray = []
	var melee: Weapon = _attacker.weapon_slots[3].weapon
	melee.can_fire = true
	melee.cooldown_left = 0.0
	var rot := _attacker.get_node_or_null("RotationNode") as Node2D
	if rot:
		rot.rotation = PI
	var policy = _WeaponPolicy.new()
	var profile = _Profile.new()
	policy.evaluate(_attacker, profile, _victim, false)
	if policy.primary_slot != 3:
		failures.append("NPC primary_slot %s, expected 3 (melee) at melee range" % policy.primary_slot)
	if not policy.fire_slots[3]:
		failures.append("NPC did not fire melee when overlapping and facing away")
	var far_target := SHIP_SCENE.instantiate() as Ship
	far_target.name = "MeleeNpcFar"
	far_target.team_id = 1
	far_target.global_position = Vector2(500, 0)
	root.add_child(far_target)
	policy.evaluate(_attacker, profile, far_target, false)
	if policy.fire_slots[3]:
		failures.append("NPC fired melee beyond hull reach")
	if policy.primary_slot == 3:
		failures.append("NPC kept melee as primary at long range")
	far_target.free()
	return failures


func _finish() -> void:
	if _failures.is_empty():
		print("melee_weapon_check: OK")
		quit(0)
	else:
		for line in _failures:
			push_error("melee_weapon_check: " + line)
		quit(1)
