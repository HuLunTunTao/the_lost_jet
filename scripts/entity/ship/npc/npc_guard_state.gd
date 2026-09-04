class_name NpcGuardState
extends NpcState

const _Hull := preload("res://scripts/entity/ship/npc/npc_hull.gd")


func tick(pilot, ship: Ship, _delta: float) -> String:
	if NpcProfile.should_enter_flee(pilot.profile.hp_ratio_of(ship), pilot.profile.flee_hp_ratio):
		return "Flee"
	if not _protectee_alive(pilot):
		if pilot.perception.has_engageable_enemy(ship, pilot.profile):
			return "Attack"
		return "Idle"
	return ""


func pick_target(pilot, ship: Ship) -> Ship:
	return super.pick_target(pilot, ship)


func fill_intent(pilot, ship: Ship, intent: NpcIntent) -> void:
	intent.mode = NpcIntent.Mode.GUARD
	intent.allow_fire = intent.target_ship != null
	intent.allow_thrust = not pilot.low_fuel
	var group = _live_escort(pilot)
	if group != null:
		intent.move_goal = group.slot_position(pilot.escort_slot)
		intent.feedforward_velocity = group.protectee_velocity
		intent.orbit_center = group.protectee_position()
		intent.orbit_radius = group.ring_radius_px
		_fill_contour(intent, ship, group.protectee, group.contour_inflate)
		return
	var protectee: Node2D = pilot.live_guard_target()
	if protectee == null:
		intent.move_goal = ship.global_position
		intent.allow_thrust = false
		return
	var threat: Ship = NpcPerception.live_ship(intent.target_ship)
	intent.target_ship = threat
	var hold_r: float = maxf(float(pilot.profile.minimum_safe_range), float(pilot.profile.guard_offset))
	intent.orbit_center = protectee.global_position
	intent.orbit_radius = hold_r
	var inflate := maxf(hold_r - _Hull.min_half_extent_body(protectee), 16.0)
	_fill_contour(intent, ship, protectee, inflate)
	var away: Vector2
	if threat != null:
		away = threat.global_position - protectee.global_position
	else:
		away = ship.global_position - protectee.global_position
	if away.length_squared() < 1.0:
		away = ship.facing_direction()
		if away.length_squared() < 0.0001:
			away = Vector2.RIGHT
	intent.move_goal = _Hull.ray_surface_body(protectee, protectee.global_position, away, inflate)


func _live_escort(pilot):
	var group = pilot.escort
	if not is_instance_valid(group):
		pilot.escort = null
		return null
	return group


func _protectee_alive(pilot) -> bool:
	return pilot.live_guard_target() != null


func _fill_contour(intent: NpcIntent, ship: Ship, protectee: Node2D, inflate: float) -> void:
	if protectee == null or not is_instance_valid(protectee):
		intent.contour_active = false
		return
	var prim: Dictionary = _Hull.primary_shape(protectee)
	# 圆船继续走已调好的极坐标圆环；矩形/胶囊才贴轮廓。
	if prim.is_empty() or prim.shape is CircleShape2D:
		intent.contour_active = false
		return
	var q: Dictionary = _Hull.query_body(protectee, ship.global_position, inflate)
	intent.contour_active = true
	intent.contour_closest = q.closest
	intent.contour_normal = q.normal
	intent.contour_sdf = q.sdf
