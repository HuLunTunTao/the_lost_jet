extends "res://scripts/test/automated_check_tree.gd"

## Headless：导弹先射线锁定再齐射；只锁敌对目标；点按发射、按住换锁。

const CRUISER_SCENE := preload("res://scene/entity/ship/battlecruiser_ship.tscn")
const SHIP_SCENE := preload("res://scene/entity/ship/ship.tscn")
const MISSILE_PATH := "res://scripts/entity/ship/missile_weapon.gd"
const _WeaponPolicy := preload("res://scripts/entity/ship/npc/npc_weapon_policy.gd")
const _Profile := preload("res://scripts/entity/ship/npc/npc_profile.gd")
const PULSE_DAMAGE := 40

var _attacker: Ship
var _victim: Ship
var _behind: Ship
var _ally: Ship
var _far: Ship
var _missile: MissileWeapon
var _failures: PackedStringArray = []


func _initialize() -> void:
	_failures.append_array(_check_blue_fx())
	_failures.append_array(_check_lock_marker())
	_failures.append_array(_check_loadout())
	if not _failures.is_empty():
		_finish()
		return
	_attacker = CRUISER_SCENE.instantiate() as Ship
	_attacker.name = "MissileCruiser"
	_attacker.team_id = 0
	_attacker.global_position = Vector2.ZERO
	root.add_child(_attacker)
	_victim = _spawn_ship("MissileVictim", 1, Vector2(220, 0))
	_behind = _spawn_ship("MissileBehind", 1, Vector2(-180, 0))
	_ally = _spawn_ship("MissileAlly", 0, Vector2(200, 80))
	_far = _spawn_ship("MissileFar", 1, Vector2(1600, 0))
	physics_frame.connect(_after_bodies, CONNECT_ONE_SHOT)


func _spawn_ship(ship_name: String, team_id: int, pos: Vector2) -> Ship:
	var ship := SHIP_SCENE.instantiate() as Ship
	ship.name = ship_name
	ship.team_id = team_id
	ship.global_position = pos
	root.add_child(ship)
	return ship


func _check_lock_marker() -> PackedStringArray:
	var failures: PackedStringArray = []
	var zoomed := Transform2D.IDENTITY.scaled(Vector2(2, 2))
	if MissileLockMarker.screen_radius(30.0, Transform2D.IDENTITY) < 44.0:
		failures.append("lock ring should stay readable when zoomed out")
	if MissileLockMarker.screen_radius(30.0, zoomed) < 59.0:
		failures.append("lock ring should grow with camera zoom")
	return failures


func _check_blue_fx() -> PackedStringArray:
	var failures: PackedStringArray = []
	var warm := Color(0.83, 0.22, 0.22, 1.0)
	var blue := ExplosionFx.blue_from(warm)
	if blue.b <= blue.r or blue.b <= blue.g:
		failures.append("missile explosion remap should be blue-dominant, got %s" % blue)
	var missile_tint := ExplosionFx.tint_for(true)
	if missile_tint.b <= missile_tint.r:
		failures.append("unified missile tint should be blue-dominant, got %s" % missile_tint)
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
	if w.max_range <= 0.0:
		failures.append("W max_range should be the lock distance")
	return failures


func _after_bodies() -> void:
	if _attacker == null or _attacker.weapon_slots.size() < 2:
		_failures.append("cruiser missing W slot")
		_finish()
		return
	var w_slot: WeaponSlot = _attacker.weapon_slots[1]
	if w_slot.weapon == null or not (w_slot.weapon is MissileWeapon):
		_failures.append("W is not MissileWeapon")
		_finish()
		return
	if w_slot.weapon.get_script() and w_slot.weapon.get_script().resource_path != MISSILE_PATH:
		_failures.append("W script is %s" % w_slot.weapon.get_script().resource_path)
	_missile = w_slot.weapon as MissileWeapon
	_face(Vector2.RIGHT)
	_zero_shields()
	_failures.append_array(_check_no_lock_no_fire())
	_failures.append_array(_check_empty_release())
	_face(Vector2.RIGHT)
	_missile.max_range = 80.0
	_paint_release(Vector2.RIGHT)
	if _missile.has_lock():
		_failures.append("should not lock beyond max_range")
	_missile.max_range = 850.0
	_ally.global_position = Vector2(180, 0)
	physics_frame.connect(_after_ally_blocks, CONNECT_ONE_SHOT)


func _check_no_lock_no_fire() -> PackedStringArray:
	var failures: PackedStringArray = []
	if _missile.has_lock():
		failures.append("fresh missile should not start locked")
	if _missile.try_fire(_attacker, Vector2.RIGHT, _attacker.team_id):
		failures.append("try_fire without lock should fail")
	if not _live_missiles().is_empty():
		failures.append("spawned missiles without a lock")
	return failures


