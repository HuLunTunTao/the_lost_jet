class_name NpcWeaponPolicy
extends RefCounted

## 选槽、交战距离、开火角。投射预判独立可单测。

const PROJECTILE_ALIGN_DEG := 6.0
const LASER_ALIGN_DEG := 3.0
const MISSILE_ALIGN_DEG := 8.0
const MISSILE_PAINT_SEC := 0.2
const SHIP_LAYER_MASK := 2
const STICKY_SCORE_MARGIN := 35.0

var desired_range: float = 450.0
var max_range: float = 900.0
var fire_slots: Array[bool] = [false, false, false, false]
var fire_held: Array[bool] = [false, false, false, false]
var primary_slot: int = 0
var aim_point: Vector2 = Vector2.ZERO
var can_fire_primary: bool = false
var is_primary_laser: bool = false
var is_primary_melee: bool = false
var _sticky_slot: int = -1
var _missile_hold_time: float = 0.0


func evaluate(ship: Ship, profile: NpcProfile, target, use_bold: bool, delta: float = 0.016666) -> void:
	target = NpcPerception.live_combatant(target)
	for i in 4:
		if i < fire_slots.size():
			fire_slots[i] = false
		else:
			fire_slots.append(false)
		if i < fire_held.size():
			fire_held[i] = false
		else:
			fire_held.append(false)
	desired_range = 450.0
	max_range = 900.0
	primary_slot = 0
	can_fire_primary = false
	is_primary_laser = false
	is_primary_melee = false
	aim_point = ship.global_position + ship.facing_direction() * 200.0 if ship else Vector2.ZERO
	if ship == null:
		return
	var slot_count := mini(4, ship.weapon_slots.size())
	if slot_count <= 0:
		return
	var dist := 0.0
	if target != null:
		dist = ship.global_position.distance_to(target.global_position)
	primary_slot = _choose_primary(ship, slot_count, dist, use_bold, profile)
	var pref_max := _slot_ranges(ship, primary_slot)
	desired_range = pref_max.x
	max_range = pref_max.y
	is_primary_laser = _is_laser(ship, primary_slot)
	is_primary_melee = _is_melee(ship, primary_slot)
	if use_bold and profile:
		desired_range *= profile.bold_range_multiplier
	# 近战必须贴船体，不能被 minimum_safe_range 推开。
	if profile and not is_primary_melee:
		desired_range = maxf(profile.minimum_safe_range, desired_range)
	if target == null:
		return
	var muzzle := _muzzle_of(ship, primary_slot)
	var bullet_speed := _bullet_speed(ship, primary_slot)
	if is_primary_laser or is_primary_melee or _is_missile(ship, primary_slot):
		# 导弹会自己拐弯，预判拦截点反而让机头拧向未来位置。
		aim_point = target.global_position
	else:
		aim_point = solve_intercept(
			muzzle,
			float(bullet_speed),
			target.global_position,
			target.combat_velocity()
		)
	var to_aim := aim_point - ship.global_position
	if to_aim.length_squared() < 0.0001:
		return
	var aim_dir := to_aim.normalized()
	var facing := ship.facing_direction()
	var aligned := true
	if not is_primary_melee:
		var align_deg := LASER_ALIGN_DEG if is_primary_laser else _projectile_align_deg(dist, pref_max.x, pref_max.y)
		if _is_missile(ship, primary_slot):
			# 先对准再画线；真正锁还要射线打中，所以按住可以比开火角稍宽。
			align_deg = MISSILE_ALIGN_DEG
		aligned = absf(rad_to_deg(facing.angle_to(aim_dir))) < align_deg
	var in_max := dist <= max_range
	if is_primary_melee:
		in_max = target is Ship and MeleeWeapon.can_reach(ship, target as Ship)
	var weapon := _weapon_at(ship, primary_slot)
	can_fire_primary = (
		weapon != null
		and weapon.can_fire
		and weapon.ammo >= weapon.ammo_cost
		and in_max
		and aligned
	)
	if is_primary_laser:
		if dist >= pref_max.x and not use_bold:
			can_fire_primary = false
		if profile and profile.hp_ratio_of(ship) < profile.flee_hp_ratio + 0.15 and not use_bold:
			can_fire_primary = false
		if _friendly_blocking(ship, target):
			can_fire_primary = false
	if _is_missile(ship, primary_slot):
		_tick_missile_trigger(ship, primary_slot, can_fire_primary, delta)
		return
	if can_fire_primary:
		fire_slots[primary_slot] = true


