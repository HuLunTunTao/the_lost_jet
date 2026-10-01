extends "res://scripts/entity/ship/projectile_pool.gd"

## 专用细分探针副本；生产池不添加逐候选计时分支。runner 核对原方法哈希，防止诊断实现过期。
var _profile_sim: bool = true

func tick(delta: float) -> void:
	_profile_sim = _Probe.enabled
	super.tick(delta)


func _tick_array(delta: float) -> void:
	if _array_live <= 0:
		return
	var roster = _roster()
	var static_started := _Probe.begin() if _profile_sim else 0
	_refresh_static_targets(roster)
	if _profile_sim:
		_Probe.end(&"ProjectilePool.static_refresh", static_started)
	var i := 0
	while i < _array_live:
		_life[i] -= delta
		if _life[i] <= 0.0:
			_retire_array(i)
			continue
		var collide_started := _Probe.begin()
		var hit := _advance_one(i, delta, roster)
		_Probe.end(&"ProjectilePool.collide", collide_started)
		if hit:
			_retire_array(i)
			continue
		i += 1



func _advance_one(i: int, delta: float, roster) -> bool:
	var math_started := _Probe.begin() if _profile_sim else 0
	var travel := _vel[i] * delta
	var dist := travel.length()
	var steps := 1
	if dist > STEP_PX:
		steps = maxi(1, int(ceil(dist / STEP_PX)))
	var step := travel / float(steps)
	if _profile_sim:
		_Probe.end(&"ProjectilePool.advance_math", math_started)
	var collect_started := _Probe.begin() if _profile_sim else 0
	_hit_scratch.clear()
	if roster != null:
		roster.collect_near(_pos[i], CIRCLE_PAD + dist, _hit_scratch)
	if _profile_sim:
		_Probe.end(&"ProjectilePool.collect_near", collect_started)
		_Probe.bump(&"projectile.candidates", _hit_scratch.size())
		_Probe.bump(&"projectile.steps", steps)
	var p0 := _pos[i]
	for _s in steps:
		var p1 := p0 + step
		if _collide_segment(i, p0, p1, _hit_scratch):
			_pos[i] = p1
			return true
		p0 = p1
	_pos[i] = p0
	return false



func _collide_segment(i: int, p0: Vector2, p1: Vector2, near: Array) -> bool:
	var team := _team[i]
	var owner_id := _owner_id[i]
	var host_id := _host_id[i]
	var dmg := _damage[i]
	var dtype := _dtype[i]
	for item in near:
		if not is_instance_valid(item) or not (item is Combatant):
			continue
		var combatant := item as Combatant
		if combatant is Building:
			continue
		if _try_hit_combatant(combatant, p0, p1, team, owner_id, host_id, dmg, dtype):
			return true
	for building in _buildings:
		if not is_instance_valid(building) or not (building is Node2D):
			continue
		if p0.distance_squared_to((building as Node2D).global_position) > 250000.0:
			continue
		if _try_hit_combatant(building as Combatant, p0, p1, team, owner_id, host_id, dmg, dtype):
			return true
	if _space == null:
		return false
	var ray_started := _Probe.begin() if _profile_sim else 0
	var query := PhysicsRayQueryParameters2D.create(p0, p1)
	query.collision_mask = OBSTACLE_MASK
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.hit_from_inside = true
	var hit := _space.intersect_ray(query)
	if _profile_sim:
		_Probe.end(&"ProjectilePool.obstacle_ray", ray_started)
	if hit.is_empty():
		return false
	var collider = hit.get("collider")
	if collider == null or not is_instance_valid(collider):
		return false
	if collider is Combatant:
		return false
	if collider.has_method("hit"):
		var damage_started := _Probe.begin() if _profile_sim else 0
		CombatDamage.apply_to(collider, float(dmg), dtype as CombatDamage.Type)
		if _profile_sim:
			_Probe.end(&"ProjectilePool.damage", damage_started)
	return true



func _try_hit_combatant(
	combatant: Combatant,
	p0: Vector2,
	p1: Vector2,
	team: int,
	owner_id: int,
	host_id: int,
	dmg: int,
	dtype: int
) -> bool:
	var filter_started := _Probe.begin() if _profile_sim else 0
	if _is_shooter_side(combatant, owner_id, host_id):
		if _profile_sim:
			_Probe.end(&"ProjectilePool.candidate_filter", filter_started)
		return false
	if combatant.team_id == team:
		if _profile_sim:
			_Probe.end(&"ProjectilePool.candidate_filter", filter_started)
		return false
	if _profile_sim:
		_Probe.end(&"ProjectilePool.candidate_filter", filter_started)
	if not _hits_body(combatant, p0, p1):
		return false
	var damage_started := _Probe.begin() if _profile_sim else 0
	CombatDamage.apply_to(combatant, float(dmg), dtype as CombatDamage.Type)
	if _profile_sim:
		_Probe.end(&"ProjectilePool.damage", damage_started)
	return true



func _hits_body(body: Node, p0: Vector2, p1: Vector2) -> bool:
	var read_started := _Probe.begin() if _profile_sim else 0
	if body is Ship or body.is_in_group("station_turret"):
		if not (body is Node2D):
			if _profile_sim:
				_Probe.end(&"ProjectilePool.target_read", read_started)
			return false
		var origin := (body as Node2D).global_position
		var radius := BULLET_RADIUS + _body_radius(body)
		if _profile_sim:
			_Probe.end(&"ProjectilePool.target_read", read_started)
		var geometry_started := _Probe.begin() if _profile_sim else 0
		var hit := _dist_seg_sq(origin, p0, p1) <= radius * radius
		if _profile_sim:
			_Probe.end(&"ProjectilePool.circle_geometry", geometry_started)
		return hit
	var items = _Hull.shape_list(body)
	if _profile_sim:
		_Probe.end(&"ProjectilePool.target_read", read_started)
	var geometry_started := _Probe.begin() if _profile_sim else 0
	if items.is_empty():
		var hit := _hits_shapes(body, body, p0, p1)
		if _profile_sim:
			_Probe.end(&"ProjectilePool.shape_geometry", geometry_started)
		return hit
	for item in items:
		if _shape_hits(item.shape, item.xf, p0, p1):
			if _profile_sim:
				_Probe.end(&"ProjectilePool.shape_geometry", geometry_started)
			return true
	if _profile_sim:
		_Probe.end(&"ProjectilePool.shape_geometry", geometry_started)
	return false



func _retire_array(i: int) -> void:
	var retire_started := _Probe.begin() if _profile_sim else 0
	var last := _array_live - 1
	if i != last:
		_pos[i] = _pos[last]
		_vel[i] = _vel[last]
		_color[i] = _color[last]
		_life[i] = _life[last]
		_team[i] = _team[last]
		_damage[i] = _damage[last]
		_dtype[i] = _dtype[last]
		_owner_id[i] = _owner_id[last]
		_host_id[i] = _host_id[last]
	_array_live = last
	_Probe.bump(&"projectile.release")
	if _profile_sim:
		_Probe.end(&"ProjectilePool.retire", retire_started)