func _check_empty_release() -> PackedStringArray:
	var failures: PackedStringArray = []
	_face(Vector2.UP)
	_missile.tick_trigger(_attacker, Vector2.UP, _attacker.team_id, true, 0.016)
	if not _missile.is_painting:
		failures.append("held trigger should paint")
	if _missile.lock_status_text() != "瞄准中":
		failures.append("painting status '%s', expected 瞄准中" % _missile.lock_status_text())
	failures.append_array(_check_operator_only_fx(true, false))
	_missile.tick_trigger(_attacker, Vector2.UP, _attacker.team_id, false, 0.016)
	if _missile.has_lock():
		failures.append("empty sky should not lock")
	if _missile.is_painting:
		failures.append("released paint should stop")
	return failures


func _after_ally_blocks() -> void:
	_paint_release(Vector2.RIGHT)
	if _missile.lock_target == _ally:
		_failures.append("should not lock a friendly ship")
	if _missile.has_lock():
		_failures.append("friendly blocker should not produce a hostile lock")
	_ally.global_position = Vector2(200, 80)
	physics_frame.connect(_after_ally_aside, CONNECT_ONE_SHOT)


func _after_ally_aside() -> void:
	_paint_release(Vector2.RIGHT)
	if _missile.lock_target != _victim:
		_failures.append("expected victim lock, got %s" % _missile.lock_target)
	if _missile.lock_status_text() != "已锁定":
		_failures.append("locked status '%s', expected 已锁定" % _missile.lock_status_text())
	_failures.append_array(_check_operator_only_fx(false, true))
	_failures.append_array(_check_lock_follows())
	_failures.append_array(_check_tap_fire_and_hold_relock())
	_failures.append_array(_check_npc_paint())
	if not _failures.is_empty():
		_finish()
		return
	_wait_for_impact(_victim.hp, _behind.hp, _attacker.hp, 90)


func _check_operator_only_fx(expect_paint: bool, expect_lock: bool) -> PackedStringArray:
	var failures: PackedStringArray = []
	if _missile.find_child("LockPaint", true, false) != null:
		failures.append("lock paint must not live on the weapon")
	var packed := load("res://scene/ui/hud/player_hud.tscn") as PackedScene
	if packed == null:
		failures.append("missing player_hud")
		return failures
	var owner_hud := packed.instantiate() as ShipAmmoHud
	var other_hud := packed.instantiate() as ShipAmmoHud
	root.add_child(owner_hud)
	root.add_child(other_hud)
	owner_hud.subject = _attacker
	other_hud.subject = _victim
	owner_hud.refresh()
	other_hud.refresh()
	var owner_line := owner_hud.get_node_or_null("LockPaint") as Line2D
	var other_line := other_hud.get_node_or_null("LockPaint") as Line2D
	var owner_mark := owner_hud.get_node_or_null("MissileLockMarker") as Node2D
	var other_mark := other_hud.get_node_or_null("MissileLockMarker") as Node2D
	if owner_line == null or other_line == null or owner_mark == null or other_mark == null:
		failures.append("player HUD missing lock paint or marker")
	else:
		if expect_paint and not owner_line.visible:
			failures.append("operator HUD should show the paint line")
		if not expect_paint and owner_line.visible:
			failures.append("operator HUD paint should be hidden")
		if other_line.visible:
			failures.append("non-operator HUD should not show the paint line")
		if expect_lock and not owner_mark.visible:
			failures.append("operator HUD should show the lock ring")
		if other_mark.visible:
			failures.append("non-operator HUD should not show the lock ring")
	owner_hud.free()
	other_hud.free()
	return failures


func _check_lock_follows() -> PackedStringArray:
	var failures: PackedStringArray = []
	if _missile.lock_target != _victim:
		return failures
	_victim.global_position = Vector2(280, 40)
	if _missile.lock_target.global_position.distance_to(Vector2(280, 40)) > 1.0:
		failures.append("lock should keep the moving ship, not a frozen point")
	_victim.global_position = Vector2(220, 0)
	_far.global_position = Vector2(1600, 0)
	_missile.tick_trigger(_attacker, Vector2.RIGHT, _attacker.team_id, false, 0.016)
	if _missile.lock_target == _far:
		failures.append("lock jumped to a ship outside the current ray")
	return failures