func _tick_missile_trigger(ship: Ship, slot: int, can_engage: bool, delta: float) -> void:
	var weapon := _weapon_at(ship, slot)
	if not (weapon is MissileWeapon):
		_missile_hold_time = 0.0
		return
	var missile := weapon as MissileWeapon
	if missile.has_lock():
		_missile_hold_time = 0.0
		if missile.can_fire and missile.ammo >= missile.ammo_cost:
			fire_slots[slot] = true
		return
	if not can_engage:
		_missile_hold_time = 0.0
		return
	_missile_hold_time += maxf(delta, 0.0)
	var facing := ship.facing_direction()
	var painted := missile.peek_hostile(ship, facing, ship.team_id)
	if _missile_hold_time >= MISSILE_PAINT_SEC and painted != null:
		# 松开这一拍完成锁定，下一拍再开火。
		fire_held[slot] = false
		_missile_hold_time = 0.0
	else:
		fire_held[slot] = true


func _choose_primary(ship: Ship, slot_count: int, dist: float, use_bold: bool, profile: NpcProfile) -> int:
	var ready: Array[int] = []
	for i in slot_count:
		var weapon := _weapon_at(ship, i)
		if weapon == null:
			continue
		if weapon.can_fire and weapon.ammo >= weapon.ammo_cost:
			ready.append(i)
	var pool: Array[int] = []
	if ready.is_empty():
		for i in slot_count:
			pool.append(i)
	else:
		pool = ready
	var in_range: Array[int] = []
	for i in pool:
		var ranges := _slot_ranges(ship, i)
		if dist <= ranges.y:
			in_range.append(i)
	var candidates: Array[int] = in_range if not in_range.is_empty() else pool
	if use_bold:
		var close_ready: Array[int] = []
		for i in candidates:
			if i in ready and _is_close_weapon(ship, i):
				close_ready.append(i)
		if not close_ready.is_empty():
			candidates = close_ready
		return _best_by_score(ship, candidates, dist, true, profile)
	return _best_by_score(ship, candidates, dist, false, profile)


func _best_by_score(ship: Ship, candidates: Array[int], dist: float, use_bold: bool, _profile: NpcProfile) -> int:
	var best_i := candidates[0] if not candidates.is_empty() else 0
	var best_s := -INF
	var sticky_s := -INF
	var sticky_ok := false
	for i in candidates:
		var score := _slot_score(ship, i, dist, use_bold)
		if i == _sticky_slot:
			sticky_s = score
			sticky_ok = true
		if score > best_s:
			best_s = score
			best_i = i
	# 槽位切换会跳变 desired_range / 预判点；需要明显更好才换。
	if sticky_ok and best_i != _sticky_slot and best_s < sticky_s + STICKY_SCORE_MARGIN:
		best_i = _sticky_slot
	_sticky_slot = best_i
	return best_i


func _slot_score(ship: Ship, index: int, dist: float, use_bold: bool) -> float:
	var ranges := _slot_ranges(ship, index)
	if use_bold:
		var score := -ranges.x
		if _is_laser(ship, index):
			score += 80.0
		return score
	var score := -absf(ranges.x - dist)
	var weapon := _weapon_at(ship, index)
	if weapon and weapon.max_ammo > 0:
		score += 40.0 * (float(weapon.ammo) / float(weapon.max_ammo))
	return score


func _is_close_weapon(ship: Ship, index: int) -> bool:
	if _is_laser(ship, index) or _is_melee(ship, index):
		return true
	return _slot_ranges(ship, index).x <= 300.0


func _is_laser(ship: Ship, index: int) -> bool:
	var weapon := _weapon_at(ship, index)
	if weapon is LaserWeapon:
		return true
	var def := _def_at(ship, index)
	return def != null and def.kind == WeaponLoadout.Kind.LASER


func _is_melee(ship: Ship, index: int) -> bool:
	var weapon := _weapon_at(ship, index)
	if weapon is MeleeWeapon:
		return true
	var def := _def_at(ship, index)
	return def != null and def.kind == WeaponLoadout.Kind.MELEE


