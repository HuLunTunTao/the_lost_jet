class_name NpcAttackState
extends NpcState

const _Hull := preload("res://scripts/entity/ship/npc/npc_hull.gd")
## 绕建筑接近时，在 hull 外包络外再留出的间隙（像素）。
const APPROACH_MARGIN := 96.0


func tick(pilot, ship: Ship, _delta: float) -> String:
	if NpcProfile.should_enter_flee(pilot.profile.hp_ratio_of(ship), pilot.profile.flee_hp_ratio):
		return "Flee"
	if _protectee_alive(pilot) and pilot.profile.duty == NpcProfile.Duty.GUARD:
		return "Guard"
	if (
		pilot.profile.personality == NpcProfile.Personality.DEFENSIVE
		and ship.global_position.distance_to(pilot.home_position) > pilot.profile.leash_radius
	):
		return "Return"
	var target := pick_target(pilot, ship)
	if target != null:
		return ""
	if pilot.perception.last_seen_valid:
		if ship.global_position.distance_to(pilot.perception.last_seen_pos) <= 48.0:
			pilot.perception.last_seen_valid = false
			return "Idle"
		return ""
	return "Idle"


func fill_intent(pilot, ship: Ship, intent: NpcIntent) -> void:
	intent.mode = NpcIntent.Mode.ATTACK
	intent.allow_fire = intent.target != null
	intent.allow_thrust = not pilot.low_fuel
	intent.nav_grid = _find_nav_grid(ship)
	var range_keep: float = intent.desired_range
	var target := NpcPerception.live_combatant(intent.target)
	intent.target = target
	if target != null:
		var engage_goal := _engage_goal(ship, target, range_keep)
		if not _has_engagement_los(ship, target, intent.nav_grid):
			# 无射界：只绕障接近，不开火。
			intent.allow_fire = false
			intent.move_goal = _approach_goal(ship, target, engage_goal, intent.nav_grid)
		else:
			intent.move_goal = engage_goal
	elif pilot.perception.last_seen_valid:
		intent.move_goal = pilot.perception.last_seen_pos
		intent.allow_fire = false
	else:
		intent.move_goal = ship.global_position
		intent.allow_thrust = false


static func _engage_goal(ship: Ship, target: Combatant, range_keep: float) -> Vector2:
	var host_bldg := _host_building(target)
	if host_bldg != null:
		var bldg_r := NpcHull.hull_extent_radius(host_bldg)
		var effective_range := range_keep + bldg_r
		var away := ship.global_position - host_bldg.global_position
		if away.length_squared() < 1.0:
			away = target.global_position - host_bldg.global_position
		if away.length_squared() < 0.0001:
			away = ship.facing_direction()
		if away.length_squared() < 0.0001:
			away = Vector2.RIGHT
		return host_bldg.global_position + away.normalized() * effective_range
	return _hold_point(ship.global_position, target.global_position, range_keep)


static func _approach_goal(
		ship: Ship,
		target: Combatant,
		engage_goal: Vector2,
		grid
	) -> Vector2:
	if grid != null and grid.has_method(&"find_path"):
		var path: PackedVector2Array = grid.find_path(ship.global_position, engage_goal, false)
		if path.size() >= 2:
			return path[1]
	var blocker := _blocking_building(ship, target)
	if blocker != null:
		return _flank_point(blocker, target.global_position)
	return engage_goal


static func _flank_point(building: Building, target_pos: Vector2) -> Vector2:
	var center := building.global_position
	var outward := target_pos - center
	if outward.length_squared() < 1.0:
		outward = Vector2.RIGHT
	var radius := NpcHull.hull_extent_radius(building) + APPROACH_MARGIN
	return center + outward.normalized() * radius


static func _has_engagement_los(ship: Ship, target: Combatant, grid) -> bool:
	var from := ship.global_position
	var to := target.global_position
	if grid != null and grid.has_method(&"has_line_of_sight"):
		return grid.has_line_of_sight(from, to)
	return _blocking_building(ship, target) == null


static func _blocking_building(ship: Ship, target: Combatant) -> Building:
	if ship == null or target == null or not ship.is_inside_tree():
		return null
	var tree := ship.get_tree()
	if tree == null:
		return null
	for node in tree.get_nodes_in_group(&"obstacle"):
		if not (node is Building):
			continue
		var bldg := node as Building
		if bldg.is_combat_dead():
			continue
		if _segment_blocked_by_building(ship.global_position, target.global_position, bldg, ship.hull_radius()):
			return bldg
	return null


static func _segment_blocked_by_building(from: Vector2, to: Vector2, host: Building, inflate: float) -> bool:
	var seg := to - from
	var seg_len := seg.length()
	if seg_len < 8.0:
		return false
	var dir := seg / seg_len
	var steps := 4
	for i in range(1, steps):
		var p := from + dir * (seg_len * float(i) / float(steps))
		var q: Dictionary = _Hull.query_body(host, p, inflate * 0.35)
		if float(q.get("sdf", 999.0)) < 0.0:
			return true
	return false


static func _host_building(target: Combatant) -> Building:
	if target is Building:
		return target as Building
	if target is StationTurret:
		var parent = target.get_parent()
		if parent is Building:
			return parent as Building
	return null


static func _find_nav_grid(ship: Ship):
	if ship == null or not ship.is_inside_tree():
		return null
	var node: Node = ship
	while node != null:
		if node is Ground:
			var ground := node as Ground
			if ground.nav_grid != null:
				return ground.nav_grid
		node = node.get_parent()
	for grid_node in ship.get_tree().get_nodes_in_group(&"nav_grid"):
		if grid_node.has_method(&"has_line_of_sight"):
			return grid_node
	return null


static func _hold_point(self_pos: Vector2, target_pos: Vector2, desired_range: float) -> Vector2:
	var away := self_pos - target_pos
	if away.length_squared() < 0.0001:
		away = Vector2.RIGHT
	return target_pos + away.normalized() * desired_range


func _protectee_alive(pilot) -> bool:
	return pilot.live_guard_target() != null
