class_name NpcAttackState
extends NpcState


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
	intent.allow_fire = intent.target_ship != null
	intent.allow_thrust = not pilot.low_fuel
	var range_keep: float = maxf(float(pilot.profile.minimum_safe_range), intent.desired_range)
	if intent.target_ship != null and is_instance_valid(intent.target_ship):
		intent.move_goal = _hold_point(ship.global_position, intent.target_ship.global_position, range_keep)
	elif pilot.perception.last_seen_valid:
		intent.move_goal = pilot.perception.last_seen_pos
		intent.allow_fire = false
	else:
		intent.move_goal = ship.global_position
		intent.allow_thrust = false


static func _hold_point(self_pos: Vector2, target_pos: Vector2, desired_range: float) -> Vector2:
	var away := self_pos - target_pos
	if away.length_squared() < 0.0001:
		away = Vector2.RIGHT
	return target_pos + away.normalized() * desired_range


func _protectee_alive(pilot) -> bool:
	if pilot.guard_target == null or not is_instance_valid(pilot.guard_target):
		return false
	if pilot.guard_target is Ship and (pilot.guard_target as Ship).is_dead:
		return false
	return true