func _check_tap_fire_and_hold_relock() -> PackedStringArray:
	var failures: PackedStringArray = []
	if not _missile.has_lock():
		_paint_release(Vector2.RIGHT)
	var ammo_before := _missile.ammo
	_missile.tick_trigger(_attacker, Vector2.RIGHT, _attacker.team_id, true, MissileWeapon.TAP_HOLD_SEC + 0.05)
	if not _missile.has_lock():
		failures.append("holding after lock should keep the lock marker")
	if not _missile.is_painting:
		failures.append("holding after lock should still paint a new line")
	if _missile.lock_status_text() != "已锁定":
		failures.append("held lock status '%s', expected 已锁定" % _missile.lock_status_text())
	if _missile.ammo != ammo_before:
		failures.append("re-aim consumed ammo")
	if not _live_missiles().is_empty():
		failures.append("re-aim launched missiles")
	_missile.tick_trigger(_attacker, Vector2.RIGHT, _attacker.team_id, false, 0.016)
	if _missile.lock_target != _victim:
		failures.append("re-aim release should lock victim again")
	if not _missile.tick_trigger(_attacker, Vector2.RIGHT, _attacker.team_id, true, 0.016):
		pass
	_missile.tick_trigger(_attacker, Vector2.RIGHT, _attacker.team_id, false, 0.016)
	var missiles := _live_missiles()
	if missiles.size() != MissileWeapon.VOLLEY_COUNT:
		failures.append("tap-fire spawned %s missiles, expected %s" % [missiles.size(), MissileWeapon.VOLLEY_COUNT])
	var origin := _attacker.global_position
	var angles: Array[float] = []
	for node in missiles:
		if node.global_position.distance_to(origin) > 8.0:
			failures.append("missile did not start at hull center: %s" % node.global_position)
			break
		var missile := node as CharacterBody2D
		if missile == null:
			failures.append("missile is not a physics body")
			continue
		if missile.get("target") != _victim:
			failures.append("missile target is %s, expected locked victim" % missile.get("target"))
		angles.append(missile.velocity.angle())
	angles.sort()
	for i in range(1, angles.size()):
		var gap := rad_to_deg(angles[i] - angles[i - 1])
		if gap + 0.01 < MissileWeapon.STEP_DEG:
			failures.append("adjacent missile gap %.1f deg, expected >= %s" % [gap, MissileWeapon.STEP_DEG])
			break
	if _missile.has_lock():
		failures.append("lock should clear after launch")
	var probe := HomingMissile.new()
	probe.target = _victim
	_victim.is_dead = true
	probe._steer(0.05)
	if probe.target == _behind:
		failures.append("dead lock should not retarget another ship")
	if probe.target != null:
		failures.append("dead lock should drop instead of keeping a corpse")
	_victim.is_dead = false
	probe.free()
	return failures


func _check_npc_paint() -> PackedStringArray:
	var failures: PackedStringArray = []
	var extra := MissileWeapon.new()
	extra.max_range = 850.0
	extra.ammo = 6
	extra.max_ammo = 6
	extra.can_fire = true
	_attacker.weapon_slots[1].weapon = extra
	var policy = _WeaponPolicy.new()
	var profile = _Profile.new()
	policy.evaluate(_attacker, profile, _victim, false, 0.05)
	if policy.primary_slot != 1:
		failures.append("NPC primary_slot %s, expected 1 (missile)" % policy.primary_slot)
	if policy.fire_slots[1]:
		failures.append("NPC fired missile before locking")
	if not policy.fire_held[1]:
		failures.append("NPC should hold to paint a missile lock")
	policy.evaluate(_attacker, profile, _victim, false, 0.3)
	if policy.fire_held[1]:
		failures.append("NPC should release after painting long enough")
	if policy.fire_slots[1]:
		failures.append("NPC released and fired in the same beat")
	extra.tick_trigger(_attacker, Vector2.RIGHT, _attacker.team_id, true, 0.05)
	extra.tick_trigger(_attacker, Vector2.RIGHT, _attacker.team_id, false, 0.016)
	if extra.lock_target != _victim:
		failures.append("NPC paint+release did not lock victim")
	policy.evaluate(_attacker, profile, _victim, false, 0.016)
	if not policy.fire_slots[1]:
		failures.append("NPC did not fire after missile lock")
	_attacker.weapon_slots[1].weapon = _missile
	extra.free()
	return failures


func _paint_release(direction: Vector2) -> void:
	_missile.tick_trigger(_attacker, direction, _attacker.team_id, true, 0.016)
	_missile.tick_trigger(_attacker, direction, _attacker.team_id, false, 0.016)


func _face(direction: Vector2) -> void:
	var rot := _attacker.get_node_or_null("RotationNode") as Node2D
	if rot:
		rot.rotation = direction.angle()


func _zero_shields() -> void:
	for ship in [_victim, _behind, _attacker, _far]:
		if ship == null:
			continue
		ship.shield = 0.0
		ship._since_last_hit = 0.0


func _wait_for_impact(victim_hp: int, behind_hp: int, self_hp: int, frames_left: int) -> void:
	if frames_left <= 0:
		_failures.append("missiles never damaged the locked target")
		_finish()
		return
	if _victim.hp < victim_hp:
		if _behind.hp != behind_hp:
			_failures.append("behind-target took damage from locked volley")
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
		finish_check(0)
	else:
		for line in _failures:
			push_error("missile_weapon_check: " + line)
		finish_check(1)