func _is_missile(ship: Ship, index: int) -> bool:
	# 场景实例和 kind 回退都认，避免只挂了 script 或只改了资源时漏判。
	var weapon := _weapon_at(ship, index)
	if weapon is MissileWeapon:
		return true
	var def := _def_at(ship, index)
	return def != null and def.kind == WeaponLoadout.Kind.MISSILE


func _weapon_at(ship: Ship, index: int) -> Weapon:
	if index < 0 or index >= ship.weapon_slots.size():
		return null
	var slot: WeaponSlot = ship.weapon_slots[index]
	if slot == null or not is_instance_valid(slot.weapon):
		return null
	return slot.weapon


func _def_at(ship: Ship, index: int) -> WeaponLoadout:
	if ship.loadout == null or index < 0 or index >= ship.loadout.weapons.size():
		return null
	return ship.loadout.weapons[index]


func _slot_ranges(ship: Ship, index: int) -> Vector2:
	if _is_melee(ship, index):
		var pulse := MeleeWeapon.pulse_radius_for_ship(ship)
		return Vector2(pulse, pulse + ship.hull_radius())
	var def := _def_at(ship, index)
	if def:
		return Vector2(def.preferred_range, def.max_range)
	return Vector2(450.0, 900.0)


func _bullet_speed(ship: Ship, index: int) -> int:
	var weapon := _weapon_at(ship, index)
	if weapon is ProjectileWeapon:
		return (weapon as ProjectileWeapon).bullet_speed
	var def := _def_at(ship, index)
	if def:
		return def.bullet_speed
	return 600


func _muzzle_of(ship: Ship, index: int) -> Vector2:
	if index >= 0 and index < ship.weapon_slots.size() and is_instance_valid(ship.weapon_slots[index]):
		return ship.weapon_slots[index].global_position
	return ship.global_position + ship.facing_direction() * 31.0


func _projectile_align_deg(dist: float, preferred: float, max_r: float) -> float:
	# 距离越远，命中角越紧，避免远距离乱打。
	var span := maxf(max_r - preferred, 1.0)
	var t := clampf((dist - preferred) / span, 0.0, 1.0)
	return lerpf(PROJECTILE_ALIGN_DEG, 2.0, t)


func _friendly_blocking(ship: Ship, target: Combatant) -> bool:
	if ship == null or target == null or not ship.is_inside_tree():
		return false
	var world := ship.get_world_2d()
	if world == null:
		return false
	var query := PhysicsRayQueryParameters2D.create(ship.global_position, target.global_position)
	query.collision_mask = SHIP_LAYER_MASK
	query.exclude = [ship.get_rid()]
	var hit := world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	var collider: Variant = hit.get("collider")
	if collider is Ship and (collider as Ship).team_id == ship.team_id and collider != target:
		return true
	return false


static func solve_intercept(muzzle: Vector2, bullet_speed: float, target_pos: Vector2, target_vel: Vector2) -> Vector2:
	var p := target_pos - muzzle
	var v := target_vel
	var s := bullet_speed
	if s <= 0.001:
		return target_pos
	var a := v.dot(v) - s * s
	var b := 2.0 * p.dot(v)
	var c := p.dot(p)
	var t := -1.0
	if absf(a) < 0.0001:
		if absf(b) > 0.0001:
			t = -c / b
	else:
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var sqrt_d := sqrt(disc)
			var t1 := (-b - sqrt_d) / (2.0 * a)
			var t2 := (-b + sqrt_d) / (2.0 * a)
			if t1 > 0.0 and t2 > 0.0:
				t = minf(t1, t2)
			elif t1 > 0.0:
				t = t1
			elif t2 > 0.0:
				t = t2
	if t <= 0.0:
		return target_pos
	return target_pos + target_vel * t


static func intercept_error_px(muzzle: Vector2, bullet_speed: float, target_pos: Vector2, target_vel: Vector2) -> float:
	var aim := solve_intercept(muzzle, bullet_speed, target_pos, target_vel)
	if bullet_speed <= 0.001:
		return aim.distance_to(target_pos)
	var travel := muzzle.distance_to(aim)
	var t := travel / bullet_speed
	var future := target_pos + target_vel * t
	return future.distance_to(aim)
